import sqlite3
import json

conn = sqlite3.connect('/opt/n8n_data/database.sqlite')
cur = conn.cursor()
cur.execute("""
    SELECT id, finished, mode, retryOf, retrySuccessId, status, createdAt, startedAt, stoppedAt
    FROM execution_entity 
    WHERE workflowId='pos_events_hub_01'
    ORDER BY id DESC LIMIT 5
""")
rows = cur.fetchall()
print("=== LAST EXECUTIONS OF pos_events_hub_01 ===")
for r in rows:
    print(r)

# Check execution data for the latest execution
if rows:
    last_id = rows[0][0]
    print(f"\nDetails of execution {last_id}:")
    cur.execute("SELECT data FROM execution_data WHERE executionId=?", (last_id,))
    d = cur.fetchone()
    if d:
        raw = d[0]
        # n8n flatted stringified JSON
        import re
        # Find headers or body
        print("Raw snippet containing body:")
        matches = [m.start() for m in re.finditer('body', raw)]
        for idx in matches[:5]:
            print(raw[max(0, idx-50):min(len(raw), idx+400)])
            print("-" * 50)
conn.close()


