import re
import logging
from datetime import datetime, timedelta
from core.config import logger, get_db_connection
from ai_engine.llm_client import get_last_active_topic

VEHICLE_NAME_MAP = {
    "81-3250": "ดั้มใหญ่ (81-3250)",
    "82-0686": "รถเครน (82-0686)",
    "81-2812": "ดั้มเล็ก (81-2812)",
    "0001": "โฟล์คลิฟท์ (0001)",
    "0002": "รถตัก (0002)"
}

ROLE_NAME_MAP = {
    "DRIVER": "🚚 คนขับรถส่งของ",
    "REQUESTER": "🛒 พนักงานหน้าร้าน / จัดของ",
    "HR": "📑 ฝ่ายบุคคล",
    "ADMIN": "👑 ผู้บริหาร / เจ้าของร้าน",
    "GAS_STATION": "⛽ ประจำปั๊มน้ำมัน"
}

HARDWARE_SYNONYM_MAP = {
    'BEGER': ['beger', 'berger', 'เบเยอร์', 'เบเจอร์'],
    'TOA': ['toa', 'ทีโอเอ'],
    'JORAKAY': ['jorakay', 'จระเข้', 'เกเตอร์'],
    'SCG_TIGER': ['เสือซุปเปอร์', 'เสือซูเปอร์', 'เสือมอร์ตาร์', 'เสือพลัส', 'เสือ', 'ตราเสือ', 'tiger'],
    'SCG_ELEPHANT': ['ช้างซุปเปอร์', 'ตราช้าง', 'ช้าง', 'scg'],
    'KRATING': ['กระทิง', 'bull', 'krating'],
    '2IN1': ['2in1', '2 in 1', '2 in1', '2-in-1', 'สองอินวัน'],
    '3IN1': ['3in1', '3 in 1', '3 in1', '3-in-1'],
    'GRIPTECH': ['กริปเทค', 'griptech'],
    'RED_FOX': ['redfox', 'red fox', 'เรดฟอกซ์'],
    'KOBE': ['kobe', 'โกเบ'],
    'DULUX': ['dulux', 'ดูลักซ์'],
    'NIPPON': ['nippon', 'นิปปอน'],
    'CAPTAIN': ['captain', 'กัปตัน'],
    'SUPER_SHIELD': ['ซุปเปอร์ชิลด์', 'supershield', 'super shield'],
    '4SEASONS': ['โฟร์ซีซั่นส์', '4seasons', 'โฟซีซั่น', '4 seasons'],
    'WIRE_MESH': ['ไวร์เมช', 'wiremesh', 'wire mesh', 'ตะแกรงเหล็ก', 'ตะแกรง'],
    'C_LINE': ['ซีไลน์', 'c-line', 'cline', 'c line'],
    'METAL_SHEET': ['เมทัลชีท', 'metalsheet', 'metal sheet'],
    'GYPSUM': ['ยิปซัม', 'ยิปซั่ม', 'gypsum'],
    'SMARTBOARD': ['สมาร์ทบอร์ด', 'smartboard', 'smart board', 'ไม้ฝา'],
    'BASE_PAINT': ['เบส a', 'เบส b', 'เบส c', 'เบส d', 'เบสa', 'เบสb', 'เบสc', 'เบสd', 'ถังเบส', 'เบส', 'base a', 'base b', 'base c', 'base d', 'base'],
    'TINTED_PAINT': ['สีผสม', 'ผสมสี', 'tinted', 'tint'],
    'BEGER_COOL': ['beger cool', 'begercool', 'เบเยอร์คูล', 'เบเยอร์ คูล'],
}

def parse_smart_product_query(text):
    """
    Smart token segmentation, brand synonym clustering, and SQL builder for hardware catalog.
    Handles typos, mixed languages (Beger/Berger/เบเยอร์), and product specs (2in1/2 in 1).
    """
    clean = text.lower()
    
    # If the user is asking about sales analytics, best sellers, debtors, cash flow, price adjustments, low margin, below cost, let specialized heuristics handle it
    if any(k in clean for k in [
        'ขายดี', 'อะไรขายดี', 'สินค้าขายดี', 'ยอดขาย', 'ขายได้', 'กระแสเงินสด', 'กำไร', 
        'ลูกหนี้', 'เจ้าหนี้', 'ซัพพลายเออร์', 'วันไหนขาย', 'เดือนไหนขาย', 'ช่วงเวลาไหน',
        'ปรับราคา', 'ปรับขึ้น', 'ปรับลง', 'ขึ้นราคา', 'ลดราคา', 'เปลี่ยนราคา', 'ราคาขึ้น', 'ราคาลง', 'ประวัติราคา', 'ราคาเปลี่ยน',
        'ปรับต้นทุน', 'ต้นทุนขึ้น', 'ต้นทุนลง', 'ประวัติต้นทุน', 'ต้นทุนเปลี่ยน',
        'ต้นทุนปรับ', 'ปรับสูงขึ้น', 'สูงขึ้น', 'แพงขึ้น', 'เพิ่มขึ้น', 'ลดลง', 'ถูกลง',
        'ต่ำกว่าทุน', 'ขายต่ำกว่าทุน', 'ราคาขายต่ำกว่าทุน', 'ขายขาดทุน', 'ขาดทุน',
        'กำไรน้อยกว่า', 'กำไรต่ำกว่า', 'กำไรไม่ถึง', 'ได้กำไรน้อย', 'มาร์จิ้นต่ำ', 'margin ต่ำ', 'กำไรน้อย', 'กำไรต่ำ'
    ]) or (("ต้นทุน" in clean or "ราคาทุน" in clean or "ราคา" in clean or "กำไร" in clean) and any(k in clean for k in ["ปรับ", "ขึ้น", "ลง", "แพง", "เพิ่ม", "สูง", "ต่าง", "%", "น้อย", "ต่ำ", "ขาดทุน"])):
        return None
    
    # Check trigger intent
    product_triggers = [
        'ตรวจสอบ', 'เช็ค', 'ค้นหา', 'มีกี่', 'กี่รายการ', 'มีอะไรบ้าง', 
        'มีไหม', 'กี่ชิ้น', 'กี่ถุง', 'กี่กระป๋อง', 'กี่กล.', 'กี่คิว', 'กี่แผ่น', 'กี่เส้น', 'กี่ถัง',
        'ราคา', 'สินค้า', 'ดูรายการ', 'เช็คราคา', 'เช็คสต็อก', 'สต็อก', 'สต๊อก', 'มีของไหม',
        'เหลือเท่าไหร่', 'เหลือเท่าไร', 'มีเหลือ', 'เหลือ',
        'ต้นทุน', 'ราคาทุน', 'ทุน', 'ทุนเฉลี่ย', 'ต้นทุนเฉลี่ย', 'ต้นทุนล่าสุด', 'wac', 'cost'
    ]
    is_product_intent = any(k in clean for k in product_triggers)
    
    # 1. Match synonym clusters (longest match first)
    matched_clusters = []
    for cluster_id, synonyms in HARDWARE_SYNONYM_MAP.items():
        sorted_syns = sorted(synonyms, key=len, reverse=True)
        found_in_cluster = False
        for syn in sorted_syns:
            if syn in clean:
                found_in_cluster = True
                break
        if found_in_cluster:
            matched_clusters.append(cluster_id)
            for syn in sorted_syns:
                clean = clean.replace(syn, ' ')
                
    if not is_product_intent and not matched_clusters:
        return None

    # 2. Clean Thai/English stopwords, question particles, and noise (longest match first)
    raw_stopwords = [
        'ขอเช็คต้นทุนล่าสุดและต้นทุนเฉลี่ย', 'ขอเช็คต้นทุนล่าสุด', 'ขอเช็คต้นทุนเฉลี่ย', 'ขอเช็คต้นทุน', 
        'ขอเช็คสต็อก', 'ขอเช็คราคา', 'ขอเช็ค', 'ขอดูรายการ', 'ขอดู', 'ขอ',
        'ต้นทุนล่าสุดและต้นทุนเฉลี่ย', 'ต้นทุนล่าสุด', 'ต้นทุนเฉลี่ย', 'ทุนเฉลี่ย', 'ทุนล่าสุด', 
        'ราคาทุน', 'ต้นทุน', 'ทุน', 'และ',
        'ตรวจสอบรายการ', 'ตรวจสอบ', 'เช็คสต็อก', 'เช็คราคา', 'เช็ค', 'ค้นหา', 'รายการ', 'ให้หน่อย', 
        'ส่วนที่เป็น', 'ส่วนที่เป้น', 'มีทั้งหมด', 'มีกี่รายการ', 'กี่รายการ', 'กี่ชิ้น', 'กี่อัน', 'กี่ถุง', 
        'กี่กระป๋อง', 'กี่กล.', 'กี่คิว', 'กี่แผ่น', 'กี่เส้น', 'กี่ถัง', 'กี่', 'ทั้งหมด', 'หน่อย', 'ช่วย', 
        'ครับ', 'ค่ะ', 'พี่ติ', 'ในร้าน', 'ในคลัง', 'สต็อก', 'สต๊อก', 'ราคา', 'มีไหม', 
        'มีอะไรบ้าง', 'มีของไหม', 'มีของ', 'มีเหลือเท่าไหร่บ้าง', 'มีเหลือเท่าไหร่', 'มีเหลือเท่าไร',
        'เหลือเท่าไหร่บ้าง', 'เหลือเท่าไหร่', 'เหลือเท่าไร', 'เหลือบ้าง', 'มีเหลือ', 'คงเหลือ', 'เหลืออยู่', 'เหลือ',
        'เท่าไหร่บ้าง', 'เท่าไหร่', 'เท่าไร', 'หรือยัง', 'หรือเปล่า', 'รึเปล่า', 'ป่าว', 'ไหม', 'มั้ย', 
        'เป็น', 'เป้น', 'ส่วน', 'ที่', 'ให้', 'ดู', 'ของ', 'ตัว', 'แบบ', 'ชนิด', 'สี', 'ปูน', 'ว่า', 
        'เบอร์สี', 'เบอร์', 'รหัสสี', 'รหัส', 'เฉดสี', 'เฉด', 'โทนสี', 'โทน',
        'มี', 'บ้าง', 'อะไร', 'ถัง', 'กระป๋อง', 'แกลลอน', 'กล.', 'ลิตร'
    ]
    stopwords = sorted(list(set(raw_stopwords)), key=len, reverse=True)
    for sw in stopwords:
        clean = clean.replace(sw, ' ')

    clean = re.sub(r'[^\w\s\.\-]', ' ', clean)
    tokens = [t.strip() for t in clean.split() if len(t.strip()) > 1]
    
    # If base paint is requested, prioritize base paint over generic tinting
    if 'BASE_PAINT' in matched_clusters and 'TINTED_PAINT' in matched_clusters:
        matched_clusters.remove('TINTED_PAINT')

    clauses = []
    for c_id in matched_clusters:
        syns = HARDWARE_SYNONYM_MAP[c_id]
        or_parts = [f"name LIKE '%{s}%'" for s in syns]
        clauses.append(f"({' OR '.join(or_parts)})")
        
    for tok in tokens:
        clauses.append(f"name LIKE '%{tok}%'")
        
    if not clauses:
        return None
        
    where_sql = ' AND '.join(clauses)
    return f"SELECT id, name, retailPrice, costPrice, averageCostPrice, stockQuantity FROM product WHERE isActive = 1 AND deletedAt IS NULL AND {where_sql} ORDER BY stockQuantity DESC, name ASC LIMIT 30;"

