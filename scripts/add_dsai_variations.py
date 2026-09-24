import sys
sys.path.append('/opt/smartpos_ai')
from invoice_engine.pos_matcher import save_supplier_learned_mapping

SUPPLIER_ID = 26

mappings = [
    ('1/2" ข้อออจากหนา *DSAI* (220ต/ก)', 5517, 1, 'ตัว'),
    ('1" ข้อออจากหนา *DSAI* (70ต/ก)', 5518, 1, 'ตัว'),
    ('1.1/2" ข้อออจากหนา *DSAI* (60ต/ก)', 5587, 1, 'ตัว'),
    ('3" ฝาครอบ*DSAI*(18ต/ก)', 2914, 1, 'ตัว'),
    ('1/2" ข้องอฉากหนา *DSAI* (220ต/ก)', 5517, 1, 'ตัว'),
    ('1" ข้อต่อตรงหนา *DSAI* (120ต/ก)', 2760, 1, 'ตัว'),
    ('1" ข้องอฉากหนา *DSAI* (70ต/ก)', 5518, 1, 'ตัว'),
    ('1.1/2" ข้องอฉากหนา *DSAI* (60ต/ก)', 5587, 1, 'ตัว'),
]

for name, pid, factor, unit in mappings:
    save_supplier_learned_mapping(SUPPLIER_ID, name, pid, quantity_factor=factor, invoice_unit=unit)

print("✅ Additional OCR variations saved to supplier_synonyms.json!")
