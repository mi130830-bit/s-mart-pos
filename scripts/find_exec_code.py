import json

text = open('/tmp/exec629.json').read()
data = json.loads(text)

# Search for "delivery_departure" in data
for i, item in enumerate(data):
    if isinstance(item, str) and 'delivery_departure' in item and len(item) > 200:
        print(f"Code string at [{i}]:\n{item}")


