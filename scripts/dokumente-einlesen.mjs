#!/usr/bin/env node
// Schickt alle Markdown-Dateien eines Ordners an den Ablauf "RAG 1 – Dokumente einlesen".
// Aufruf: node --env-file=.env scripts/dokumente-einlesen.mjs [Ordner]
import { readFile, readdir } from 'node:fs/promises';
import { join } from 'node:path';

export function liesDokument(inhalt, datei) {
  const teile = inhalt.replace(/\r\n/g, '\n').match(/^---\n([\s\S]*?)\n---\n([\s\S]*)$/);
  if (!teile) throw new Error(`${datei}: Metadaten zwischen --- fehlen`);
  const meta = {};
  for (const zeile of teile[1].split('\n')) {
    const i = zeile.indexOf(':');
    if (i > 0) meta[zeile.slice(0, i).trim()] = zeile.slice(i + 1).trim().replace(/^"(.*)"$/, '$1');
  }
  // Der Hinweis "Beispieldokument" am Anfang (Zeilen mit >) gehört nicht zum Inhalt.
  const text = teile[2].replace(/^(?:>.*\n)+/, '').trim();
  return { source_key: meta.source_key, title: meta.title, category: meta.category, version: meta.version, text };
}

export async function liesOrdner(ordner) {
  const dateien = (await readdir(ordner)).filter((d) => d.endsWith('.md') && d !== 'README.md').sort();
  return Promise.all(dateien.map(async (d) => liesDokument(await readFile(join(ordner, d), 'utf8'), d)));
}

if (import.meta.url === `file://${process.argv[1]}`) {
  const { N8N_WEBHOOK_BASIS, RAG_API_SCHLUESSEL } = process.env;
  if (!N8N_WEBHOOK_BASIS || !RAG_API_SCHLUESSEL) {
    console.error('N8N_WEBHOOK_BASIS und RAG_API_SCHLUESSEL fehlen. Vorlage: .env.example');
    process.exit(1);
  }
  const dokumente = await liesOrdner(process.argv[2] ?? 'beispieldokumente');
  const antwort = await fetch(`${N8N_WEBHOOK_BASIS.replace(/\/$/, '')}/rag-dokumente`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', 'X-API-Key': RAG_API_SCHLUESSEL },
    body: JSON.stringify({ dokumente }),
  });
  console.log(`HTTP ${antwort.status}`);
  console.log(await antwort.text());
  if (!antwort.ok) process.exit(1);
}
