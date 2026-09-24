import os
import shutil

# 1. Update supplier_profiles.py
prof_path = '/opt/smartpos_ai/invoice_engine/supplier_profiles.py'
bak_prof = prof_path + '.bak_20260924_sahapleum'
if not os.path.exists(bak_prof):
    shutil.copy2(prof_path, bak_prof)

with open(prof_path, 'r', encoding='utf-8') as f:
    prof_code = f.read()

sahapleum_profile = '''    "SAHAPLEUM": {
        "id": 26,
        "key": "SAHAPLEUM",
        "name": "สหปลื้ม",
        "short_name": "สหปลื้ม",
        "tax_id": "",
        "aliases": [
            "สหปลื้ม", "สุริยภัณฑ์", "สหอารีย์", "สหอารี", "สุริยภัณฑ์ สตีลไพพ์",
            "สหอารีอินดัสทรี", "สหอารีย์อินดัสทรี", "dsai", "lucky", "690026", "sahapleum", "sahapluem"
        ],
        "core_categories": ["ท่อและข้อต่อ", "PVC", "วาล์ว", "อุปกรณ์ยึดท่อ"],
        "core_keywords": ["dsai", "lucky", "ข้องอ", "ต่อตรง", "ฝาครอบ", "บอลวาล์ว", "กิ๊ป", "กิ๊ปรัดท่อ", "แค้มป์"],
        "parser_type": "standard",
        "default_terms": "เครดิต 30 วัน",
        "vat_mode": "exclusive",
    },
}'''

if '"SAHAPLEUM":' not in prof_code:
    prof_code = prof_code.replace('    },\n}', '    },\n' + sahapleum_profile)
    # Also update detect_supplier_profile fallback / keywords
    fallback_check = '''    if "สหปลื้ม" in text or "สุริยภัณฑ์" in text or "สหอารี" in text or "sahapleum" in text_lower or "dsai" in text_lower or "690026" in text_lower:
        return SUPPLIER_PROFILES["SAHAPLEUM"]
    if "t.n." in text_lower or "เทรดดิ้ง" in text or "tn " in text_lower or " iv27" in text_lower:'''
    prof_code = prof_code.replace('    if "t.n." in text_lower or "เทรดดิ้ง" in text or "tn " in text_lower or " iv27" in text_lower:', fallback_check)
    with open(prof_path, 'w', encoding='utf-8') as f:
        f.write(prof_code)
    print("✅ Successfully updated supplier_profiles.py with SAHAPLEUM!")
else:
    print("ℹ️ SAHAPLEUM already exists in supplier_profiles.py")

# 2. Update catalog.py
cat_path = '/opt/smartpos_ai/invoice_engine/catalog.py'
bak_cat = cat_path + '.bak_20260924_sahapleum'
if not os.path.exists(bak_cat):
    shutil.copy2(cat_path, bak_cat)

with open(cat_path, 'r', encoding='utf-8') as f:
    cat_code = f.read()

target_cat = "elif any(k in text for k in ['สหปลื้ม', 'สหอารีย์', 'สุริยภัณฑ์']) or 'sahapluem' in lower_text: alias = 'สหปลื้ม'"
replace_cat = "elif any(k in text for k in ['สหปลื้ม', 'สหอารีย์', 'สหอารี', 'สุริยภัณฑ์', 'dsai', '690026']) or any(k in lower_text for k in ['sahapluem', 'sahapleum', 'dsai']): alias = 'สหปลื้ม'"

if target_cat in cat_code:
    cat_code = cat_code.replace(target_cat, replace_cat)
    with open(cat_path, 'w', encoding='utf-8') as f:
        f.write(cat_code)
    print("✅ Successfully updated catalog.py with Sahapleum aliases!")
else:
    print("ℹ️ catalog.py already updated or target pattern not found")
