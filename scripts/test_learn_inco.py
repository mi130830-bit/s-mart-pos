import sys
sys.path.insert(0, '/opt/smartpos_ai')
from invoice_engine.pos_matcher import save_supplier_learned_mapping, match_items_against_pos
import pymysql

def db_conn():
    return pymysql.connect(
        host="192.168.1.201", user="admin", password="1234", database="sorborikan",
        cursorclass=pymysql.cursors.DictCursor
    )

# Save learned mapping for Incosource (13) -> Product 2504
save_supplier_learned_mapping(
    supplier_id=13,
    invoice_item_name="[1007345] à¸—à¸´à¸™à¹€à¸™à¸­à¸£à¹Œ AAA à¸à¸¥. 2K ICS",
    pos_product_id=2504,
    quantity_factor=1,
    invoice_unit="à¸à¸¥.",
    invoice_code="93886907619"
)

# Test matching
sample_items = [{
    "name": "[1007345] à¸—à¸´à¸™à¹€à¸™à¸­à¸£à¹Œ AAA à¸à¸¥. 2K ICS",
    "code": "93886907619",
    "qty": 18.0,
    "unit": "à¸à¸¥.",
    "cost_price": 120.56,
    "amount": 2170.09
}]

matched, changes, chg_cnt, found = match_items_against_pos(sample_items, {'id': 13}, db_conn)
print(f"Matched: {found}/{len(matched)}")
for m in matched:
    print(f"  Item: {m['name']} -> POS #{m['product_id']}: {m['pos_name']} (Cost: {m['cost_price']})")

