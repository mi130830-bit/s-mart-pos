import json

with open('/opt/smartpos_ai/supplier_synonyms.json', 'r', encoding='utf-8') as f:
    syn = json.load(f)

for k in list(syn.keys())[:3]:
    print(f"Supplier {k}:")
    sample_items = dict(list(syn[k].items())[:3])
    print(json.dumps(sample_items, ensure_ascii=False, indent=2))

