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

def get_base_stocks():
    with conn.cursor() as cur:
        cur.execute("SELECT id, name, stockQuantity, retailPrice FROM product WHERE (name LIKE '%เบส%' OR name LIKE '%base%') AND isActive = 1")
        bases = cur.fetchall()
        base_map = {}
        for b in bases:
            b_name = b['name']
            letter = 'A' if 'เบสA' in b_name or 'เบส A' in b_name else ('B' if 'เบสB' in b_name or 'เบส B' in b_name else ('C' if 'เบสC' in b_name or 'เบส C' in b_name else ('D' if 'เบสD' in b_name or 'เบส D' in b_name else None)))
            size = '2.5' if '2.5' in b_name else '1'
            if letter and size:
                base_map[(letter, size)] = b
        return base_map

base_map = get_base_stocks()
print("Base Map Loaded:", {f"{k[0]}_{k[1]}": v['name'] + f" ({v['stockQuantity']} ถัง)" for k, v in base_map.items()})

def format_tinted_test(shade_query):
    with conn.cursor() as cur:
        cur.execute(f"SELECT id, name, stockQuantity, retailPrice FROM product WHERE name LIKE '%{shade_query}%' AND isActive = 1 LIMIT 5")
        rows = cur.fetchall()
        
        lines = []
        for idx, r in enumerate(rows, 1):
            name = r['name']
            price = float(r['retailPrice'] or 0)
            price_str = f"฿{price:,.2f}" if price > 0 else "ราคาตามสูตร"
            
            # Map shade to base
            m = re.search(r'([A-Za-z0-9]+)-([0-9])', name)
            size = "2.5" if "2.5" in name else "1"
            base_letter = None
            if m:
                suffix = m.group(2)
                if suffix == '1': base_letter = 'A'
                elif suffix in ['2', '3', '4']: base_letter = 'B'
                elif suffix == '5': base_letter = 'C'
                elif suffix == '6': base_letter = 'D'
            
            matched_base = base_map.get((base_letter, size))
            if matched_base:
                real_stock = float(matched_base['stockQuantity'] or 0)
                base_name = matched_base['name']
                lines.append(
                    f"<b>{idx}. 📦 {name}</b>\n"
                    f"   └ 🎨 <b>ผูกกับถังเบส:</b> {base_name}\n"
                    f"   └ 📊 <b>สต็อกจริงที่ผสมได้:</b> <b>{real_stock:,.0f} ถัง</b> (ตามถังเบสที่เหลือ) | ราคา: <b>{price_str}</b>"
                )
            else:
                lines.append(f"<b>{idx}. 📦 {name}</b>\n   └ 📊 สต็อก: <b>{float(r['stockQuantity']):,.0f} หน่วย</b> | ราคา: <b>{price_str}</b>")
                
        return "\n\n".join(lines)

print("\n--- Test Shade 068-5 ---")
print(format_tinted_test("068-5"))

print("\n--- Test Shade 139-4 ---")
print(format_tinted_test("139-4"))

conn.close()

