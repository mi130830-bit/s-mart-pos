import sqlite3, json
conn = sqlite3.connect('/opt/n8n_data/database.sqlite')
cur = conn.cursor()
cur.execute("SELECT id, name, nodes, connections, settings FROM workflow_entity WHERE id='pos_low_stock_01'")
row = cur.fetchone()
wid, name, nodes_str, conn_str, sett_str = row
wf = {
    "id": wid,
    "name": name,
    "nodes": json.loads(nodes_str),
    "connections": json.loads(conn_str),
    "settings": json.loads(sett_str)
}
with open('/tmp/pos_low_stock_current.json', 'w', encoding='utf-8') as f:
    json.dump([wf], f, ensure_ascii=False, indent=2)
print("Dumped current low stock wf successfully")
conn.close()

