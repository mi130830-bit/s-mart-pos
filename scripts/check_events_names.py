import json

with open('/opt/n8n_data/clean_events.json', 'r', encoding='utf-8') as f:
    wf = json.load(f)[0]

print("Node names in clean_events.json:")
for n in wf['nodes']:
    print(f"  - '{n.get('name')}' ({n.get('type')})")

