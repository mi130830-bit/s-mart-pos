import sys
import os
import pymysql

sys.path.append('/opt/smartpos_ai')
from invoice_engine.engine import get_db_connection

conn = get_db_connection()
with conn.cursor() as cur:
    print("=== Products for Bill 1 (DSAI) ===")
    cur.execute("""
        SELECT id, barcode, name, costPrice, retailPrice, stockQuantity, supplierId, unitId 
        FROM product 
        WHERE (name LIKE '%DSAI%' OR name LIKE '%à¸•à¹ˆà¸­à¸•à¸£à¸‡1%' OR name LIKE '%à¸‚à¹‰à¸­à¸‡à¸­1%' OR name LIKE '%à¸à¸²à¸„à¸£à¸­à¸š3%')
          AND isActive = 1
    """)
    for r in cur.fetchall():
        print(f"ID {r['id']}: {r['name']} | Cost: {r['costPrice']} | Retail: {r['retailPrice']} | Stock: {r['stockQuantity']} | Supp: {r['supplierId']}")

    print("\n=== Products for Bill 2 (LUCKY) ===")
    cur.execute("""
        SELECT id, barcode, name, costPrice, retailPrice, stockQuantity, supplierId, unitId 
        FROM product 
        WHERE (name LIKE '%Lucky%' OR name LIKE '%à¸šà¸­à¸¥à¸§à¸²à¸¥à¹Œà¸§%')
          AND isActive = 1
    """)
    for r in cur.fetchall():
        print(f"ID {r['id']}: {r['name']} | Cost: {r['costPrice']} | Retail: {r['retailPrice']} | Stock: {r['stockQuantity']} | Supp: {r['supplierId']}")

    print("\n=== Products for Bill 3 (à¹à¸„à¹‰à¸¡à¸›à¹Œ / à¸à¸´à¹Šà¸š 4 à¸™à¸´à¹‰à¸§) ===")
    cur.execute("""
        SELECT id, barcode, name, costPrice, retailPrice, stockQuantity, supplierId, unitId 
        FROM product 
        WHERE (name LIKE '%à¹à¸„à¹‰à¸¡%' OR name LIKE '%à¸à¸´à¹Šà¸š%' OR name LIKE '%à¸à¸´à¹Šà¸›%')
          AND isActive = 1
    """)
    for r in cur.fetchall():
        print(f"ID {r['id']}: {r['name']} | Cost: {r['costPrice']} | Retail: {r['retailPrice']} | Stock: {r['stockQuantity']} | Supp: {r['supplierId']}")

