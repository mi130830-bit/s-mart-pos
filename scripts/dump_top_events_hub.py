import sqlite3
import json

conn = sqlite3.connect('/opt/n8n_data/database.sqlite')
cur = conn.cursor()
cur.execute("SELECT nodes FROM workflow_entity WHERE id='pos_events_hub_01'")
row = cur.fetchone()
nodes = json.loads(row[0])

for n in nodes:
    if n.get('type') == 'n8n-nodes-base.code':
        code = n.get('parameters', {}).get('jsCode', '')
        lines = code.split('\n')
        for i, l in enumerate(lines[:120]):
            print(f"{i+1:3d}: {l}")

conn.close()

