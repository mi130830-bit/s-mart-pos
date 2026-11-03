import sqlite3
from datetime import datetime, timezone, timedelta
conn = sqlite3.connect('/opt/n8n_data/database.sqlite')
cur = conn.cursor()
cur.execute("SELECT id, workflowId, startedAt FROM execution_entity WHERE workflowId='pos_events_hub_01' ORDER BY id DESC LIMIT 30")
for r in cur.fetchall():
    eid, wid, s = r
    dt_utc = datetime.strptime(s.split('.')[0], "%Y-%m-%d %H:%M:%S").replace(tzinfo=timezone.utc)
    dt_bkk = dt_utc + timedelta(hours=7)
    print(f"Exec {eid} | Bangkok: {dt_bkk.strftime('%Y-%m-%d %H:%M:%S')}")
conn.close()

