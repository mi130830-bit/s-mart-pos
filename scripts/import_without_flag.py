import subprocess
import sqlite3

files = ['clean_hourly.json', 'clean_low_stock.json', 'clean_oil.json', 'clean_events.json']
for fn in files:
    subprocess.run(["docker", "cp", f"/opt/n8n_data/{fn}", f"n8n:/tmp/{fn}"], check=True)
    res = subprocess.run(["docker", "exec", "-u", "node", "n8n", "n8n", "import:workflow", f"--input=/tmp/{fn}"], capture_output=True, text=True)
    print(f"Import {fn}:", res.stdout.strip() or res.stderr.strip())

# Activate all workflows in sqlite
conn = sqlite3.connect('/opt/n8n_data/database.sqlite')
cur = conn.cursor()
cur.execute("UPDATE workflow_entity SET active=1 WHERE id IN ('pos_hourly_sales_01', 'pos_low_stock_01', 'pos_oil_price_alert_01', 'pos_events_hub_01', 'pos_health_check_01')")
conn.commit()
conn.close()

# Restart container
subprocess.run(["docker", "restart", "n8n"], check=True)
print("ðŸš€ Re-imported and activated workflows, restarted n8n container!")

