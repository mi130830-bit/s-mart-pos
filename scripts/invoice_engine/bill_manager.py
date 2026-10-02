"""
bill_manager.py: Smart Bill Search, Inspection & Payment Status Management
Modular invoice retrieval, photo/PDF attachment viewer, and payment status controller for Jenny AI Assistant.
"""

import os
import re
import json
import time
import datetime
from decimal import Decimal
import pymysql.cursors

# Constants & Paths
INVOICE_DRAFTS_FILE = "/opt/smartpos_ai/invoice_drafts.json" if os.path.exists("/opt/smartpos_ai") else "c:/pos_desktop/scripts/invoice_drafts.json"
KNOWLEDGE_INVOICE_DIR = "/opt/smartpos_ai/knowledge/invoices" if os.path.exists("/opt/smartpos_ai") else "c:/pos_desktop/knowledge/invoices"

THAI_MONTHS = {
    'ม.ค.': 1, 'มกราคม': 1, 'มกรา': 1,
    'ก.พ.': 2, 'กุมภาพันธ์': 2, 'กุมภา': 2,
    'มี.ค.': 3, 'มีนาคม': 3, 'มีนา': 3,
    'เม.ย.': 4, 'เมษายน': 4, 'เมษา': 4,
    'พ.ค.': 5, 'พฤษภาคม': 5, 'พฤษภา': 5,
    'มิ.ย.': 6, 'มิถุนายน': 6, 'มิถุนา': 6,
    'ก.ค.': 7, 'กรกฎาคม': 7, 'กรกฎา': 7,
    'ส.ค.': 8, 'สิงหาคม': 8, 'สิงหา': 8,
    'ก.ย.': 9, 'กันยายน': 9, 'กันยา': 9,
    'ต.ค.': 10, 'ตุลาคม': 10, 'ตุลา': 10,
    'พ.ย.': 11, 'พฤศจิกายน': 11, 'พฤศจิกา': 11,
    'ธ.ค.': 12, 'ธันวาคม': 12, 'ธันวา': 12,
}

# Mapping Canonical DB Name -> Search Aliases (Matches actual DB supplier.name)
SUPPLIER_ALIASES = {
    "Wurth": ["เวือร์ท", "wurth", "wuerth", "เวอร์ท", "เวิร์ท", "บจก. เวือร์ท"],
    "เบเยอร์": ["เบเยอร์", "beger", "เบเยอ", "บริษัท เบเยอร์"],
    "Incosource": ["incosource", "อินโคซอร์ส", "inco", "อินโค", "อินโคซอร์ซ"],
    "ชนะยนต์": ["ชนะยนต์", "ร้านชนะยนต์"],
    "ส.วัสดุ": ["ส.วัสดุ", "สุรสิทธิ์", "กุลภัทร์", "สุรสิทธิ์ค้าวัสดุ"],
    "ฉลวย": ["ฉลวย", "กล้วยคอนกรีต", "ร้านฉลวย", "ฉลวยคอนกรีต"],
    "คิงบางกอก": ["คิงบางกอก", "kingbangkok", "eurox"],
    "อดทน": ["อดทน", "odthon"],
    "ธงชัย": ["ธงชัย", "ธงไชย", "thongchai"],
    "เรืองพร": ["เรืองพร", "ruangporn"],
    "ไทยเจริญฯ": ["ไทยเจริญ", "ไทยเจริญฯ"],
    "สหปลื้ม": ["สหปลื้ม"],
    "TN": ["tn", "ทีเอ็น"]
}


def get_db_connection():
    """Connect to Master MySQL database"""
    try:
        from telegram_ai_bot import get_db_connection as bot_db
        return bot_db()
    except Exception:
        pass
    
    return pymysql.connect(
        host="192.168.1.201",
        user="admin",
        password="1234",
        database="sorborikan",
        charset="utf8mb4",
        port=3306,
        cursorclass=pymysql.cursors.DictCursor
    )


def get_invoice_drafts_data():
    """Load cached invoice drafts from JSON file"""
    if os.path.exists(INVOICE_DRAFTS_FILE):
        try:
            with open(INVOICE_DRAFTS_FILE, 'r', encoding='utf-8') as f:
                return json.load(f)
        except Exception:
            return {}
    return {}


