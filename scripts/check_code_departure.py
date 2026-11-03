import sqlite3
import json

conn = sqlite3.connect('/opt/n8n_data/database.sqlite')
cur = conn.cursor()
cur.execute('SELECT id, name, nodes FROM workflow_entity')
for wid, name, nodes_str in cur.fetchall():
    nodes = json.loads(nodes_str)
    for n in nodes:
        code = n.get('parameters', {}).get('jsCode', '')
        if 'delivery_departure' in code:
            print(f"Workflow: {wid} ({name}), Node: {n.get('name')}")
            for line in code.split('\n'):
                if any(k in line for k in ['results.push', 'GPS_BOT', 'NOTIFY_BOT', 'delivery_departure', 'GPS_CHAT', 'NOTIFY_CHAT', 'isGps']):
                    print('  ', line.strip())
conn.close()