def try_fast_heuristic_sql(text, chat_id=None):
    clean = text.lower()
    last_topic = get_last_active_topic(chat_id) if chat_id is not None else None
    # 0.00001 Fuel Price Management & Inquiry
    # Update fuel price: "ปรับราคาน้ำมันเป็น 42.19", "อัปเดตค่าน้ำมัน 42.19", "เปลี่ยนราคาน้ำมันดีเซล 42.19"
    m_fuel_set = re.search(r'(?:ปรับ|แก้|เปลี่ยน|อัปเดต|บันทึก)ราคาน้ำมัน(?:ดีเซล)?\s*(?:เป็น|=)?\s*([0-9]+(?:\.[0-9]+)?)', clean)
    if m_fuel_set:
        new_fuel_p = float(m_fuel_set.group(1))
        today_date = datetime.now().strftime('%Y-%m-%d')
        conn = get_db_connection()
        if conn:
            try:
                with conn.cursor() as cur:
                    cur.execute("""
                        INSERT INTO fuel_prices (effective_date, price_per_liter, note)
                        VALUES (%s, %s, 'ปรับราคาผ่านข้อความ Telegram โดยพี่ติ')
                        ON DUPLICATE KEY UPDATE price_per_liter = VALUES(price_per_liter), note = VALUES(note)
                    """, (today_date, new_fuel_p))
                conn.commit()
            except Exception as e:
                logger.error(f"Error updating fuel price via heuristic: {e}")
            finally:
                conn.close()
        return f"""
        SELECT 
            price_per_liter, effective_date, note,
            'FUEL_PRICE_UPDATED' as query_type
        FROM fuel_prices 
        WHERE effective_date = '{today_date}' 
        LIMIT 1;
        """

    # Check fuel price: "ราคาน้ำมันในระบบ", "ต้นทุนน้ำมันเท่าไหร่", "เช็คราคาน้ำมัน", "ราคาน้ำมันดีเซล"
    if any(k in clean for k in ["ราคาน้ำมัน", "ต้นทุนน้ำมัน", "ค่าน้ำมันต่อลิตร"]) and not any(k in clean for k in ["ยอดขาย", "กำไร", "บิล", "วิ่งรถ", "ค่าส่ง", "รายจ่าย"]):
        return """
        SELECT 
            price_per_liter, effective_date, note,
            'FUEL_PRICE_INQUIRY' as query_type
        FROM fuel_prices 
        WHERE effective_date <= CURDATE() 
        ORDER BY effective_date DESC 
        LIMIT 1;
        """

    # 0.0008 Single Customer Profile / Search Intent (ขอรายละเอียดลูกค้าชื่อ..., ข้อมูลลูกค้า..., ลูกค้าชื่อ..., เช็คข้อมูลลูกค้า...)
    clean_cust = re.sub(r'(?:ครับ|ค่ะ|คะ|จ้า|นะ|น้า|หน่อย|ที|ให้หน่อย|ดูหน่อย)$', '', text).strip()

    cust_m = re.search(r'(?:ขอ)?(?:เช็ค)?(?:ดู)?(?:รายละเอียด|ข้อมูล|ประวัติ|เบอร์)?(?:ของ)?ลูกค้า(?:ชื่อ|เบอร์|รหัส)?\s*[:\s]?\s*(.+)', clean_cust, re.IGNORECASE)
    if not cust_m and any(k in clean_cust.lower() for k in ["ลูกค้าชื่อ", "ข้อมูลลูกค้า", "รายละเอียดลูกค้า"]):
        cust_m = re.search(r'(?:ลูกค้าชื่อ|ข้อมูลลูกค้า|รายละเอียดลูกค้า)\s*[:\s]?\s*(.+)', clean_cust, re.IGNORECASE)
    
    if cust_m:
        cand_name = cust_m.group(1).strip()
        cand_name = re.sub(r'[?\.!]+$', '', cand_name).strip()
        ignore_words = ["ทั้งหมด", "ทุกคน", "ที่ติดหนี้", "ติดหนี้เยอะ", "ซื้อเยอะ", "กี่คน", "เท่าไหร่", "ผิดนัด", "เกินกำหนด", "ดอกเบี้ย"]
        if cand_name and len(cand_name) >= 2 and not any(w in cand_name for w in ignore_words):
            safe_q = cand_name.replace("'", "''")
            return f"""
            SELECT 
                id, memberCode, firstName, lastName, phone, address, 
                COALESCE(currentDebt, 0) as currentDebt, 
                COALESCE(totalSpending, 0) as totalSpending, 
                COALESCE(currentPoints, 0) as currentPoints, 
                COALESCE(creditLimit, 0) as creditLimit,
                notes,
                'CUSTOMER_PROFILE' as query_type
            FROM customer
            WHERE (
                firstName LIKE '%{safe_q}%' 
                OR lastName LIKE '%{safe_q}%' 
                OR CONCAT(firstName, ' ', COALESCE(lastName, '')) LIKE '%{safe_q}%' 
                OR phone LIKE '%{safe_q}%'
                OR memberCode LIKE '%{safe_q}%'
            )
            AND (isDeleted = 0 OR isDeleted IS NULL)
            ORDER BY 
                CASE 
                    WHEN firstName = '{safe_q}' THEN 0
                    WHEN CONCAT(firstName, ' ', COALESCE(lastName, '')) = '{safe_q}' THEN 1
                    WHEN firstName LIKE '{safe_q}%' THEN 2
                    WHEN phone = '{safe_q}' THEN 3
                    ELSE 4
                END
            LIMIT 5;
            """.strip()

    # 0.001 HR Attendance & Work Week / Leave Intent (ใครมาครบ 6 วัน, สัปดาห์นี้ใครมาครบ, ใครไม่ลา, สถิติการมาทำงาน)
    is_hr_attendance = any(k in clean for k in [
        "มาครบ 6 วัน", "มาครบ6วัน", "ครบ 6 วัน", "ครบ6วัน", "ใครมาครบ", 
        "ใครไม่ลา", "ไม่ลาบ้าง", "ไม่ลา", "ใครลาบ้าง", "สถิติการมาทำงาน", 
        "สถิติเข้างาน", "มาทำงานกี่วัน", "เข้างานกี่วัน", "มาทำงานครบ"
    ]) or (
        ("อาทิตย์นี้" in clean or "สัปดาห์นี้" in clean or "week" in clean) and 
        any(k in clean for k in ["มาครบ", "เข้างาน", "มาทำงาน", "วันทำงาน", "ขาด", "ลา"])
    )
    if is_hr_attendance:
        return """
        SELECT 
            e.id,
            e.display_name,
            COALESCE(att.days_worked, 0) as days_worked,
            COALESCE(lv.total_leave_days, 0) as total_leave_days,
            'WEEKLY_ATTENDANCE' as query_type
        FROM employee_profile e
        LEFT JOIN (
            SELECT employee_id, COUNT(DISTINCT date) as days_worked
            FROM attendance_log
            WHERE date >= DATE_SUB(CURDATE(), INTERVAL WEEKDAY(CURDATE()) DAY)
              AND date <= DATE_ADD(DATE_SUB(CURDATE(), INTERVAL WEEKDAY(CURDATE()) DAY), INTERVAL 5 DAY)
            GROUP BY employee_id
        ) att ON e.id = att.employee_id
        LEFT JOIN (
            SELECT employee_id, SUM(total_days) as total_leave_days
            FROM leave_request
            WHERE status = 'APPROVED'
              AND start_date >= DATE_SUB(CURDATE(), INTERVAL WEEKDAY(CURDATE()) DAY)
              AND start_date <= DATE_ADD(DATE_SUB(CURDATE(), INTERVAL WEEKDAY(CURDATE()) DAY), INTERVAL 5 DAY)
            GROUP BY employee_id
        ) lv ON e.id = lv.employee_id
        WHERE e.is_active = 1
        ORDER BY days_worked DESC, total_leave_days ASC;
        """.strip()

    # 0.003 Low Margin / Below Cost Intent (สินค้าขายต่ำกว่าทุน, ขาดทุน, กำไรน้อยกว่า X%, กำไรต่ำกว่า X%)
    is_below_cost = any(k in clean for k in [
        "ต่ำกว่าทุน", "ขายต่ำกว่าทุน", "ราคาขายต่ำกว่าทุน", "ขายขาดทุน", "ขาดทุน", 
        "ทุนสูงกว่าราคาขาย", "ทุนแพงกว่าขาย", "ทุนมากกว่าราคาขาย"
    ])
    is_low_margin = is_below_cost or any(k in clean for k in [
        "กำไรน้อยกว่า", "กำไรต่ำกว่า", "กำไรไม่ถึง", "ได้กำไรน้อย", "มาร์จิ้นต่ำ", "margin ต่ำ", 
        "กำไรน้อย", "กำไรต่ำ", "กำไรหด", "ไม่ถึง 30%"
    ]) or (("กำไร" in clean or "margin" in clean) and any(k in clean for k in ["น้อยกว่า", "ต่ำกว่า", "ไม่ถึง", "น้อย", "ต่ำ"]))

    if is_low_margin:
        limit_val = 50 if any(k in clean for k in ["ทั้งหมด", "ทุกตัว", "ครบ"]) else 30
        if is_below_cost:
            return f"""
            SELECT 
                p.id,
                p.name,
                p.costPrice,
                p.retailPrice,
                ROUND(p.retailPrice - p.costPrice, 2) as profit_amount,
                ROUND(((p.retailPrice - p.costPrice) / p.costPrice) * 100, 1) as markup_pct,
                ROUND(((p.retailPrice - p.costPrice) / p.retailPrice) * 100, 1) as margin_pct,
                p.stockQuantity,
                (SELECT COUNT(*) FROM product p2 WHERE p2.isActive = 1 AND p2.deletedAt IS NULL AND p2.costPrice > 0 AND p2.retailPrice > 0 AND p2.retailPrice < p2.costPrice) as total_below_cost_count,
                'BELOW_COST' as query_type
            FROM product p
            WHERE p.isActive = 1 AND p.deletedAt IS NULL AND p.costPrice > 0 AND p.retailPrice > 0
              AND p.retailPrice < p.costPrice
            ORDER BY markup_pct ASC, profit_amount ASC
            LIMIT {limit_val};
            """.strip()
        else:
            threshold_pct = 30.0
            pct_match = re.search(r'(\d+(?:\.\d+)?)\s*%', clean)
            if pct_match:
                try:
                    threshold_pct = float(pct_match.group(1))
                except (ValueError, TypeError):
                    threshold_pct = 30.0

            return f"""
            SELECT 
                p.id,
                p.name,
                p.costPrice,
                p.retailPrice,
                ROUND(p.retailPrice - p.costPrice, 2) as profit_amount,
                ROUND(((p.retailPrice - p.costPrice) / p.costPrice) * 100, 1) as markup_pct,
                ROUND(((p.retailPrice - p.costPrice) / p.retailPrice) * 100, 1) as margin_pct,
                p.stockQuantity,
                (SELECT COUNT(*) FROM product p2 WHERE p2.isActive = 1 AND p2.deletedAt IS NULL AND p2.costPrice > 0 AND p2.retailPrice > 0 AND ((p2.retailPrice - p2.costPrice) / p2.costPrice) * 100 < {threshold_pct}) as total_low_margin_count,
                (SELECT COUNT(*) FROM product p3 WHERE p3.isActive = 1 AND p3.deletedAt IS NULL AND p3.costPrice > 0 AND p3.retailPrice > 0 AND p3.retailPrice < p3.costPrice) as total_below_cost_count,
                {threshold_pct} as threshold_pct,
                'LOW_MARGIN' as query_type
            FROM product p
            WHERE p.isActive = 1 AND p.deletedAt IS NULL AND p.costPrice > 0 AND p.retailPrice > 0
              AND ((p.retailPrice - p.costPrice) / p.costPrice) * 100 < {threshold_pct}
            ORDER BY markup_pct ASC, profit_amount ASC
            LIMIT {limit_val};
            """.strip()

    # 0.005 Audit Price History from product_price_history table
    is_audit_history = any(k in clean for k in ["ประวัติการปรับ", "ประวัติต้นทุน", "ประวัติราคา", "บันทึกการปรับ", "ใครปรับราคา", "ปรับราคาเมื่อไหร่"])
    if is_audit_history:
        return """
        SELECT 
            pph.id,
            p.name,
            pph.oldCostPrice,
            pph.newCostPrice,
            pph.oldRetailPrice,
            pph.newRetailPrice,
            pph.changedBy,
            pph.changeType,
            pph.createdAt
        FROM product_price_history pph
        JOIN product p ON pph.productId = p.id
        ORDER BY pph.createdAt DESC
        LIMIT 15;
        """.strip()

    # 0.006 Linked Products / BOM / Component Linkage Intent (สินค้าที่มีการเชื่อมโยงกับสินค้าอื่น, สินค้าผูก, สินค้าชุด, BOM)
    is_linkage = any(k in clean for k in [
        "เชื่อมโยง", "การเชื่อมโยง", "เชื่อมโยงกับสินค้าอื่น", "สินค้าเชื่อมโยง", 
        "สินค้าผูก", "ผูกสินค้า", "สินค้าชุด", "bom", "ส่วนประกอบ", "สินค้าประกอบ"
    ])
    if is_linkage:
        return """
        SELECT 
            pc.id as link_id,
            pc.parent_product_id,
            p1.name as parent_name,
            p1.stockQuantity as parent_stock,
            p1.retailPrice as parent_retail_price,
            pc.child_product_id,
            p2.name as child_name,
            p2.stockQuantity as child_stock,
            pc.quantity as component_quantity,
            (SELECT COUNT(DISTINCT parent_product_id) FROM product_components WHERE parent_product_id IN (SELECT id FROM product WHERE isActive = 1 AND deletedAt IS NULL)) as total_active_parent_products,
            (SELECT COUNT(DISTINCT child_product_id) FROM product_components WHERE child_product_id IN (SELECT id FROM product WHERE isActive = 1 AND deletedAt IS NULL)) as total_active_child_products,
            (SELECT COUNT(*) FROM product_components WHERE parent_product_id IN (SELECT id FROM product WHERE isActive = 1 AND deletedAt IS NULL)) as total_active_links_count,
            'LINKED_PRODUCTS' as query_type
        FROM product_components pc
        JOIN product p1 ON pc.parent_product_id = p1.id
        JOIN product p2 ON pc.child_product_id = p2.id
        WHERE p1.isActive = 1 AND p1.deletedAt IS NULL
        ORDER BY p1.id DESC
        LIMIT 35;
        """.strip()

    # 0.01 Price & Cost Changes / Adjustments Intent (สินค้าที่มีการปรับราคาขึ้น/ลง, ปรับต้นทุนขึ้น, สินค้าขึ้นราคา)
    # Anti-confusion guard: skip if context is about paint formulas, rounding, or teaching memory
    is_price_adj = False
    is_paint_or_rounding_or_teach = any(k in clean for k in [
        "สูตรสี", "ผสมสี", "สีผสม", "สร้างสูตร", "เศษสตางค์", "ปัดลง", "ปีดลง", "ปัดเศษ",
        "จำไว้", "จำเรื่อง", "ช่วยจำ", "บันทึกไว้", "สอน"
    ])
    if not is_paint_or_rounding_or_teach:
        is_price_adj = any(k in clean for k in [
            "ปรับราคา", "ขึ้นราคา", "ลดราคา", "เปลี่ยนราคา", "ราคาขึ้น", "ราคาลง", 
            "ประวัติราคา", "ราคาเปลี่ยน", "ปรับขึ้น", "ปรับลง",
            "ปรับต้นทุน", "ต้นทุนขึ้น", "ต้นทุนลง", "ประวัติต้นทุน", "ต้นทุนเปลี่ยน",
            "ต้นทุนปรับ", "ปรับสูงขึ้น", "สูงขึ้น", "แพงขึ้น", "เพิ่มขึ้น", "ลดลง", "ถูกลง"
        ]) or (("ต้นทุน" in clean or "ราคาทุน" in clean) and any(k in clean for k in ["ปรับ", "ขึ้น", "ลง", "แพง", "เพิ่ม", "สูง", "ต่าง", "%"]))
    if is_price_adj:
        interval = "2 MONTH"
        period_label = "2 เดือนที่ผ่านมา"
        month_match = re.search(r'(\d+)\s*(?:เดือน|month)', clean)
        if month_match:
            m_val = int(month_match.group(1))
            interval = f"{m_val} MONTH"
            period_label = f"{m_val} เดือนที่ผ่านมา"
        elif any(k in clean for k in ["เดือนเดียว", "เดือนที่แล้ว", "เดือนล่าสุด"]):
            interval = "1 MONTH"
            period_label = "1 เดือนที่ผ่านมา"
        elif any(k in clean for k in ["ไตรมาส"]):
            interval = "3 MONTH"
            period_label = "3 เดือนที่ผ่านมา"
        elif any(k in clean for k in ["ครึ่งปี"]):
            interval = "6 MONTH"
            period_label = "6 เดือนที่ผ่านมา"
        elif any(k in clean for k in ["1 ปี", "1ปี", "ปีนี้", "ทั้งปี", "1 year"]):
            interval = "1 YEAR"
            period_label = "1 ปีที่ผ่านมา"

        # Check for percentage threshold (e.g., เกิน 10%, มากกว่า 10%, 10% ขึ้นไป, เกิน 5%)
        threshold_pct = None
        pct_match = re.search(r'(?:เกิน|มากกว่า|อย่างน้อย|ตั้งแต่|เกินกว่า|\>\=|\>)\s*(\d+(?:\.\d+)?)\s*%', clean)
        if not pct_match:
            pct_match = re.search(r'(\d+(?:\.\d+)?)\s*%\s*(?:ขึ้นไป)?', clean)
        if pct_match:
            try:
                threshold_pct = float(pct_match.group(1))
            except (ValueError, TypeError):
                threshold_pct = None

        is_down = any(k in clean for k in ["ปรับราคาลง", "ลดราคา", "ราคาลง", "ปรับลง", "ถูกลง", "ลดลง"])
        if is_down:
            having_clause = "max_po_cost < min_po_cost"
            if threshold_pct is not None:
                having_clause += f" AND diff_pct <= -{threshold_pct}"
            order_clause = "diff_pct ASC, diff_amount ASC"
        else:
            having_clause = "max_po_cost > min_po_cost"
            if threshold_pct is not None:
                having_clause += f" AND diff_pct >= {threshold_pct}"
            order_clause = "diff_pct DESC, diff_amount DESC"

        if threshold_pct is not None:
            direction_str = "ลดลง" if is_down else "สูงขึ้น"
            period_label += f" ({direction_str}เกิน {threshold_pct:g}%)"

        return f"""
        SELECT 
            poi.productId,
            poi.productName,
            MIN(poi.costPrice) as min_po_cost,
            MAX(poi.costPrice) as max_po_cost,
            ROUND(MAX(poi.costPrice) - MIN(poi.costPrice), 2) as diff_amount,
            ROUND(((MAX(poi.costPrice) - MIN(poi.costPrice)) / MIN(poi.costPrice)) * 100, 1) as diff_pct,
            COUNT(DISTINCT poi.poId) as po_count,
            MIN(po.createdAt) as first_date,
            MAX(po.createdAt) as latest_date,
            '{period_label}' as period_label
        FROM purchase_order_item poi
        JOIN purchase_order po ON poi.poId = po.id
        WHERE po.createdAt >= DATE_SUB(CURDATE(), INTERVAL {interval})
          AND poi.costPrice > 0
        GROUP BY poi.productId, poi.productName
        HAVING {having_clause}
        ORDER BY {order_clause}
        LIMIT 25;
        """.strip()

    # 0.0 Smart Product Search / Catalog / Stock Query (handles brand synonyms & token splitting)
    prod_sql = parse_smart_product_query(text)
    if prod_sql:
        return prod_sql

    # 0. Context-Aware Follow Up: "เหลือค้างอีกเท่าไหร่", "ค้างจ่ายเท่าไหร่", "ยอดค้าง", "ค้างจ่าย", "เหลือค้าง"
    is_residual_query = any(k in clean for k in ["เหลือค้าง", "ค้างจ่าย", "ค้างชำระ", "ยอดค้าง", "ค้างอีก", "ค้างเท่าไหร่", "เหลือเท่าไหร่", "ค้างอยู่", "ค้างไหม"])
    if is_residual_query:
        if last_topic == "SUPPLIER" or any(k in clean for k in ["ซัพพลาย", "คู่ค้า", "โรงงาน", "เจ้าหนี้", "po", "ซื้อ"]):
            return """
            SELECT 
                s.id, s.name, s.phone, COUNT(po.id) as unpaid_pos,
                COALESCE(SUM(po.totalAmount), 0) as total_unpaid_amount
            FROM purchase_order po
            JOIN supplier s ON po.supplierId = s.id
            WHERE po.isPaid = 0 AND po.status != 'CANCELLED'
            GROUP BY s.id, s.name, s.phone
            ORDER BY total_unpaid_amount DESC
            LIMIT 10;
            """.strip()
        elif last_topic == "DEBTOR" or any(k in clean for k in ["ลูกหนี้", "ลูกค้า"]):
            return """
            SELECT c.id, c.firstName, c.lastName, c.phone, c.currentDebt 
            FROM customer c 
            WHERE c.currentDebt > 0 AND (c.isDeleted = 0 OR c.isDeleted IS NULL) 
            ORDER BY c.currentDebt DESC 
            LIMIT 10;
            """.strip()
        elif last_topic == "INVENTORY" or any(k in clean for k in ["สต็อก", "สินค้า"]):
            return """
            SELECT name, stockQuantity, reorderPoint, costPrice 
            FROM product 
            WHERE isActive = 1 AND deletedAt IS NULL AND stockQuantity > 0 
            ORDER BY stockQuantity ASC 
            LIMIT 10;
            """.strip()

    # 1. Active Employees List / Count (พนักงานมีทั้งหมดกี่คน / มีใครบ้าง)
    if any(k in clean for k in ["พนักงาน", "ลูกจ้าง", "คนงาน"]) and any(k in clean for k in ["กี่คน", "ใครบ้าง", "มีใคร", "รายชื่อ", "ทั้งหมด"]):
        return "SELECT id, display_name, role_type, phone, wage_type, daily_wage, base_salary FROM employee_profile WHERE is_active = 1 ORDER BY id ASC;"

    # 2. Leave Statistics (ใครลาบ่อย / วันลา / ประวัติการลา / สถิติการลา)
    is_supp = any(k in clean for k in ["ซัพพลาย", "ซับพลาย", "พลาย", "คู่ค้า", "โรงงาน", "เจ้าหนี้"])
    is_leave = any(k in clean for k in ["ลาบ่อย", "วันลา", "ประวัติการลา", "สถิติการลา", "ใครลา", "ลากี่วัน", "ลาหยุด", "ลาป่วย", "ลากิจ", "ลางาน", "ขอลา", "การลา"])
    if not is_supp and is_leave:
        return """
        SELECT ep.display_name, lr.leave_type, COUNT(lr.id) as leave_count, SUM(lr.total_days) as total_leave_days 
        FROM leave_request lr 
        JOIN employee_profile ep ON lr.employee_id = ep.id 
        WHERE lr.status = 'APPROVED' 
        GROUP BY ep.display_name, lr.leave_type 
        ORDER BY total_leave_days DESC;
        """.strip()

    # 3. Wages and Salaries (ค่าจ้าง / ค่าแรง / เงินเดือนพนักงาน / ค่าจ้างพนักงานแต่ละคน)
    if any(k in clean for k in ["ค่าจ้าง", "ค่าแรง", "อัตราค่าจ้าง", "เรตค่าแรง", "เงินเดือนพนักงาน", "ค่าจ้างพนักงาน"]) and any(k in clean for k in ["ใคร", "เท่าไหร่", "เท่าไร", "แต่ละคน", "บ้าง", "ดู", "รายคน"]):
        return """
        SELECT id, display_name, role_type, wage_type, daily_wage, base_salary, trip_rate 
        FROM employee_profile 
        WHERE is_active = 1 
        ORDER BY id ASC;
        """.strip()

    # 4. Suppliers (ซัพพลายเออร์ / คู่ค้า / โรงงาน / สั่งของเจ้าไหนบ่อย / สั่งของใครเยอะสุด / ค้างจ่ายซัพพลายเออร์)
    if any(k in clean for k in ["ซัพพลาย", "ซับพลาย", "พลาย", "คู่ค้า", "โรงงาน", "เจ้าหนี้การค้า"]):
        if any(k in clean for k in ["ไม่มีการซื้อ", "ไม่มีการสั่ง", "ไม่ได้ซื้อ", "ไม่ได้สั่ง", "ไม่สั่งนาน", "เกิน 3 เดือน", "เกิน 90 วัน", "ไม่มีประวัติ", "ไม่ได้ติดต่อ"]):
            return """
            SELECT 
                s.id, s.name, s.phone, s.saleName,
                MAX(po.createdAt) as last_order_date,
                COALESCE(DATEDIFF(CURDATE(), MAX(po.createdAt)), 999) as days_since_last_order
            FROM supplier s
            LEFT JOIN purchase_order po ON s.id = po.supplierId
            GROUP BY s.id, s.name, s.phone, s.saleName
            HAVING last_order_date IS NULL OR last_order_date < DATE_SUB(CURDATE(), INTERVAL 90 DAY)
            ORDER BY last_order_date ASC
            LIMIT 10;
            """.strip()
        elif any(k in clean for k in ["ค้างจ่าย", "เหลือค้าง", "ค้างชำระ", "ยังไม่จ่าย", "หนี้ซัพพลายเออร์"]):
            return """
            SELECT 
                s.id, s.name, s.phone, COUNT(po.id) as unpaid_pos,
                COALESCE(SUM(po.totalAmount), 0) as total_unpaid_amount
            FROM purchase_order po
            JOIN supplier s ON po.supplierId = s.id
            WHERE po.isPaid = 0 AND po.status != 'CANCELLED'
            GROUP BY s.id, s.name, s.phone
            ORDER BY total_unpaid_amount DESC
            LIMIT 10;
            """.strip()
        else:
            return """
            SELECT 
                s.id, s.name, COUNT(po.id) as total_pos, COALESCE(SUM(po.totalAmount), 0) as total_amount, MAX(po.createdAt) as latest_po
            FROM supplier s
            JOIN purchase_order po ON s.id = po.supplierId
            GROUP BY s.id, s.name
            ORDER BY total_pos DESC, total_amount DESC
            LIMIT 10;
            """.strip()

    # 5. Overdue Debtors & Interest calculation
    if ("ผิดนัด" in clean or "เกินกำหนด" in clean or "ค้างชำระ" in clean or "ดอกเบี้ย" in clean or "คิดดอก" in clean) and any(k in clean for k in ["ลูกหนี้", "หนี้", "จ่าย", "เกิน"]):
        return """
        SELECT 
            c.id, c.firstName, c.lastName, c.phone, c.currentDebt,
            COALESCE(DATEDIFF(CURDATE(), MAX(dt.createdAt)), 0) as overdue_days,
            ROUND(c.currentDebt * 0.03, 2) as interest_3pct,
            ROUND(c.currentDebt * 1.03, 2) as total_amount_with_interest
        FROM customer c
        LEFT JOIN debtor_transaction dt ON c.id = dt.customerId
        WHERE c.currentDebt > 0 AND (c.isDeleted = 0 OR c.isDeleted IS NULL)
        GROUP BY c.id, c.firstName, c.lastName, c.phone, c.currentDebt
        ORDER BY c.currentDebt DESC
        LIMIT 10;
        """.strip()

    # 6.1 Top Delivered Products (สินค้าที่ลูกค้าสั่งให้ไปส่งมากที่สุด / สินค้าที่ส่งบ่อยสุด)
    if any(k in clean for k in ["ส่งมากสุด", "ส่งบ่อย", "ส่งเยอะ", "สั่งให้ไปส่ง", "สั้งให้ไปส่ง", "สั่งส่ง", "สั้งส่ง", "สินค้าที่ส่ง", "ของที่ส่ง"]) and any(k in clean for k in ["สินค้า", "ของ", "รายการ", "อะไร", "มากสุด", "เยอะสุด", "บ่อยสุด"]):
        return """
        SELECT 
            oi.productName,
            COUNT(DISTINCT dh.id) as delivery_trips_count,
            SUM(oi.quantity) as total_delivered_qty,
            SUM(oi.total) as total_delivered_sales
        FROM delivery_history dh
        JOIN orderitem oi ON dh.orderId = oi.orderId
        WHERE dh.orderId IS NOT NULL AND dh.orderId > 0 AND oi.productName NOT LIKE '%ค่าขนส่ง%'
        GROUP BY oi.productId, oi.productName
        ORDER BY delivery_trips_count DESC, total_delivered_qty DESC
        LIMIT 10;
        """.strip()

    # 6. Delivery Trips & Vehicle Fleet Queries (รองรับ: เดือนที่แล้ว / เดือนนี้ / วันนี้ / ทั้งหมด)
    if any(k in clean for k in ["รถคันไหน", "รถที่ใช้", "รถส่งของ", "วิ่งส่งของ", "ทะเบียนรถ", "รอบวิ่ง", "ส่งของกี่รอบ", "วิ่งกี่รอบ", "ส่งของ"]) and any(k in clean for k in ["มากสุด", "เยอะสุด", "กี่รอบ", "ส่งของ", "สถิติ", "บ่อยสุด", "บ่อย", "วิ่งกี่", "ใช้บ่อย", "กี่เที่ยว", "เที่ยววิ่ง", "เดือนที่แล้ว", "เดือนนี้"]):
        if any(k in clean for k in ["รอบวิ่ง", "กี่รอบ", "ส่งของกี่รอบ", "กี่เที่ยว", "เที่ยววิ่ง", "ส่งของทั้งหมด"]) and not any(k in clean for k in ["คันไหน", "ทะเบียน", "แต่ละคัน"]):
            # Aggregate trip totals for the period
            if any(k in clean for k in ["เดือนที่แล้ว", "เดือนที่ผ่านมา", "เดือนก่อน", "สิงหา"]):
                return """
                SELECT 
                    COUNT(id) as total_trips,
                    COALESCE(SUM(distanceKm), 0) as total_distance_km,
                    COALESCE(SUM(fuelCostEstimate), 0) as total_fuel_cost,
                    COALESCE(SUM(totalAmount), 0) as total_delivered_sales,
                    'เดือนที่แล้ว (สิงหาคม)' as period_label
                FROM delivery_history
                WHERE MONTH(completedAt) = MONTH(DATE_SUB(CURDATE(), INTERVAL 1 MONTH))
                  AND YEAR(completedAt) = YEAR(DATE_SUB(CURDATE(), INTERVAL 1 MONTH));
                """.strip()
            elif any(k in clean for k in ["เดือนนี้", "กันยา"]):
                return """
                SELECT 
                    COUNT(id) as total_trips,
                    COALESCE(SUM(distanceKm), 0) as total_distance_km,
                    COALESCE(SUM(fuelCostEstimate), 0) as total_fuel_cost,
                    COALESCE(SUM(totalAmount), 0) as total_delivered_sales,
                    'เดือนนี้ (กันยายน)' as period_label
                FROM delivery_history
                WHERE MONTH(completedAt) = MONTH(CURDATE())
                  AND YEAR(completedAt) = YEAR(CURDATE());
                """.strip()
            elif any(k in clean for k in ["วันนี้"]):
                return """
                SELECT 
                    COUNT(id) as total_trips,
                    COALESCE(SUM(distanceKm), 0) as total_distance_km,
                    COALESCE(SUM(fuelCostEstimate), 0) as total_fuel_cost,
                    COALESCE(SUM(totalAmount), 0) as total_delivered_sales,
                    'วันนี้' as period_label
                FROM delivery_history
                WHERE DATE(completedAt) = CURDATE();
                """.strip()
        else:
            # Per-vehicle breakdown
            if any(k in clean for k in ["เดือนที่แล้ว", "เดือนที่ผ่านมา", "เดือนก่อน", "สิงหา"]):
                return """
                SELECT 
                    vehiclePlate, COUNT(id) as total_trips,
                    COALESCE(SUM(totalAmount), 0) as total_delivered_amount,
                    COALESCE(SUM(distanceKm), 0) as total_distance_km,
                    COALESCE(SUM(fuelCostEstimate), 0) as total_fuel_cost,
                    'เดือนที่แล้ว (สิงหาคม)' as period_label
                FROM delivery_history
                WHERE MONTH(completedAt) = MONTH(DATE_SUB(CURDATE(), INTERVAL 1 MONTH))
                  AND YEAR(completedAt) = YEAR(DATE_SUB(CURDATE(), INTERVAL 1 MONTH))
                  AND vehiclePlate != ''
                GROUP BY vehiclePlate
                ORDER BY total_trips DESC;
                """.strip()
            elif any(k in clean for k in ["เดือนนี้", "กันยา"]):
                return """
                SELECT 
                    vehiclePlate, COUNT(id) as total_trips,
                    COALESCE(SUM(totalAmount), 0) as total_delivered_amount,
                    COALESCE(SUM(distanceKm), 0) as total_distance_km,
                    COALESCE(SUM(fuelCostEstimate), 0) as total_fuel_cost,
                    'เดือนนี้ (กันยายน)' as period_label
                FROM delivery_history
                WHERE MONTH(completedAt) = MONTH(CURDATE())
                  AND YEAR(completedAt) = YEAR(CURDATE())
                  AND vehiclePlate != ''
                GROUP BY vehiclePlate
                ORDER BY total_trips DESC;
                """.strip()
            elif any(k in clean for k in ["วันนี้"]):
                return """
                SELECT 
                    vehiclePlate, COUNT(id) as total_trips,
                    COALESCE(SUM(totalAmount), 0) as total_delivered_amount,
                    COALESCE(SUM(distanceKm), 0) as total_distance_km,
                    COALESCE(SUM(fuelCostEstimate), 0) as total_fuel_cost,
                    'วันนี้' as period_label
                FROM delivery_history
                WHERE DATE(completedAt) = CURDATE()
                  AND vehiclePlate != ''
                GROUP BY vehiclePlate
                ORDER BY total_trips DESC;
                """.strip()
            else:
                return """
                SELECT 
                    vehiclePlate, COUNT(id) as total_trips,
                    COALESCE(SUM(totalAmount), 0) as total_delivered_amount,
                    COALESCE(SUM(distanceKm), 0) as total_distance_km,
                    COALESCE(SUM(fuelCostEstimate), 0) as total_fuel_cost,
                    'ทั้งหมดตั้งแต่เปิดร้าน' as period_label
                FROM delivery_history
                WHERE vehiclePlate != ''
                GROUP BY vehiclePlate
                ORDER BY total_trips DESC;
                """.strip()

    # 7. Driver queries
    if any(k in clean for k in ["คนขับ", "ใครส่งของ", "พนักงานส่งของ", "คนส่งของ"]) and any(k in clean for k in ["เยอะสุด", "มากสุด", "บ่อยสุด", "ใคร", "กี่รอบ"]):
        return "SELECT driverName, COUNT(id) as jobs_completed, SUM(totalAmount) as total_delivered_amount FROM delivery_history WHERE driverName != '' GROUP BY driverName ORDER BY jobs_completed DESC LIMIT 5;"

    # 8. Moving Shortage / Reorder Point Queries
    if ("เคลื่อนไหว" in clean or "หมุนเวียน" in clean or ("ขาย" in clean and "ขาด" in clean)) and any(k in clean for k in ["ขาดสต๊อก", "ขาดสต็อก", "หมดสต็อก", "จุดสั่งซื้อ", "สั่งซื้อ", "หมด"]):
        return """
        SELECT 
            COUNT(DISTINCT p.id) as moving_shortage_count,
            COUNT(DISTINCT CASE WHEN o.createdAt >= DATE_SUB(NOW(), INTERVAL 90 DAY) THEN p.id END) as recent_90d_count
        FROM product p
        JOIN orderitem oi ON p.id = oi.productId
        JOIN `order` o ON oi.orderId = o.id
        WHERE p.isActive = 1 AND p.deletedAt IS NULL
          AND o.status != 'CANCELLED'
          AND (p.stockQuantity <= 0 OR (p.reorderPoint > 0 AND p.stockQuantity <= p.reorderPoint));
        """

    # 8.1 Reorder Point items
    if any(k in clean for k in ["ถึงจุดสั่งซื้อ", "จุดสั่งซื้อ", "ต้องสั่งซื้อ", "จุดสั่ง"]):
        if any(k in clean for k in ["กี่", "จำนวน", "เท่าไหร่", "เท่าไร"]):
            return """
            SELECT 
                COUNT(*) as at_reorder_count,
                COUNT(CASE WHEN stockQuantity <= 0 THEN 1 END) as zero_stock_count
            FROM product 
            WHERE (reorderPoint > 0 AND stockQuantity <= reorderPoint) 
              AND isActive = 1 AND (deletedAt IS NULL);
            """
        else:
            return """
            SELECT name, stockQuantity, reorderPoint, retailPrice 
            FROM product 
            WHERE (reorderPoint > 0 AND stockQuantity <= reorderPoint) 
              AND isActive = 1 AND (deletedAt IS NULL) 
            ORDER BY (stockQuantity / reorderPoint) ASC 
            LIMIT 15;
            """

    # 9. Out of stock queries
    if any(k in clean for k in ["ขาดสต๊อก", "ขาดสต็อก", "หมดสต็อก", "สต๊อกหมด", "สต็อกหมด", "ของหมด"]):
        if any(k in clean for k in ["กี่", "จำนวน", "เท่าไหร่", "เท่าไร", "มีกี่"]):
            return "SELECT COUNT(*) as total_out_of_stock FROM product WHERE stockQuantity <= 0 AND isActive = 1 AND (deletedAt IS NULL)"
        else:
            return "SELECT name, stockQuantity, retailPrice FROM product WHERE stockQuantity <= 0 AND isActive = 1 AND (deletedAt IS NULL) ORDER BY name ASC LIMIT 15"

    # 10. Multi-Metric: Sales & Purchases (ยอดขาย และ ยอดรับของเข้า/ซื้อของเข้า)
    has_sales_word = any(k in clean for k in ["ยอดขาย", "ขายได้", "ขาย"])
    has_purchase_word = any(k in clean for k in ["รับของเข้า", "ซื้อของเข้า", "รับของ", "ยอดซื้อ", "ซื้อเข้า", "สั่งของเข้า", "รับสินค้า", "ซื้อของ", "po"])
    
    if has_sales_word and has_purchase_word:
        if any(k in clean for k in ["เดือนที่แล้ว", "เดือนที่ผ่านมา", "เดือนก่อน", "สิงหา"]):
            return """
            SELECT 
                (SELECT COALESCE(SUM(sales), 0) FROM (
                    SELECT CASE WHEN status = 'COMPLETED' AND LOWER(paymentMethod) != 'credit' THEN grandTotal ELSE 0 END as sales FROM `order` WHERE MONTH(createdAt) = MONTH(DATE_SUB(CURDATE(), INTERVAL 1 MONTH)) AND YEAR(createdAt) = YEAR(DATE_SUB(CURDATE(), INTERVAL 1 MONTH)) AND status IN ('COMPLETED', 'UNPAID')
                    UNION ALL
                    SELECT ABS(amount) as sales FROM debtor_transaction WHERE MONTH(createdAt) = MONTH(DATE_SUB(CURDATE(), INTERVAL 1 MONTH)) AND YEAR(createdAt) = YEAR(DATE_SUB(CURDATE(), INTERVAL 1 MONTH)) AND transactionType = 'DEBT_PAYMENT' AND (isDeleted = 0 OR isDeleted IS NULL)
                ) as t) as cash_sales,
                (SELECT COALESCE(SUM(grandTotal), 0) FROM `order` WHERE status != 'CANCELLED' AND MONTH(createdAt) = MONTH(DATE_SUB(CURDATE(), INTERVAL 1 MONTH)) AND YEAR(createdAt) = YEAR(DATE_SUB(CURDATE(), INTERVAL 1 MONTH))) as total_sales,
                (SELECT COUNT(id) FROM `order` WHERE status != 'CANCELLED' AND MONTH(createdAt) = MONTH(DATE_SUB(CURDATE(), INTERVAL 1 MONTH)) AND YEAR(createdAt) = YEAR(DATE_SUB(CURDATE(), INTERVAL 1 MONTH))) as total_bills,
                (SELECT COALESCE(SUM(totalAmount), 0) FROM purchase_order WHERE status != 'CANCELLED' AND MONTH(createdAt) = MONTH(DATE_SUB(CURDATE(), INTERVAL 1 MONTH)) AND YEAR(createdAt) = YEAR(DATE_SUB(CURDATE(), INTERVAL 1 MONTH))) as total_purchases,
                (SELECT COUNT(id) FROM purchase_order WHERE status != 'CANCELLED' AND MONTH(createdAt) = MONTH(DATE_SUB(CURDATE(), INTERVAL 1 MONTH)) AND YEAR(createdAt) = YEAR(DATE_SUB(CURDATE(), INTERVAL 1 MONTH))) as total_pos,
                (SELECT COALESCE(SUM(CASE WHEN isPaid = 1 THEN totalAmount ELSE 0 END), 0) FROM purchase_order WHERE status != 'CANCELLED' AND MONTH(createdAt) = MONTH(DATE_SUB(CURDATE(), INTERVAL 1 MONTH)) AND YEAR(createdAt) = YEAR(DATE_SUB(CURDATE(), INTERVAL 1 MONTH))) as total_paid_purchases,
                (SELECT COALESCE(SUM(CASE WHEN isPaid = 0 THEN totalAmount ELSE 0 END), 0) FROM purchase_order WHERE status != 'CANCELLED' AND MONTH(createdAt) = MONTH(DATE_SUB(CURDATE(), INTERVAL 1 MONTH)) AND YEAR(createdAt) = YEAR(DATE_SUB(CURDATE(), INTERVAL 1 MONTH))) as total_unpaid_purchases,
                'เดือนที่แล้ว (สิงหาคม)' as period_label;
            """.strip()
        elif any(k in clean for k in ["เดือนนี้", "กันยา"]):
            return """
            SELECT 
                (SELECT COALESCE(SUM(sales), 0) FROM (
                    SELECT CASE WHEN status = 'COMPLETED' AND LOWER(paymentMethod) != 'credit' THEN grandTotal ELSE 0 END as sales FROM `order` WHERE MONTH(createdAt) = MONTH(CURDATE()) AND YEAR(createdAt) = YEAR(CURDATE()) AND status IN ('COMPLETED', 'UNPAID')
                    UNION ALL
                    SELECT ABS(amount) as sales FROM debtor_transaction WHERE MONTH(createdAt) = MONTH(CURDATE()) AND YEAR(createdAt) = YEAR(CURDATE()) AND transactionType = 'DEBT_PAYMENT' AND (isDeleted = 0 OR isDeleted IS NULL)
                ) as t) as cash_sales,
                (SELECT COALESCE(SUM(grandTotal), 0) FROM `order` WHERE status != 'CANCELLED' AND MONTH(createdAt) = MONTH(CURDATE()) AND YEAR(createdAt) = YEAR(CURDATE())) as total_sales,
                (SELECT COUNT(id) FROM `order` WHERE status != 'CANCELLED' AND MONTH(createdAt) = MONTH(CURDATE()) AND YEAR(createdAt) = YEAR(CURDATE())) as total_bills,
                (SELECT COALESCE(SUM(totalAmount), 0) FROM purchase_order WHERE status != 'CANCELLED' AND MONTH(createdAt) = MONTH(CURDATE()) AND YEAR(createdAt) = YEAR(CURDATE())) as total_purchases,
                (SELECT COUNT(id) FROM purchase_order WHERE status != 'CANCELLED' AND MONTH(createdAt) = MONTH(CURDATE()) AND YEAR(createdAt) = YEAR(CURDATE())) as total_pos,
                (SELECT COALESCE(SUM(CASE WHEN isPaid = 1 THEN totalAmount ELSE 0 END), 0) FROM purchase_order WHERE status != 'CANCELLED' AND MONTH(createdAt) = MONTH(CURDATE()) AND YEAR(createdAt) = YEAR(CURDATE())) as total_paid_purchases,
                (SELECT COALESCE(SUM(CASE WHEN isPaid = 0 THEN totalAmount ELSE 0 END), 0) FROM purchase_order WHERE status != 'CANCELLED' AND MONTH(createdAt) = MONTH(CURDATE()) AND YEAR(createdAt) = YEAR(CURDATE())) as total_unpaid_purchases,
                'เดือนนี้ (กันยายน)' as period_label;
            """.strip()
        elif any(k in clean for k in ["วันนี้"]):
            return """
            SELECT 
                (SELECT COALESCE(SUM(sales), 0) FROM (
                    SELECT CASE WHEN status = 'COMPLETED' AND LOWER(paymentMethod) != 'credit' THEN grandTotal ELSE 0 END as sales FROM `order` WHERE DATE(createdAt) = CURDATE() AND status IN ('COMPLETED', 'UNPAID')
                    UNION ALL
                    SELECT ABS(amount) as sales FROM debtor_transaction WHERE DATE(createdAt) = CURDATE() AND transactionType = 'DEBT_PAYMENT' AND (isDeleted = 0 OR isDeleted IS NULL)
                ) as t) as cash_sales,
                (SELECT COALESCE(SUM(grandTotal), 0) FROM `order` WHERE status != 'CANCELLED' AND DATE(createdAt) = CURDATE()) as total_sales,
                (SELECT COUNT(id) FROM `order` WHERE status != 'CANCELLED' AND DATE(createdAt) = CURDATE()) as total_bills,
                (SELECT COALESCE(SUM(totalAmount), 0) FROM purchase_order WHERE status != 'CANCELLED' AND DATE(createdAt) = CURDATE()) as total_purchases,
                (SELECT COUNT(id) FROM purchase_order WHERE status != 'CANCELLED' AND DATE(createdAt) = CURDATE()) as total_pos,
                (SELECT COALESCE(SUM(CASE WHEN isPaid = 1 THEN totalAmount ELSE 0 END), 0) FROM purchase_order WHERE status != 'CANCELLED' AND DATE(createdAt) = CURDATE()) as total_paid_purchases,
                (SELECT COALESCE(SUM(CASE WHEN isPaid = 0 THEN totalAmount ELSE 0 END), 0) FROM purchase_order WHERE status != 'CANCELLED' AND DATE(createdAt) = CURDATE()) as total_unpaid_purchases,
                'วันนี้' as period_label;
            """.strip()

    # 10.1 Purchases / Stock In only (ยอดรับของเข้า / ยอดซื้อของเข้า)
    if has_purchase_word and not has_sales_word and any(k in clean for k in ["เท่าไหร่", "เท่าไร", "กี่บาท", "รวม", "ทั้งหมด", "ยอด"]):
        if any(k in clean for k in ["เดือนที่แล้ว", "เดือนที่ผ่านมา", "เดือนก่อน", "สิงหา"]):
            return """
            SELECT 
                COUNT(id) as total_pos,
                COALESCE(SUM(totalAmount), 0) as total_purchases,
                COALESCE(SUM(CASE WHEN isPaid = 1 THEN totalAmount ELSE 0 END), 0) as paid_amount,
                COALESCE(SUM(CASE WHEN isPaid = 0 THEN totalAmount ELSE 0 END), 0) as unpaid_amount,
                'เดือนที่แล้ว (สิงหาคม)' as period_label
            FROM purchase_order
            WHERE status != 'CANCELLED' AND MONTH(createdAt) = MONTH(DATE_SUB(CURDATE(), INTERVAL 1 MONTH)) AND YEAR(createdAt) = YEAR(DATE_SUB(CURDATE(), INTERVAL 1 MONTH));
            """.strip()
        elif any(k in clean for k in ["เดือนนี้", "กันยา"]):
            return """
            SELECT 
                COUNT(id) as total_pos,
                COALESCE(SUM(totalAmount), 0) as total_purchases,
                COALESCE(SUM(CASE WHEN isPaid = 1 THEN totalAmount ELSE 0 END), 0) as paid_amount,
                COALESCE(SUM(CASE WHEN isPaid = 0 THEN totalAmount ELSE 0 END), 0) as unpaid_amount,
                'เดือนนี้ (กันยายน)' as period_label
            FROM purchase_order
            WHERE status != 'CANCELLED' AND MONTH(createdAt) = MONTH(CURDATE()) AND YEAR(createdAt) = YEAR(CURDATE());
            """.strip()
        elif any(k in clean for k in ["วันนี้"]):
            return """
            SELECT 
                COUNT(id) as total_pos,
                COALESCE(SUM(totalAmount), 0) as total_purchases,
                COALESCE(SUM(CASE WHEN isPaid = 1 THEN totalAmount ELSE 0 END), 0) as paid_amount,
                COALESCE(SUM(CASE WHEN isPaid = 0 THEN totalAmount ELSE 0 END), 0) as unpaid_amount,
                'วันนี้' as period_label
            FROM purchase_order
            WHERE status != 'CANCELLED' AND DATE(createdAt) = CURDATE();
            """.strip()

    # 10.1 Cash Flow / รายรับ-รายจ่าย / เงินหมุนเวียน / เงินเข้าร้าน / เงินออก
    if any(k in clean for k in ["กระแสเงินสด", "เงินหมุนเวียน", "รายรับรายจ่าย", "รายรับ-รายจ่าย", "cash flow", "สภาพคล่อง", "เงินเข้าเงินออก", "เงินหมุน", "เงินเข้าร้าน", "เงินเข้า", "เงินออก", "รายรับ", "รายได้", "เงินสดรับ", "เงินเข้าบัญชี"]):
        if any(k in clean for k in ["เดือนที่แล้ว", "เดือนก่อน", "สิงหา"]):
            return """
            SELECT 
                'เดือนที่แล้ว (สิงหาคม 2569)' as period_label,
                (SELECT COUNT(id) FROM `order` WHERE MONTH(createdAt) = MONTH(DATE_SUB(CURDATE(), INTERVAL 1 MONTH)) AND YEAR(createdAt) = YEAR(DATE_SUB(CURDATE(), INTERVAL 1 MONTH)) AND status NOT IN ('CANCELLED', 'VOID')) as total_bills,
                (SELECT COALESCE(SUM(grandTotal), 0) FROM `order` WHERE MONTH(createdAt) = MONTH(DATE_SUB(CURDATE(), INTERVAL 1 MONTH)) AND YEAR(createdAt) = YEAR(DATE_SUB(CURDATE(), INTERVAL 1 MONTH)) AND status NOT IN ('CANCELLED', 'VOID')) as total_sales,
                (SELECT COALESCE(SUM(received), 0) FROM `order` WHERE MONTH(createdAt) = MONTH(DATE_SUB(CURDATE(), INTERVAL 1 MONTH)) AND YEAR(createdAt) = YEAR(DATE_SUB(CURDATE(), INTERVAL 1 MONTH)) AND status NOT IN ('CANCELLED', 'VOID')) as total_cash_received,
                (SELECT COALESCE(SUM(totalAmount), 0) FROM purchase_order WHERE MONTH(createdAt) = MONTH(DATE_SUB(CURDATE(), INTERVAL 1 MONTH)) AND YEAR(createdAt) = YEAR(DATE_SUB(CURDATE(), INTERVAL 1 MONTH)) AND isPaid = 1 AND status != 'CANCELLED') as total_supplier_paid,
                (SELECT COALESCE(SUM(amount), 0) FROM expense WHERE MONTH(createdAt) = MONTH(DATE_SUB(CURDATE(), INTERVAL 1 MONTH)) AND YEAR(createdAt) = YEAR(DATE_SUB(CURDATE(), INTERVAL 1 MONTH))) as total_expenses
            """.strip()
        elif any(k in clean for k in ["เดือนนี้", "กันยา"]):
            return """
            SELECT 
                'เดือนนี้ (กันยายน 2569)' as period_label,
                (SELECT COUNT(id) FROM `order` WHERE MONTH(createdAt) = MONTH(CURDATE()) AND YEAR(createdAt) = YEAR(CURDATE()) AND status NOT IN ('CANCELLED', 'VOID')) as total_bills,
                (SELECT COALESCE(SUM(grandTotal), 0) FROM `order` WHERE MONTH(createdAt) = MONTH(CURDATE()) AND YEAR(createdAt) = YEAR(CURDATE()) AND status NOT IN ('CANCELLED', 'VOID')) as total_sales,
                (SELECT COALESCE(SUM(received), 0) FROM `order` WHERE MONTH(createdAt) = MONTH(CURDATE()) AND YEAR(createdAt) = YEAR(CURDATE()) AND status NOT IN ('CANCELLED', 'VOID')) as total_cash_received,
                (SELECT COALESCE(SUM(totalAmount), 0) FROM purchase_order WHERE MONTH(createdAt) = MONTH(CURDATE()) AND YEAR(createdAt) = YEAR(CURDATE()) AND isPaid = 1 AND status != 'CANCELLED') as total_supplier_paid,
                (SELECT COALESCE(SUM(amount), 0) FROM expense WHERE MONTH(createdAt) = MONTH(CURDATE()) AND YEAR(createdAt) = YEAR(CURDATE())) as total_expenses
            """.strip()
        elif any(k in clean for k in ["วันนี้"]):
            return """
            SELECT 
                'วันนี้' as period_label,
                (SELECT COUNT(id) FROM `order` WHERE DATE(createdAt) = CURDATE() AND status NOT IN ('CANCELLED', 'VOID')) as total_bills,
                (SELECT COALESCE(SUM(grandTotal), 0) FROM `order` WHERE DATE(createdAt) = CURDATE() AND status NOT IN ('CANCELLED', 'VOID')) as total_sales,
                (SELECT COALESCE(SUM(received), 0) FROM `order` WHERE DATE(createdAt) = CURDATE() AND status NOT IN ('CANCELLED', 'VOID')) as total_cash_received,
                (SELECT COALESCE(SUM(totalAmount), 0) FROM purchase_order WHERE DATE(createdAt) = CURDATE() AND isPaid = 1 AND status != 'CANCELLED') as total_supplier_paid,
                (SELECT COALESCE(SUM(amount), 0) FROM expense WHERE DATE(createdAt) = CURDATE()) as total_expenses
            """.strip()
        else:
            # Default to Whole Year (ปีนี้ / ทั้งปี)
            return """
            SELECT 
                'ทั้งปี 2569' as period_label,
                (SELECT COUNT(id) FROM `order` WHERE YEAR(createdAt) = YEAR(CURDATE()) AND status NOT IN ('CANCELLED', 'VOID')) as total_bills,
                (SELECT COALESCE(SUM(grandTotal), 0) FROM `order` WHERE YEAR(createdAt) = YEAR(CURDATE()) AND status NOT IN ('CANCELLED', 'VOID')) as total_sales,
                (SELECT COALESCE(SUM(received), 0) FROM `order` WHERE YEAR(createdAt) = YEAR(CURDATE()) AND status NOT IN ('CANCELLED', 'VOID')) as total_cash_received,
                (SELECT COALESCE(SUM(totalAmount), 0) FROM purchase_order WHERE YEAR(createdAt) = YEAR(CURDATE()) AND isPaid = 1 AND status != 'CANCELLED') as total_supplier_paid,
                (SELECT COALESCE(SUM(amount), 0) FROM expense WHERE YEAR(createdAt) = YEAR(CURDATE())) as total_expenses
            """.strip()

    # 10.2 Sales today / month / last month / year
    if any(k in clean for k in ["ยอดขาย", "ขายได้", "ยอดบิล", "ขายของ"]):
        if any(k in clean for k in ["วันไหน", "แต่ละวัน", "รายวัน", "ในสัปดาห์", "แต่ละสัปดาห์"]):
            return """
            SELECT 
                DAYOFWEEK(createdAt) as day_num,
                CASE DAYOFWEEK(createdAt)
                    WHEN 1 THEN 'วันอาทิตย์'
                    WHEN 2 THEN 'วันจันทร์'
                    WHEN 3 THEN 'วันอังคาร'
                    WHEN 4 THEN 'วันพุธ'
                    WHEN 5 THEN 'วันพฤหัสบดี'
                    WHEN 6 THEN 'วันศุกร์'
                    WHEN 7 THEN 'วันเสาร์'
                END as day_name,
                COUNT(id) as total_bills,
                COALESCE(SUM(grandTotal), 0) as total_sales,
                ROUND(COALESCE(AVG(grandTotal), 0), 2) as avg_per_bill
            FROM `order`
            WHERE YEAR(createdAt) = YEAR(CURDATE()) AND status NOT IN ('CANCELLED', 'VOID')
            GROUP BY DAYOFWEEK(createdAt), day_name
            ORDER BY total_sales DESC;
            """.strip()
        elif any(k in clean for k in ["เดือนไหน", "แต่ละเดือน", "รายเดือน"]):
            return """
            SELECT 
                MONTH(createdAt) as month_num,
                CASE MONTH(createdAt)
                    WHEN 1 THEN 'มกราคม'
                    WHEN 2 THEN 'กุมภาพันธ์'
                    WHEN 3 THEN 'มีนาคม'
                    WHEN 4 THEN 'เมษายน'
                    WHEN 5 THEN 'พฤษภาคม'
                    WHEN 6 THEN 'มิถุนายน'
                    WHEN 7 THEN 'กรกฎาคม'
                    WHEN 8 THEN 'สิงหาคม'
                    WHEN 9 THEN 'กันยายน'
                    WHEN 10 THEN 'ตุลาคม'
                    WHEN 11 THEN 'พฤศจิกายน'
                    WHEN 12 THEN 'ธันวาคม'
                END as month_name,
                COUNT(id) as total_bills,
                COALESCE(SUM(grandTotal), 0) as total_sales
            FROM `order`
            WHERE YEAR(createdAt) = YEAR(CURDATE()) AND status NOT IN ('CANCELLED', 'VOID')
            GROUP BY MONTH(createdAt), month_name
            ORDER BY total_sales DESC;
            """.strip()
        elif any(k in clean for k in ["ปีนี้", "ทั้งปี", "2569", "2026", "ตลอดทั้งปี"]):
            return "SELECT COUNT(id) as total_bills, COALESCE(SUM(grandTotal), 0) as total_sales, 'ทั้งปี 2569 (2026)' as period_label FROM `order` WHERE YEAR(createdAt) = YEAR(CURDATE()) AND status != 'CANCELLED'"
        elif any(k in clean for k in ["เดือนที่แล้ว", "เดือนที่ผ่านมา", "เดือนก่อน", "สิงหา"]):
            return "SELECT COUNT(id) as total_bills, COALESCE(SUM(grandTotal), 0) as total_sales, 'เดือนที่แล้ว (สิงหาคม)' as period_label FROM `order` WHERE MONTH(createdAt) = MONTH(DATE_SUB(CURDATE(), INTERVAL 1 MONTH)) AND YEAR(createdAt) = YEAR(DATE_SUB(CURDATE(), INTERVAL 1 MONTH)) AND status != 'CANCELLED'"
        elif any(k in clean for k in ["เดือนนี้", "กันยา"]):
            return "SELECT COUNT(id) as total_bills, COALESCE(SUM(grandTotal), 0) as total_sales, 'เดือนนี้ (กันยายน)' as period_label FROM `order` WHERE MONTH(createdAt) = MONTH(CURDATE()) AND YEAR(createdAt) = YEAR(CURDATE()) AND status != 'CANCELLED'"
        elif any(k in clean for k in ["วันนี้"]):
            return "SELECT COUNT(id) as total_bills, COALESCE(SUM(grandTotal), 0) as total_sales, 'วันนี้' as period_label FROM `order` WHERE DATE(createdAt) = CURDATE() AND status != 'CANCELLED'"

    # 10.3 Best Day of Week (วันไหนขายดีที่สุดในแต่ละสัปดาห์ / วันไหนคนเยอะสุด / วันขายดี)
    if any(k in clean for k in ["วันไหนขายดี", "วันขายดี", "ขายดีวันไหน", "วันไหนยอดเยอะ", "วันไหนขายของดี", "ยอดขายรายวัน", "ขายดีที่สุดในแต่ละสัปดาห์", "ในแต่ละสัปดาห์", "แต่ละสัปดาห์", "วันไหนคนเยอะ"]):
        return """
        SELECT 
            DAYOFWEEK(createdAt) as day_num,
            CASE DAYOFWEEK(createdAt)
                WHEN 1 THEN 'วันอาทิตย์'
                WHEN 2 THEN 'วันจันทร์'
                WHEN 3 THEN 'วันอังคาร'
                WHEN 4 THEN 'วันพุธ'
                WHEN 5 THEN 'วันพฤหัสบดี'
                WHEN 6 THEN 'วันศุกร์'
                WHEN 7 THEN 'วันเสาร์'
            END as day_name,
            COUNT(id) as total_bills,
            COALESCE(SUM(grandTotal), 0) as total_sales,
            ROUND(COALESCE(AVG(grandTotal), 0), 2) as avg_per_bill
        FROM `order`
        WHERE YEAR(createdAt) = YEAR(CURDATE()) AND status NOT IN ('CANCELLED', 'VOID')
        GROUP BY DAYOFWEEK(createdAt), day_name
        ORDER BY total_sales DESC;
        """.strip()

    # 10.4 Best Month of Year (เดือนไหนขายดีที่สุด / สรุปยอดขายรายเดือน)
    if any(k in clean for k in ["เดือนไหนขายดี", "เดือนขายดี", "ขายดีเดือนไหน", "เดือนไหนยอดเยอะ", "ยอดขายรายเดือน", "สรุปแต่ละเดือน", "เดือนไหนปังสุด"]):
        return """
        SELECT 
            MONTH(createdAt) as month_num,
            CASE MONTH(createdAt)
                WHEN 1 THEN 'มกราคม'
                WHEN 2 THEN 'กุมภาพันธ์'
                WHEN 3 THEN 'มีนาคม'
                WHEN 4 THEN 'เมษายน'
                WHEN 5 THEN 'พฤษภาคม'
                WHEN 6 THEN 'มิถุนายน'
                WHEN 7 THEN 'กรกฎาคม'
                WHEN 8 THEN 'สิงหาคม'
                WHEN 9 THEN 'กันยายน'
                WHEN 10 THEN 'ตุลาคม'
                WHEN 11 THEN 'พฤศจิกายน'
                WHEN 12 THEN 'ธันวาคม'
            END as month_name,
            COUNT(id) as total_bills,
            COALESCE(SUM(grandTotal), 0) as total_sales
        FROM `order`
        WHERE YEAR(createdAt) = YEAR(CURDATE()) AND status NOT IN ('CANCELLED', 'VOID')
        GROUP BY MONTH(createdAt), month_name
        ORDER BY total_sales DESC;
        """.strip()

    # 10.5 Peak Hours (ช่วงเวลาไหนขายดีที่สุด / ชั่วโมงไหนคนเยอะ / กี่โมงขายดี)
    if any(k in clean for k in ["ช่วงเวลาไหนขายดี", "ชั่วโมงไหน", "เวลาไหนขายดี", "กี่โมงขายดี", "เวลาไหนคนเยอะ", "ช่วงไหนขายดี", "ชั่วโมงทอง"]):
        return """
        SELECT 
            HOUR(createdAt) as hour_num,
            COUNT(id) as total_bills,
            COALESCE(SUM(grandTotal), 0) as total_sales
        FROM `order`
        WHERE YEAR(createdAt) = YEAR(CURDATE()) AND status NOT IN ('CANCELLED', 'VOID')
        GROUP BY HOUR(createdAt)
        ORDER BY total_sales DESC
        LIMIT 6;
        """.strip()

    # 12.0 Combined Debt / Overview of Store's Receivables & Payables (ยอดหนี้รวมทั้งหมดของร้าน / สรุปหนี้สิน)
    if any(k in clean for k in ["หนี้ทั้งหมดของร้าน", "ยอดหนี้ทั้งหมดของร้าน", "ยอดหนี้รวมของร้าน", "หนี้ของร้านทั้งหมด", "สรุปหนี้สิน", "หนี้สินของร้าน", "ยอดหนี้ร้าน", "หนี้รวมทั้งหมดของร้าน"]):
        return """
        SELECT 
            (SELECT COUNT(o.id) FROM `order` o WHERE (o.grandTotal - o.received) > 0.5 AND o.status != 'VOID' AND o.customerId > 0) as total_ar_bills,
            (SELECT COUNT(DISTINCT o.customerId) FROM `order` o WHERE (o.grandTotal - o.received) > 0.5 AND o.status != 'VOID' AND o.customerId > 0) as total_ar_debtors,
            (SELECT COALESCE(SUM(o.grandTotal - o.received), 0) FROM `order` o WHERE (o.grandTotal - o.received) > 0.5 AND o.status != 'VOID' AND o.customerId > 0) as total_ar_debt,
            (SELECT COUNT(po.id) FROM purchase_order po WHERE po.isPaid = 0 AND po.status != 'CANCELLED') as total_ap_pos,
            (SELECT COUNT(DISTINCT po.supplierId) FROM purchase_order po WHERE po.isPaid = 0 AND po.status != 'CANCELLED') as total_ap_suppliers,
            (SELECT COALESCE(SUM(po.totalAmount), 0) FROM purchase_order po WHERE po.isPaid = 0 AND po.status != 'CANCELLED') as total_ap_debt
        """.strip()

    # 12.1 Suppliers / Accounts Payable (เจ้าหนี้ / ร้านติดเงินซัพพลายเออร์ / ค่าของค้างจ่าย / ค้างจ่าย PO)
    if any(k in clean for k in ["เจ้าหนี้", "ซัพพลายเออร์", "ซัพพลายเออ", "ค่าของค้างจ่าย", "ค้างจ่ายซัพ", "เราติดเงินใคร", "ร้านติดหนี้ใคร", "ค้างจ่าย po", "รับเข้าค้างจ่าย"]):
        if any(k in clean for k in ["ใครบ้าง", "รายชื่อ", "ดูเจ้าหนี้", "มีใคร", "เจ้าไหน"]):
            return """
            SELECT 
                COALESCE(s.name, 'ไม่ระบุซัพพลายเออร์') as supplierName,
                COUNT(po.id) as pending_bills_count,
                COALESCE(SUM(po.totalAmount), 0) as total_pending
            FROM purchase_order po
            LEFT JOIN supplier s ON po.supplierId = s.id
            WHERE po.isPaid = 0 AND po.status != 'CANCELLED'
            GROUP BY s.id, s.name
            ORDER BY total_pending DESC
            LIMIT 10;
            """.strip()
        else:
            return """
            SELECT 
                COUNT(po.id) as total_pending_pos,
                COUNT(DISTINCT po.supplierId) as total_suppliers,
                COALESCE(SUM(po.totalAmount), 0) as total_payable
            FROM purchase_order po
            WHERE po.isPaid = 0 AND po.status != 'CANCELLED';
            """.strip()

    # 12.2 Debtors / Accounts Receivable (ลูกหนี้ / เงินที่ลูกค้าติดร้าน / บิลค้างชำระ)
    if any(k in clean for k in ["ลูกหนี้", "ลูกค้าติดเงิน", "บิลค้าง", "ยอดหนี้", "หนี้คงค้าง", "หนี้รวม", "ลูกหนี้ทั้งหมด"]):
        if any(k in clean for k in ["ใครบ้าง", "รายชื่อ", "ดูหนี้", "มีใคร", "คนไหน"]):
            return """
            SELECT 
                c.id, c.firstName, c.lastName, c.phone,
                COUNT(o.id) as pending_bills_count,
                COALESCE(SUM(o.grandTotal - o.received), 0) as currentDebt
            FROM `order` o
            JOIN customer c ON o.customerId = c.id
            WHERE (o.grandTotal - o.received) > 0.5 
              AND o.status != 'VOID' 
              AND o.customerId > 0
            GROUP BY c.id, c.firstName, c.lastName, c.phone
            ORDER BY currentDebt DESC
            LIMIT 15;
            """.strip()
        else:
            return """
            SELECT 
                COUNT(o.id) as total_bills,
                COUNT(DISTINCT o.customerId) as total_debtors,
                COALESCE(SUM(o.grandTotal - o.received), 0) as total_debt
            FROM `order` o
            WHERE (o.grandTotal - o.received) > 0.5 
              AND o.status != 'VOID' 
              AND o.customerId > 0;
            """.strip()

    # 12.1 Profit / Most Profitable Products (สินค้าที่ได้กำไรมากที่สุด / สินค้ากำไรดี - ดึงต้นทุนจริงจาก product.costPrice)
    if any(k in clean for k in ["กำไรมากสุด", "กำไรเยอะสุด", "กำไรสูงสุด", "ได้กำไรมากสุด", "กำไรดีสุด", "อันดับสินค้าทำกำไร", "สินค้าทำกำไรสูงสุด", "สินค้าทำกำไรดี"]):
        return """
        SELECT 
            p.id as productId,
            p.name as productName,
            COALESCE(SUM(oi.quantity), 0) as total_sold_qty,
            COALESCE(SUM(oi.total), 0) as total_sales,
            COALESCE(SUM(oi.quantity * p.costPrice), 0) as total_cost,
            COALESCE(SUM(oi.total - (oi.quantity * COALESCE(p.costPrice, 0))), 0) as total_profit
        FROM orderitem oi
        JOIN product p ON oi.productId = p.id
        JOIN `order` o ON oi.orderId = o.id
        WHERE o.status != 'CANCELLED' AND p.costPrice > 0
        GROUP BY p.id, p.name
        ORDER BY total_profit DESC
        LIMIT 10;
        """.strip()

    # 13. Best selling products by period (สินค้าขายดี / อะไรขายดีช่วง...)
    if any(k in clean for k in ["สินค้าขายดี", "ขายดีสุด", "ขายดี 10", "อันดับขายดี", "อะไรขายดี", "ขายดีอันดับ", "ของขายดี"]):
        if any(k in clean for k in ["เดือนที่แล้ว", "เดือนก่อน", "สิงหา"]):
            return """
            SELECT oi.productName, SUM(oi.quantity) as total_qty, SUM(oi.total) as total_amount, 'เดือนที่แล้ว (สิงหาคม)' as period_label
            FROM orderitem oi
            JOIN `order` o ON oi.orderId = o.id
            WHERE MONTH(o.createdAt) = MONTH(DATE_SUB(CURDATE(), INTERVAL 1 MONTH))
              AND YEAR(o.createdAt) = YEAR(DATE_SUB(CURDATE(), INTERVAL 1 MONTH))
              AND o.status NOT IN ('CANCELLED', 'VOID')
            GROUP BY oi.productId, oi.productName
            ORDER BY total_amount DESC
            LIMIT 10;
            """.strip()
        elif any(k in clean for k in ["เดือนนี้", "กันยา"]):
            return """
            SELECT oi.productName, SUM(oi.quantity) as total_qty, SUM(oi.total) as total_amount, 'เดือนนี้ (กันยายน)' as period_label
            FROM orderitem oi
            JOIN `order` o ON oi.orderId = o.id
            WHERE MONTH(o.createdAt) = MONTH(CURDATE())
              AND YEAR(o.createdAt) = YEAR(CURDATE())
              AND o.status NOT IN ('CANCELLED', 'VOID')
            GROUP BY oi.productId, oi.productName
            ORDER BY total_amount DESC
            LIMIT 10;
            """.strip()
        elif any(k in clean for k in ["วันนี้"]):
            return """
            SELECT oi.productName, SUM(oi.quantity) as total_qty, SUM(oi.total) as total_amount, 'วันนี้' as period_label
            FROM orderitem oi
            JOIN `order` o ON oi.orderId = o.id
            WHERE DATE(o.createdAt) = CURDATE()
              AND o.status NOT IN ('CANCELLED', 'VOID')
            GROUP BY oi.productId, oi.productName
            ORDER BY total_amount DESC
            LIMIT 10;
            """.strip()
        else:
            # Default: Whole Year (ปีนี้)
            return """
            SELECT oi.productName, SUM(oi.quantity) as total_qty, SUM(oi.total) as total_amount, 'ทั้งปี 2569' as period_label
            FROM orderitem oi
            JOIN `order` o ON oi.orderId = o.id
            WHERE YEAR(o.createdAt) = YEAR(CURDATE())
              AND o.status NOT IN ('CANCELLED', 'VOID')
            GROUP BY oi.productId, oi.productName
            ORDER BY total_amount DESC
            LIMIT 10;
            """.strip()

    return None
