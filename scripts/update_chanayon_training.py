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
        "name": "à¸£à¹‰à¸²à¸™à¸Šà¸™à¸°à¸¢à¸™à¸•à¹Œ (à¸”à¸‡à¸‚à¸¸à¸¢ à¸Šà¸™à¹à¸”à¸™ à¹€à¸žà¸Šà¸£à¸šà¸¹à¸£à¸“à¹Œ)",
        "short_name": "à¸Šà¸™à¸°à¸¢à¸™à¸•à¹Œ",
        "tax_id": "",
        "aliases": [
            "à¸Šà¸™à¸°à¸¢à¸™à¸•à¹Œ", "à¸£à¹‰à¸²à¸™à¸Šà¸™à¸°à¸¢à¸™à¸•à¹Œ", "chanayon", "056-769349", "056769349", "271 à¸¡.2", "à¸”à¸‡à¸‚à¸¸à¸¢"
        ],
        "core_categories": ["à¹€à¸«à¸¥à¹‡à¸à¸£à¸¹à¸›à¸žà¸£à¸£à¸“", "à¹€à¸«à¸¥à¹‡à¸à¸à¸¥à¹ˆà¸­à¸‡", "à¹€à¸«à¸¥à¹‡à¸à¸‰à¸²à¸", "à¹€à¸«à¸¥à¹‡à¸à¹€à¸žà¸¥à¸²", "à¹€à¸«à¸¥à¹‡à¸à¹à¸šà¸™"],
        "core_keywords": ["à¹€à¸«à¸¥à¹‡à¸", "à¸à¸¥à¹ˆà¸­à¸‡", "à¸‰à¸²à¸", "à¹€à¸žà¸¥à¸²", "à¹€à¸žà¸¥à¸²à¸‚à¸²à¸§", "à¹à¸šà¸™", "à¹€à¸ªà¹‰à¸™", "à¸à¸."],
        "parser_type": "simple",
        "default_terms": "à¹€à¸‡à¸´à¸™à¸ªà¸” / à¸ªà¹ˆà¸‡à¸–à¸¶à¸‡à¸£à¹‰à¸²à¸™",
        "vat_mode": "none",
    },
}'''

if '"CHANAYON":' not in prof_code:
    prof_code = prof_code.replace('    },\n}', '    },\n' + chanayon_profile)
    # Also update detect_supplier_profile
    detect_check = '''    if "à¸Šà¸™à¸°à¸¢à¸™à¸•à¹Œ" in text or "chanayon" in text_lower or "056-769349" in text or "056769349" in text:
        return SUPPLIER_PROFILES["CHANAYON"]
    if "à¸ªà¸«à¸›à¸¥à¸·à¹‰à¸¡" in text or "à¸ªà¸¸à¸£à¸´à¸¢à¸ à¸±à¸“à¸‘à¹Œ" in text or "à¸ªà¸«à¸­à¸²à¸£à¸µ" in text or "sahapleum" in text_lower or "dsai" in text_lower or "690026" in text_lower:'''
    prof_code = prof_code.replace('    if "à¸ªà¸«à¸›à¸¥à¸·à¹‰à¸¡" in text or "à¸ªà¸¸à¸£à¸´à¸¢à¸ à¸±à¸“à¸‘à¹Œ" in text or "à¸ªà¸«à¸­à¸²à¸£à¸µ" in text or "sahapleum" in text_lower or "dsai" in text_lower or "690026" in text_lower:', detect_check)
    with open(prof_path, 'w', encoding='utf-8') as f:
        f.write(prof_code)
    print("âœ… Successfully added CHANAYON to supplier_profiles.py!")
else:
    print("â„¹ï¸ CHANAYON already in supplier_profiles.py")

# 2. Backup and update vision_parser.py PROMPT
parser_path = '/opt/smartpos_ai/invoice_engine/parsers/vision_parser.py'
bak_parser = parser_path + '.bak_20260929_chanayon'
if not os.path.exists(bak_parser):
    shutil.copy2(parser_path, bak_parser)

with open(parser_path, 'r', encoding='utf-8') as f:
    parser_code = f.read()

steel_prompt_addition = '''à¸ªà¸³à¸«à¸£à¸±à¸šà¸šà¸´à¸¥à¹€à¸‚à¸µà¸¢à¸™à¸¡à¸·à¸­à¸£à¹‰à¸²à¸™à¹€à¸«à¸¥à¹‡à¸ (à¹€à¸Šà¹ˆà¸™ à¸£à¹‰à¸²à¸™à¸Šà¸™à¸°à¸¢à¸™à¸•à¹Œ à¸”à¸‡à¸‚à¸¸à¸¢):
- à¸•à¸£à¸²à¸›à¸£à¸°à¸—à¸±à¸šà¸ªà¸µà¸™à¹‰à¸³à¹€à¸‡à¸´à¸™ 'à¸£à¹‰à¸²à¸™à¸Šà¸™à¸°à¸¢à¸™à¸•à¹Œ 271 à¸¡.2 à¸•.à¸”à¸‡à¸‚à¸¸à¸¢ à¸­.à¸Šà¸™à¹à¸”à¸™ à¸ˆ.à¹€à¸žà¸Šà¸£à¸šà¸¹à¸£à¸“à¹Œ à¹‚à¸—à¸£. 056-769349' à¹ƒà¸«à¹‰à¸­à¹ˆà¸²à¸™ supplier_name: 'à¸£à¹‰à¸²à¸™à¸Šà¸™à¸°à¸¢à¸™à¸•à¹Œ'
- à¸«à¸™à¹ˆà¸§à¸¢à¹ƒà¸™à¸Šà¹ˆà¸­à¸‡à¸ˆà¸³à¸™à¸§à¸™à¸—à¸µà¹ˆà¹€à¸‚à¸µà¸¢à¸™ 'à¸ª.' à¸«à¸£à¸·à¸­ 'à¸ª' (à¹€à¸Šà¹ˆà¸™ 60 à¸ª., 59 à¸ª., 10 à¸ª., 20 à¸ª.) à¸«à¸¡à¸²à¸¢à¸–à¸¶à¸‡ 'à¹€à¸ªà¹‰à¸™' à¹ƒà¸«à¹‰à¹ƒà¸ªà¹ˆ unit: 'à¹€à¸ªà¹‰à¸™' à¸—à¸¸à¸à¸£à¸²à¸¢à¸à¸²à¸£
- à¸ªà¸±à¸à¸¥à¸±à¸à¸©à¸“à¹Œà¸ªà¸µà¹ˆà¹€à¸«à¸¥à¸µà¹ˆà¸¢à¸¡ 'â–¡' à¹ƒà¸™à¸Šà¹ˆà¸­à¸‡à¸£à¸²à¸¢à¸à¸²à¸£ à¸«à¸¡à¸²à¸¢à¸–à¸¶à¸‡ 'à¹€à¸«à¸¥à¹‡à¸à¸à¸¥à¹ˆà¸­à¸‡' à¹€à¸Šà¹ˆà¸™:
  - 'à¹€à¸«à¸¥à¹‡à¸ â–¡ 3 x 1 1/2 9.6 à¸à¸.' à¹ƒà¸«à¹‰à¸­à¹ˆà¸²à¸™à¹€à¸›à¹‡à¸™ 'à¹€à¸«à¸¥à¹‡à¸à¸à¸¥à¹ˆà¸­à¸‡ 3x1.5 à¸™à¸´à¹‰à¸§ (9.6 à¸à¸.)'
  - 'à¹€à¸«à¸¥à¹‡à¸ â–¡ 2 x 2 10.2 à¸à¸.' à¹ƒà¸«à¹‰à¸­à¹ˆà¸²à¸™à¹€à¸›à¹‡à¸™ 'à¹€à¸«à¸¥à¹‡à¸à¸à¸¥à¹ˆà¸­à¸‡ 2x2 à¸™à¸´à¹‰à¸§ (10.2 à¸à¸.)'
