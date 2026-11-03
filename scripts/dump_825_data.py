import sqlite3
import json

conn = sqlite3.connect('/opt/n8n_data/database.sqlite')
cur = conn.cursor()
cur.execute("SELECT data FROM execution_data WHERE executionId = 825")
row = cur.fetchone()
d = json.loads(row[0])
print("Type of d:", type(d))
if isinstance(d, list):
    print("Len of d:", len(d))
    print("Item 0 keys:", d[0].keys() if isinstance(d[0], dict) else type(d[0]))
    for item in d:
        print(json.dumps(item, ensure_ascii=False)[:300])
elif isinstance(d, dict):
    print("Keys of d:", list(d.keys()))

conn.close()

