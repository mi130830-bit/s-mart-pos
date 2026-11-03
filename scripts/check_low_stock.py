import sqlite3, json
conn = sqlite3.connect('/opt/n8n_data/database.sqlite')
cur = conn.cursor()
cur.execute("SELECT nodes FROM workflow_entity WHERE id='pos_low_stock_01'")
nodes = json.loads(cur.fetchone()[0])
for n in nodes:
    print("NODE:", n.get('name'), "| TYPE:", n.get('type'))
    if 'code' in n.get('type', '').lower():
        print(n.get('parameters', {}).get('jsCode', '')[:500])
conn.close()

