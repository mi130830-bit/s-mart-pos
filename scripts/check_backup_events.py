import sqlite3
import json

conn = sqlite3.connect('/opt/n8n_data/database.sqlite.bak_20260926_084358')
cur = conn.cursor()
cur.execute("SELECT nodes FROM workflow_entity WHERE id='pos_events_hub_01'")
row = cur.fetchone()
nodes = json.loads(row[0])
for n in nodes:
    if n.get('type') == 'n8n-nodes-base.code':
        code = n.get('parameters', {}).get('jsCode', '')
        print("Backup pos_events_hub_01 code length:", len(code))
        if 'gps_engine' in code:
            print("FOUND gps_engine in backup code!")
        else:
            print("NOT found gps_engine in backup code")

conn.close()

