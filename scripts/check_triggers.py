import sqlite3, json
conn = sqlite3.connect('/opt/n8n_data/database.sqlite')
cur = conn.cursor()
cur.execute('SELECT id, name, active, nodes FROM workflow_entity WHERE active=1')
for wid, name, active, nodes_str in cur.fetchall():
    nodes = json.loads(nodes_str)
    print("=" * 60)
    print(f"WORKFLOW: {wid} - {name} (active: {active})")
    for n in nodes:
        ntype = n.get('type', '')
        if any(t in ntype.lower() for t in ['trigger', 'schedule', 'cron', 'interval']):
            print(f"  TRIGGER: {n.get('name')} | Type: {ntype} | Params: {json.dumps(n.get('parameters', {}), ensure_ascii=False)}")
conn.close()

