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
        "name": "à¸ªà¸«à¸›à¸¥à¸·à¹‰à¸¡",
        "short_name": "à¸ªà¸«à¸›à¸¥à¸·à¹‰à¸¡",
        "tax_id": "",
        "aliases": [
            "à¸ªà¸«à¸›à¸¥à¸·à¹‰à¸¡", "à¸ªà¸¸à¸£à¸´à¸¢à¸ à¸±à¸“à¸‘à¹Œ", "à¸ªà¸«à¸­à¸²à¸£à¸µà¸¢à¹Œ", "à¸ªà¸«à¸­à¸²à¸£à¸µ", "à¸ªà¸¸à¸£à¸´à¸¢à¸ à¸±à¸“à¸‘à¹Œ à¸ªà¸•à¸µà¸¥à¹„à¸žà¸žà¹Œ",
            "à¸ªà¸«à¸­à¸²à¸£à¸µà¸­à¸´à¸™à¸”à¸±à¸ªà¸—à¸£à¸µ", "à¸ªà¸«à¸­à¸²à¸£à¸µà¸¢à¹Œà¸­à¸´à¸™à¸”à¸±à¸ªà¸—à¸£à¸µ", "dsai", "lucky", "690026", "sahapleum", "sahapluem"
        ],
        "core_categories": ["à¸—à¹ˆà¸­à¹à¸¥à¸°à¸‚à¹‰à¸­à¸•à¹ˆà¸­", "PVC", "à¸§à¸²à¸¥à¹Œà¸§", "à¸­à¸¸à¸›à¸à¸£à¸“à¹Œà¸¢à¸¶à¸”à¸—à¹ˆà¸­"],
        "core_keywords": ["dsai", "lucky", "à¸‚à¹‰à¸­à¸‡à¸­", "à¸•à¹ˆà¸­à¸•à¸£à¸‡", "à¸à¸²à¸„à¸£à¸­à¸š", "à¸šà¸­à¸¥à¸§à¸²à¸¥à¹Œà¸§", "à¸à¸´à¹Šà¸›", "à¸à¸´à¹Šà¸›à¸£à¸±à¸”à¸—à¹ˆà¸­", "à¹à¸„à¹‰à¸¡à¸›à¹Œ"],
        "parser_type": "standard",
        "default_terms": "à¹€à¸„à¸£à¸”à¸´à¸• 30 à¸§à¸±à¸™",
        "vat_mode": "exclusive",
    },
}'''

if '"SAHAPLEUM":' not in prof_code:
    prof_code = prof_code.replace('    },\n}', '    },\n' + sahapleum_profile)
    # Also update detect_supplier_profile fallback / keywords
    fallback_check = '''    if "à¸ªà¸«à¸›à¸¥à¸·à¹‰à¸¡" in text or "à¸ªà¸¸à¸£à¸´à¸¢à¸ à¸±à¸“à¸‘à¹Œ" in text or "à¸ªà¸«à¸­à¸²à¸£à¸µ" in text or "sahapleum" in text_lower or "dsai" in text_lower or "690026" in text_lower:
        return SUPPLIER_PROFILES["SAHAPLEUM"]
    if "t.n." in text_lower or "à¹€à¸—à¸£à¸”à¸”à¸´à¹‰à¸‡" in text or "tn " in text_lower or " iv27" in text_lower:'''
    prof_code = prof_code.replace('    if "t.n." in text_lower or "à¹€à¸—à¸£à¸”à¸”à¸´à¹‰à¸‡" in text or "tn " in text_lower or " iv27" in text_lower:', fallback_check)
    with open(prof_path, 'w', encoding='utf-8') as f:
        f.write(prof_code)
    print("âœ… Successfully updated supplier_profiles.py with SAHAPLEUM!")
else:
    print("â„¹ï¸ SAHAPLEUM already exists in supplier_profiles.py")

# 2. Update catalog.py
cat_path = '/opt/smartpos_ai/invoice_engine/catalog.py'
bak_cat = cat_path + '.bak_20260924_sahapleum'
if not os.path.exists(bak_cat):
    shutil.copy2(cat_path, bak_cat)

with open(cat_path, 'r', encoding='utf-8') as f:
    cat_code = f.read()

target_cat = "elif any(k in text for k in ['à¸ªà¸«à¸›à¸¥à¸·à¹‰à¸¡', 'à¸ªà¸«à¸­à¸²à¸£à¸µà¸¢à¹Œ', 'à¸ªà¸¸à¸£à¸´à¸¢à¸ à¸±à¸“à¸‘à¹Œ']) or 'sahapluem' in lower_text: alias = 'à¸ªà¸«à¸›à¸¥à¸·à¹‰à¸¡'"
replace_cat = "elif any(k in text for k in ['à¸ªà¸«à¸›à¸¥à¸·à¹‰à¸¡', 'à¸ªà¸«à¸­à¸²à¸£à¸µà¸¢à¹Œ', 'à¸ªà¸«à¸­à¸²à¸£à¸µ', 'à¸ªà¸¸à¸£à¸´à¸¢à¸ à¸±à¸“à¸‘à¹Œ', 'dsai', '690026']) or any(k in lower_text for k in ['sahapluem', 'sahapleum', 'dsai']): alias = 'à¸ªà¸«à¸›à¸¥à¸·à¹‰à¸¡'"

if target_cat in cat_code:
    cat_code = cat_code.replace(target_cat, replace_cat)
    with open(cat_path, 'w', encoding='utf-8') as f:
        f.write(cat_code)
    print("âœ… Successfully updated catalog.py with Sahapleum aliases!")
else:
    print("â„¹ï¸ catalog.py already updated or target pattern not found")