def parse_date_range(text):
    """
    Extract start_date and end_date (YYYY-MM-DD) from Thai text.
    Handles relative phrases ('เดือนนี้', 'เดือนที่แล้ว', 'วันนี้') and specific dates.
    """
    today = datetime.date.today()
    clean = text.lower()

    # 1. Today / Yesterday
    if "วันนี้" in clean:
        return today.strftime('%Y-%m-%d'), today.strftime('%Y-%m-%d'), "วันนี้"
    if "เมื่อวาน" in clean or "เมื่อวานนี้" in clean:
        yest = today - datetime.timedelta(days=1)
        return yest.strftime('%Y-%m-%d'), yest.strftime('%Y-%m-%d'), "เมื่อวาน"

    # 2. This Month
    if "เดือนนี้" in clean:
        start = today.replace(day=1)
        return start.strftime('%Y-%m-%d'), today.strftime('%Y-%m-%d'), "เดือนนี้"

    # 3. Last Month
    if "เดือนที่แล้ว" in clean or "เดือนก่อน" in clean:
        first_of_this_month = today.replace(day=1)
        last_of_prev_month = first_of_this_month - datetime.timedelta(days=1)
        start_of_prev_month = last_of_prev_month.replace(day=1)
        return start_of_prev_month.strftime('%Y-%m-%d'), last_of_prev_month.strftime('%Y-%m-%d'), "เดือนที่แล้ว"

    # 4. Past 7 days / Past 30 days
    m_days = re.search(r'(\d+)\s*วัน(?:ที่ผ่านมา|ล่าสุด)', clean)
    if m_days:
        days = int(m_days.group(1))
        start = today - datetime.timedelta(days=days)
        return start.strftime('%Y-%m-%d'), today.strftime('%Y-%m-%d'), f"{days} วันล่าสุด"

    # 5. Specific Month (e.g. "เดือนกันยายน", "เดือน ก.ย.", "สิงหาคม")
    for m_name, m_num in THAI_MONTHS.items():
        if m_name in clean:
            # Check year if provided (e.g. 2569 or 2026)
            year = today.year
            y_match = re.search(r'(?:25|20)\d{2}', clean)
            if y_match:
                y_val = int(y_match.group(0))
                year = y_val - 543 if y_val > 2400 else y_val
            
            # Determine last day of month
            if m_num == 12:
                next_month = datetime.date(year + 1, 1, 1)
            else:
                next_month = datetime.date(year, m_num + 1, 1)
            last_day = (next_month - datetime.timedelta(days=1)).day
            
            # Check day range within that month (e.g. "1 ถึง 15 ก.ย.", "20-30 ก.ย.")
            range_m = re.search(r'(\d{1,2})\s*(?:ถึง|-)\s*(\d{1,2})', clean)
            if range_m:
                d1 = int(range_m.group(1))
                d2 = int(range_m.group(2))
                start_d = datetime.date(year, m_num, min(d1, d2))
                end_d = datetime.date(year, m_num, min(max(d1, d2), last_day))
                return start_d.strftime('%Y-%m-%d'), end_d.strftime('%Y-%m-%d'), f"{d1}-{d2} {m_name}"
            
            start_d = datetime.date(year, m_num, 1)
            end_d = datetime.date(year, m_num, last_day)
            return start_d.strftime('%Y-%m-%d'), end_d.strftime('%Y-%m-%d'), f"เดือน{m_name}"

    # 6. Explicit standard date ranges: YYYY-MM-DD or DD/MM/YYYY
    date_matches = re.findall(r'(\d{1,4})[-/](\d{1,2})[-/](\d{1,4})', clean)
    if len(date_matches) >= 2:
        def parse_d(parts):
            p1, p2, p3 = int(parts[0]), int(parts[1]), int(parts[2])
            if p1 > 1000: # YYYY-MM-DD
                y = p1 - 543 if p1 > 2400 else p1
                return datetime.date(y, p2, p3)
            else: # DD-MM-YYYY
                y = p3 - 543 if p3 > 2400 else p3
                return datetime.date(y, p2, p1)
        try:
            d1 = parse_d(date_matches[0])
            d2 = parse_d(date_matches[1])
            start_d = min(d1, d2)
            end_d = max(d1, d2)
            return start_d.strftime('%Y-%m-%d'), end_d.strftime('%Y-%m-%d'), f"{start_d.strftime('%d/%m/%Y')} - {end_d.strftime('%d/%m/%Y')}"
        except Exception:
            pass

    return None, None, None


def extract_supplier_from_text(text):
    """Detect matching supplier name from text"""
    clean = text.lower()
    for canonical, aliases in SUPPLIER_ALIASES.items():
        for al in aliases:
            if al in clean:
                return canonical
    return None


def extract_doc_no_from_text(text):
    """Extract document/invoice number if mentioned directly"""
    patterns = [
        r'(?:บิล|ใบส่งของ|เลขที่|invoice|inv|po\s*#?)\s*[:\s]?\s*([A-Za-z0-9_\-\.\/]{4,30})',
        r'\b(418\d{7})\b', # Wurth
        r'\b(026\d{8})\b', # Beger
        r'\b(INV\/\d{4}\/\d{2}\/\d{4})\b', # Incosource
        r'\b(IMG-[a-f0-9]{20})\b',
    ]
    for p in patterns:
        m = re.search(p, text, re.IGNORECASE)
        if m:
            cand = m.group(1).strip()
            # Ignore common Thai words that might be captured
            if cand not in ["เดือนนี้", "เดือนที่แล้ว", "เมื่อวาน", "วันนี้", "ทั้งหมด"]:
                return cand
    return None


def get_supplier_search_clauses(supplier_kw):
    """Generate SQL WHERE clauses matching all aliases for supplier"""
    if not supplier_kw:
        return "", []
    
    aliases = [supplier_kw]
    # Check if keyword maps to known aliases
    for canonical, al_list in SUPPLIER_ALIASES.items():
        if canonical.lower() == supplier_kw.lower() or any(a.lower() in supplier_kw.lower() for a in al_list):
            aliases = list(set([canonical] + al_list))
            break
            
    clauses = []
    params = []
    for al in aliases:
        clauses.append("s.name LIKE %s")
        params.append(f"%{al}%")
        
    return f"({' OR '.join(clauses)})", params


