import sys
import json
sys.path.append('/opt/smartpos_ai')
from invoice_engine.vision_client import call_vision
from invoice_engine.parsers.vision_parser import PROMPT

prompt_text = PROMPT

for i, img in enumerate(['/tmp/sahapleum_bill1.jpg', '/tmp/sahapleum_bill2.jpg', '/tmp/sahapleum_bill3.jpg'], 1):
    print(f"=== Testing Bill {i}: {img} ===")
    try:
        resp = call_vision([img], prompt_text, is_json=True)
        raw = json.loads(resp) if isinstance(resp, str) else resp
        print(f"Bill {i} JSON:")
        print(json.dumps(raw, ensure_ascii=False, indent=2))
        with open(f"/tmp/bill{i}_parsed.json", "w", encoding="utf-8") as f:
            json.dump(raw, f, ensure_ascii=False, indent=2)
    except Exception as e:
        print(f"Bill {i} error: {e}")

