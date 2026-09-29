import sys
import json
import time

sys.path.append('/opt/smartpos_ai')
from invoice_engine.vision_client import call_vision
from invoice_engine.parsers.vision_parser import PROMPT

CHANAYON_PROMPT = PROMPT + '''
สำหรับบิลเขียนมือร้านเหล็ก (เช่น ร้านชนะยนต์ ดงขุย):
- ตราประทับสีน้ำเงิน 'ร้านชนะยนต์ 271 ม.2 ต.ดงขุย อ.ชนแดน จ.เพชรบูรณ์ โทร. 056-769349' ให้อ่าน supplier_name: 'ร้านชนะยนต์'
- หน่วยในช่องจำนวนที่เขียน 'ส.' หรือ 'ส' (เช่น 60 ส., 59 ส., 10 ส., 20 ส.) หมายถึง 'เส้น' ให้ใส่ unit: 'เส้น' ทุกรายการ
- สัญลักษณ์สี่เหลี่ยม '□' ในช่องรายการ หมายถึง 'เหล็กกล่อง' เช่น:
  - 'เหล็ก □ 3 x 1 1/2 9.6 กก.' ให้อ่านเป็น 'เหล็กกล่อง 3x1.5 นิ้ว (9.6 กก.)'
  - 'เหล็ก □ 2 x 2 10.2 กก.' ให้อ่านเป็น 'เหล็กกล่อง 2x2 นิ้ว (10.2 กก.)'
- สัญลักษณ์ 'L' ในช่องรายการ หมายถึง 'เหล็กฉาก' เช่น:
  - 'เหล็ก L 2 x 3 มม' ให้อ่านเป็น 'เหล็กฉาก 2 นิ้ว 3 มม.'
- คำว่า 'เพลาขาว' เขียนหวัด ห้ามอ่านเป็น ท่อขาว ให้สะกดเป็น 'เพลาขาว' เสมอ เช่น:
  - 'เพลาขาว 3/8' (ไม่ใช่ ท่อขาว 3/8)
  - 'เพลาขาว 1/2' (ไม่ใช่ ท่อขาว 1/2)
- คำว่า 'เหล็กแบน 1 x 1/8' ให้อ่านเป็น 'เหล็กแบน 1 x 1/8 นิ้ว'
'''

print("Calling vision on Chanayon bill with enhanced steel prompt...")
t0 = time.time()
resp = call_vision(['/tmp/chanayon_bill.jpg'], CHANAYON_PROMPT, is_json=True)
print(f"Done in {time.time() - t0:.1f}s")
raw = json.loads(resp) if isinstance(resp, str) else resp
print(json.dumps(raw, ensure_ascii=False, indent=2))
with open('/tmp/chanayon_enhanced_parsed.json', 'w', encoding='utf-8') as f:
    json.dump(raw, f, ensure_ascii=False, indent=2)
