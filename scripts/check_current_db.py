import sqlite3

conn = sqlite3.connect('/opt/n8n_data/database.sqlite')
cur = conn.cursor()
cur.execute("SELECT id, name FROM workflow_entity WHERE id='pos_hourly_sales_01'")
print("Direct SQLite query:", cur.fetchone())
conn.close()

