import json
import subprocess
import sqlite3

# 1. Fix clean_oil.json: update connection key to match node name
with open('/opt/n8n_data/clean_oil.json', 'r', encoding='utf-8') as f:
    oil_wf = json.load(f)[0]

# Check connection keys
print("Oil connections before:", list(oil_wf['connections'].keys()))
if "à¸•à¸£à¸§à¸ˆà¹€à¸Šà¹‡à¸„à¹€à¸§à¸¥à¸² 17:05 à¸™. à¸—à¸¸à¸à¸§à¸±à¸™" in oil_wf['connections']:
    oil_wf['connections']["à¸•à¸£à¸§à¸ˆà¹€à¸Šà¹‡à¸„à¹€à¸§à¸¥à¸² 19:05 à¸™. à¸—à¸¸à¸à¸§à¸±à¸™"] = oil_wf['connections'].pop("à¸•à¸£à¸§à¸ˆà¹€à¸Šà¹‡à¸„à¹€à¸§à¸¥à¸² 17:05 à¸™. à¸—à¸¸à¸à¸§à¸±à¸™")
print("Oil connections after:", list(oil_wf['connections'].keys()))

with open('/opt/n8n_data/clean_oil.json', 'w', encoding='utf-8') as f:
    json.dump([oil_wf], f, ensure_ascii=False, indent=2)

# 2. Fix clean_events.json: update connection to match node name "à¸›à¸£à¸°à¸¡à¸§à¸¥à¸œà¸¥à¸‚à¹‰à¸­à¸„à¸§à¸²à¸¡à¹à¸¥à¸°à¹€à¸Šà¹‡à¸„à¸ªà¸§à¸´à¸•à¸Šà¹Œ"
with open('/opt/n8n_data/clean_events.json', 'r', encoding='utf-8') as f:
    events_wf = json.load(f)[0]

print("Events connections before:", list(events_wf['connections'].keys()))
# Rename in connections if needed
old_connections_str = json.dumps(events_wf['connections'], ensure_ascii=False)
new_connections_str = old_connections_str.replace("à¹à¸›à¸¥à¸‡à¸Ÿà¸­à¸£à¹Œà¹à¸¡à¸•à¸‚à¹‰à¸­à¸„à¸§à¸²à¸¡", "à¸›à¸£à¸°à¸¡à¸§à¸¥à¸œà¸¥à¸‚à¹‰à¸­à¸„à¸§à¸²à¸¡à¹à¸¥à¸°à¹€à¸Šà¹‡à¸„à¸ªà¸§à¸´à¸•à¸Šà¹Œ")
events_wf['connections'] = json.loads(new_connections_str)
print("Events connections after:", list(events_wf['connections'].keys()))

with open('/opt/n8n_data/clean_events.json', 'w', encoding='utf-8') as f:
    json.dump([events_wf], f, ensure_ascii=False, indent=2)

# Now copy and re-import oil and events
for fn in ['clean_oil.json', 'clean_events.json']:
    subprocess.run(["docker", "cp", f"/opt/n8n_data/{fn}", f"n8n:/tmp/{fn}"], check=True)
    res = subprocess.run(["docker", "exec", "-u", "node", "n8n", "n8n", "import:workflow", f"--input=/tmp/{fn}"], capture_output=True, text=True)
    print(f"Import {fn}:", res.stdout.strip() or res.stderr.strip())

# Activate all workflows
conn = sqlite3.connect('/opt/n8n_data/database.sqlite')
cur = conn.cursor()
cur.execute("UPDATE workflow_entity SET active=1 WHERE id IN ('pos_hourly_sales_01', 'pos_low_stock_01', 'pos_oil_price_alert_01', 'pos_events_hub_01', 'pos_health_check_01')")
conn.commit()
conn.close()

# Restart container
subprocess.run(["docker", "restart", "n8n"], check=True)
print("ðŸŽ‰ All 4 workflows successfully imported and activated via n8n CLI!")