- à¸ªà¸±à¸à¸¥à¸±à¸à¸©à¸“à¹Œ 'L' à¹ƒà¸™à¸Šà¹ˆà¸­à¸‡à¸£à¸²à¸¢à¸à¸²à¸£ à¸«à¸¡à¸²à¸¢à¸–à¸¶à¸‡ 'à¹€à¸«à¸¥à¹‡à¸à¸‰à¸²à¸' à¹€à¸Šà¹ˆà¸™:
  - 'à¹€à¸«à¸¥à¹‡à¸ L 2 x 3 à¸¡à¸¡' à¹ƒà¸«à¹‰à¸­à¹ˆà¸²à¸™à¹€à¸›à¹‡à¸™ 'à¹€à¸«à¸¥à¹‡à¸à¸‰à¸²à¸ 2 à¸™à¸´à¹‰à¸§ 3 à¸¡à¸¡.'
- à¸„à¸³à¸§à¹ˆà¸² 'à¹€à¸žà¸¥à¸²à¸‚à¸²à¸§' à¹€à¸‚à¸µà¸¢à¸™à¸«à¸§à¸±à¸” à¸«à¹‰à¸²à¸¡à¸­à¹ˆà¸²à¸™à¹€à¸›à¹‡à¸™ à¸—à¹ˆà¸­à¸‚à¸²à¸§ à¹ƒà¸«à¹‰à¸ªà¸°à¸à¸”à¹€à¸›à¹‡à¸™ 'à¹€à¸žà¸¥à¸²à¸‚à¸²à¸§' à¹€à¸ªà¸¡à¸­ à¹€à¸Šà¹ˆà¸™:
  - 'à¹€à¸žà¸¥à¸²à¸‚à¸²à¸§ 3/8' (à¹„à¸¡à¹ˆà¹ƒà¸Šà¹ˆ à¸—à¹ˆà¸­à¸‚à¸²à¸§ 3/8)
  - 'à¹€à¸žà¸¥à¸²à¸‚à¸²à¸§ 1/2' (à¹„à¸¡à¹ˆà¹ƒà¸Šà¹ˆ à¸—à¹ˆà¸­à¸‚à¸²à¸§ 1/2)
