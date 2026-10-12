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

def get_base_products():
    with conn.cursor() as cur:
        cur.execute("SELECT id, name, stockQuantity, retailPrice FROM product WHERE (name LIKE '%เบส%' OR name LIKE '%base%') AND isActive = 1")
        return cur.fetchall()

all_bases = get_base_products()

def match_shade_to_base(shade_name):
    # Determine base letter from suffix
    m = re.search(r'([A-Za-z0-9]+)-([0-9])', shade_name)
    base_letter = None
    if m:
        suffix = m.group(2)
        if suffix == '1': base_letter = 'A'
        elif suffix in ['2', '3', '4']: base_letter = 'B'
        elif suffix == '5': base_letter = 'C'
        elif suffix == '6': base_letter = 'D'
    elif 'เบสA' in shade_name or 'เบส A' in shade_name: base_letter = 'A'
    elif 'เบสB' in shade_name or 'เบส B' in shade_name: base_letter = 'B'
    elif 'เบสC' in shade_name or 'เบส C' in shade_name: base_letter = 'C'
    elif 'เบสD' in shade_name or 'เบส D' in shade_name: base_letter = 'D'
    
    if not base_letter:
        return None
        
    is_griptech = any(k in shade_name.lower() for k in ['กริปเทค', 'รัสพรูฟ', 'griptech'])
    is_2_5 = "2.5" in shade_name
    
    for b in all_bases:
        b_name = b['name']
        b_letter_match = f"เบส{base_letter}" in b_name or f"เบส {base_letter}" in b_name
        if not b_letter_match:
            continue
            
        b_is_griptech = any(k in b_name.lower() for k in ['กริปเทค', 'รัสพรูฟ', 'griptech'])
        if is_griptech != b_is_griptech:
            continue
            
        b_is_2_5 = "2.5" in b_name
        if is_2_5 == b_is_2_5:
            return b
            
    # Fallback to closest letter match
    for b in all_bases:
        b_name = b['name']
        if f"เบส{base_letter}" in b_name or f"เบส {base_letter}" in b_name:
            if is_2_5 == ("2.5" in b_name):
                return b
                
    return None

test_shades = [
    "สีผสม Beger Cool 068-5 1 กล.",
    "สีผสม Beger Cool 068-5 2.5 กล.",
    "สีผสม Beger Cool 139-4 1 กล.",
    "สีผสม Beger Cool 102-6 2.5 กล.",
    "สีผสม Beger Cool 042-1 1 กล.",
    "สีผสม Beger Cool 042-1 2.5 กล."
]

for s in test_shades:
    b = match_shade_to_base(s)
    if b:
        print(f"🎨 {s}\n   └ 🔗 ผูกกับ: {b['name']} | สต็อกจริงที่ผสมได้: {b['stockQuantity']} ถัง\n")

conn.close()

