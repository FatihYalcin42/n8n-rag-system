-- 001 Tabellen und Indizes
-- Eigenes Schema "rag": Supabase veröffentlicht es nicht über die REST-API.

create schema if not exists extensions;
create extension if not exists vector with schema extensions;

create schema if not exists rag;
revoke all on schema rag from public;

create table rag.documents (
  id              bigint generated always as identity primary key,
  source_key      text        not null unique check (source_key ~ '^[a-z0-9][a-z0-9._-]{0,99}$'),
  title           text        not null check (length(title) between 1 and 200),
  category        text        not null check (category ~ '^[a-z0-9-]{1,40}$'),
  version         text,
  content_hash    text        not null,
  pipeline        text        not null,
  chunk_count     integer     not null check (chunk_count > 0),
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now()
);

comment on column rag.documents.source_key   is 'Fester Schlüssel des Dokuments. Gleicher Schlüssel = gleiches Dokument.';
comment on column rag.documents.content_hash is 'SHA-256 über Text, Metadaten und Pipeline. Unverändert = kein neues Einlesen.';
comment on column rag.documents.pipeline     is 'Embedding-Modell und Zerlege-Version. Ein Wechsel löst neues Einlesen aus.';

create table rag.chunks (
  id           bigint generated always as identity primary key,
  document_id  bigint  not null references rag.documents (id) on delete cascade,
  chunk_index  integer not null check (chunk_index >= 0),
  heading      text    not null default '',
  content      text    not null check (length(content) between 1 and 4000),
  embedding    extensions.vector(768) not null,
  search_text  tsvector generated always as (
    setweight(to_tsvector('german'::regconfig, heading), 'A') ||
    setweight(to_tsvector('german'::regconfig, content), 'B')
  ) stored,
  unique (document_id, chunk_index)
);

create index chunks_embedding_idx   on rag.chunks using hnsw (embedding extensions.vector_cosine_ops);
create index chunks_search_text_idx on rag.chunks using gin (search_text);

-- Protokoll ohne Fragetext: genug für Anfragebremse und Auswertung, ohne Personenbezug.
create table rag.requests (
  id              bigint generated always as identity primary key,
  created_at      timestamptz not null default now(),
  finished_at     timestamptz,
  status          text not null default 'offen',
  top_similarity  real,
  source_keys     text[] not null default '{}'
);

create index requests_created_at_idx on rag.requests (created_at);

-- Zweite Sicherung: RLS an, keine Policies. Zugriff geht nur über die Funktionen.
alter table rag.documents enable row level security;
alter table rag.chunks    enable row level security;
alter table rag.requests  enable row level security;
revoke all on all tables in schema rag from public;