def search_bills(text=None, supplier_kw=None, start_date=None, end_date=None, is_paid=None, doc_no=None, limit=20):
    """
    Search purchase orders in MySQL matching supplier, date range, payment status, or doc number.
    Returns structured summary and results list.
    """
    range_label = None
    if text:
        parsed_start, parsed_end, r_label = parse_date_range(text)
        range_label = r_label
        if not start_date and parsed_start:
            start_date = parsed_start
        if not end_date and parsed_end:
            end_date = parsed_end
        if not supplier_kw:
            supplier_kw = extract_supplier_from_text(text)
        if not doc_no:
            doc_no = extract_doc_no_from_text(text)
        
        clean = text.lower()
        if is_paid is None:
            if any(k in clean for k in ["ค้างจ่าย", "ยังไม่จ่าย", "ค้างชำระ", "ยังไม่ได้จ่าย", "หนี้"]):
                is_paid = 0
            elif any(k in clean for k in ["จ่ายแล้ว", "ที่จ่ายแล้ว", "ชำระแล้ว", "โอนแล้ว"]):
                is_paid = 1

    conn = get_db_connection()
    try:
        with conn.cursor() as cur:
            conditions = ["po.status != 'CANCELLED'"]
            params = []

            if doc_no:
                conditions.append("(po.documentNo LIKE %s OR po.id = %s)")
                params.extend([f"%{doc_no}%", int(doc_no) if doc_no.isdigit() else -1])

            if supplier_kw:
                clause, sup_params = get_supplier_search_clauses(supplier_kw)
                if clause:
                    conditions.append(clause)
                    params.extend(sup_params)

            if start_date:
                conditions.append("DATE(po.createdAt) >= %s")
                params.append(start_date)

            if end_date:
                conditions.append("DATE(po.createdAt) <= %s")
                params.append(end_date)

            if is_paid is not None:
                conditions.append("po.isPaid = %s")
                params.append(1 if is_paid else 0)

            where_clause = " AND ".join(conditions)
            sql = f"""
                SELECT 
                    po.id,
                    po.documentNo,
                    po.supplierId,
                    COALESCE(s.name, 'ไม่ระบุผู้ขาย') AS supplierName,
                    s.phone AS supplierPhone,
                    po.totalAmount,
                    po.status,
                    po.isPaid,
                    po.dueDate,
                    po.creditDays,
                    po.createdAt,
                    po.note
                FROM purchase_order po
                LEFT JOIN supplier s ON po.supplierId = s.id
                WHERE {where_clause}
                ORDER BY po.createdAt DESC, po.id DESC
                LIMIT {limit};
            """
            cur.execute(sql, tuple(params))
            rows = cur.fetchall()

            # Calculate aggregates
            total_count = len(rows)
            grand_total = sum(float(r['totalAmount'] or 0) for r in rows)
            paid_bills = [r for r in rows if r['isPaid'] == 1]
            unpaid_bills = [r for r in rows if r['isPaid'] == 0]
            paid_total = sum(float(r['totalAmount'] or 0) for r in paid_bills)
            unpaid_total = sum(float(r['totalAmount'] or 0) for r in unpaid_bills)

            return {
                "success": True,
                "count": total_count,
                "grand_total": grand_total,
                "paid_count": len(paid_bills),
                "paid_total": paid_total,
                "unpaid_count": len(unpaid_bills),
                "unpaid_total": unpaid_total,
                "bills": rows,
                "filter_supplier": supplier_kw,
                "filter_start": start_date,
                "filter_end": end_date,
                "range_label": range_label,
                "filter_paid": is_paid,
                "filter_doc": doc_no
            }
    finally:
        conn.close()


def format_bills_summary_card(search_res):
    """Format search results into rich HTML card for Telegram"""
    if not search_res.get("success") or search_res["count"] == 0:
        filter_parts = []
        if search_res.get("filter_supplier"):
            filter_parts.append(f"ซัพพลายเออร์: <b>{search_res['filter_supplier']}</b>")
        if search_res.get("range_label"):
            filter_parts.append(f"ช่วง: <b>{search_res['range_label']}</b>")
        elif search_res.get("filter_start") and search_res.get("filter_end"):
            filter_parts.append(f"ช่วงวันที่: <b>{search_res['filter_start']} ถึง {search_res['filter_end']}</b>")
        if search_res.get("filter_paid") is not None:
            filter_parts.append("สถานะ: " + ("<b>จ่ายแล้ว</b>" if search_res['filter_paid'] == 1 else "<b>ยังไม่จ่าย</b>"))
        
        filter_desc = f" ({', '.join(filter_parts)})" if filter_parts else ""
        return (
            f"👩‍💼 <b>น้องเจนนี่ตรวจสอบข้อมูลบิลแล้วค่ะพี่ติ!</b> 🔍✨\n\n"
            f"ไม่พบบิลเอกสารที่ตรงตามเงื่อนไข{filter_desc} ค่ะ 😊\n"
            f"<i>(หากเพิ่งรับเข้าสินค้า หรือต้องการค้นหาด้วยเลขที่บิลโดยตรง พี่ติสามารถพิมพ์บอกน้องได้เลยนะคะ)</i>"
        )

    bills = search_res["bills"]
    count = search_res["count"]
    grand_total = search_res["grand_total"]
    paid_count = search_res["paid_count"]
    paid_total = search_res["paid_total"]
    unpaid_count = search_res["unpaid_count"]
    unpaid_total = search_res["unpaid_total"]

    # Header section
    meta_info = []
    if search_res.get("filter_supplier"):
        meta_info.append(f"🏢 <b>ซัพพลายเออร์:</b> {search_res['filter_supplier']}")
    if search_res.get("range_label"):
        meta_info.append(f"📅 <b>ช่วงเวลา:</b> {search_res['range_label']}")
    elif search_res.get("filter_start") and search_res.get("filter_end"):
        meta_info.append(f"📅 <b>ช่วงวันที่:</b> {search_res['filter_start']} ถึง {search_res['filter_end']}")
    meta_str = "\n".join(meta_info) + "\n" if meta_info else ""

    lines = [
        "🧾 <b>รายงานสรุปบิลเอกสาร (น้องเจนนี่)</b> 📋✨",
        "━━━━━━━━━━━━━━━━━━━━━━━━━",
        f"{meta_str}"
        f"📊 <b>พบทั้งหมด:</b> <b>{count} บิล</b>\n"
        f"💰 <b>ยอดรวมสุทธิ:</b> <b>฿{grand_total:,.2f}</b>\n"
        f"  • ✅ <b>ชำระแล้ว:</b> ฿{paid_total:,.2f} ({paid_count} บิล)\n"
        f"  • ⏳ <b>ค้างชำระ:</b> <b>฿{unpaid_total:,.2f}</b> ({unpaid_count} บิล)",
        "━━━━━━━━━━━━━━━━━━━━━━━━━",
        "<b>รายการบิลเอกสาร:</b>"
    ]

    for idx, b in enumerate(bills[:8], 1):
        doc = b.get('documentNo') or f"PO-{b['id']}"
        sup = b.get('supplierName', 'ไม่ระบุ')
        amt = float(b.get('totalAmount') or 0)
        c_date = b['createdAt'].strftime('%d/%m/%Y') if isinstance(b.get('createdAt'), (datetime.datetime, datetime.date)) else str(b.get('createdAt', ''))[:10]
        paid_icon = "✅ จ่ายแล้ว" if b['isPaid'] == 1 else "⏳ <b>ยังไม่จ่าย</b>"
        status_tag = f"[{b.get('status', 'ORDERED')}]"

        lines.append(
            f"{idx}. 📄 <code>{doc}</code> ({sup})\n"
            f"   └ 📅 {c_date} | 💵 <b>฿{amt:,.2f}</b> | {paid_icon} {status_tag}"
        )

    if count > 8:
        lines.append(f"\n<i>...และอีก {count - 8} บิล (รวม {count} บิล)</i>")

    lines.append("━━━━━━━━━━━━━━━━━━━━━━━━━")
    lines.append("💡 <i>พี่ติสามารถแตะปุ่มด้านล่างเพื่อ <b>'ดูรายละเอียด/รูปบิล'</b> หรือ <b>'บันทึกจ่ายเงิน'</b> ได้ทันทีเลยนะคะ 👇💖</i>")

    return "\n".join(lines)


