import sys
import os
import shutil

sys.path.append('/opt/smartpos_ai')
from invoice_engine.pos_matcher import save_supplier_learned_mapping, SYNONYMS_FILE

# Backup synonyms file first
bak_syn = SYNONYMS_FILE + '.bak_20260924_sahapleum'
if not os.path.exists(bak_syn) and os.path.exists(SYNONYMS_FILE):
    shutil.copy2(SYNONYMS_FILE, bak_syn)

SUPPLIER_ID = 26

mappings = [
    # Bill 3: กิ๊บ 4" -> แค้มป์รัดท่อPVC4 (#4635)
    ('4" กิ๊ปรัดท่อพีวีซีสีฟ้า นท* (25ตัว/ก) @ 43.20', 4635, 1, 'ตัว'),
    ('4" กิ๊ปจับท่อพีวีซีสีฟ้า นท* (25ตัว/ก) @ 43.20', 4635, 1, 'ตัว'),
    ('4" กิ๊ปรัดท่อพีวีซีสีฟ้า', 4635, 1, 'ตัว'),
    ('กิ๊บ 4"', 4635, 1, 'ตัว'),
    ('กิ๊บ4"', 4635, 1, 'ตัว'),
    ('กิ๊ปรัดท่อ 4"', 4635, 1, 'ตัว'),
    
    # Bill 2: 2" LUCKY บอลวาล์ว -> บอลวาล์ว2 Lucky (#513)
    ('2" LUCKY บอลวาล์วPVC สวม(24ต/ล)@170', 513, 1, 'ตัว'),
    ('2" LUCKY ท่อลวดขาวPVC สวม(24ต/ล)@170', 513, 1, 'ตัว'),
    ('2" LUCKY บอลวาล์วPVC', 513, 1, 'ตัว'),
    ('2" LUCKY บอลวาล์ว', 513, 1, 'ตัว'),
    
    # Bill 1: DSAI items
    ('1/2" ข้องอฉากหนา *DSAI* (220ต/ก) @ 4.20', 5517, 1, 'ตัว'),
    ('1/2" ข้องอฉากหนา *DSAI* (200ต/ก) @ 4.20', 5517, 1, 'ตัว'),
    ('1/2" ข้องอฉากหนา *DSAI*', 5517, 1, 'ตัว'),
    ('1/2" ช่องอากาศหนา *DSAI* (รอยัลคลิก) @4.20', 5517, 1, 'ตร.ม.'),
    ('1/2" ช่องอากาศหนา *DSAI*', 5517, 1, 'ตร.ม.'),
    
    ('1" ข้อต่อตรงหนา *DSAI* (120ต/ก) @ 7.30', 2760, 1, 'ตัว'),
    ('1" ข้อต่อตรงหนา *DSAI*', 2760, 1, 'ตัว'),
    ('1" ช่องอากาศหนา *DSAI* (รอยัลคลิก) @7.30', 2760, 1, 'ตร.ม.'),
    
    ('1" ข้องอฉากหนา *DSAI* (70ต/ก) @ 10.20', 5518, 1, 'ตัว'),
    ('1" ข้องอฉากหนา *DSAI*', 5518, 1, 'ตัว'),
    ('1" ช่องอากาศหนา *DSAI* (70ม/ก) @10.20', 5518, 1, 'ตร.ม.'),
    
    ('1.1/2" ข้องอฉากหนา *DSAI* (60ต/ก) @ 22', 5587, 1, 'ตัว'),
    ('1.1/2" ข้องอฉากหนา *DSAI*', 5587, 1, 'ตัว'),
    ('1.1/2" ช่องอากาศหนา *DSAI* (60ม/ก) @22', 5587, 1, 'ตร.ม.'),
    
    ('3" ฝาครอบ *DSAI* (18ต/ก) @ 69.60', 2914, 1, 'ตัว'),
    ('3" ฝาครอบ *DSAI*', 2914, 1, 'ตัว'),
    ('3" ฝาครอบ*DSAI* (18ม/ก) @ 69.60', 2914, 1, 'ตร.ม.'),
    ('3" ฝาครอบ*DSAI*', 2914, 1, 'ตร.ม.')
]

count = 0
for name, pid, factor, unit in mappings:
    save_supplier_learned_mapping(SUPPLIER_ID, name, pid, quantity_factor=factor, invoice_unit=unit)
    count += 1

print(f"✅ Successfully taught {count} item mappings for Supplier 26 (สหปลื้ม) into {SYNONYMS_FILE}!")
