-- 002 Funktionen: die einzige Schnittstelle zwischen n8n und der Datenbank

-- Prüfsumme über alles, was das Ergebnis des Einlesens beeinflusst.
create or replace function rag.document_hash(p_doc jsonb, p_pipeline text)
returns text
language sql
stable
set search_path = ''
as $$
  select encode(sha256(convert_to(jsonb_build_array(
    p_doc ->> 'title', p_doc ->> 'category', p_doc ->> 'version', p_doc ->> 'text', p_pipeline
  )::text, 'UTF8')), 'hex');
$$;

-- Muss dieses Dokument eingelesen werden? Läuft vor den Embeddings und spart Kosten.
create or replace function rag.check_document(p_doc jsonb, p_pipeline text)
returns table (source_key text, needs_ingest boolean, state text)
language sql
stable
security definer
set search_path = ''
as $$
  select
    p_doc ->> 'source_key',
    d.id is null or d.content_hash <> rag.document_hash(p_doc, p_pipeline),
    case
      when d.id is null then 'neu'
      when d.content_hash <> rag.document_hash(p_doc, p_pipeline) then 'geaendert'
      else 'unveraendert'
    end
  from (select 1) as eine_zeile
  left join rag.documents d on d.source_key = p_doc ->> 'source_key';
$$;

-- Ersetzt ein Dokument mit allen Abschnitten in einer Transaktion.
-- Schlägt etwas fehl, bleibt der alte Stand vollständig erhalten.
create or replace function rag.upsert_document(p_doc jsonb, p_pipeline text, p_chunks jsonb)
returns table (source_key text, state text, chunk_count integer)
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_key    text := p_doc ->> 'source_key';
  v_hash   text := rag.document_hash(p_doc, p_pipeline);
  v_id     bigint;
  v_old    text;
  v_count  integer;
begin
  if jsonb_typeof(p_chunks) is distinct from 'array' or jsonb_array_length(p_chunks) = 0 then
    raise exception 'p_chunks muss eine nicht leere Liste sein';
  end if;

  -- Zwei gleichzeitige Läufe für dasselbe Dokument warten aufeinander.
  perform pg_advisory_xact_lock(hashtextextended('rag:' || v_key, 0));

  select d.id, d.content_hash into v_id, v_old
  from rag.documents d where d.source_key = v_key;

  if v_old = v_hash then
    return query
      select d.source_key, 'unveraendert'::text, d.chunk_count
      from rag.documents d where d.id = v_id;
    return;
  end if;

  v_count := jsonb_array_length(p_chunks);

  insert into rag.documents as d (source_key, title, category, version, content_hash, pipeline, chunk_count)
  values (v_key, p_doc ->> 'title', p_doc ->> 'category', p_doc ->> 'version', v_hash, p_pipeline, v_count)
  on conflict on constraint documents_source_key_key do update set
    title = excluded.title,
    category = excluded.category,
    version = excluded.version,
    content_hash = excluded.content_hash,
    pipeline = excluded.pipeline,
    chunk_count = excluded.chunk_count,
    updated_at = now()
  returning d.id into v_id;

  delete from rag.chunks c where c.document_id = v_id;

  insert into rag.chunks (document_id, chunk_index, heading, content, embedding)
  select v_id, (c ->> 'index')::integer, coalesce(c ->> 'heading', ''), c ->> 'content',
         (c ->> 'embedding')::extensions.vector(768)
  from jsonb_array_elements(p_chunks) as c;

  return query select v_key, case when v_old is null then 'neu' else 'aktualisiert' end, v_count;
end;
$$;

-- Hybridsuche: Bedeutung (Vektor) und Stichwort (deutsche Volltextsuche),
-- zusammengeführt mit Reciprocal Rank Fusion (k = 60).
create or replace function rag.hybrid_search(
  p_question   text,
  p_embedding  text,
  p_category   text default null,
  p_limit      integer default 6
)
returns table (
  chunk_id bigint, source_key text, title text, category text, version text,
  chunk_index integer, heading text, content text,
  similarity double precision, vector_rank bigint, keyword_rank bigint, score double precision
)
language sql
stable
security definer
set search_path = ''
as $$
  with eingabe as (
    select
      p_embedding::extensions.vector(768) as vektor,
      -- Wörter mit ODER verknüpfen: Eine Frage enthält immer auch Wörter, die im Text fehlen.
      (select string_agg('''' || replace(replace(w, '\', '\\'), '''', '''''') || '''', ' | ')
       from unnest(tsvector_to_array(to_tsvector('german'::regconfig, p_question))) as w)::tsquery as woerter
  ),
  nach_vektor as (
    select c.id, row_number() over (order by c.embedding operator(extensions.<=>) e.vektor) as rang
    from rag.chunks c
    join rag.documents d on d.id = c.document_id
    cross join eingabe e
    where p_category is null or d.category = p_category
    order by c.embedding operator(extensions.<=>) e.vektor
    limit 20
  ),
  nach_wort as (
    select c.id, row_number() over (order by ts_rank_cd(c.search_text, e.woerter) desc, c.id) as rang
    from rag.chunks c
    join rag.documents d on d.id = c.document_id
    cross join eingabe e
    where c.search_text @@ e.woerter and (p_category is null or d.category = p_category)
    order by ts_rank_cd(c.search_text, e.woerter) desc, c.id
    limit 20
  )
  select
    c.id, d.source_key, d.title, d.category, d.version, c.chunk_index, c.heading, c.content,
    1 - (c.embedding operator(extensions.<=>) e.vektor),
    v.rang, w.rang,
    coalesce(1.0 / (60 + v.rang), 0)::double precision + coalesce(1.0 / (60 + w.rang), 0)::double precision
  from nach_vektor v
  full join nach_wort w on w.id = v.id
  join rag.chunks c on c.id = coalesce(v.id, w.id)
  join rag.documents d on d.id = c.document_id
  cross join eingabe e
  order by 12 desc, 9 desc
  limit least(greatest(p_limit, 1), 20);
$$;

-- Anfragebremse: zählt alle Anfragen und begrenzt damit auch die KI-Kosten.
create or replace function rag.begin_request(p_per_minute integer, p_per_day integer)
returns table (allowed boolean, request_id bigint)
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id bigint;
begin
  perform pg_advisory_xact_lock(hashtextextended('rag:requests', 0));
  delete from rag.requests r where r.created_at < now() - interval '30 days';

  if (select count(*) from rag.requests r where r.created_at > now() - interval '1 minute') >= p_per_minute
     or (select count(*) from rag.requests r where r.created_at > now() - interval '1 day') >= p_per_day then
    return query select false, null::bigint;
    return;
  end if;

  insert into rag.requests default values returning id into v_id;
  return query select true, v_id;
end;
$$;

create or replace function rag.finish_request(
  p_request_id bigint, p_status text, p_top_similarity real, p_source_keys jsonb
)
returns void
language sql
security definer
set search_path = ''
as $$
  update rag.requests r set
    finished_at = now(),
    status = left(p_status, 40),
    top_similarity = p_top_similarity,
    source_keys = array(select jsonb_array_elements_text(coalesce(p_source_keys, '[]'::jsonb)))
  where r.id = p_request_id and r.finished_at is null;
$$;
