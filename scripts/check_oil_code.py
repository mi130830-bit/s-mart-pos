import sqlite3, json
conn = sqlite3.connect('/opt/n8n_data/database.sqlite')
cur = conn.cursor()
cur.execute("SELECT nodes FROM workflow_entity WHERE id='pos_oil_price_alert_01'")
nodes = json.loads(cur.fetchone()[0])
for n in nodes:
    if 'code' in n.get('type', '').lower():
        print(n.get('parameters', {}).get('jsCode', ''))
conn.close()

