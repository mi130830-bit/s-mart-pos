import json

with open('/opt/smartpos_ai/invoice_drafts.json', 'r', encoding='utf-8') as f:
    drafts = json.load(f)

latest_id = list(drafts.keys())[-1]
d = drafts[latest_id]
for k, v in d.items():
    if k != 'items':
        print(f"  {k}: {v}")

