import sqlite3, json
conn = sqlite3.connect('/opt/n8n_data/database.sqlite')
cur = conn.cursor()
cur.execute("SELECT nodes FROM workflow_entity WHERE id='pos_low_stock_01'")
nodes = json.loads(cur.fetchone()[0])
for n in nodes:
    if n.get('name') == 'ตั้งเวลาตรวจเช็ค (Schedule)':
        print(json.dumps(n, ensure_ascii=False, indent=2))
conn.close()

