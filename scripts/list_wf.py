import json
import subprocess

out = subprocess.check_output(["docker", "exec", "n8n", "n8n", "export:workflow", "--all", "--output=/tmp/all_wf.json"])
out2 = subprocess.check_output(["docker", "cp", "n8n:/tmp/all_wf.json", "/tmp/all_wf.json"])

with open("/tmp/all_wf.json", "r", encoding="utf-8") as f:
    wfs = json.load(f)

print(f"Total workflows: {len(wfs)}")
for w in wfs:
    print(f"\n==========================================")
    print(f"ID: {w.get('id')} | Name: {w.get('name')} | Active: {w.get('active')}")
    # Search nodes for telegram tokens or chat IDs
    for n in w.get('nodes', []):
        params = json.dumps(n.get('parameters', {}), ensure_ascii=False)
        if 'chat_id' in params or 'targetChatId' in params or 'telegram' in params.lower() or 'botToken' in params:
            print(f"  Node: {n.get('name')} ({n.get('type')})")
            if 'parameters' in n:
                if 'jsCode' in n['parameters']:
                    code = n['parameters']['jsCode']
                    for line in code.split('\n'):
                        if any(k in line for k in ['CHAT_ID', 'BOT_TOKEN', 'targetChatId', 'botToken', 'chat_id']):
                            print(f"    Code line: {line.strip()}")
                if 'bodyParameters' in n['parameters']:
                    print(f"    Body params: {n['parameters']['bodyParameters']}")


