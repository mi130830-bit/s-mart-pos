import sqlite3
import json

conn = sqlite3.connect('/opt/n8n_data/database.sqlite')
cur = conn.cursor()
cur.execute("SELECT connections, nodes FROM workflow_entity WHERE id='pos_events_hub_01'")
conns_str, nodes_str = cur.fetchone()
nodes = json.loads(nodes_str)
conns = json.loads(conns_str)

print("Nodes:")
for n in nodes:
    print(f"  - {n.get('name')} ({n.get('type')})")

print("\nConnections:")
print(json.dumps(conns, indent=2, ensure_ascii=False))

conn.close()

