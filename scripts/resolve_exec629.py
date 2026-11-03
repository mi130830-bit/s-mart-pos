import json
import sqlite3

conn = sqlite3.connect('/opt/n8n_data/database.sqlite')
cur = conn.cursor()
cur.execute("SELECT data FROM execution_data WHERE executionId=629")
d = cur.fetchone()[0]

# Write a python parser to unflatten flatted json
flatted_data = json.loads(d)

def resolve_ref(val):
    if isinstance(val, str) and val.isdigit():
        idx = int(val)
        if idx < len(flatted_data):
            return flatted_data[idx]
    return val

# Look at element 75 (which was the body)
body_elem = flatted_data[75]
print("Element 75 raw:", body_elem)
resolved_body = {}
for k, v in body_elem.items():
    resolved_body[k] = resolve_ref(v)
print("\nResolved Body:")
print(json.dumps(resolved_body, indent=2, ensure_ascii=False))

# Now look at all elements in flatted_data that reference this
print("\nLet's see the input of node à¹à¸›à¸¥à¸‡à¸Ÿà¸­à¸£à¹Œà¹à¸¡à¸•à¸‚à¹‰à¸­à¸„à¸§à¸²à¸¡:")
for i, item in enumerate(flatted_data):
    if isinstance(item, dict):
        if 'name' in item and item['name'] == 'à¹à¸›à¸¥à¸‡à¸Ÿà¸­à¸£à¹Œà¹à¸¡à¸•à¸‚à¹‰à¸­à¸„à¸§à¸²à¸¡':
            print("Found node item:", item)

conn.close()

