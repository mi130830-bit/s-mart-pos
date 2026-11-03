import sqlite3
import json

conn = sqlite3.connect('/opt/n8n_data/database.sqlite')
cur = conn.cursor()
cur.execute("SELECT id, name, active, nodes FROM workflow_entity")
for wid, name, active, nodes_str in cur.fetchall():
    nodes = json.loads(nodes_str)
    for n in nodes:
        if n.get('type') == 'n8n-nodes-base.webhook':
            path = n.get('parameters', {}).get('path')
            print(f"Workflow: {wid} | Name: {name} | Active: {active} | Webhook Path: {path}")
conn.close()

