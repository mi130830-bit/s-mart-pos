import json

text = open('/tmp/exec629.json').read()
data = json.loads(text)

# Let's inspect the flatted structure
# find runData in data
runData = None
for it in data:
    if isinstance(it, dict) and 'runData' in it:
        runData = it['runData']
        break

print("runData keys:", runData.keys() if isinstance(runData, dict) else "not dict")

if isinstance(runData, dict):
    for node_name, node_runs in runData.items():
        print(f"\n--- Node: {node_name} ---")
        print("Runs:", node_runs)

# Let's check how many executions happened at 8:33 AM!
import sqlite3
conn = sqlite3.connect('/opt/n8n_data/database.sqlite')
cur = conn.cursor()
cur.execute("SELECT id, createdAt FROM execution_entity WHERE createdAt LIKE '%2026-09-26 01:33%'")
print("Executions at 01:33 UTC:", cur.fetchall())
conn.close()