def get_bill_detail(po_id_or_doc):
    """
    Fetch comprehensive bill details including items, PDF url, and photo paths on disk.
    """
    conn = get_db_connection()
    try:
        with conn.cursor() as cur:
            # Query header
            cur.execute("""
                SELECT 
                    po.id,
                    po.documentNo,
                    po.supplierId,
                    COALESCE(s.name, 'ไม่ระบุผู้ขาย') AS supplierName,
                    s.phone AS supplierPhone,
                    po.totalAmount,
                    po.status,
                    po.isPaid,
                    po.dueDate,
                    po.creditDays,
                    po.createdAt,
                    po.note
                FROM purchase_order po
                LEFT JOIN supplier s ON po.supplierId = s.id
                WHERE po.id = %s OR po.documentNo = %s
                ORDER BY po.id DESC
                LIMIT 1;
            """, (int(po_id_or_doc) if str(po_id_or_doc).isdigit() else -1, str(po_id_or_doc)))
            header = cur.fetchone()

            if not header:
                return {"success": False, "error": f"ไม่พบบิล '{po_id_or_doc}' ในระบบ POS ค่ะ"}

            po_id = header['id']
            doc_no = header['documentNo'] or f"PO-{po_id}"
            supplier_name = header['supplierName']

            # Query items
            cur.execute("""
                SELECT 
                    id,
                    productId,
                    productName,
                    quantity,
                    costPrice,
                    total,
                    receivedQuantity,
                    retailPrice
                FROM purchase_order_item
                WHERE poId = %s
                ORDER BY id ASC;
            """, (po_id,))
            items = cur.fetchall()

            # Locate PDF URL
            pdf_url = ""
            note = header.get('note') or ""
            m_pdf = re.search(r'PDF:\s*(https?://[^\s|]+)', note)
            if m_pdf:
                pdf_url = m_pdf.group(1)

            # Check cached invoice draft if available
            drafts = get_invoice_drafts_data()
            matched_draft = None
            for d_id, d_val in drafts.items():
                if d_val.get('poId') == po_id or d_val.get('invoiceNo') == doc_no:
                    matched_draft = d_val
                    if not pdf_url and d_val.get('pdfUrl'):
                        pdf_url = d_val.get('pdfUrl')
                    break

            # Locate original bill photos on disk
            photo_paths = []
            if matched_draft and matched_draft.get('imagePaths'):
                for p in matched_draft['imagePaths']:
                    if p and os.path.exists(p) and p not in photo_paths:
                        photo_paths.append(p)

            # Check knowledge directory
            clean_sup = re.sub(r'[\s/\\:*?"<>|]', '_', supplier_name)
            sup_dirs = [os.path.join(KNOWLEDGE_INVOICE_DIR, clean_sup)]
            # Also check alias directories
            for canonical, al_list in SUPPLIER_ALIASES.items():
                if supplier_name.lower() in [canonical.lower()] + [a.lower() for a in al_list]:
                    sup_dirs.append(os.path.join(KNOWLEDGE_INVOICE_DIR, canonical))
                    for al in al_list:
                        sup_dirs.append(os.path.join(KNOWLEDGE_INVOICE_DIR, al))

            for s_dir in set(sup_dirs):
                if os.path.exists(s_dir):
                    for folder in os.listdir(s_dir):
                        if (doc_no and doc_no in folder) or (str(po_id) in folder):
                            folder_path = os.path.join(s_dir, folder)
                            if os.path.isdir(folder_path):
                                for fname in sorted(os.listdir(folder_path)):
                                    if fname.startswith("bill_page_") and fname.lower().endswith(('.jpg', '.jpeg', '.png')):
                                        img_full = os.path.join(folder_path, fname)
                                        if img_full not in photo_paths and os.path.exists(img_full):
                                            photo_paths.append(img_full)

            # Check /tmp for Wurth or other multi-page files
            if not photo_paths and "wurth" in supplier_name.lower():
                wurth_dir = "/tmp/wurth"
                if os.path.exists(wurth_dir):
                    for fname in sorted(os.listdir(wurth_dir)):
                        if fname.startswith("page") and fname.endswith(".jpg"):
                            img_full = os.path.join(wurth_dir, fname)
                            if img_full not in photo_paths:
                                photo_paths.append(img_full)

            return {
                "success": True,
                "header": header,
                "items": items,
                "pdf_url": pdf_url,
                "photo_paths": photo_paths,
                "draft": matched_draft
            }
    finally:
        conn.close()


