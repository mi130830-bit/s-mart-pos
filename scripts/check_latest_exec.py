import sqlite3
import json

conn = sqlite3.connect('/opt/n8n_data/database.sqlite')
cur = conn.cursor()
cur.execute("SELECT id, status, workflowId, startedAt FROM execution_entity WHERE workflowId='pos_hourly_sales_01' ORDER BY id DESC LIMIT 1")
latest = cur.fetchone()
print("Latest Exec:", latest)

cur.execute("SELECT data FROM execution_data WHERE executionId = ?", (latest[0],))
row = cur.fetchone()
d = json.loads(row[0])
for item in d:
    if isinstance(item, str) and ('à¸¢à¸­à¸”à¸‚à¸²à¸¢' in item or '????' in item or 'n8n Hub' in item):
        print("Found text:", item)

conn.close()

