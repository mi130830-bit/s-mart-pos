import sys
import json

sys.path.append('/opt/smartpos_ai')
from invoice_engine.pos_matcher import match_items_against_pos
from invoice_engine.engine import get_db_connection

items_raw = [
    {"name": "à¹€à¸«à¸¥à¹‡à¸à¸à¸¥à¹ˆà¸­à¸‡ 3x1.5 à¸™à¸´à¹‰à¸§ (9.6 à¸à¸.)", "qty": 60.0, "unit": "à¹€à¸ªà¹‰à¸™", "cost_price": 270.0, "amount": 16200.0},
    {"name": "à¹€à¸«à¸¥à¹‡à¸à¸à¸¥à¹ˆà¸­à¸‡ 2x2 à¸™à¸´à¹‰à¸§ (10.2 à¸à¸.)", "qty": 59.0, "unit": "à¹€à¸ªà¹‰à¸™", "cost_price": 280.0, "amount": 16520.0},
    {"name": "à¹€à¸«à¸¥à¹‡à¸à¸‰à¸²à¸ 2 à¸™à¸´à¹‰à¸§ 3 à¸¡à¸¡.", "qty": 10.0, "unit": "à¹€à¸ªà¹‰à¸™", "cost_price": 370.0, "amount": 3700.0},
    {"name": "à¹€à¸žà¸¥à¸²à¸‚à¸²à¸§ 3/8", "qty": 10.0, "unit": "à¹€à¸ªà¹‰à¸™", "cost_price": 150.0, "amount": 1500.0},
    {"name": "à¹€à¸žà¸¥à¸²à¸‚à¸²à¸§ 1/2", "qty": 10.0, "unit": "à¹€à¸ªà¹‰à¸™", "cost_price": 235.0, "amount": 2350.0},
    {"name": "à¹€à¸«à¸¥à¹‡à¸à¹à¸šà¸™ 1 x 1/8 à¸™à¸´à¹‰à¸§", "qty": 20.0, "unit": "à¹€à¸ªà¹‰à¸™", "cost_price": 120.0, "amount": 2400.0}
]

matched_items, changes, change_count, found = match_items_against_pos(items_raw, {'id': 61}, get_db_connection)
print(f"Found: {found}/{len(items_raw)}")
for it in matched_items:
    print(f"- {it['name']} -> Product [{it.get('product_id')}]: {it.get('pos_name')} (reason: {it.get('match_reason')})")
    if not it.get('product_id'):
        print(f"   Candidates: {it.get('candidates')}")

