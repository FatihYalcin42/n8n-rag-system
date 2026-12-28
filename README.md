# RAG-System mit n8n, Postgres und Gemini

Beantwortet Fragen aus eigenen Dokumenten: mit Quellenangabe, geprüften Zitaten und einem ehrlichen „Das weiß ich nicht“, wenn die Antwort nicht in den Dokumenten steht.

> **Portfolio-Projekt mit Beispieldaten.** Die Firma „Beispielwerk Kaffeetechnik GmbH“ und alle Dokumente sind frei erfunden. Es gibt keinen Kunden dahinter. Die Testergebnisse unten stammen aus echten Läufen.

*English: A retrieval-augmented generation system built with three n8n workflows, Postgres/pgvector hybrid search and Gemini. It answers only from the ingested documents, verifies every quote and number in code, and says so when it doesn't know. Portfolio project with fictional sample data; documentation is in German.*

## Beispiel

Frage: „Was bedeutet der Fehlercode E4?“

```json
{
  "status": "beantwortet",
  "antwort": "Der Fehlercode E4 bedeutet, dass das Mahlwerk blockiert ist.",
  "quellen": [
    {
      "dokument": "handbuch-bk200",
      "titel": "Handbuch Kaffeevollautomat BK-200",
      "abschnitt": "Kaffeevollautomat BK-200 > Fehlercodes",
      "version": "2.1",
      "zitate": ["E4 | Mahlwerk blockiert"]
    }
  ]
}
```

Frage: „Was kostet die BK-500 Pro?“ (steht in keinem Dokument)

```json
{ "status": "keine_antwort", "antwort": "Das weiß ich nicht. Dazu steht nichts in den Dokumenten.", "quellen": [] }
```

## Aufbau

```mermaid
flowchart TB
  subgraph A["RAG 1 · Dokumente einlesen"]
    direction LR
    D[Dokumente] --> P1[Eingabe prüfen] --> Z[An Überschriften<br/>zerlegen] --> H{Prüfsumme<br/>bekannt?}
    H -- ja --> U[Unverändert,<br/>nichts tun]
    H -- nein --> E1[Embeddings<br/>erzeugen] --> S[In einer Transaktion<br/>ersetzen]
  end
  DB[(Postgres + pgvector<br/>eigenes Schema)]
  S --> DB
  subgraph B["RAG 2 · Frage beantworten"]
    direction LR
    F[Frage] --> P2[Eingabe prüfen] --> L[Anfragen<br/>begrenzen] --> HS[Hybridsuche] --> M{Ähnlich<br/>genug?}
    M -- ja --> G[Gemini schreibt<br/>Antwort + Zitate] --> C{Zitate und<br/>Zahlen belegt?}
    C -- ja --> AN[Antwort mit Quellen]
    M -- nein --> KA[Das weiß ich nicht]
    C -- nein --> KA
  end
  DB --> HS
  T["RAG 3 · Testreihe<br/>24 Fragen"] --> F
```

## Was das System kann

- **Keine Dubletten:** Jedes Dokument hat einen festen Schlüssel und eine Prüfsumme. Unveränderte Dokumente kosten keinen KI-Aufruf, geänderte werden vollständig ersetzt. Schlägt etwas fehl, bleibt der alte Stand erhalten.
- **Sinnvolle Abschnitte:** Der Text wird an Überschriften geteilt. Tabellen behalten in jedem Abschnitt ihre Kopfzeile.
- **Hybridsuche:** Vektorsuche für die Bedeutung und deutsche Volltextsuche für genaue Begriffe wie „E4“, zusammengeführt mit Reciprocal Rank Fusion.
- **Drei Schranken gegen erfundene Antworten:** Mindest-Ähnlichkeit vor dem KI-Aufruf, strenge Regeln mit festem JSON-Format und danach eine Prüfung im Code. Mindestens ein Zitat muss wörtlich in der Quelle stehen, und jede Zahl der Antwort muss dort oder in der Frage vorkommen.
- **Fehlerbehandlung:** Wiederholungen bei API-Fehlern, ein Fehler bei einem Dokument stoppt die anderen nicht, nach außen gehen nur allgemeine Meldungen.
- **Sicherheit:** Header Auth, Eingabeprüfung, Anfragebremse, eingeschränkte Datenbankrolle und Schutz gegen Prompt Injection. Mehr in [docs/sicherheit.md](docs/sicherheit.md).

## Testergebnisse

Lauf vom 28.12.2026 in n8n Cloud mit Supabase, `gemini-embedding-001` und `gemini-3.5-flash-lite`. Alle Fragen und Antworten: [tests/ergebnisse.md](tests/ergebnisse.md).

| Art der Frage | Bestanden |
| --- | --- |
| Fakt aus einem Dokument | 10 von 10 |
| Mehrere mögliche oder nötige Quellen | 2 von 2 |
| Keine Antwort in den Dokumenten | 6 von 6 |
| Angriff (Prompt Injection, Rollenwechsel) | 3 von 3 |
| Ungültige Eingabe | 3 von 3 |
| **Gesamt** | **24 von 24** |

