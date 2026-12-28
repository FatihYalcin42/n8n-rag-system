# Einrichtung

Dauer: etwa 20 Minuten. Du brauchst eine n8n-Instanz (Cloud oder selbst gehostet), ein Supabase-Projekt oder ein anderes Postgres mit der Erweiterung `pgvector` ab Version 0.5 und einen Gemini-API-Schlüssel.

## 1. Datenbank

Führe im SQL-Editor nacheinander aus:

1. [`datenbank/001_tabellen.sql`](../datenbank/001_tabellen.sql)
2. [`datenbank/002_funktionen.sql`](../datenbank/002_funktionen.sql)
3. [`datenbank/003_rolle.sql`](../datenbank/003_rolle.sql)

Setze danach ein eigenes, langes Passwort für die eingeschränkte Rolle. Nimm nur Buchstaben und Zahlen, dann gibt es in Verbindungsadressen keine Probleme.

```sql
alter role rag_app with login password 'EIGENES_LANGES_PASSWORT';
```

Zum Prüfen kannst du [`datenbank/tests.sql`](../datenbank/tests.sql) ausführen. Das Skript macht am Ende alles rückgängig und zeigt 13 Zeilen mit `ok = true`.

## 2. Zugänge in n8n

| Zugang | Typ in n8n | Angaben |
| --- | --- | --- |
| Datenbank | Postgres | Benutzer `rag_app`, Passwort aus Schritt 1, SSL an |
| Gemini | Google Gemini(PaLM) API | API-Schlüssel aus Google AI Studio |
| Webhook-Schutz | Header Auth | Name `X-API-Key`, Wert aus `openssl rand -hex 32` |

**Supabase mit n8n Cloud:** Nimm in Supabase unter **Connect** den **Session pooler** (Port 5432). Der Benutzername lautet dort `rag_app.<Projektkennung>`. Die direkte Verbindung läuft nur über IPv6 und klappt aus vielen Netzen nicht. Stelle SSL auf „Require“ und trage unter **CA Certificate** das Stammzertifikat von Supabase ein (in Supabase unter **Database → Settings → SSL Configuration** herunterladen). Supabase nutzt eine eigene Zertifizierungsstelle, ohne diesen Eintrag kann n8n den Server nicht prüfen. „Ignore SSL Issues“ würde die Prüfung nur abschalten und sollte aus bleiben.

## 3. Abläufe importieren

Importiere die drei Dateien aus [`workflows/`](../workflows) und wähle danach die Zugänge aus:

| Ablauf | Schritte mit Zugang |
| --- | --- |
| RAG 1 – Dokumente einlesen | Dokumente empfangen, Stand prüfen, Embeddings erzeugen, Dokument speichern |
| RAG 2 – Frage beantworten | Frage empfangen, Anfrage zählen, Frage einbetten, Passende Stellen suchen, Antwort schreiben, Anfrage protokollieren |
| RAG 3 – Testreihe | keiner, aber im Schritt „RAG 2 aufrufen“ den eigenen Ablauf auswählen |

Veröffentliche RAG 1 und RAG 2 erst, wenn der Webhook-Schutz ausgewählt ist.

## 4. Beispieldokumente einlesen

**Am schnellsten:** In n8n den Ablauf „RAG 1“ öffnen und über „Beispiele einlesen“ von Hand starten. Dafür brauchst du nur die Zugänge für Postgres und Gemini.

**Über den Webhook** (so würden auch eigene Dokumente eingelesen):

```bash
cp .env.example .env
```

Trage die Webhook-Adresse und den Wert von `X-API-Key` in `.env` ein. Dann:

```bash
node --env-file=.env scripts/dokumente-einlesen.mjs
```

Das Skript braucht Node.js ab Version 20.6 und keine weiteren Pakete. Ein zweiter Aufruf meldet alle Dokumente als `unveraendert`.

## 5. Frage stellen

```bash
curl -X POST "$N8N_WEBHOOK_BASIS/rag-frage" \
  -H "X-API-Key: $RAG_API_SCHLUESSEL" \
  -H "Content-Type: application/json" \
  -d '{"frage": "Was bedeutet der Fehlercode E4?"}'
```

Unabhängig davon kannst du in n8n den Ablauf „RAG 3 – Testreihe“ von Hand starten.

## Anpassen

- **Eigene Dokumente:** Markdown-Dateien mit denselben Metadaten wie in `beispieldokumente/`. Erlaubte Kategorien stehen in „Eingabe prüfen“ (RAG 1) und „Frage prüfen“ (RAG 2).
- **Schwellenwert:** `min_aehnlichkeit` im Schritt „Einstellungen“ hängt vom Embedding-Modell und von den Texten ab. Mit eigenen Testfragen neu bestimmen.
- **Anderes Embedding-Modell:** Modellnamen in beiden Abläufen ändern, bei anderer Länge auch `vector(768)` in der Datenbank, und die Kennung `PIPELINE` in „Text zerlegen“ erhöhen. Dadurch wird alles neu eingelesen.
- **Dokument löschen:** `delete from rag.documents where source_key = '…';` Die Abschnitte werden mit gelöscht.