- à¸„à¸³à¸§à¹ˆà¸² 'à¹€à¸«à¸¥à¹‡à¸à¹à¸šà¸™ 1 x 1/8' à¹ƒà¸«à¹‰à¸­à¹ˆà¸²à¸™à¹€à¸›à¹‡à¸™ 'à¹€à¸«à¸¥à¹‡à¸à¹à¸šà¸™ 1 x 1/8 à¸™à¸´à¹‰à¸§'
'''

target_anchor = "à¸§à¸±à¸™à¸—à¸µà¹ˆà¹ƒà¸Šà¹‰à¸‚à¹‰à¸­à¸„à¸§à¸²à¸¡à¸§à¸±à¸™à¸—à¸µà¹ˆà¸šà¸™à¸šà¸´à¸¥à¹€à¸—à¹ˆà¸²à¸™à¸±à¹‰à¸™ à¹„à¸¡à¹ˆà¹€à¸›à¸¥à¸µà¹ˆà¸¢à¸™à¹€à¸›à¹‡à¸™à¸§à¸±à¸™à¸—à¸µà¹ˆà¸ªà¹ˆà¸‡à¸ à¸²à¸ž"
if "à¸ªà¸³à¸«à¸£à¸±à¸šà¸šà¸´à¸¥à¹€à¸‚à¸µà¸¢à¸™à¸¡à¸·à¸­à¸£à¹‰à¸²à¸™à¹€à¸«à¸¥à¹‡à¸" not in parser_code and target_anchor in parser_code:
    parser_code = parser_code.replace(target_anchor, steel_prompt_addition + target_anchor)
    with open(parser_path, 'w', encoding='utf-8') as f:
        f.write(parser_code)
    print("âœ… Successfully added steel bill rules to vision_parser.py PROMPT!")
else:
    print("â„¹ï¸ Steel bill rules already in vision_parser.py")

