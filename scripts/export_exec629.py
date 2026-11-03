import sqlite3
import json

conn = sqlite3.connect('/opt/n8n_data/database.sqlite')
cur = conn.cursor()
cur.execute("SELECT data FROM execution_data WHERE executionId=629")
d = cur.fetchone()
if d:
    # write to file
    with open('/tmp/exec629.json', 'w') as f:
        f.write(d[0])
    print("Wrote /tmp/exec629.json, size:", len(d[0]))
conn.close()

