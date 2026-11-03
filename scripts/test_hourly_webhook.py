import urllib.request
import sqlite3
import json
import time

req = urllib.request.Request(
    "http://127.0.0.1:5678/webhook/hourly-sales",
    data=b'{"test": true}',
    headers={'Content-Type': 'application/json'}
)
try:
    with urllib.request.urlopen(req) as resp:
        print("Webhook HTTP response:", resp.status, resp.read().decode())
except Exception as e:
    print("Webhook error:", e)

time.sleep(1.5)

conn = sqlite3.connect('/opt/n8n_data/database.sqlite')
cur = conn.cursor()
cur.execute("SELECT id, status, data FROM execution_entity WHERE workflowId='pos_hourly_sales_01' ORDER BY id DESC LIMIT 1")
row = cur.fetchone()
if row:
    print(f"Latest Execution ID: {row[0]}, Status: {row[1]}")
    exec_data_str = row[2]
    has_question = '?? ??????????' in exec_data_str
    print("Contains '?? ??????????':", has_question)
    has_thai = any('\u0e00' <= char <= '\u0e7f' for char in exec_data_str)
    print("Contains Thai characters:", has_thai)
    
    # Let's extract the exact text that was sent
    try:
        edata = json.loads(exec_data_str)
        # Find the text in node execution data
        node_exec = edata.get('resultData', {}).get('runData', {})
        code_result = node_exec.get('à¸ˆà¸±à¸”à¸Ÿà¸­à¸£à¹Œà¹à¸¡à¸•à¸‚à¹‰à¸­à¸„à¸§à¸²à¸¡à¸ªà¸£à¸¸à¸›', [{}])[0].get('data', {}).get('main', [[{}]])[0][0].get('json', {})
        print("\nGenerated Text:\n" + code_result.get('text', 'No text found'))
    except Exception as e:
        print("Error parsing runData:", e)

conn.close()

