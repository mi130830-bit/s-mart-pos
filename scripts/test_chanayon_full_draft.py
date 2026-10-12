import sys
import json

sys.path.append('/opt/smartpos_ai')
from invoice_engine.engine import parse_and_process_invoice

print("Running parse_and_process_invoice on Chanayon bill...")
res = parse_and_process_invoice('/tmp/chanayon_bill.jpg')
print(f"Draft ID: {res['draftId']}")
print(f"Supplier: {res['supplierName']} (ID: {res['supplierId']})")
print(f"Invoice No: {res['invoiceNo']}")
print(f"Total Items: {res['totalCount']}, Found in POS: {res['foundCount']}")
print(f"Grand Total: {res['grandTotal']}")
print(f"PDF URL: {res['pdfUrl']}")
print("Items:")
for it in res['items']:
    print(f"  - [{it['product_id']}] {it['pos_name']} | Qty: {it['qty']} {it['unit']} @ {it['cost_price']} = {it['amount']}")

