import json
import os
from pathlib import Path
import pymysql
from decimal import Decimal

def default_json(obj):
    if isinstance(obj, Decimal):
        return float(obj)
    return str(obj)

conn = pymysql.connect(
    host="192.168.1.201", user="admin", password="1234", database="sorborikan",
    cursorclass=pymysql.cursors.DictCursor
)
cur = conn.cursor()

# Search products for à¸à¸£à¸°à¸—à¸´à¸‡, K1000, à¹„à¸žà¸£à¹€à¸¡à¸­à¸£à¹Œ
print("--- Searching Beger products in POS ---")
cur.execute("""
    SELECT id, name, barcode, costPrice, retailPrice, stockQuantity, isActive, unitId 
    FROM product 
    WHERE name LIKE '%à¸à¸£à¸°à¸—à¸´à¸‡%' OR name LIKE '%K1000%' OR name LIKE '%à¹„à¸žà¸£à¹€à¸¡à¸­à¸£à¹Œ%'
    ORDER BY id
""")
products = cur.fetchall()
print(f"Found {len(products)} products:")
for p in products:
    print(f"  #{p['id']}: {p['name']} | Barcode: {p['barcode']} | Cost: {p['costPrice']} | Retail: {p['retailPrice']} | Stock: {p['stockQuantity']} | Active: {p['isActive']}")

# Check Beger supplier (id = 5)
cur.execute("SELECT id, name, taxId FROM supplier WHERE id = 5 OR name LIKE '%à¹€à¸šà¹€à¸¢à¸­à¸£à¹Œ%'")
print("\nBeger supplier in DB:", cur.fetchall())

# Check synonyms for supplier 5
syn_file = '/opt/smartpos_ai/supplier_synonyms.json'
if os.path.exists(syn_file):
    with open(syn_file, 'r', encoding='utf-8') as f:
        syn = json.load(f)
    print("\nBeger (5) synonyms count:", len(syn.get('5', {})))
    print("Sample Beger synonyms:", json.dumps(dict(list(syn.get('5', {}).items())[:5]), ensure_ascii=False, indent=2))

conn.close()

