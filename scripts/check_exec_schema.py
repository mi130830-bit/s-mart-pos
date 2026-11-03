import sqlite3

conn = sqlite3.connect('/opt/n8n_data/database.sqlite')
cur = conn.cursor()
cur.execute("PRAGMA table_info(execution_entity)")
for col in cur.fetchall():
    print(col[1], col[2])

cur.execute("SELECT id, status, workflowId, startedAt FROM execution_entity WHERE workflowId='pos_hourly_sales_01' ORDER BY id DESC LIMIT 1")
print("Latest Exec:", cur.fetchone())

conn.close()

