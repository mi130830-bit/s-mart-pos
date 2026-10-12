import sys
sys.path.append('/opt/smartpos_ai')
from invoice_engine.vision_client import call_vision
from invoice_engine.parsers.vision_parser import PROMPT

print("Calling vision on Bill 1 directly...")
raw_resp = call_vision(['/tmp/sahapleum_bill1.jpg'], PROMPT, is_json=False)
print("Raw Response Length:", len(raw_resp) if raw_resp else 0)
print("Raw Response Content:")
print(raw_resp)

with open('/tmp/bill1_raw_response.txt', 'w', encoding='utf-8') as f:
    f.write(raw_resp or "")

