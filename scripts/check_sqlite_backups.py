import sqlite3

backups = [
    '/opt/n8n_data/database.sqlite.bak_20260926_084358',
    '/opt/n8n_data/database.sqlite.bak_',
    '/opt/n8n_data/database.sqlite.bak_20260914'
]

for b in backups:
    try:
        conn = sqlite3.connect(b)
        cur = conn.cursor()
        cur.execute("SELECT id, name FROM workflow_entity WHERE id='pos_hourly_sales_01'")
        row = cur.fetchone()
        if row:
            print(f"Backup {b} -> Name: {row[1]}")
        conn.close()
    except Exception as e:
        print(f"Backup {b} -> Error: {e}")

