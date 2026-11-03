import sqlite3
import subprocess

conn = sqlite3.connect('/opt/n8n_data/database.sqlite')
cur = conn.cursor()
cur.execute("UPDATE workflow_entity SET active=0 WHERE id='pos_oil_price_alert_01'")
conn.commit()
conn.close()

subprocess.run(["docker", "restart", "n8n"], check=True)
print("Deactivated pos_oil_price_alert_01 successfully!")

