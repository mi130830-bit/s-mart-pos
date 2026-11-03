import json

for fname in ['wf_hourly_sales.json', 'wf_low_stock.json']:
    with open(f"/opt/n8n_data/{fname}", "r", encoding="utf-8") as f:
        data = json.load(f)
    wf = data[0] if isinstance(data, list) else data
    print(f"\n==================== {fname} ====================")
    print("Workflow Name:", wf.get("name"))
    print("Nodes count:", len(wf.get("nodes", [])))
    for n in wf.get("nodes", []):
        print("  - Node Name:", n.get("name"), f"({n.get('type')})")
        if n.get("type") == "n8n-nodes-base.code":
            print("    Code preview:\n    " + n.get("parameters", {}).get("jsCode", "").replace("\n", "\n    ")[:350])

