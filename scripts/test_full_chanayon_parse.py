import sys
import json

sys.path.append('/opt/smartpos_ai')
from invoice_engine.parsers import get_parser_for_profile
from invoice_engine.catalog import resolve_supplier
from invoice_engine.engine import get_db_connection

parser = get_parser_for_profile({})
parsed = parser.parse(['/tmp/chanayon_bill.jpg'])
print("Parsed raw:")
print(json.dumps(parsed, ensure_ascii=False, indent=2))

resolved = resolve_supplier(parsed, get_db_connection)
print("\nResolved supplier:")
print(f"ID: {resolved.get('supplier_id')}, Name: {resolved.get('supplier_name')}")

