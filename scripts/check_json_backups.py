import json

for fname in ['wf_hourly_sales.json', 'wf_low_stock.json', 'wf_events_hub.json', 'wf_oil_price_alert.json']:
    path = f"/opt/n8n_data/{fname}"
    try:
        with open(path, 'r', encoding='utf-8') as f:
            d = json.load(f)
            raw_str = json.dumps(d, ensure_ascii=False)
            has_thai = any('\u0e00' <= char <= '\u0e7f' for char in raw_str)
            has_question = '??' in raw_str
            print(f"File: {fname} | Type: {type(d)} | Len: {len(d)} | Has Thai: {has_thai} | Has '??': {has_question}")
            if isinstance(d, list) and len(d) > 0 and isinstance(d[0], dict):
                print(f"  First node name: {d[0].get('name')}")
    except Exception as e:
        print(f"File: {fname} error: {e}")

