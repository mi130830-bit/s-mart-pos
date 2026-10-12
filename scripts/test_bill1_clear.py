import sys
import json
import time

sys.path.append('/opt/smartpos_ai')
from invoice_engine.vision_client import call_vision
from invoice_engine.parsers.vision_parser import PROMPT

print("Calling vision on clear Bill 1...")
t0 = time.time()
resp = call_vision(['/tmp/sahapleum_bill1_clear.jpg'], PROMPT, is_json=True)
print(f"Done in {time.time() - t0:.1f}s")
raw = json.loads(resp) if isinstance(resp, str) else resp
print(json.dumps(raw, ensure_ascii=False, indent=2))
with open('/tmp/bill1_clear_parsed.json', 'w', encoding='utf-8') as f:
    json.dump(raw, f, ensure_ascii=False, indent=2)

