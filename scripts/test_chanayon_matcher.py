import sys
import json

sys.path.append('/opt/smartpos_ai')
from invoice_engine.pos_matcher import match_items_against_pos
from invoice_engine.engine import get_db_connection

items_raw = [
    {"name": "เหล็กกล่อง 3x1.5 นิ้ว (9.6 กก.)", "qty": 60.0, "unit": "เส้น", "cost_price": 270.0, "amount": 16200.0},
    {"name": "เหล็กกล่อง 2x2 นิ้ว (10.2 กก.)", "qty": 59.0, "unit": "เส้น", "cost_price": 280.0, "amount": 16520.0},
    {"name": "เหล็กฉาก 2 นิ้ว 3 มม.", "qty": 10.0, "unit": "เส้น", "cost_price": 370.0, "amount": 3700.0},
    {"name": "เพลาขาว 3/8", "qty": 10.0, "unit": "เส้น", "cost_price": 150.0, "amount": 1500.0},
    {"name": "เพลาขาว 1/2", "qty": 10.0, "unit": "เส้น", "cost_price": 235.0, "amount": 2350.0},
    {"name": "เหล็กแบน 1 x 1/8 นิ้ว", "qty": 20.0, "unit": "เส้น", "cost_price": 120.0, "amount": 2400.0}
]

matched_items, changes, change_count, found = match_items_against_pos(items_raw, {'id': 61}, get_db_connection)
print(f"Found: {found}/{len(items_raw)}")
for it in matched_items:
    print(f"- {it['name']} -> Product [{it.get('product_id')}]: {it.get('pos_name')} (reason: {it.get('match_reason')})")
    if not it.get('product_id'):
        print(f"   Candidates: {it.get('candidates')}")
