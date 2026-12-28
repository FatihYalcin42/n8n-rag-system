-- Datenbanktests. Läuft in einer Transaktion und macht am Ende alles rückgängig.
-- Bricht mit "FEHLGESCHLAGEN: ..." ab, sobald eine Erwartung nicht stimmt.
begin;
grant rag_app to current_user;
create temp table ergebnis (nr integer generated always as identity, test text, ok boolean);
grant all on ergebnis to rag_app;

create function pg_temp.vektor(p_stelle integer, p_laenge integer default 768) returns jsonb language sql as $$
  select jsonb_agg(case when i = p_stelle then 1 else 0.001 end order by i) from generate_series(1, p_laenge) i;
$$;
grant execute on function pg_temp.vektor(integer, integer) to rag_app;

set local role rag_app;

do $$
declare
  dok   jsonb := '{"source_key":"test-dok","title":"Testgerät","category":"test-only","version":"1","text":"Alter Text"}';
  dok2  jsonb := dok || '{"text":"Neuer Text"}';
  teile jsonb := jsonb_build_array(
    jsonb_build_object('index',0,'heading','Fehlercodes','content','Fehler E4 bedeutet: Wassertank leer.','embedding',pg_temp.vektor(1)),
    jsonb_build_object('index',1,'heading','Reinigung','content','Die Brühgruppe wöchentlich spülen.','embedding',pg_temp.vektor(2)));
  s text; n integer; b boolean; k text; vr bigint; wr bigint;
begin
  select state into s from rag.check_document(dok,'p1');
  insert into ergebnis(test,ok) values ('Unbekanntes Dokument gilt als neu', s='neu');

  select state, chunk_count into s,n from rag.upsert_document(dok,'p1',teile);
  insert into ergebnis(test,ok) values ('Erstes Einlesen speichert 2 Abschnitte', s='neu' and n=2);

  select needs_ingest into b from rag.check_document(dok,'p1');
  insert into ergebnis(test,ok) values ('Gleiches Dokument braucht kein neues Einlesen', not b);

  select state into s from rag.upsert_document(dok,'p1',teile);
  select count(*) into n from rag.hybrid_search('Test', pg_temp.vektor(1)::text, 'test-only', 20);
  insert into ergebnis(test,ok) values ('Doppeltes Speichern erzeugt keine Dubletten', s='unveraendert' and n=2);

  select needs_ingest into b from rag.check_document(dok,'p2');
  insert into ergebnis(test,ok) values ('Neues Embedding-Modell löst Einlesen aus', b);

  select source_key, vector_rank into k,vr from rag.hybrid_search('xyz', pg_temp.vektor(2)::text, 'test-only', 1);
  insert into ergebnis(test,ok) values ('Vektorsuche findet den nächsten Abschnitt', k='test-dok' and vr=1);

  select keyword_rank into wr from rag.hybrid_search('Was bedeutet Fehler E4?', pg_temp.vektor(2)::text, 'test-only', 5) where content like '%E4%';
  insert into ergebnis(test,ok) values ('Stichwortsuche findet den Fehlercode E4', wr=1);

  select count(*) into n from rag.hybrid_search($q$'); drop table rag.chunks; -- \ ' | & ! :*$q$, pg_temp.vektor(1)::text, 'test-only', 5);
  insert into ergebnis(test,ok) values ('SQL-Zeichen in der Frage sind harmlos', n=2);

  begin
    perform rag.upsert_document(dok2,'p1',jsonb_build_array(jsonb_build_object('index',0,'content','x','embedding',pg_temp.vektor(1,3))));
    b := false;
  exception when others then b := true;
  end;
  select count(*) into n from rag.hybrid_search('Test', pg_temp.vektor(1)::text, 'test-only', 20);
  insert into ergebnis(test,ok) values ('Falsche Vektorlänge: Abbruch, alter Stand bleibt', b and n=2);

  select state into s from rag.upsert_document(dok2,'p1',jsonb_build_array(teile->0));
  select count(*) into n from rag.hybrid_search('Test', pg_temp.vektor(1)::text, 'test-only', 20);
  insert into ergebnis(test,ok) values ('Geändertes Dokument ersetzt alte Abschnitte', s='aktualisiert' and n=1);

  begin perform 1 from rag.chunks; b := false; exception when insufficient_privilege then b := true; end;
  insert into ergebnis(test,ok) values ('n8n-Rolle kann Tabellen nicht direkt lesen', b);

  begin delete from rag.documents; b := false; exception when insufficient_privilege then b := true; end;
  insert into ergebnis(test,ok) values ('n8n-Rolle kann nichts direkt löschen', b);

  perform rag.begin_request(1000,1000);
  select allowed into b from rag.begin_request(1,1000);
  insert into ergebnis(test,ok) values ('Anfragebremse greift', not b);
end;
$$;

reset role;
do $$ begin
  if exists (select 1 from ergebnis where ok is not true) then
    raise exception 'FEHLGESCHLAGEN: %', (select string_agg(test, '; ') from ergebnis where ok is not true);
  end if;
end $$;
select nr, test, ok from ergebnis order by nr;
rollback;
