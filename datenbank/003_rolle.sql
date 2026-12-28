-- 003 Eingeschränkte Rolle für n8n
-- Darf nur die fünf Funktionen aufrufen, keine Tabelle direkt lesen oder ändern.
-- Anmelden kann sie sich erst, wenn du selbst ein Passwort setzt (siehe docs/einrichtung.md).

do $$
begin
  if not exists (select 1 from pg_roles where rolname = 'rag_app') then
    create role rag_app nologin;
  end if;
end;
$$;

alter role rag_app set statement_timeout = '15s';

revoke all on all functions in schema rag from public;
grant usage on schema rag to rag_app;
grant execute on function rag.check_document(jsonb, text)                 to rag_app;
grant execute on function rag.upsert_document(jsonb, text, jsonb)         to rag_app;
grant execute on function rag.hybrid_search(text, text, text, integer)    to rag_app;
grant execute on function rag.begin_request(integer, integer)             to rag_app;
grant execute on function rag.finish_request(bigint, text, real, jsonb)   to rag_app;