def format_bill_detail_card(detail_data):
    """Build rich HTML description of single bill with items breakdown"""
    if not detail_data.get("success"):
        return detail_data.get("error", "ไม่พบข้อมูลบิลค่ะ")

    h = detail_data["header"]
    items = detail_data["items"]
    pdf_url = detail_data["pdf_url"]
    photos = detail_data["photo_paths"]

    doc_no = h.get('documentNo') or f"PO-{h['id']}"
    sup = h.get('supplierName', 'ไม่ระบุ')
    amt = float(h.get('totalAmount') or 0)
    c_date = h['createdAt'].strftime('%d/%m/%Y %H:%M') if isinstance(h.get('createdAt'), (datetime.datetime, datetime.date)) else str(h.get('createdAt', ''))
    paid_status = "✅ <b>ชำระเงินเรียบร้อยแล้ว</b>" if h['isPaid'] == 1 else "⏳ <b>ค้างชำระ (ยังไม่จ่าย)</b>"
    status_label = h.get('status', 'ORDERED')

    items_text = ""
    for idx, it in enumerate(items[:12], 1):
        p_name = it.get('productName', 'สินค้า')
        qty = float(it.get('quantity') or 0)
        cost = float(it.get('costPrice') or 0)
        tot = float(it.get('total') or 0)
        qty_str = f"{int(qty)}" if qty == int(qty) else f"{qty:.2f}"
        items_text += f"  {idx}. <b>{p_name}</b>\n     └ จำนวน {qty_str} @ ฿{cost:,.2f} = <b>฿{tot:,.2f}</b>\n"

    if len(items) > 12:
        items_text += f"  <i>...และอีก {len(items) - 12} รายการ (รวม {len(items)} รายการ)</i>\n"

    pdf_section = ""
    if pdf_url:
        pdf_section = f"📑 <b>เอกสารสรุปตรวจรับ (PDF):</b>\n🔗 <a href='{pdf_url}'>คลิกเปิดดูไฟล์ PDF ที่นี่</a>\n"

    photo_info = ""
    if photos:
        photo_info = f"📸 <b>รูปถ่ายต้นฉบับ:</b> มีรูปถ่ายบิลในระบบ ({len(photos)} รูป)\n"

    return (
        f"📄 <b>รายละเอียดบิลเอกสาร: {doc_no}</b> 🧾✨\n"
        f"━━━━━━━━━━━━━━━━━━━━━━━━━\n"
        f"• 🆔 <b>รหัสระบบ:</b> <b>PO #{h['id']}</b> (สถานะ: {status_label})\n"
        f"• 🏢 <b>ซัพพลายเออร์:</b> {sup}\n"
        f"• 📅 <b>วันที่บันทึก:</b> {c_date}\n"
        f"• 💰 <b>ยอดรวมสุทธิ:</b> <b>฿{amt:,.2f}</b>\n"
        f"• 💳 <b>สถานะการจ่าย:</b> {paid_status}\n"
        f"━━━━━━━━━━━━━━━━━━━━━━━━━\n"
        f"📦 <b>รายการสินค้า ({len(items)} รายการ):</b>\n"
        f"{items_text}"
        f"━━━━━━━━━━━━━━━━━━━━━━━━━\n"
        f"{photo_info}"
        f"{pdf_section}\n"
        f"<i>(🛡️ เชื่อมต่อระบบ POS หน้าร้านแบบ Real-time ข้อมูลตรงกัน 100%)</i>"
    )


def mark_bill_payment_status(po_id_or_doc, is_paid=True):
    """
    Update payment status in MySQL Master and local draft cache.
    is_paid=True -> Paid (1), is_paid=False -> Unpaid (0)
    """
    conn = get_db_connection()
    try:
        with conn.cursor() as cur:
            # Check current record
            cur.execute("""
                SELECT po.id, po.documentNo, s.name as supplierName, po.totalAmount, po.isPaid
                FROM purchase_order po
                LEFT JOIN supplier s ON po.supplierId = s.id
                WHERE po.id = %s OR po.documentNo = %s
                LIMIT 1;
            """, (int(po_id_or_doc) if str(po_id_or_doc).isdigit() else -1, str(po_id_or_doc)))
            row = cur.fetchone()

            if not row:
                return {"success": False, "error": f"ไม่พบข้อมูลบิล '{po_id_or_doc}' ในระบบ POS ค่ะ"}

            po_id = row['id']
            new_val = 1 if is_paid else 0
            cur.execute("UPDATE purchase_order SET isPaid = %s, updatedAt = NOW() WHERE id = %s", (new_val, po_id))
            conn.commit()

            # Update cache file if available
            try:
                drafts = get_invoice_drafts_data()
                for d_id, d_val in drafts.items():
                    if d_val.get('poId') == po_id or d_val.get('invoiceNo') == row['documentNo']:
                        d_val['isPaid'] = is_paid
                        with open(INVOICE_DRAFTS_FILE, 'w', encoding='utf-8') as f:
                            json.dump(drafts, f, ensure_ascii=False, indent=2)
                        break
            except Exception:
                pass

            return {
                "success": True,
                "po_id": po_id,
                "document_no": row['documentNo'] or f"PO-{po_id}",
                "supplier_name": row.get('supplierName', 'ไม่ระบุ'),
                "total_amount": float(row.get('totalAmount') or 0),
                "is_paid": is_paid
            }
    finally:
        conn.close()


