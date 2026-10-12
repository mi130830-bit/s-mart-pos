import pymysql

conn = pymysql.connect(
    host='192.168.1.201',
    user='admin',
    password='1234',
    database='sorborikan',
    charset='utf8mb4',
    cursorclass=pymysql.cursors.DictCursor
)

with conn.cursor() as cur:
    sql = """
        SELECT id, name, retailPrice, stockQuantity 
        FROM product 
        WHERE isActive = 1 AND deletedAt IS NULL 
          AND (name LIKE '%beger%' OR name LIKE '%berger%' OR name LIKE '%เบเยอร์%' OR name LIKE '%เบเจอร์%') 
          AND (name LIKE '%2in1%' OR name LIKE '%2 in 1%' OR name LIKE '%2 in1%' OR name LIKE '%2-in-1%' OR name LIKE '%สองอินวัน%') 
        ORDER BY stockQuantity DESC, name ASC;
    """
    cur.execute(sql)
    rows = cur.fetchall()
    
    total_count = len(rows)
    total_stock = sum(float(r.get('stockQuantity') or 0) for r in rows)
    
    lines = []
    for idx, r in enumerate(rows[:8], 1):
        name = r.get('name', '')
        stock = float(r.get('stockQuantity') or 0)
        price = float(r.get('retailPrice') or 0)
        price_str = f"฿{price:,.2f}" if price > 0 else "ราคาตามสูตรผสม"
        lines.append(f"<b>{idx}. 🎨 {name}</b>\n   └ 📦 สต็อก: <b>{stock:,.0f} หน่วย</b> | ราคา: <b>{price_str}</b>")
        
    msg = (
        f"👩‍💼 <b>สรุปรายการสินค้ากลุ่ม Beger / เบเยอร์ 2in1 ในระบบร้านเราค่ะพี่ติ!</b> 🎨✨\n\n"
        f"• 📋 <b>จำนวนรายการสินค้าทั้งหมด:</b> <b>{total_count:,} รายการ</b>\n"
        f"• 📦 <b>ยอดสต็อกคงเหลือรวม:</b> <b>{total_stock:,.0f} ชิ้น/กระป๋อง</b>\n\n"
        f"<b>📊 ตัวอย่างรายการสินค้าที่มีสต็อกพร้อมขาย:</b>\n\n"
        + "\n\n".join(lines) +
        f"\n\n━━━━━━━━━━━━━━━━━━━━\n"
        f"💡 <i>สินค้ากลุ่มนี้มีทั้ง <b>สีผสม Beger Cool 2in1</b>, <b>เบเยอร์กริปเทค 2in1 (กันสนิม)</b> และ <b>เบสผสมสี</b> ค่ะ พี่ติต้องการเช็คเบอร์สีไหนหรือตัดขายบอกเจนนี่ได้เลยนะคะ 😊💖</i>"
    )
    print(msg)

conn.close()

