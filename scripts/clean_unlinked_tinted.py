import pymysql
import re
import json
from datetime import datetime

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

    cur.execute("SELECT * FROM product WHERE name LIKE '%สีผสม%'")
    all_tinted = cur.fetchall()
    
    linked_ids = []
    unlinked_ids = []
    unlinked_rows = []
    
    for p in all_tinted:
        matched = match_shade_to_base(p['name'])
        if matched:
            linked_ids.append(p['id'])
        else:
            unlinked_ids.append(p['id'])
            unlinked_rows.append(p)

    # 1. Save backup of unlinked items
    backup_path = '/opt/smartpos_ai/backup_unlinked_tinted.json'
    with open(backup_path, 'w', encoding='utf-8') as f:
        json.dump({
            "timestamp": datetime.now().isoformat(),
            "count": len(unlinked_rows),
            "unlinked_items": unlinked_rows
        }, f, ensure_ascii=False, indent=2, default=str)
    print(f"✅ Saved unlinked backup to {backup_path} ({len(unlinked_rows)} items)")

    # 2. Soft delete unlinked items
    if unlinked_ids:
        cur.execute(f"UPDATE product SET isActive = 0, deletedAt = NOW() WHERE id IN ({','.join(map(str, unlinked_ids))})")
        print(f"✅ Soft deleted {cur.rowcount} unlinked tinted products.")

    # 3. Ensure linked items are active
    if linked_ids:
        cur.execute(f"UPDATE product SET isActive = 1, deletedAt = NULL WHERE id IN ({','.join(map(str, linked_ids))})")
        print(f"✅ Kept/activated {cur.rowcount} linked tinted products.")

    conn.commit()

    # 4. Final verification
    cur.execute("SELECT COUNT(id) as cnt FROM product WHERE name LIKE '%สีผสม%' AND isActive = 1 AND deletedAt IS NULL")
    active_tinted = cur.fetchone()['cnt']
    print(f"\nFinal Active Linked Tinted Products: {active_tinted}")

    cur.execute("SELECT COUNT(id) as cnt FROM product WHERE name LIKE '%สีผสม%' AND (isActive = 0 OR deletedAt IS NOT NULL)")
    deleted_tinted = cur.fetchone()['cnt']
    print(f"Final Inactive/Deleted Unlinked Tinted Products: {deleted_tinted}")

conn.close()

