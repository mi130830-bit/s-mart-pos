import sqlite3
import json

conn = sqlite3.connect('/opt/n8n_data/database.sqlite')
cur = conn.cursor()
cur.execute("SELECT nodes FROM workflow_entity WHERE id='pos_hourly_sales_01'")
row = cur.fetchone()
nodes = json.loads(row[0])
for n in nodes:
    print("Node:", n.get('name'))
    if n.get('type') == 'n8n-nodes-base.code':
        print(n.get('parameters', {}).get('jsCode', '')[:400])

conn.close()

