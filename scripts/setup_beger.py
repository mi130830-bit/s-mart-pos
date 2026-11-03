import sys
sys.path.insert(0, '/opt/smartpos_ai')
from invoice_engine.pos_matcher import save_supplier_learned_mapping, match_items_against_pos
import pymysql

# 1. Update Beger taxId in MySQL
conn = pymysql.connect(
    host="192.168.1.201", user="admin", password="1234", database="sorborikan",
    cursorclass=pymysql.cursors.DictCursor
)
with conn.cursor() as cur:
    cur.execute("UPDATE supplier SET taxId = '0105547029156' WHERE id = 20")
    cur.execute("SELECT * FROM supplier WHERE id = 20")
    print("Supplier 20 updated:", cur.fetchone())
conn.commit()
conn.close()

# 2. Update Beger ID in supplier_profiles.py (5 -> 20)
profile_path = '/opt/smartpos_ai/invoice_engine/supplier_profiles.py'
with open(profile_path, 'r', encoding='utf-8') as f:
    text = f.read()

# Replace Beger id: 5 with id: 20
old_beger = '''    "BEGER": {
        "id": 5,'''
new_beger = '''    "BEGER": {
        "id": 20,'''

if old_beger in text:
    text = text.replace(old_beger, new_beger, 1)
    with open(profile_path, 'w', encoding='utf-8') as f:
        f.write(text)
    print("SUCCESS: Updated Beger ID to 20 in supplier_profiles.py")
else:
    print("Beger id: 5 already changed or not found")

# 3. Add learned mappings for Beger (both ID 20 and 5)
for sid in [20, 5]:
    # Item 1: à¸–à¸±à¸‡ (18L) -> #1355
    save_supplier_learned_mapping(
        supplier_id=sid,
        invoice_item_name="à¸à¸£à¸°à¸—à¸´à¸‡ à¸—à¸¹à¸­à¸´à¸™à¸§à¸±à¸™ à¹„à¸žà¸£à¹€à¸¡à¸­à¸£à¹Œ (à¸ªà¸¹à¸•à¸£à¸™à¹‰à¸³) K1000",
        pos_product_id=1355,
        quantity_factor=1,
        invoice_unit="à¸–à¸±à¸‡",
        invoice_code="F169P11W01D30K1000"
    )
    # Item 2: 2.5 à¸à¸¥. -> #5674
    save_supplier_learned_mapping(
        supplier_id=sid,
        invoice_item_name="à¸à¸£à¸°à¸—à¸´à¸‡ à¸—à¸¹à¸­à¸´à¸™à¸§à¸±à¸™ à¹„à¸žà¸£à¹€à¸¡à¸­à¸£à¹Œ (à¸ªà¸¹à¸•à¸£à¸™à¹‰à¸³) K1000",
        pos_product_id=5674,
        quantity_factor=1,
        invoice_unit="2.5 à¸à¸¥.",
        invoice_code="F169P11W01H10K1000"
    )
print("SUCCESS: Saved learned mappings for Beger items!")

