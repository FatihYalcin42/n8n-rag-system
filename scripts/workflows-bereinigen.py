#!/usr/bin/env python3
"""Entfernt alles Private aus einem n8n-Export, bevor er ins Repo kommt.

Aufruf: python3 scripts/workflows-bereinigen.py export.json workflows/ziel.json

Behalten wird nur, was hier ausdrücklich aufgezählt ist (Positivliste). Zugänge,
Webhook-IDs, Testdaten und Angaben zur eigenen n8n-Instanz fallen dadurch weg.
"""
import json
import sys

KNOTEN_FELDER = ("id", "name", "type", "typeVersion", "position", "parameters",
                 "onError", "retryOnFail", "maxTries", "waitBetweenTries")
EINSTELLUNGEN = ("executionOrder", "executionTimeout")


def bereinigen(export: dict) -> dict:
    knoten = []
    for n in export["nodes"]:
        k = {f: n[f] for f in KNOTEN_FELDER if f in n}
        if n["type"] == "n8n-nodes-base.executeWorkflow":
            k["parameters"]["workflowId"] = {"__rl": True, "mode": "id", "value": "BITTE_RAG_2_AUSWAEHLEN"}
        if n["type"] == "n8n-nodes-base.stickyNote":
            k["name"] = "Notiz"
        knoten.append(k)
    return {
        "name": export["name"],
        "nodes": knoten,
        "connections": export["connections"],
        "settings": {k: v for k, v in export.get("settings", {}).items() if k in EINSTELLUNGEN},
        "pinData": {},
        "active": False,
    }


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    with open(sys.argv[1], encoding="utf-8") as f:
        daten = json.load(f)
    with open(sys.argv[2], "w", encoding="utf-8") as f:
        json.dump(bereinigen(daten), f, ensure_ascii=False, indent=2)
        f.write("\n")
