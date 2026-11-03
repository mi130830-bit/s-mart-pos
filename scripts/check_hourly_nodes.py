import sqlite3, json
conn = sqlite3.connect('/opt/n8n_data/database.sqlite')
cur = conn.cursor()
cur.execute("SELECT nodes, settings FROM workflow_entity WHERE id='pos_hourly_sales_01'")
row = cur.fetchone()
print("SETTINGS:", row[1])
nodes = json.loads(row[0])
for n in nodes:
    print("NAME:", n.get('name'), "| TYPE:", n.get('type'))
    if 'schedule' in n.get('type', '').lower():
        print("  PARAMS:", json.dumps(n.get('parameters'), ensure_ascii=False))
conn.close()

