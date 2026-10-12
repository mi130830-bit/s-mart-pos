import sqlite3

conn = sqlite3.connect('/opt/n8n_data/database.sqlite')
cur = conn.cursor()
cur.execute("SELECT id, workflowId, status, startedAt, stoppedAt FROM execution_entity ORDER BY id DESC LIMIT 10")
rows = cur.fetchall()
print(f"{'ID':<6} | {'Workflow':<25} | {'Status':<10} | {'Started At':<25}")
print("-" * 75)
for r in rows:
    print(f"{r[0]:<6} | {str(r[1]):<25} | {str(r[2]):<10} | {str(r[3]):<25}")



