import json

with open('/opt/smartpos_ai/supplier_synonyms.json', 'r', encoding='utf-8') as f:
    syn = json.load(f)

print("Supplier 13 synonyms in file:")
if '13' in syn:
    print(json.dumps(syn['13'], ensure_ascii=False, indent=2))
else:
    print("Supplier 13 not in supplier_synonyms.json yet!")

