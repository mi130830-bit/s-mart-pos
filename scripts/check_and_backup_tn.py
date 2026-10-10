import os
import shutil
import json
import sys
sys.path.insert(0, '/opt/smartpos_ai')
from invoice_engine.engine import get_db_connection

# 1. Check if PO exists
conn = get_db_connection()
try:
    with conn.cursor() as cur:
        cur.execute("SELECT id, documentNo, supplierId, totalAmount, status FROM purchase_order WHERE documentNo LIKE '%2708309%'")
        rows = cur.fetchall()
        print("Existing PO for IV2708309:", rows)
finally:
    conn.close()

# 2. Backup files
shutil.copyfile('/opt/smartpos_ai/supplier_synonyms.json', '/opt/smartpos_ai/supplier_synonyms.json.bak_20261010')
shutil.copyfile('/opt/smartpos_ai/invoice_engine/parsers/vision_parser.py', '/opt/smartpos_ai/invoice_engine/parsers/vision_parser.py.bak_20261010')
print("✅ Backups created successfully!")
