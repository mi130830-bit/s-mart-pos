import sqlite3
import json

conn = sqlite3.connect('/opt/n8n_data/database.sqlite.bak_20260926_084358')
cur = conn.cursor()

for wid in ['pos_hourly_sales_01', 'pos_low_stock_01']:
    cur.execute("SELECT id, name, nodes FROM workflow_entity WHERE id=?", (wid,))
    row = cur.fetchone()
    if row:
        print(f"=== {row[0]} ===")
        print("Name:", row[1])
        nodes = json.loads(row[2])
        for n in nodes:
            if n.get('type') == 'n8n-nodes-base.code':
                print(f"Node '{n.get('name')}':")
                print(n.get('parameters', {}).get('jsCode', '')[:300])

conn.close()

