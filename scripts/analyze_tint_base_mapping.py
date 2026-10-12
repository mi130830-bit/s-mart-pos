import pymysql
import re

conn = pymysql.connect(
    host='192.168.1.201',
    user='admin',
    password='1234',
    database='sorborikan',
    charset='utf8mb4',
    cursorclass=pymysql.cursors.DictCursor
)

with conn.cursor() as cur:
    # Get all Base products
    cur.execute("""
        SELECT id, name, stockQuantity, retailPrice 
        FROM product 
        WHERE (name LIKE '%เบส%' OR name LIKE '%base%') AND isActive = 1
    """)
    bases = cur.fetchall()
    print("Available Bases:")
    base_stock_map = {}
    for b in bases:
        print(f"  - [{b['id']}] {b['name']}: Stock = {b['stockQuantity']}")
        # Normalize key e.g. "BEGER_2IN1_A_1GL", "BEGER_2IN1_B_2.5GL", etc.
        b_name = b['name']
        base_stock_map[b['id']] = b

    # Get all 286 tinted products
    cur.execute("SELECT id, name, barcode, retailPrice, stockQuantity FROM product WHERE name LIKE '%สีผสม%'")
    tinted = cur.fetchall()
    print(f"\nAnalyzing {len(tinted)} tinted products mapping:")
    
    mapped_count = 0
    for p in tinted[:25]:
        name = p['name']
        # Find shade code e.g. 068-5, 139-4, OW3-3
        m = re.search(r'([A-Za-z0-9]+)-([0-9])', name)
        size = "2.5กล" if "2.5" in name else ("1กล" if "1 กล" in name else "other")
        
        target_base = None
        if m:
            suffix = m.group(2)
            if suffix == '1':
                base_letter = 'A'
            elif suffix in ['2', '3', '4']:
                base_letter = 'B'
            elif suffix == '5':
                base_letter = 'C'
            elif suffix == '6':
                base_letter = 'D'
            else:
                base_letter = 'A'
            
            # Find matching base in bases
            for b in bases:
                if f"เบส{base_letter}" in b['name'] or f"เบส {base_letter}" in b['name']:
                    if size == "2.5กล" and "2.5" in b['name']:
                        target_base = b
                        break
                    elif size == "1กล" and "1กล" in b['name']:
                        target_base = b
                        break
        
        if target_base:
            mapped_count += 1
            print(f"  [{p['id']}] {name} ➔ Mapped to Base: [{target_base['id']}] {target_base['name']} (Real Stock: {target_base['stockQuantity']})")
        else:
            print(f"  [{p['id']}] {name} ➔ Base not directly inferred (Size: {size})")

conn.close()

