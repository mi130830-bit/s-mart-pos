import sys
sys.path.insert(0, '/opt/smartpos_ai')
import json
from pathlib import Path
from PIL import Image

from invoice_engine.parsers import get_parser_for_profile

bills = [
    '/tmp/sahapleum_bill1.jpg',
    '/tmp/sahapleum_bill2.jpg',
    '/tmp/sahapleum_bill3.jpg'
]

parser = get_parser_for_profile({})

for idx, b in enumerate(bills, 1):
    print(f"\n==================== BILL {idx}: {b} ====================")
    im = Image.open(b)
    print("Size:", im.size)
    try:
        raw = parser.parse([b])
        print("--- Extracted Raw ---")
        print("Supplier:", raw.get('supplier_name'))
        print("Invoice No:", raw.get('invoice_no'))
        print("Invoice Date:", raw.get('invoice_date'))
        print("Subtotal:", raw.get('subtotal'))
        print("VAT:", raw.get('vat'))
        print("Grand Total:", raw.get('grand_total'))
        print("Items:")
        for item in raw.get('items', []):
            print(f"  â€¢ {item.get('name')} | Qty: {item.get('qty')} {item.get('unit')} | Cost: à¸¿{item.get('cost_price')} | Amount: à¸¿{item.get('amount')}")
    except Exception as e:
        print("Error parsing bill:", e)

