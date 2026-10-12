import sys
sys.path.insert(0, '/opt/smartpos_ai')
import invoice_engine
from invoice_engine.receiving import validate_draft

img_path = '/tmp/tn_bill.jpg'
res = invoice_engine.parse_and_process_invoice(img_path)

print("=== PARSE & PROCESS TN BILL RESULT ===")
print("Supplier ID:", res.get("supplierId"))
print("Supplier Name:", res.get("supplierName"))
print("Invoice No:", res.get("invoiceNo"))
print("Invoice Date:", res.get("invoiceDate"))
print("Found Count:", res.get("foundCount"))
print("Total Count:", res.get("totalCount"))
for idx, it in enumerate(res.get("items", []), 1):
    print(f"  {idx}. {it.get('name')} -> PID: {it.get('product_id')} | POS: {it.get('pos_name')} | Qty: {it.get('qty')} {it.get('unit')} | Cost: ฿{it.get('cost_price')} | Amount: ฿{it.get('amount')}")

try:
    validate_draft(res)
    print("\n✅ validate_draft: PASSED 100%!")
except Exception as e:
    print(f"\n❌ validate_draft FAILED: {e}")
