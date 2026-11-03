import sqlite3
import json

conn = sqlite3.connect('/opt/n8n_data/database.sqlite')
cur = conn.cursor()
cur.execute("SELECT id, status, startedAt FROM execution_entity WHERE workflowId='pos_events_hub_01' ORDER BY id DESC LIMIT 1")
latest = cur.fetchone()
print("Latest Exec:", latest)

cur.execute("SELECT data FROM execution_data WHERE executionId = ?", (latest[0],))
row = cur.fetchone()
d = json.loads(row[0])
for item in d:
    if isinstance(item, str):
        if '-5507041706' in item:
            print("ðŸŽ¯ SENT TO POS-GPS (-5507041706) SUCCESS!")
        elif '-5576020223' in item:
            print("âš ï¸ WARNING: SENT TO POS notfy (-5576020223)!")

conn.close()

