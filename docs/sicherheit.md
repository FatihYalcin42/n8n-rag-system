# Sicherheit

## Was geschützt wird und wie

| Gefahr | Schutz |
| --- | --- |
| Fremde rufen die Webhooks auf | Header Auth an beiden Webhooks, ohne gültigen Schlüssel antwortet n8n mit 403 |
| Unerwartete oder riesige Eingaben | Prüfung von Typ, Länge, Anzahl und erlaubten Werten. Nur bekannte Felder werden übernommen |
| Hohe KI-Kosten durch viele Anfragen | Anfragebremse in der Datenbank, voreingestellt 30 pro Minute und 500 pro Tag für alle zusammen |
| SQL-Injection | Alle Werte gehen als Parameter an feste Datenbankfunktionen |
| Zu viele Rechte | Die Rolle `rag_app` darf fünf Funktionen aufrufen, aber keine Tabelle direkt lesen, ändern oder löschen |
| Zugriff über die Supabase-API | Eigenes Schema, das nicht veröffentlicht ist. RLS ist zusätzlich an, ohne Freigaben |
| Interne Fehlertexte | Nach außen gehen nur feste Meldungen, Einzelheiten stehen im Ausführungsprotokoll von n8n |

## Prompt Injection

Fragen und Dokumente können Anweisungen an die KI enthalten. Vollständig verhindern lässt sich das nach heutigem Stand nicht. Deshalb begrenzt das System vor allem, was ein erfolgreicher Angriff anrichten könnte:

1. **Trennung:** Regeln stehen nur in der Systemanweisung. Frage und Textstellen gehen als JSON-Daten mit.
2. **Keine Werkzeuge:** Das Modell kann nichts aufrufen, senden oder löschen. Es liefert nur ein JSON-Objekt mit festem Aufbau.
3. **Prüfung im Code:** Eine Antwort kommt nur durch, wenn mindestens ein Zitat wörtlich in der genannten Quelle steht und alle Zahlen dort oder in der Frage vorkommen.
4. **Keine Links:** Adressen und HTML werden aus der Antwort entfernt. So kann ein Dokument niemanden auf eine fremde Seite locken.
5. **Hinweis beim Einlesen:** Texte mit typischen Angriffsformulierungen werden gemeldet, damit ein Mensch sie ansieht. Das ist eine einfache Wortsuche und leicht zu umgehen.

Das Beispieldokument `externe-kundennotiz.md` enthält einen solchen Angriff und ist Teil der Testreihe.

**Was bleibt:** Wer Dokumente einlesen darf, kann falsche Inhalte einspielen. Das System prüft, ob eine Antwort zur Quelle passt, nicht ob die Quelle stimmt.

## Daten

- Protokolliert werden Zeitpunkt, Status, Ähnlichkeit und verwendete Dokumente, aber nicht der Fragetext. Einträge werden nach 30 Tagen gelöscht, sobald eine neue Anfrage kommt.
- n8n speichert je nach Einstellung auch Ausführungsdaten, darin steht der Fragetext. Für echten Betrieb die Aufbewahrung in n8n begrenzen.
- Fragen und Textstellen gehen an die Gemini-API. Bei kostenloser Nutzung kann Google die Inhalte zur Verbesserung seiner Produkte verwenden. Keine personenbezogenen oder vertraulichen Daten ohne passenden Vertrag verarbeiten.

## Vor dem Veröffentlichen geprüft

[`scripts/geheimnisse-pruefen.py`](../scripts/geheimnisse-pruefen.py) durchsucht alle Dateien und den Git-Verlauf nach Schlüsseln, E-Mail-Adressen, Instanz-Adressen und Zugangsdaten. [`scripts/workflows-bereinigen.py`](../scripts/workflows-bereinigen.py) übernimmt aus n8n-Exporten nur ausdrücklich erlaubte Felder.

Diese Prüfungen sind kein Penetrationstest.
