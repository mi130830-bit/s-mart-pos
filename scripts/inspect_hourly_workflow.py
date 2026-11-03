import sqlite3
import json

conn = sqlite3.connect('/opt/n8n_data/database.sqlite')
cur = conn.cursor()
cur.execute("SELECT id, name, nodes FROM workflow_entity WHERE id LIKE '%hourly%' OR name LIKE '%à¸¢à¸­à¸”à¸‚à¸²à¸¢%' OR name LIKE '%sales%'")
rows = cur.fetchall()
for r in rows:
    print(f"ID: {r[0]} | Name: {r[1]}")
    nodes = json.loads(r[2])
    for n in nodes:
        print(f"  Node: {n.get('name')} ({n.get('type')})")
        params = n.get('parameters', {})
        if 'jsCode' in params:
            print("    [jsCode]:\n", params['jsCode'])
        if 'text' in params:
            print("    [text]:\n", params['text'])
        if 'message' in params:
            print("    [message]:\n", params['message'])

# Also check recent executions of hourly sales
print("\n--- Recent Executions ---")
cur.execute("SELECT id, workflowId, status, startedAt, stoppedAt FROM execution_entity WHERE workflowId LIKE '%hourly%' ORDER BY id DESC LIMIT 5")
for row in cur.fetchall():
    print(row)

conn.close()

