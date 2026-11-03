import sqlite3

conn = sqlite3.connect('/opt/n8n_data/database.sqlite')
cur = conn.cursor()
cur.execute("SELECT id, name FROM workflow_entity")
rows = cur.fetchall()
for r in rows:
    print(f"ID: {r[0]} | Name: {r[1]}")

conn.close()

