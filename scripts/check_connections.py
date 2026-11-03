import sqlite3
import json

conn = sqlite3.connect('/opt/n8n_data/database.sqlite')
cur = conn.cursor()
cur.execute("SELECT connections FROM workflow_entity WHERE id='pos_hourly_sales_01'")
row = cur.fetchone()
print("Connections in pos_hourly_sales_01:")
print(row[0])
conn.close()

