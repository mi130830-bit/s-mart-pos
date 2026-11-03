import sys
sys.path.insert(0, '/opt/smartpos_ai')
import invoice_engine

drafts = invoice_engine.get_invoice_drafts()
for k, v in drafts.items():
    if v.get('grandTotal') == 37775.0 or '325dac' in str(v.get('invoiceNo')):
        print("MATCHED KEY:", repr(k))
        print("draftId in dict:", repr(v.get('draftId')))
