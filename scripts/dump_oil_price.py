import sqlite3
import json

conn = sqlite3.connect('/opt/n8n_data/database.sqlite')
cur = conn.cursor()
cur.execute("SELECT name, nodes FROM workflow_entity WHERE id='pos_oil_price_alert_01'")
row = cur.fetchone()
print("Workflow Name:", row[0])
nodes = json.loads(row[1])
for n in nodes:
    print(f"\n--- Node: {n.get('name')} ({n.get('type')}) ---")
    print("Parameters:", json.dumps(n.get('parameters', {}), ensure_ascii=False, indent=2))

conn.close()

