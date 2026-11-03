import sqlite3
from datetime import datetime, timezone, timedelta
conn = sqlite3.connect('/opt/n8n_data/database.sqlite')
cur = conn.cursor()
cur.execute("SELECT id, workflowId, status, startedAt, stoppedAt FROM execution_entity ORDER BY id DESC LIMIT 50")
rows = cur.fetchall()
bkk = timezone(timedelta(hours=7))
print(f"Total rows fetched: {len(rows)}")
for r in rows:
    eid, wid, status, start_str, stop_str = r
    # parse timestamp
    try:
        # e.g. 2026-10-01 12:00:00.000 or ISO
        dt = datetime.fromisoformat(start_str.replace('Z', '+00:00'))
        dt_bkk = dt.astimezone(bkk)
        print(f"Exec {eid} | WF: {wid:<22} | Status: {status} | BKK Time: {dt_bkk.strftime('%Y-%m-%d %H:%M:%S')}")
    except Exception as e:
        print(f"Exec {eid} | WF: {wid} | Status: {status} | Time: {start_str}")
conn.close()