def handle_natural_payment_command(text):
    """
    Processes natural payment commands, e.g.:
    - "บิลเดือนที่แล้วของเบเยอร์จ่ายแล้วนะ"
    - "จ่ายบิล 02609015329 แล้ว"
    - "บิลเวือร์ทจ่ายเงินแล้ว"
    """
    sup_kw = extract_supplier_from_text(text)
    doc_no = extract_doc_no_from_text(text)
    start_d, end_d, range_label = parse_date_range(text)

    # 1. If explicit document number is given
    if doc_no:
        res = mark_bill_payment_status(doc_no, is_paid=True)
        if res.get("success"):
            return {
                "type": "MARKED_PAID_SINGLE",
                "result": res,
                "message": (
                    f"✅ <b>น้องเจนนี่บันทึกสถานะชำระเงินเรียบร้อยแล้วค่ะพี่ติ!</b> 🧾🎉\n\n"
                    f"• 🏢 <b>ซัพพลายเออร์:</b> {res['supplier_name']}\n"
                    f"• 📄 <b>เลขที่บิล:</b> <code>{res['document_no']}</code> (PO #{res['po_id']})\n"
                    f"• 💰 <b>ยอดชำระ:</b> <b>฿{res['total_amount']:,.2f}</b>\n"
                    f"• 📅 <b>วันที่บันทึก:</b> {datetime.date.today().strftime('%d/%m/%Y')}\n\n"
                    f"<i>(💡 อัปเดตเข้าระบบ POS Desktop หน้าร้านเรียบร้อย ยอดหนี้ค้างของบิลนี้ถูกตัดออกแล้วค่ะ 💖)</i>"
                )
            }

    # 2. Search for unpaid bills for this supplier / date range
    search_res = search_bills(
        supplier_kw=sup_kw,
        start_date=start_d,
        end_date=end_d,
        is_paid=0
    )

    if not search_res.get("success") or search_res["count"] == 0:
        # Check if already paid
        check_paid = search_bills(supplier_kw=sup_kw, start_date=start_d, end_date=end_d, is_paid=1)
        if check_paid.get("success") and check_paid["count"] > 0:
            return {
                "type": "ALREADY_PAID",
                "message": (
                    f"👩‍💼 <b>น้องเจนนี่ตรวจสอบแล้วค่ะพี่ติ:</b> ✨\n\n"
                    f"บิลของ <b>{sup_kw or 'ซัพพลายเออร์'}</b> ในช่วง{range_label or 'ที่ระบุ'} "
                    f"<b>ได้มีการบันทึกชำระเงินครบแล้วทั้งหมด {check_paid['count']} บิล (ยอด ฿{check_paid['grand_total']:,.2f})</b> ค่ะ! 🎉\n"
                    f"ไม่มีบิลค้างชำระตกค้างในระบบ POS เลยค่ะ 😊💖"
                )
            }
        return {
            "type": "NOT_FOUND",
            "message": (
                f"👩‍💼 <b>น้องเจนนี่ตรวจเช็คในฐานข้อมูลแล้วค่ะ:</b>\n"
                f"ไม่พบบิลค้างจ่ายของ <b>{sup_kw or 'ซัพพลายเออร์'}</b> ในช่วง{range_label or 'ที่ระบุ'} ค่ะ 😊\n"
                f"<i>(พี่ติสามารถระบุเลขที่บิล หรือพิมพ์ 'ค้นหาบิล' เพื่อดูรายการทั้งหมดได้นะคะ)</i>"
            )
        }

    unpaid_bills = search_res["bills"]

    # Exactly 1 unpaid bill found -> Safe auto-mark as paid
    if len(unpaid_bills) == 1:
        single_po = unpaid_bills[0]
        res = mark_bill_payment_status(single_po['id'], is_paid=True)
        return {
            "type": "MARKED_PAID_SINGLE",
            "result": res,
            "message": (
                f"✅ <b>น้องเจนนี่บันทึกสถานะชำระเงินเรียบร้อยแล้วค่ะพี่ติ!</b> 🧾🎉\n\n"
                f"• 🏢 <b>ซัพพลายเออร์:</b> {res['supplier_name']}\n"
                f"• 📄 <b>เลขที่บิล:</b> <code>{res['document_no']}</code> (PO #{res['po_id']})\n"
                f"• 📅 <b>ช่วงเวลาที่สั่ง:</b> {range_label or 'ล่าสุด'}\n"
                f"• 💰 <b>ยอดชำระ:</b> <b>฿{res['total_amount']:,.2f}</b>\n\n"
                f"<i>(💡 อัปเดตเข้าระบบ POS Desktop หน้าร้านทันที ยอดหนี้การค้ารายการนี้ถูกตัดออกเรียบร้อยค่ะ 💖)</i>"
            )
        }

    # Multiple unpaid bills found -> Present selection buttons
    return {
        "type": "MULTIPLE_CHOICES",
        "bills": unpaid_bills,
        "supplier_name": sup_kw or unpaid_bills[0].get('supplierName'),
        "range_label": range_label,
        "total_amount": search_res["grand_total"],
        "message": (
            f"⚠️ <b>น้องเจนนี่ตรวจพบ {len(unpaid_bills)} บิลค้างจ่ายของ {sup_kw or 'ซัพพลายเออร์'} ค่ะ!</b> 🧾\n"
            f"📅 <b>ช่วงเวลา:</b> {range_label or 'ที่ระบุ'} | 💰 <b>ยอดรวม:</b> <b>฿{search_res['grand_total']:,.2f}</b>\n\n"
            f"เพื่อความถูกต้องแม่นยำ พี่ติต้องการบันทึกจ่ายบิลไหนคะ? เลือกแตะปุ่มด้านล่างได้เลยค่ะ 👇✨"
        )
    }


def is_payment_command(text):
    """Detect if user is instructing to mark bill as paid"""
    clean = text.lower()
    pay_verbs = ["จ่ายแล้ว", "จ่ายบิล", "โอนแล้ว", "ชำระแล้ว", "เคลียร์แล้ว", "จ่ายตังค์แล้ว", "โอนเงินแล้ว", "จ่ายไปแล้ว"]
    bill_nouns = ["บิล", "ใบส่งของ", "invoice", "ยอด", "po", "ค่าของ"]
    
    has_pay = any(v in clean for v in pay_verbs)
    if not has_pay:
        return False
        
    is_question = any(q in clean for q in ["หรือยัง", "ยังไง", "เท่าไหร่", "กี่บาท", "ไหม", "มั้ย", "รึยัง", "ใช่ไหม", "ได้ไหม"])
    if is_question:
        return False
        
    has_bill = any(b in clean for b in bill_nouns) or extract_doc_no_from_text(text) or extract_supplier_from_text(text)
    return bool(has_bill)


def is_bill_query(text):
    """Detect if user is searching or inspecting invoices"""
    clean = text.lower()
    has_bill_noun = any(b in clean for b in ["บิล", "ใบส่งของ", "ใบกำกับ", "invoice", "เอกสารรับเข้า", "po"])
    if not has_bill_noun:
        return False
        
    # Exclude customer sales & deletion events
    if any(k in clean for k in ["บิลขาย", "ขายหน้าร้าน", "บิลลูกค้า", "เปิดบิลขาย", "ลบบิล", "บิลที่ลบ", "ใบเสร็จลูกค้า", "ใบเสร็จหน้าร้าน"]):
        return False
        
    query_words = [
        "ค้นหา", "เช็ค", "ตรวจ", "ดู", "มีบิล", "สรุป", "เรียกเก็บ", 
        "ค้างจ่าย", "ของบริษัท", "ของร้าน", "ระหว่างวัน", "ช่วงวัน", 
        "กี่ใบ", "กี่บาท", "รวม", "เดือนนี้", "เดือนที่แล้ว", "เมื่อวาน"
    ]
    if any(q in clean for q in query_words) or extract_supplier_from_text(text) or extract_doc_no_from_text(text):
        return True
        
    return False


