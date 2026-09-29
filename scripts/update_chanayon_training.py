import os
import shutil

# 1. Backup and update supplier_profiles.py
prof_path = '/opt/smartpos_ai/invoice_engine/supplier_profiles.py'
bak_prof = prof_path + '.bak_20260929_chanayon'
if not os.path.exists(bak_prof):
    shutil.copy2(prof_path, bak_prof)

with open(prof_path, 'r', encoding='utf-8') as f:
    prof_code = f.read()

chanayon_profile = '''    "CHANAYON": {
        "id": 61,
        "key": "CHANAYON",
        "name": "ร้านชนะยนต์ (ดงขุย ชนแดน เพชรบูรณ์)",
        "short_name": "ชนะยนต์",
        "tax_id": "",
        "aliases": [
            "ชนะยนต์", "ร้านชนะยนต์", "chanayon", "056-769349", "056769349", "271 ม.2", "ดงขุย"
        ],
        "core_categories": ["เหล็กรูปพรรณ", "เหล็กกล่อง", "เหล็กฉาก", "เหล็กเพลา", "เหล็กแบน"],
        "core_keywords": ["เหล็ก", "กล่อง", "ฉาก", "เพลา", "เพลาขาว", "แบน", "เส้น", "กก."],
        "parser_type": "simple",
        "default_terms": "เงินสด / ส่งถึงร้าน",
        "vat_mode": "none",
    },
}'''

if '"CHANAYON":' not in prof_code:
    prof_code = prof_code.replace('    },\n}', '    },\n' + chanayon_profile)
    # Also update detect_supplier_profile
    detect_check = '''    if "ชนะยนต์" in text or "chanayon" in text_lower or "056-769349" in text or "056769349" in text:
        return SUPPLIER_PROFILES["CHANAYON"]
    if "สหปลื้ม" in text or "สุริยภัณฑ์" in text or "สหอารี" in text or "sahapleum" in text_lower or "dsai" in text_lower or "690026" in text_lower:'''
    prof_code = prof_code.replace('    if "สหปลื้ม" in text or "สุริยภัณฑ์" in text or "สหอารี" in text or "sahapleum" in text_lower or "dsai" in text_lower or "690026" in text_lower:', detect_check)
    with open(prof_path, 'w', encoding='utf-8') as f:
        f.write(prof_code)
    print("✅ Successfully added CHANAYON to supplier_profiles.py!")
else:
    print("ℹ️ CHANAYON already in supplier_profiles.py")

# 2. Backup and update vision_parser.py PROMPT
parser_path = '/opt/smartpos_ai/invoice_engine/parsers/vision_parser.py'
bak_parser = parser_path + '.bak_20260929_chanayon'
if not os.path.exists(bak_parser):
    shutil.copy2(parser_path, bak_parser)

with open(parser_path, 'r', encoding='utf-8') as f:
    parser_code = f.read()

steel_prompt_addition = '''สำหรับบิลเขียนมือร้านเหล็ก (เช่น ร้านชนะยนต์ ดงขุย):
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

target_anchor = "วันที่ใช้ข้อความวันที่บนบิลเท่านั้น ไม่เปลี่ยนเป็นวันที่ส่งภาพ"
if "สำหรับบิลเขียนมือร้านเหล็ก" not in parser_code and target_anchor in parser_code:
    parser_code = parser_code.replace(target_anchor, steel_prompt_addition + target_anchor)
    with open(parser_path, 'w', encoding='utf-8') as f:
        f.write(parser_code)
    print("✅ Successfully added steel bill rules to vision_parser.py PROMPT!")
else:
    print("ℹ️ Steel bill rules already in vision_parser.py")
