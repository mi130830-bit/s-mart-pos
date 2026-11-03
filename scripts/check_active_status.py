import sqlite3

conn = sqlite3.connect('/opt/n8n_data/database.sqlite')
cur = conn.cursor()
cur.execute("SELECT id, name, active FROM workflow_entity")
for r in cur.fetchall():
    print(f"ID: {r[0]} | Active: {bool(r[2])} | Name: {r[1]}")
conn.close()

