import os

for f in ['/tmp/pos_hourly_sales.json', '/tmp/build_events_hub.py', '/tmp/update_oil_price_wf.py']:
    print(f"\n===== {f} (first 20 lines) =====")
    try:
        with open(f, 'r', encoding='utf-8', errors='replace') as fp:
            for i in range(25):
                line = fp.readline()
                if not line: break
                print(line.rstrip())
    except Exception as e:
        print("Error:", e)

