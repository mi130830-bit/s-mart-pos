import sqlite3
import json

b_conn = sqlite3.connect('/opt/n8n_data/database.sqlite.bak_20260926_084358')
b_cur = b_conn.cursor()

c_conn = sqlite3.connect('/opt/n8n_data/database.sqlite')
c_cur = c_conn.cursor()

b_cur.execute("SELECT id, name, updatedAt FROM workflow_entity")
b_wfs = {r[0]: (r[1], r[2]) for r in b_cur.fetchall()}

c_cur.execute("SELECT id, name, updatedAt FROM workflow_entity")
c_wfs = {r[0]: (r[1], r[2]) for r in c_cur.fetchall()}

print("Workflows in backup vs current:")
for wid in c_wfs:
    b_name, b_updated = b_wfs.get(wid, (None, None))
    c_name, c_updated = c_wfs[wid]
    print(f"ID: {wid}")
    print(f"  Backup:  Name='{b_name}', UpdatedAt='{b_updated}'")
    print(f"  Current: Name='{c_name}', UpdatedAt='{c_updated}'")

b_conn.close()
c_conn.close()

