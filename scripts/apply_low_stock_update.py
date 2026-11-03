import json
import subprocess
import sqlite3

with open('/tmp/pos_low_stock_current.json', 'r', encoding='utf-8') as f:
    wf_list = json.load(f)

wf = wf_list[0]
for node in wf['nodes']:
    if node['name'] == 'ตั้งเวลาตรวจเช็ค (Schedule)':
        node['parameters'] = {
            "rule": {
                "interval": [
                    {
                        "field": "cronExpression",
                        "expression": "0 10,15 * * *"
                    }
                ]
            }
        }
        print("Updated Schedule Trigger node successfully")

wf['settings']['timezone'] = 'Asia/Bangkok'
print("Updated settings timezone to Asia/Bangkok")

with open('/tmp/pos_low_stock_updated.json', 'w', encoding='utf-8') as f:
    json.dump([wf], f, ensure_ascii=False, indent=2)

subprocess.run(["docker", "cp", "/tmp/pos_low_stock_updated.json", "n8n:/tmp/pos_low_stock_updated.json"], check=True)
res = subprocess.run(["docker", "exec", "-u", "node", "n8n", "n8n", "import:workflow", "--input=/tmp/pos_low_stock_updated.json"], capture_output=True, text=True)
print("Import result:", res.stdout.strip() or res.stderr.strip())

# Make sure it's active
conn = sqlite3.connect('/opt/n8n_data/database.sqlite')
cur = conn.cursor()
cur.execute("UPDATE workflow_entity SET active=1 WHERE id='pos_low_stock_01'")
conn.commit()
conn.close()

subprocess.run(["docker", "restart", "n8n"], check=True)
print("🎉 n8n restarted and pos_low_stock_01 active with 10:00 & 15:00 schedule!")

