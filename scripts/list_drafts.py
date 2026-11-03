import sys
sys.path.insert(0, '/opt/smartpos_ai')
import invoice_engine
import json

drafts = invoice_engine.get_invoice_drafts()
print(f"Total drafts: {len(drafts)}")
for k, v in drafts.items():
    print(f"- Key: {k} | Doc: {v.get('invoiceNo')} | Sup: {v.get('supplierName')} | Total: {v.get('grandTotal')} | Status: {v.get('status')}")
    if '325dac' in str(v.get('invoiceNo', '')) or '325dac' in k or '37,775' in str(v.get('grandTotal', '')) or v.get('grandTotal') == 37775.0:
        print(f"=== MATCHED DRAFT {k} ===")
        print(json.dumps(v, ensure_ascii=False, indent=2, default=str))
