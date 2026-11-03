import json
import subprocess

# Export all workflows
subprocess.run(["docker", "exec", "-i", "n8n", "n8n", "export:workflow", "--all", "--output=/tmp/current_workflows.json"], check=True)
subprocess.run(["docker", "cp", "n8n:/tmp/current_workflows.json", "/tmp/current_workflows.json"], check=True)

with open('/tmp/current_workflows.json', 'r', encoding='utf-8') as f:
    wfs = json.load(f)

print("=" * 60)
print("ðŸ” à¸•à¸£à¸§à¸ˆà¸ªà¸­à¸šà¸«à¹‰à¸­à¸‡à¸›à¸¥à¸²à¸¢à¸—à¸²à¸‡ Telegram à¹ƒà¸™à¸—à¸¸à¸ Workflow à¸šà¸™ n8n")
print("=" * 60)

for wf in wfs:
    wf_name = wf.get('name', 'Unknown')
    wf_id = wf.get('id', 'Unknown')
    print(f"\nðŸ“‚ Workflow: [{wf_id}] {wf_name}")
    nodes = wf.get('nodes', [])
    for n in nodes:
        params = n.get('parameters', {})
        # 1. Telegram Node
        if n.get('type') == 'n8n-nodes-base.telegram':
            chat_id = params.get('chatId', 'N/A')
            print(f"  â€¢ [Telegram Node] {n.get('name')} -> ChatId: {chat_id}")
        
        # 2. HTTP Request to Telegram
        if n.get('type') == 'n8n-nodes-base.httpRequest':
            url = params.get('url', '')
            if 'telegram.org' in url:
                body_params = params.get('bodyParameters', {}).get('parameters', [])
                chat_id_param = next((p.get('value') for p in body_params if p.get('name') == 'chat_id'), 'N/A')
                print(f"  â€¢ [HTTP Telegram] {n.get('name')} -> URL: {url[:50]}... -> ChatId: {chat_id_param}")
                
        # 3. Code Node
        if n.get('type') == 'n8n-nodes-base.code':
            code = params.get('jsCode', '')
            matched_lines = []
            for line in code.split('\n'):
                l = line.strip()
                if any(k in l for k in ['CHAT_ID', 'chatId', 'targetChatId', 'botToken']) and not l.startswith('//'):
                    matched_lines.append(l)
            if matched_lines:
                print(f"  â€¢ [Code Node] {n.get('name')}:")
                for ml in matched_lines[:6]:
                    print(f"      {ml}")

print("\n" + "=" * 60)

