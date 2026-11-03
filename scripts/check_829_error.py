import sqlite3
import json

conn = sqlite3.connect('/opt/n8n_data/database.sqlite')
cur = conn.cursor()
cur.execute("SELECT data FROM execution_data WHERE executionId = 829")
row = cur.fetchone()
d = json.loads(row[0])
for item in d:
    if isinstance(item, dict) and ('error' in item or 'errorMessage' in item or 'description' in item):
        print("Error details:", item)
    elif isinstance(item, str) and ('error' in item.lower() or 'bad request' in item.lower() or '400' in item):
        print("Error string:", item)

conn.close()

