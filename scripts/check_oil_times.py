import sqlite3
from datetime import datetime, timezone, timedelta
conn = sqlite3.connect('/opt/n8n_data/database.sqlite')
cur = conn.cursor()
cur.execute("SELECT id, startedAt FROM execution_entity WHERE workflowId='pos_oil_price_alert_01' ORDER BY id DESC LIMIT 5")
for r in cur.fetchall():
    eid, s = r
    dt_utc = datetime.strptime(s.split('.')[0], "%Y-%m-%d %H:%M:%S").replace(tzinfo=timezone.utc)
    dt_bkk = dt_utc + timedelta(hours=7)
    print(f"Exec {eid} | UTC: {s[:19]} -> Bangkok: {dt_bkk.strftime('%Y-%m-%d %H:%M:%S')}")
conn.close()

