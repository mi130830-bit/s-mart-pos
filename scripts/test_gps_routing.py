import urllib.request
import sqlite3
import json
import time

# Test gps_engine event
payload = {
    "event": "gps_engine",
    "vehicle": "à¸”à¸±à¹‰à¸¡à¹€à¸¥à¹‡à¸",
    "status": "started",
    "source": "TEST_GPS"
}

req = urllib.request.Request(
    "http://127.0.0.1:5678/webhook/pos-notify",
    data=json.dumps(payload).encode('utf-8'),
    headers={'Content-Type': 'application/json'}
)
try:
    with urllib.request.urlopen(req) as resp:
        print("pos-notify HTTP Status:", resp.status, resp.read().decode())
except Exception as e:
    print("Error:", e)

time.sleep(2)

conn = sqlite3.connect('/opt/n8n_data/database.sqlite')
cur = conn.cursor()
cur.execute("SELECT id, status, startedAt FROM execution_entity WHERE workflowId='pos_events_hub_01' ORDER BY id DESC LIMIT 1")
latest = cur.fetchone()
print("Latest Exec:", latest)

cur.execute("SELECT data FROM execution_data WHERE executionId = ?", (latest[0],))
row = cur.fetchone()
d = json.loads(row[0])
for item in d:
    if isinstance(item, str) and ('-5507041706' in item or '-5576020223' in item or 'PosGPS' in item or 'S-Mart Logistics' in item):
        print("Item:", item)

conn.close()

