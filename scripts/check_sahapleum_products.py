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
        WHERE (name LIKE '%DSAI%' OR name LIKE '%ต่อตรง1%' OR name LIKE '%ข้องอ1%' OR name LIKE '%ฝาครอบ3%')
          AND isActive = 1
    """)
    for r in cur.fetchall():
        print(f"ID {r['id']}: {r['name']} | Cost: {r['costPrice']} | Retail: {r['retailPrice']} | Stock: {r['stockQuantity']} | Supp: {r['supplierId']}")

    print("\n=== Products for Bill 2 (LUCKY) ===")
    cur.execute("""
        SELECT id, barcode, name, costPrice, retailPrice, stockQuantity, supplierId, unitId 
        FROM product 
        WHERE (name LIKE '%Lucky%' OR name LIKE '%บอลวาล์ว%')
          AND isActive = 1
    """)
    for r in cur.fetchall():
        print(f"ID {r['id']}: {r['name']} | Cost: {r['costPrice']} | Retail: {r['retailPrice']} | Stock: {r['stockQuantity']} | Supp: {r['supplierId']}")

    print("\n=== Products for Bill 3 (แค้มป์ / กิ๊บ 4 นิ้ว) ===")
    cur.execute("""
        SELECT id, barcode, name, costPrice, retailPrice, stockQuantity, supplierId, unitId 
        FROM product 
        WHERE (name LIKE '%แค้ม%' OR name LIKE '%กิ๊บ%' OR name LIKE '%กิ๊ป%')
          AND isActive = 1
    """)
    for r in cur.fetchall():
        print(f"ID {r['id']}: {r['name']} | Cost: {r['costPrice']} | Retail: {r['retailPrice']} | Stock: {r['stockQuantity']} | Supp: {r['supplierId']}")