def make_bills_inline_keyboard(types, search_res):
    """Create TeleBot InlineKeyboardMarkup for search results"""
    markup = types.InlineKeyboardMarkup()
    bills = search_res.get("bills", [])

    for b in bills[:5]:
        po_id = b['id']
        doc = b.get('documentNo') or f"PO-{po_id}"
        # Shorten doc if too long
        doc_disp = (doc[:14] + '..') if len(doc) > 16 else doc
        btn_view = types.InlineKeyboardButton(f"📄 ดูบิล #{doc_disp}", callback_data=f"view_bill:{po_id}")
        row = [btn_view]

        if b.get('isPaid') == 0:
            btn_pay = types.InlineKeyboardButton("💳 จ่ายแล้ว", callback_data=f"pay_bill:{po_id}")
            row.append(btn_pay)
        markup.row(*row)

    unpaid = [b for b in bills if b.get('isPaid') == 0]
    if len(unpaid) > 1:
        ids_str = ",".join(str(b['id']) for b in unpaid[:8])
        tot_unpaid = sum(float(b.get('totalAmount') or 0) for b in unpaid)
        btn_all = types.InlineKeyboardButton(f"✅ บันทึกจ่ายทั้งหมด {len(unpaid)} บิล (฿{tot_unpaid:,.2f})", callback_data=f"pay_all:{ids_str}")
        markup.row(btn_all)

    return markup


def make_bill_detail_keyboard(types, detail_data):
    """Create TeleBot InlineKeyboardMarkup for single bill detail"""
    markup = types.InlineKeyboardMarkup()
    h = detail_data.get("header", {})
    po_id = h.get("id")
    photos = detail_data.get("photo_paths", [])

    row1 = []
    if photos:
        btn_photo = types.InlineKeyboardButton(f"📸 ดูรูปถ่ายบิลต้นฉบับ ({len(photos)} รูป)", callback_data=f"view_photo:{po_id}")
        row1.append(btn_photo)

    if h.get("isPaid") == 0:
        btn_pay = types.InlineKeyboardButton("💳 บันทึกว่าจ่ายเงินแล้ว", callback_data=f"pay_bill:{po_id}")
        row1.append(btn_pay)
    else:
        btn_unpay = types.InlineKeyboardButton("↩️ เปลี่ยนเป็นยังไม่จ่าย", callback_data=f"unpay_bill:{po_id}")
        row1.append(btn_unpay)

    if row1:
        markup.row(*row1)

    return markup


def make_single_payment_keyboard(types, po_id):
    """Undo button after marking bill paid"""
    markup = types.InlineKeyboardMarkup()
    btn_undo = types.InlineKeyboardButton("↩️ ยกเลิก / เปลี่ยนเป็นยังไม่จ่าย", callback_data=f"unpay_bill:{po_id}")
    markup.row(btn_undo)
    return markup


def make_multiple_payments_keyboard(types, bills):
    """Buttons when multiple bills need payment selection"""
    markup = types.InlineKeyboardMarkup()
    for b in bills[:5]:
        po_id = b['id']
        doc = b.get('documentNo') or f"PO-{po_id}"
        doc_disp = (doc[:14] + '..') if len(doc) > 16 else doc
        amt = float(b.get('totalAmount') or 0)
        btn = types.InlineKeyboardButton(f"💳 จ่ายบิล #{doc_disp} (฿{amt:,.2f})", callback_data=f"pay_bill:{po_id}")
        markup.row(btn)

    if len(bills) > 1:
        ids_str = ",".join(str(b['id']) for b in bills[:8])
        tot = sum(float(b.get('totalAmount') or 0) for b in bills)
        btn_all = types.InlineKeyboardButton(f"✅ จ่ายครบทั้งหมด {len(bills)} บิล (฿{tot:,.2f})", callback_data=f"pay_all:{ids_str}")
        markup.row(btn_all)

    return markup


def send_bill_photo(bot, chat_id, po_id_or_doc):
    """Send original bill photos from disk to user on Telegram"""
    detail = get_bill_detail(po_id_or_doc)
    if not detail.get("success"):
        bot.send_message(chat_id, detail.get("error", "ไม่พบบิลค่ะ"))
        return

    photos = detail.get("photo_paths", [])
    doc_no = detail["header"].get("documentNo") or f"PO-{detail['header']['id']}"
    sup_name = detail["header"].get("supplierName", "")

    if not photos:
        bot.send_message(
            chat_id,
            f"ℹ️ บิล <code>{doc_no}</code> ({sup_name}) บันทึกผ่านหน้าจอ POS Desktop หน้าร้าน "
            f"จึงไม่มีไฟล์รูปถ่ายต้นฉบับในระบบค่ะ แต่พี่ติสามารถดูรายการสินค้าและยอดเงินได้ครบถ้วนค่ะ 😊",
            parse_mode="HTML"
        )
        return

    bot.send_chat_action(chat_id, 'upload_photo')
    for idx, p_path in enumerate(photos, 1):
        try:
            caption = f"📸 รูปถ่ายบิลต้นฉบับ: <b>{doc_no}</b> ({sup_name})\n📄 หน้า {idx}/{len(photos)}"
            with open(p_path, 'rb') as f:
                bot.send_photo(chat_id, f, caption=caption, parse_mode="HTML")
        except Exception as e:
            bot.send_message(chat_id, f"⚠️ ไม่สามารถส่งรูป {p_path}: {e}")


