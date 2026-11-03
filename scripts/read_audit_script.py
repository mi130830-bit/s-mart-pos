import os

for f in ['/tmp/audit_telegram_destinations.py']:
    print(f"\n===== {f} =====")
    try:
        with open(f, 'r', encoding='utf-8', errors='replace') as fp:
            print(fp.read()[:1000])
    except Exception as e:
        print("Error:", e)

