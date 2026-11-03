import json
import sqlite3

conn = sqlite3.connect('/opt/n8n_data/database.sqlite')
cur = conn.cursor()
cur.execute("SELECT data FROM execution_data WHERE executionId=629")
raw_data = cur.fetchone()[0]
conn.close()

# Full unflatten for flatted format
flatted = json.loads(raw_data)

def unflatten(idx, seen=None):
    if seen is None: seen = {}
    if isinstance(idx, int) and idx in seen:
        return seen[idx]
    if not isinstance(idx, (int, str)):
        return idx
    if isinstance(idx, str) and not idx.isdigit():
        return idx
    i = int(idx)
    if i >= len(flatted):
        return idx
    val = flatted[i]
    if isinstance(val, dict):
        res = {}
        seen[i] = res
        for k, v in val.items():
            res[k] = unflatten(v, seen)
        return res
    elif isinstance(val, list):
        res = []
        seen[i] = res
        for item in val:
            res.append(unflatten(item, seen))
        return res
    else:
        return val

root = unflatten(0)
# Print executionData / runData
runData = root.get('resultData', {}).get('runData', {})
print("Nodes in runData:", list(runData.keys()))

for node_name, runs in runData.items():
    print(f"\n================ Node: {node_name} ================")
    for run_idx, run in enumerate(runs):
        data_out = run.get('data', {})
        print(f"Run {run_idx}:")
        main_out = data_out.get('main', [])
        for out_idx, out_items in enumerate(main_out):
            print(f"  Output branch {out_idx}: count={len(out_items)}")
            for item_idx, it in enumerate(out_items):
                j = it.get('json', {})
                # print summary of json
                summary = {k: (str(v)[:60] + '...' if len(str(v)) > 60 else v) for k, v in j.items()}
                print(f"    Item {item_idx}: {summary}")

