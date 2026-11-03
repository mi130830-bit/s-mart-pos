import json

for fname in ['wf_hourly_sales.json', 'wf_low_stock.json']:
    print(f"\n==================== {fname} ====================")
    with open(f"/opt/n8n_data/{fname}", "r", encoding="utf-8") as f:
        data = json.load(f)
    print(json.dumps(data, ensure_ascii=False, indent=2))

