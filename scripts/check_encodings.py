import sqlite3
import json

conn = sqlite3.connect('/opt/n8n_data/database.sqlite')
cur = conn.cursor()

for w_id in ['pos_events_hub_01', 'pos_low_stock_01', 'pos_hourly_sales_01']:
    cur.execute("SELECT id, name, nodes FROM workflow_entity WHERE id=?", (w_id,))
    row = cur.fetchone()
    if row:
        print(f"\n==================== {row[0]} : {row[1]} ====================")
        nodes = json.loads(row[2])
        for n in nodes:
            name = n.get('name')
            ntype = n.get('type')
            code = n.get('parameters', {}).get('jsCode', '')
            has_thai = any('\u0e00' <= char <= '\u0e7f' for char in code)
            has_question = '??' in code
            print(f"Node: {name} ({ntype}) - Thai in code: {has_thai}, '??' in code: {has_question}")
            if ntype == 'n8n-nodes-base.code':
                # print first few lines of jsCode
                lines = code.split('\n')[:8]
                print("   Snippet:\n   " + "\n   ".join(lines))

conn.close()

