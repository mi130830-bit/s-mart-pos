import sqlite3
import json

conn = sqlite3.connect('/opt/n8n_data/database.sqlite')
cur = conn.cursor()
cur.execute("SELECT nodes FROM workflow_entity WHERE id='pos_events_hub_01'")
nodes = json.loads(cur.fetchone()[0])
for n in nodes:
    if n.get('name') == 'à¹à¸›à¸¥à¸‡à¸Ÿà¸­à¸£à¹Œà¹à¸¡à¸•à¸‚à¹‰à¸­à¸„à¸§à¸²à¸¡':
        code = n.get('parameters', {}).get('jsCode', '')
        with open('/tmp/code_node_exact.js', 'w', encoding='utf-8') as f:
            f.write(code)
        print("Wrote /tmp/code_node_exact.js, length:", len(code), "lines:", len(code.splitlines()))

conn.close()

