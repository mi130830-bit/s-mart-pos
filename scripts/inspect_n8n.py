import sqlite3
import json

conn = sqlite3.connect('/opt/n8n_data/database.sqlite')
cur = conn.cursor()
cur.execute('SELECT id, name, active, nodes FROM workflow_entity')

print('=== N8N WORKFLOW AUDIT ===')
for row in cur.fetchall():
    wid, wname, active, nodes_str = row
    nodes = json.loads(nodes_str)
    print(f"\n=======================================================")
    print(f"Workflow ID: {wid}")
    print(f"Name: {wname}")
    print(f"Active: {active}")
    print("-------------------------------------------------------")
    
    triggers = []
    actions = []
    
    for n in nodes:
        ntype = n.get('type', '')
        name = n.get('name', '')
        params = n.get('parameters', {})
        
        # Detect Triggers
        if any(t in ntype.lower() for t in ['trigger', 'schedule', 'cron', 'webhook']):
            triggers.append((name, ntype, params))
        
        # Detect Telegram nodes
        if 'telegram' in ntype.lower():
            actions.append(('Telegram Node', name, params.get('chatId'), params.get('text', '')))
            
        # Detect HTTP Requests (especially Telegram / LINE)
        if 'httprequest' in ntype.lower():
            url = params.get('url', '')
            body = params.get('bodyParametersUi', {}) or params.get('jsonParameters', '') or params.get('options', {})
            actions.append(('HTTP Request Node', name, url, str(body)[:150]))
            
        # Detect Code nodes that prepare payloads
        if 'code' in ntype.lower():
            js_code = params.get('jsCode', '') or params.get('pythonCode', '')
            actions.append(('Code Node', name, 'Code Length: ' + str(len(js_code)), js_code))
            
    print("Triggers:")
    for t in triggers:
        print(f"  - [{t[1]}] {t[0]}: {json.dumps(t[2], ensure_ascii=False)}")
        
    print("Nodes & Message Destinations:")
    for a in actions:
        if a[0] == 'Code Node':
            print(f"  - [{a[0]}] {a[1]}:")
            # print all lines
            for l in a[3].split('\n'):
                if any(k in l.lower() for k in ['chat_id', 'bot', 'token', 'telegram', '5507041706', '5576020223', '5637538985', 'line', 'push', 'url', 'http', 'event', 'status']):
                    print(f"      {l.strip()[:140]}")
        else:
            print(f"  - [{a[0]}] {a[1]}: target={a[2]} detail={a[3]}")

conn.close()