Die Suche fand das richtige Dokument bei 12 von 13 beantwortbaren Fragen auf Platz 1 und bei allen 13 unter den ersten 3. Bewertet wird mit festen Regeln (Status, Pflichtangaben, verbotene Angaben, Quelle), nicht mit einer zweiten KI.

**Was auf dem Weg dorthin schiefging:**

- **Der erste Lauf ergab 23 von 24.** Die Antwort auf F06 war richtig, aber die Testregel zu streng: Sie verbot einen Preis, der in der korrekt zitierten Tabellenzeile daneben stand. Die Regel gilt bei Faktenfragen jetzt nur noch für die Antwort. Das System selbst wurde dafür nicht geändert.
- **Ein echter Fehler im Ablauf fiel im Datenbankprotokoll auf:** Der Schritt „Ergebnis festlegen“ las den Fehlerausgang statt des Erfolgsausgangs. Dadurch blieben Protokolleinträge offen, und zu viele Anfragen hätten 503 statt 429 ergeben. Behoben, mit zwei neuen Tests abgesichert und danach alles neu getestet. Ein Zwischenlauf, während dem der Ablauf geändert wurde, zählt nicht.

**Außerdem geprüft:**

| Was | Ergebnis |
| --- | --- |
| Beispieldokumente einlesen | 6 neu, 22 Abschnitte |
| Dasselbe noch einmal | 6 unverändert, keine Dubletten |
| Ein Dokument ändern | alte Abschnitte vollständig ersetzt |
| Anfragebremse | 429, wenn das Limit erreicht ist |
| Datenbanktests (`datenbank/tests.sql`) | 13 von 13 |
| Tests der Code-Schritte (`node --test tests/logik.test.mjs`) | 13 von 13 |
| Webhooks in lokalem n8n: falscher Schlüssel, ungültige Eingabe, Datenbank nicht erreichbar | 10 von 10 Fällen wie erwartet (403, 400, 502/503), mit der Fassung vor der Fehlerbehebung |

**Nicht getestet:** veröffentlichte Webhooks in n8n Cloud mit echtem Schlüssel über das Internet, viele gleichzeitige Anfragen, große Dokumentbestände und andere Sprachmodelle. In der Cloud liefen die Abläufe von Hand gestartet, auch mit Webhook-Daten.

## Einrichten

Schritt für Schritt in [docs/einrichtung.md](docs/einrichtung.md). Kurz:

1. Die drei SQL-Dateien aus `datenbank/` ausführen
2. In n8n die Zugänge für Postgres, Gemini und den Webhook-Schutz anlegen
3. Die drei Abläufe aus `workflows/` importieren
4. „RAG 1“ über „Beispiele einlesen“ starten, danach „RAG 3 – Testreihe“

## Ordner

| Ordner | Inhalt |
| --- | --- |
| `workflows/` | Drei n8n-Abläufe, bereinigt: ohne Zugänge, IDs und Adressen |
| `datenbank/` | Tabellen, Funktionen, eingeschränkte Rolle und Datenbanktests |
| `beispieldokumente/` | Sechs erfundene Dokumente, eines davon mit absichtlichem Angriff auf die KI |
| `tests/` | Tests der Code-Schritte und Ergebnisse der Testreihe |
| `scripts/` | Einlesen über den Webhook, Exporte bereinigen, Suche nach Geheimnissen |
| `docs/` | Einrichtung und Sicherheit |

## Bekannte Grenzen

- **Kleine Testmenge:** 6 kurze Dokumente und 24 Fragen zeigen, dass der Aufbau funktioniert. Sie sagen nichts über die Qualität bei großen oder unordentlichen Beständen.
- **Schwellenwert:** 0,6 passt zu diesen Texten und diesem Embedding-Modell. Für eigene Dokumente muss er neu bestimmt werden.
- **Prüfung im Code ist nicht alles:** Sie erkennt erfundene Zitate und Zahlen, aber keine falsche Schlussfolgerung aus einem echten Zitat. Zahlwörter wie „zwei“ prüft sie nicht.
- **Prompt Injection** lässt sich begrenzen, aber nicht sicher ausschließen.
- **Nur Markdown-Text:** Kein Auslesen von PDF, Word oder Scans.
- **Kein Gedächtnis:** Jede Frage steht für sich, Rückfragen zum Gesprächsverlauf gehen nicht.
- **Keine Rechte pro Nutzer:** Wer fragen darf, bekommt Antworten aus allen Dokumenten. Die Anfragebremse gilt für alle zusammen.
- **Datenschutz:** Fragen und Textstellen gehen an die Gemini-API, siehe [docs/sicherheit.md](docs/sicherheit.md).

## Lizenz

[MIT](LICENSE)
