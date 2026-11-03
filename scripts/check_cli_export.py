import subprocess
import json

cmd = ["docker", "exec", "-u", "node", "n8n", "n8n", "export:workflow", "--id=pos_hourly_sales_01"]
out = subprocess.check_output(cmd).decode('utf-8')
print("CLI Export:")
print(out[:500])
wf = json.loads(out)
w = wf[0] if isinstance(wf, list) else wf
print("Name in CLI export:", w.get('name'))
for n in w.get('nodes', []):
    print("  Node:", n.get('name'))
    if n.get('type') == 'n8n-nodes-base.code':
        print("    Code snippet:", repr(n.get('parameters', {}).get('jsCode', ''))[:150])

