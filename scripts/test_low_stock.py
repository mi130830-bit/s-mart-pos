import urllib.request
import sqlite3
import json
import time

req = urllib.request.Request(
    "http://127.0.0.1:5678/webhook/low-stock",
    data=b'{"test": true}',
    headers={'Content-Type': 'application/json'}
)
try:
    with urllib.request.urlopen(req) as resp:
        print("low-stock HTTP Status:", resp.status, resp.read().decode())
except Exception as e:
    print("Error:", e)

time.sleep(2)

conn = sqlite3.connect('/opt/n8n_data/database.sqlite')
cur = conn.cursor()
cur.execute("SELECT id, status, startedAt FROM execution_entity WHERE workflowId='pos_low_stock_01' ORDER BY id DESC LIMIT 1")
latest = cur.fetchone()
print("Latest Exec:", latest)

cur.execute("SELECT data FROM execution_data WHERE executionId = ?", (latest[0],))
row = cur.fetchone()
d = json.loads(row[0])
for item in d:
    if isinstance(item, str) and ('à¸ªà¸•à¹‡à¸­à¸' in item or '????' in item or 'n8n Hub' in item):
        print("\n--- Low stock text ---\n", item)
        break

conn.close()

