import urllib.request
import sqlite3
import json
import time

time.sleep(2)

req = urllib.request.Request(
    "http://127.0.0.1:5678/webhook/hourly-sales",
    data=b'{"test": true}',
    headers={'Content-Type': 'application/json'}
)
try:
    with urllib.request.urlopen(req) as resp:
        print("HTTP Status:", resp.status)
except Exception as e:
    print("Error:", e)

time.sleep(1.5)

conn = sqlite3.connect('/opt/n8n_data/database.sqlite')
cur = conn.cursor()
cur.execute("SELECT id, status, workflowId, startedAt FROM execution_entity WHERE workflowId='pos_hourly_sales_01' ORDER BY id DESC LIMIT 1")
latest = cur.fetchone()
print("Latest Exec:", latest)

cur.execute("SELECT data FROM execution_data WHERE executionId = ?", (latest[0],))
row = cur.fetchone()
d = json.loads(row[0])
for item in d:
    if isinstance(item, str) and ('à¸£à¸²à¸¢à¸‡à¸²à¸™à¸¢à¸­à¸”à¸‚à¸²à¸¢' in item or 'n8n Hub' in item):
        print("\n--- Message found in execution data: ---\n", item)
        break

conn.close()