def handle_bill_callback(bot, types, call):
    chat_id = call.message.chat.id
    data = call.data

    # 1. View bill detail
    if data.startswith("view_bill:"):
        po_id = data.split(":", 1)[1]
        det = get_bill_detail(po_id)
        if det.get("success"):
            try:
                bot.answer_callback_query(call.id, "กำลังดึงรายละเอียดบิล...")
            except Exception:
                pass
            card = format_bill_detail_card(det)
            markup = make_bill_detail_keyboard(types, det)
            bot.send_message(chat_id, card, parse_mode="HTML", reply_markup=markup)
        else:
            bot.answer_callback_query(call.id, det.get("error", "ไม่พบบิล"), show_alert=True)
        return

    # 2. View bill photo
    if data.startswith("view_photo:"):
        po_id = data.split(":", 1)[1]
        try:
            bot.answer_callback_query(call.id, "กำลังส่งรูปถ่ายบิลต้นฉบับ...")
        except Exception:
            pass
        send_bill_photo(bot, chat_id, po_id)
        return

    # 3. Pay single bill
    if data.startswith("pay_bill:"):
        po_id = data.split(":", 1)[1]
        res = mark_bill_payment_status(po_id, is_paid=True)
        if res.get("success"):
            try:
                bot.answer_callback_query(call.id, f"✅ บันทึกจ่ายบิล #{res['document_no']} สำเร็จ!")
            except Exception:
                pass
            undo_markup = make_single_payment_keyboard(types, res['po_id'])
            msg = (
                f"✅ <b>น้องเจนนี่บันทึกสถานะชำระเงินเรียบร้อยแล้วค่ะพี่ติ!</b> 🧾🎉\n\n"
                f"• 🏢 <b>ซัพพลายเออร์:</b> {res['supplier_name']}\n"
                f"• 📄 <b>เลขที่บิล:</b> <code>{res['document_no']}</code> (PO #{res['po_id']})\n"
                f"• 💰 <b>ยอดชำระ:</b> <b>฿{res['total_amount']:,.2f}</b>\n"
                f"• 📅 <b>วันที่บันทึก:</b> {datetime.date.today().strftime('%d/%m/%Y')}\n\n"
                f"<i>(💡 อัปเดตสถานะ 'จ่ายแล้ว' ใน POS Desktop หน้าร้านเรียบร้อยแล้วค่ะ 💖)</i>"
            )
            bot.send_message(chat_id, msg, parse_mode="HTML", reply_markup=undo_markup)
        else:
            bot.answer_callback_query(call.id, res.get("error", "เกิดข้อผิดพลาด"), show_alert=True)
        return

    # 4. Unpay (Undo) single bill
    if data.startswith("unpay_bill:"):
        po_id = data.split(":", 1)[1]
        res = mark_bill_payment_status(po_id, is_paid=False)
        if res.get("success"):
            try:
                bot.answer_callback_query(call.id, f"↩️ เปลี่ยนบิล #{res['document_no']} เป็นยังไม่จ่ายแล้ว")
            except Exception:
                pass
            msg = (
                f"↩️ <b>น้องเจนนี่ยกเลิกสถานะจ่ายเงินเรียบร้อยแล้วค่ะพี่ติ!</b> ⚠️\n\n"
                f"• 📄 <b>เลขที่บิล:</b> <code>{res['document_no']}</code> (PO #{res['po_id']})\n"
                f"• 🏢 <b>ซัพพลายเออร์:</b> {res['supplier_name']}\n"
                f"• 💳 <b>สถานะปัจจุบัน:</b> ⏳ <b>ค้างชำระ (ยังไม่จ่าย)</b>\n\n"
                f"<i>(ระบบ POS หน้าร้านจะกลับมาแสดงเป็นยอดหนี้ค้างจ่ายตามเดิมค่ะ)</i>"
            )
            bot.send_message(chat_id, msg, parse_mode="HTML")
        else:
            bot.answer_callback_query(call.id, res.get("error", "เกิดข้อผิดพลาด"), show_alert=True)
        return

    # 5. Bulk pay multiple bills
    if data.startswith("pay_all:"):
        ids_str = data.split(":", 1)[1]
        po_ids = [int(i.strip()) for i in ids_str.split(",") if i.strip().isdigit()]
        updated_count = 0
        tot_amt = 0.0
        doc_names = []

        for p_id in po_ids:
            r = mark_bill_payment_status(p_id, is_paid=True)
            if r.get("success"):
                updated_count += 1
                tot_amt += r.get("total_amount", 0.0)
                doc_names.append(f"• 📄 <code>{r['document_no']}</code> ({r['supplier_name']}) - ฿{r['total_amount']:,.2f}")

        try:
            bot.answer_callback_query(call.id, f"✅ บันทึกจ่ายแล้ว {updated_count} บิล รวม ฿{tot_amt:,.2f}")
        except Exception:
            pass
        docs_summary = "\n".join(doc_names[:8])
        msg = (
            f"✅ <b>น้องเจนนี่บันทึกชำระเงินครบทั้งหมดเรียบร้อยค่ะพี่ติ!</b> 🧾🎉\n\n"
            f"📊 <b>จำนวนที่ชำระ:</b> <b>{updated_count} บิล</b>\n"
            f"💰 <b>ยอดรวมทั้งสิ้น:</b> <b>฿{tot_amt:,.2f}</b>\n\n"
            f"<b>รายการบิลที่ตัดจ่าย:</b>\n{docs_summary}\n\n"
            f"<i>(💡 ทุกรายการอัปเดตเป็น 'จ่ายแล้ว' ใน POS Desktop เรียบร้อย ไร้ยอดหนี้ค้างค่ะ 💖)</i>"
        )
        bot.send_message(chat_id, msg, parse_mode="HTML")
        return


def register_bill_callbacks(bot, types):
    """
    Registers Telegram callback queries for:
    - view_bill:{id}
    - view_photo:{id}
    - pay_bill:{id}
    - unpay_bill:{id}
    - pay_all:{ids}
    """
    @bot.callback_query_handler(func=lambda call: call.data and call.data.startswith(("view_bill:", "view_photo:", "pay_bill:", "unpay_bill:", "pay_all:")))
    def bill_callback_handler(call):
        handle_bill_callback(bot, types, call)

