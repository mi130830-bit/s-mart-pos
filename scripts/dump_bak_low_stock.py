import sqlite3
import json

conn = sqlite3.connect('/opt/n8n_data/database.sqlite.bak_20260926_084358')
cur = conn.cursor()
cur.execute("SELECT name, nodes FROM workflow_entity WHERE id='pos_low_stock_01'")
row = cur.fetchone()
print("Backup pos_low_stock_01 Name:", row[0])
nodes = json.loads(row[1])
for n in nodes:
    print(f"\n--- Node: {n.get('name')} ({n.get('type')}) ---")
    print("Parameters:", json.dumps(n.get('parameters', {}), ensure_ascii=False, indent=2))

conn.close()

