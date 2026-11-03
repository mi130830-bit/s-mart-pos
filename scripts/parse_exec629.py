import json
import re

text = open('/tmp/exec629.json').read()

print("=== PARSING EXECUTION 629 RAW JSON ===")
data = json.loads(text)
# data is a list of objects in flatted format: data[0] is root index, data[1..] are objects/strings/primitives
print(f"Total elements in flatted array: {len(data)}")

print("\nKey indices:")
for idx in [75, 91, 92, 93, 94, 95, 96, 97]:
    if idx < len(data):
        print(f"data[{idx}] = {data[idx]}")

# Find where "à¹à¸›à¸¥à¸‡à¸Ÿà¸­à¸£à¹Œà¹à¸¡à¸•à¸‚à¹‰à¸­à¸„à¸§à¸²à¸¡" output is
for i, item in enumerate(data):
    if isinstance(item, dict) and 'channel' in item and 'botToken' in item:
        print(f"Result Item [{i}]:")
        for k, v in item.items():
            val = data[int(v)] if isinstance(v, str) and v.isdigit() and int(v) < len(data) else v
            if k == 'text':
                print(f"  {k}: {str(val)[:80]}...")
            else:
                print(f"  {k}: {val}")

conn.close()




