import sqlite3
from datetime import datetime, timezone, timedelta
conn = sqlite3.connect('/opt/n8n_data/database.sqlite')
cur = conn.cursor()
cur.execute("SELECT id, workflowId, startedAt FROM execution_entity WHERE workflowId='pos_hourly_sales_01' ORDER BY id DESC LIMIT 25")
rows = cur.fetchall()
print("=== POS_HOURLY_SALES_01 EXECUTIONS ===")
for r in rows:
    eid, wid, s = r
    # s is like "2026-10-02 01:00:00.014"
    dt_utc = datetime.strptime(s.split('.')[0], "%Y-%m-%d %H:%M:%S").replace(tzinfo=timezone.utc)
    dt_bkk = dt_utc + timedelta(hours=7)
    print(f"Exec {eid} | UTC: {s[:19]} -> Bangkok: {dt_bkk.strftime('%Y-%m-%d %H:%M:%S')}")
conn.close()

