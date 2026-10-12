import pymysql
import re
import json

conn = pymysql.connect(
    host='192.168.1.201',
    user='admin',
    password='1234',
    database='sorborikan',
    charset='utf8mb4',
    cursorclass=pymysql.cursors.DictCursor
)

with conn.cursor() as cur:
    # Get all 10 Base products
    cur.execute("SELECT id, name, stockQuantity, retailPrice FROM product WHERE (name LIKE '%เบส%' OR name LIKE '%base%') AND isActive = 1")
    all_bases = cur.fetchall()

    def match_shade_to_base(shade_name):
        m = re.search(r'([A-Za-z0-9]+)-([0-9])', shade_name)
        base_letter = None
        if m:
            suffix = m.group(2)
            if suffix == '1': base_letter = 'A'
            elif suffix in ['2', '3', '4']: base_letter = 'B'
            elif suffix == '5': base_letter = 'C'
            elif suffix == '6': base_letter = 'D'
        elif 'เบสA' in shade_name or 'เบส A' in shade_name or 'BASE A' in shade_name: base_letter = 'A'
        elif 'เบสB' in shade_name or 'เบส B' in shade_name or 'BASE B' in shade_name: base_letter = 'B'
        elif 'เบสC' in shade_name or 'เบส C' in shade_name or 'BASE C' in shade_name: base_letter = 'C'
        elif 'เบสD' in shade_name or 'เบส D' in shade_name or 'BASE D' in shade_name: base_letter = 'D'
        
        if not base_letter:
            return None
            
        is_griptech = any(k in shade_name.lower() for k in ['กริปเทค', 'รัสพรูฟ', 'griptech'])
        is_2_5 = "2.5" in shade_name
        is_1 = ("1 กล" in shade_name or "1กล" in shade_name or "1แกลลอน" in shade_name or "1gl" in shade_name.lower()) and not is_2_5 and not ("1/4" in shade_name)
        
        if not is_2_5 and not is_1:
            return None
            
        for b in all_bases:
            b_name = b.get('name', '')
            b_letter_match = f"เบส{base_letter}" in b_name or f"เบส {base_letter}" in b_name
            if not b_letter_match:
                continue
            b_is_griptech = any(k in b_name.lower() for k in ['กริปเทค', 'รัสพรูฟ', 'griptech'])
            if is_griptech != b_is_griptech:
                continue
            b_is_2_5 = "2.5" in b_name
            if is_2_5 == b_is_2_5:
                return b
                
        for b in all_bases:
            b_name = b.get('name', '')
            if f"เบส{base_letter}" in b_name or f"เบส {base_letter}" in b_name:
                if is_2_5 == ("2.5" in b_name):
                    return b
                    
        return None

    cur.execute("SELECT id, name, barcode, retailPrice, costPrice, stockQuantity, isActive, deletedAt FROM product WHERE name LIKE '%สีผสม%'")
    all_tinted = cur.fetchall()
    
    linked_items = []
    unlinked_items = []
    
    for p in all_tinted:
        matched = match_shade_to_base(p['name'])
        if matched:
            linked_items.append((p, matched))
        else:
            unlinked_items.append(p)
            
    print(f"Total 'สีผสม' products: {len(all_tinted)}")
    print(f"✅ Linked products (Valid base & size): {len(linked_items)}")
    print(f"❌ Unlinked products (Dummy / Unmatched size or recipe): {len(unlinked_items)}")
    
    print("\n--- Sample Unlinked Items (to be soft deleted) ---")
    for p in unlinked_items[:10]:
        print(f"  - [{p['id']}] {p['name']} | Stock: {p['stockQuantity']} | Price: ฿{p['retailPrice']}")

    print("\n--- Sample Linked Items (to be KEPT ACTIVE) ---")
    for p, b in linked_items[:10]:
        print(f"  - [{p['id']}] {p['name']} ➔ Base: {b['name']} (Stock: {b['stockQuantity']})")

conn.close()

