import sqlite3
import json

conn = sqlite3.connect('/opt/n8n_data/database.sqlite.bak_20260926_084358')
cur = conn.cursor()
cur.execute("SELECT nodes FROM workflow_entity WHERE id='pos_hourly_sales_01'")
row = cur.fetchone()
nodes = json.loads(row[0])

print("Backup pos_hourly_sales_01 Nodes:")
for n in nodes:
    print(f"\n--- Node: {n.get('name')} ({n.get('type')}) ---")
    print("Parameters:", json.dumps(n.get('parameters', {}), ensure_ascii=False, indent=2))

conn.close()

