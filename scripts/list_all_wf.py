import sqlite3
conn = sqlite3.connect('/opt/n8n_data/database.sqlite')
cur = conn.cursor()
cur.execute('SELECT id, name, active FROM workflow_entity')
for row in cur.fetchall():
    print(row)
conn.close()

