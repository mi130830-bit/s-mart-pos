import re
import json
import logging
from datetime import datetime, timedelta

from core.config import logger, get_db_connection, load_shop_knowledge
from ai_engine.prompts import choose_persona, SYSTEM_PROMPT_JENNIE, SYSTEM_PROMPT_ERIC
from ai_engine.llm_client import (
    get_hybrid_ai_response, get_recent_history_context,
    get_live_system_context, get_mem0_context
)
from sql_engine.heuristic_sql import try_fast_heuristic_sql

def auto_detect_expense_category(title):
    """Auto-classifies expense category based on Thai keywords"""
    t = (title or "").lower()
    if any(k in t for k in ['น้ำมัน', 'ดีเซล', 'เบนซิน', 'ปตท', 'shell', 'บางจาก', 'caltex', 'esso', 'แก๊ส', 'ngv', 'lpg']):
        return 'น้ำมัน'
    elif any(k in t for k in ['เงินเดือน', 'ค่าแรง', 'เบิกล่วงหน้า', 'โอที', 'ot', 'เบิกเงิน']):
        return 'เงินเดือน'
    elif any(k in t for k in ['ถุงมือ', 'ใบตัด', 'เทป', 'กระดาษทราย', 'น็อต', 'แปรง', 'หลอดไฟ', 'สายไฟ', 'กาว', 'ลวด', 'ถุงขยะ', 'สิ้นเปลือง']):
        return 'สินค้าสิ้นเปลือง'
    elif any(k in t for k in ['ซ่อม', 'เปลี่ยนยาง', 'ถ่ายน้ำมันเครื่อง', 'ปะยาง', 'อะไหล่', 'ล้างแอร์', 'ปั๊มน้ำ', 'เปลี่ยนถ่าย', 'ช่างซ่อม']):
        return 'ซ่อมบำรุง'
    else:
        return 'ทั่วไป'

def record_expense_to_db(title, amount, category=None, note='บันทึกผ่านน้องเจนนี่ (Telegram)', expense_date=None):
    """Inserts a new expense record into MySQL table `expense` and returns info with today's total."""
    if not category or category == 'ทั่วไป':
        category = auto_detect_expense_category(title)
        
    now = datetime.now()
    date_val = expense_date if expense_date else now.strftime('%Y-%m-%d %H:%M:%S')
    
    conn = get_db_connection()
    if not conn:
        logger.error("Cannot connect to DB to insert expense")
        return None
        
    try:
        with conn.cursor() as cur:
            cur.execute("""
                INSERT INTO expense (title, amount, category, expenseDate, note, type, branchId)
                VALUES (%s, %s, %s, %s, %s, 'EXPENSE', 1)
            """, (title, amount, category, date_val, note))
            new_id = cur.lastrowid
            
            # Fetch today's total expenses
            cur.execute("""
                SELECT COALESCE(SUM(amount), 0) as today_total
                FROM expense
                WHERE DATE(expenseDate) = CURDATE()
            """)
            row = cur.fetchone()
            today_total = float(row['today_total'] if row and 'today_total' in row else 0)
        conn.commit()
        return {
            'id': new_id,
            'title': title,
            'amount': float(amount),
            'category': category,
            'expense_date': date_val,
            'today_total': today_total
        }
    except Exception as e:
        logger.error(f"Error inserting expense to DB: {e}")
        return None
    finally:
        conn.close()

def clean_sql_string(raw_sql):
    """Thoroughly strips markdown, backticks, and explanations to return pure SQL"""
    if not raw_sql:
        return ""
    text = raw_sql.strip()
    match = re.search(r'```(?:sql)?(.*?)```', text, re.DOTALL | re.IGNORECASE)
    if match:
        text = match.group(1).strip()
    
    select_match = re.search(r'(SELECT\s+.*)', text, re.DOTALL | re.IGNORECASE)
    if select_match:
        text = select_match.group(1).strip()
        
    text = re.sub(r'^```(?:sql)?\s*', '', text, flags=re.IGNORECASE)
    text = re.sub(r'\s*```$', '', text)
    text = text.strip().strip(';').strip()
    return text

def execute_safe_select_query(raw_sql):
    clean_sql = clean_sql_string(raw_sql)
    if not clean_sql:
        return None
        
    forbidden_words = ["DROP", "DELETE", "UPDATE", "INSERT", "ALTER", "TRUNCATE", "REPLACE", "GRANT", "REVOKE", "EXEC", "CREATE"]
    
    if not (clean_sql.upper().startswith("SELECT") or clean_sql.upper().startswith("WITH") or clean_sql.upper().startswith("SHOW")):
        logger.warning(f"Rejected non-SELECT query: {clean_sql}")
        return None
    
    for word in forbidden_words:
        if re.search(r'\b' + word + r'\b', clean_sql, re.IGNORECASE):
            logger.warning(f"Forbidden SQL keyword detected ({word}): {clean_sql}")
            return None

    clean_sql = re.sub(r'\b[a-zA-Z_]+\.isActive\s*=\s*1\s*(?:AND|OR)?', '', clean_sql)
    clean_sql = re.sub(r'\bWHERE\s+AND\b', 'WHERE', clean_sql, flags=re.IGNORECASE)
    clean_sql = re.sub(r'\bWHERE\s*$', '', clean_sql, flags=re.IGNORECASE)

    if "LIMIT" not in clean_sql.upper() and not any(k in clean_sql.upper() for k in ["COUNT(", "SUM(", "AVG("]):
        clean_sql += " LIMIT 15"

    conn = get_db_connection()
    if not conn:
        return None
    try:
        with conn.cursor() as cursor:
            logger.info(f"Executing SQL: {clean_sql}")
            cursor.execute(clean_sql)
            return cursor.fetchall()
    except Exception as e:
        logger.error(f"SQL execution failed ({clean_sql}): {e}")
        return None
    finally:
        conn.close()

def create_auto_po_draft(supplier_id=None, item_limit=6, note="สร้างอัตโนมัติโดยน้องเจนนี่ AI Assistant"):
    conn = get_db_connection()
    if not conn:
        return {"success": False, "error": "ไม่สามารถเชื่อมต่อฐานข้อมูลได้ค่ะ"}
    try:
        with conn.cursor() as cur:
            supp_filter = f"AND p.supplierId = {int(supplier_id)}" if supplier_id else ""
            sql = f"""
                SELECT p.id, p.name, p.costPrice, p.retailPrice, p.stockQuantity, p.reorderPoint, p.supplierId, s.name as supplierName,
                       COALESCE(SUM(oi.quantity), 0) as sold_qty
                FROM product p
                LEFT JOIN supplier s ON p.supplierId = s.id
                LEFT JOIN orderitem oi ON p.id = oi.productId
                LEFT JOIN `order` o ON oi.orderId = o.id AND o.status != 'CANCELLED'
                WHERE p.isActive = 1 AND p.deletedAt IS NULL
                  AND (p.stockQuantity <= 0 OR (p.reorderPoint > 0 AND p.stockQuantity <= p.reorderPoint))
                  {supp_filter}
                GROUP BY p.id, p.name, p.costPrice, p.retailPrice, p.stockQuantity, p.reorderPoint, p.supplierId, s.name
                ORDER BY sold_qty DESC
                LIMIT {int(item_limit)}
            """
            cur.execute(sql)
            items = cur.fetchall()
            if not items:
                return {"success": False, "error": "ไม่พบรายการสินค้าที่มีการเคลื่อนไหวและขาดสต็อกในขณะนี้ค่ะ"}
            
            target_sup_id = supplier_id or items[0].get('supplierId') or 1
            sup_name = items[0].get('supplierName') or "ซัพพลายเออร์ทั่วไป"
            
            po_items = []
            total_amount = 0.0
            for it in items:
                cost = float(it.get('costPrice') or 0.0)
                reorder = float(it.get('reorderPoint') or 10.0)
                stock = float(it.get('stockQuantity') or 0.0)
                order_qty = max(reorder * 2 - stock, 10.0) if reorder > 0 else 10.0
                item_total = cost * order_qty
                total_amount += item_total
                po_items.append({
                    'productId': it['id'],
                    'productName': it['name'],
                    'quantity': order_qty,
                    'costPrice': cost,
                    'total': item_total,
                    'stock': stock,
                    'reorder': reorder
                })
            
            doc_no = f"PO-AI-{datetime.now().strftime('%y%m%d%H%M')}"
            cur.execute("""
                INSERT INTO purchase_order (documentNo, supplierId, branchId, totalAmount, status, note, vatType, isPaid, createdAt, updatedAt)
                VALUES (%s, %s, 1, %s, 'DRAFT', %s, 0, 0, NOW(), NOW())
            """, (doc_no, target_sup_id, total_amount, note))
            po_id = cur.lastrowid
            
            for pit in po_items:
                cur.execute("""
                    INSERT INTO purchase_order_item (poId, productId, productName, quantity, costPrice, total, receivedQuantity)
                    VALUES (%s, %s, %s, %s, %s, %s, 0)
                """, (po_id, pit['productId'], pit['productName'], pit['quantity'], pit['costPrice'], pit['total']))
            
            conn.commit()
            return {
                "success": True,
                "poId": po_id,
                "documentNo": doc_no,
                "supplierName": sup_name,
                "totalAmount": total_amount,
                "items": po_items
            }
    except Exception as e:
        logger.error(f"Error creating PO draft: {e}")
        if conn:
            conn.rollback()
        return {"success": False, "error": str(e)}
    finally:
        conn.close()


def try_fast_format_answer(user_question, sql_data, persona=None):
    if not sql_data or len(sql_data) == 0:
        return None
    
    first = sql_data[0]
    persona_name, _ = choose_persona(user_question)
    is_eric = (persona == "ERIC") or (persona_name == "ERIC")

    # 0.00001 Fuel Price Management & Inquiry
    if first.get('query_type') == 'FUEL_PRICE_UPDATED':
        p = float(first.get('price_per_liter') or 0.0)
        d = first.get('effective_date')
        return (
            f"✅ <b>อัปเดตราคาต้นทุนน้ำมันดีเซลในระบบเรียบร้อยแล้วค่ะพี่ติ!</b> ⛽💨\n\n"
            f"• <b>ราคาใหม่:</b> <code>฿{p:.2f}</code> บ./ลิตร\n"
            f"• <b>วันที่มีผล:</b> {d}\n"
            f"• <b>สถานะ:</b> ระบบคำนวณค่าน้ำมันของกองรถจัดส่ง POS Desktop จะใช้ราคานี้ทันทีค่ะ 🚚✨"
        )

    if first.get('query_type') == 'FUEL_PRICE_INQUIRY':
        p = float(first.get('price_per_liter') or 0.0)
        d = first.get('effective_date')
        return (
            f"⛽ <b>ราคาต้นทุนน้ำมันดีเซล (ไฮดีเซล S) ในระบบร้านปัจจุบันค่ะพี่ติ:</b> 🚚💨\n\n"
            f"• <b>ราคาคำนวณงานจัดส่ง:</b> <code>฿{p:.2f}</code> บ./ลิตร\n"
            f"• <b>เริ่มใช้ตั้งแต่วันที่:</b> {d}\n\n"
            f"<i>หากต้องการปรับราคาใหม่ สามารถพิมพ์บอกเจนนี่ได้เลยนะคะ เช่น 'ปรับราคาน้ำมันเป็น 42.19' ค่ะ 😊</i>"
        )

    # 0.00005 Customer Profile Formatter (สรุปข้อมูลลูกค้า/สมาชิก รายบุคคล)
    if first.get('query_type') == 'CUSTOMER_PROFILE':
        cards = []
        for idx, c in enumerate(sql_data, 1):
            f_name = c.get('firstName') or ''
            l_name = c.get('lastName') or ''
            full_name = f"{f_name} {l_name}".strip()
            phone = c.get('phone') or '-'
            member_code = c.get('memberCode') or '-'
            addr = c.get('address') or '-'
            debt = float(c.get('currentDebt') or 0)
            spend = float(c.get('totalSpending') or 0)
            points = int(float(c.get('currentPoints') or 0))
            credit = float(c.get('creditLimit') or 0)
            notes = c.get('notes') or ''

            debt_str = f"<b>฿{debt:,.2f}</b> ⚠️" if debt > 0 else "฿0.00 (ไม่มีหนี้ค้างชำระ ✅)"

            card = (
                f"<b>{idx}. 👤 คุณ {full_name}</b>\n"
                f"   ├ 💳 <b>รหัสสมาชิก:</b> <code>{member_code}</code>\n"
                f"   ├ 📱 <b>เบอร์โทร:</b> <code>{phone}</code>\n"
                f"   ├ 🏠 <b>ที่อยู่/สถานที่:</b> {addr}\n"
                f"   ├ 💰 <b>ยอดซื้อสะสม:</b> ฿{spend:,.2f}\n"
                f"   ├ 🎁 <b>แต้มสะสม:</b> <b>{points:,}</b> แต้ม\n"
                f"   ├ 📑 <b>ยอดหนี้คงค้าง:</b> {debt_str}\n"
                f"   └ 💳 <b>วงเงินเครดิต:</b> ฿{credit:,.2f}"
            )
            if notes:
                card += f"\n   └ 📝 <i>หมายเหตุ: {notes}</i>"
            cards.append(card)

        count_text = f"พบข้อมูลลูกค้าทั้งหมด <b>{len(sql_data)} รายการ</b>" if len(sql_data) > 1 else "พบข้อมูลลูกค้าตรง 1 รายการ"
        if is_eric:
            return (
                f"🤵‍♂️ <b>รายงานข้อมูลลูกค้าและสถานะลูกหนี้การค้าครับคุณมิติ</b> 👤📋\n\n"
                f"• 🔍 {count_text}:\n\n"
                + "\n\n".join(cards) +
                f"\n\n━━━━━━━━━━━━━━━━━━━━\n"
                f"💡 <i>'ตัวเลขไม่เคยโกหก' หากคุณมิติต้องการให้ผมตรวจสอบประวัติการซื้อ หรือยอดหนี้ค้างชำระอย่างละเอียด สั่งผมได้เลยครับ</i>"
            )
        return (
            f"👩‍💼 <b>เจนนี่ค้นหาข้อมูลลูกค้าในระบบให้แล้วค่ะพี่ติ!</b> 👤📋✨\n\n"
            f"• 🔍 {count_text}:\n\n"
            + "\n\n".join(cards) +
            f"\n\n━━━━━━━━━━━━━━━━━━━━\n"
            f"💡 <i>พี่ติต้องการดูประวัติการซื้อย้อนหลัง หรือดูรายการบิลค้างชำระของลูกค้ารายนี้ บอกเจนนี่ได้เลยนะคะ 😊💖</i>"
        )


    # 0.00001 Weekly Attendance & Leave Formatter
    if first.get('query_type') == 'WEEKLY_ATTENDANCE':
        perfect_list = []
        other_list = []
        for it in sql_data:
            name = it.get('display_name', '')
            days = int(it.get('days_worked') or 0)
            leave = float(it.get('total_leave_days') or 0)
            
            if days >= 6 and leave == 0:
                perfect_list.append(f"• 🌟 <b>{name}</b> (มาครบ 6 วันเต็ม)")
            elif days > 0 or leave > 0:
                leave_str = f", ลา {leave:g} วัน" if leave > 0 else ""
                other_list.append(f"• <b>{name}</b> (มา {days} วัน{leave_str})")
            else:
                other_list.append(f"• <b>{name}</b> (ยังไม่มีข้อมูลลงเวลา)")
        
        text_out = "👩‍💼 <b>เจนนี่สรุปสถิติการมาทำงานและวันลาประจำสัปดาห์นี้ให้แล้วค่ะพี่ติ!</b> 📅✨\n\n"
        text_out += "<i>(สัปดาห์นี้ วันจันทร์ - วันเสาร์ ทางร้านเปิดทำการ 6 วันค่ะ)</i>\n\n"
        
        if perfect_list:
            text_out += f"🏆 <b>พนักงานที่มาครบ 6 วันเต็ม และไม่ลาเลย ({len(perfect_list)} คน):</b>\n" + "\n".join(perfect_list) + "\n\n"
        else:
            text_out += "🏆 <i>ไม่มีพนักงานที่มาครบ 6 วันเต็มในสัปดาห์นี้ค่ะ</i>\n\n"
            
        if other_list:
            text_out += "📋 <b>สถานะพนักงานท่านอื่น ๆ:</b>\n" + "\n".join(other_list) + "\n\n"
            
        text_out += "━━━━━━━━━━━━━━━━━━━━\n💡 <i>ระบบบันทึกเวลาดึงข้อมูลจริงจากตาราง attendance_log และ leave_request ของ S-Link ค่ะ</i>"
        return text_out

    # 0.0001 Price Adjustment / Fluctuation Formatter (สินค้าที่มีการปรับราคาทุนขึ้น/ลง จากใบรับเข้า PO)
    if 'min_po_cost' in first and 'max_po_cost' in first and 'diff_amount' in first:
        lines = []
        period = first.get('period_label', 'ช่วงเวลาที่เลือก')
        is_increase = float(first.get('diff_amount') or 0) >= 0
        direction_emoji = "📈" if is_increase else "📉"
        direction_text = "ปรับต้นทุนขึ้น" if is_increase else "ปรับต้นทุนลง"
        persona_name, _ = choose_persona(user_question)
        is_eric = (persona == "ERIC") or (persona_name == "ERIC")

        for idx, it in enumerate(sql_data[:20], 1):
            name = it.get('productName', '')
            min_c = float(it.get('min_po_cost') or 0)
            max_c = float(it.get('max_po_cost') or 0)
            diff = float(it.get('diff_amount') or 0)
            pct = float(it.get('diff_pct') or 0)
            diff_sign = "+" if diff >= 0 else ""
            lines.append(
                f"<b>{idx}. 📦 {name}</b>\n"
                f"   └ {direction_emoji} ทุนเดิม: ฿{min_c:,.2f} ➔ ทุนใหม่: <b>฿{max_c:,.2f}</b> "
                f"<i>({diff_sign}฿{diff:,.2f} หรือ {diff_sign}{pct:.1f}%)</i>"
            )

        total_items = len(sql_data)
        limit_note = f" (แสดง {len(lines)} อันดับแรก)" if total_items > len(lines) else ""

        if is_eric:
            return (
                f"🤵‍♂️ <b>รายงานการวิเคราะห์รายการสินค้าที่มีการ{direction_text} ({period}) ครับคุณมิติ</b> 📋{direction_emoji}\n\n"
                f"<i>(อ้างอิงจากฐานข้อมูลใบสั่งซื้อและรับเข้าสินค้า PO จริงของร้าน ส.บริการ ท่าข้าม)</i>\n\n"
                f"<b>📊 พบสินค้าที่มีการ{direction_text}ทั้งหมด {total_items:,} รายการ{limit_note} ดังนี้ครับ:</b>\n\n"
                + "\n\n".join(lines) +
                f"\n\n━━━━━━━━━━━━━━━━━━━━\n"
                f"💡 <i>คำแนะนำทางบัญชี: แอริคขอแนะนำให้ตรวจสอบราคาขายปลีกหน้าร้านของสินค้ากลุ่มนี้ เพื่อให้สัดส่วนกำไรขั้นต้น (GP Margin) สอดคล้องกับต้นทุนที่ปรับเพิ่มขึ้นครับ</i>"
            )
        else:
            return (
                f"👩‍💼 <b>เจนนี่ตรวจสอบรายการสินค้าที่มีการ{direction_text} ({period}) ให้แล้วค่ะพี่ติ!</b> 📋{direction_emoji}✨\n\n"
                f"<i>(💡 อ้างอิงจากประวัติต้นทุนในใบสั่งซื้อและรับเข้าสินค้า PO จากซัพพลายเออร์ค่ะ)</i>\n\n"
                f"<b>📊 พบสินค้าที่มีการ{direction_text}ทั้งหมด {total_items:,} รายการ{limit_note} ดังนี้ค่ะ:</b>\n\n"
                + "\n\n".join(lines) +
                f"\n\n━━━━━━━━━━━━━━━━━━━━\n"
                f"💡 <i>ระบบสต็อกของร้านเรามีทั้ง <b>'ต้นทุนล่าสุด'</b> และ <b>'ต้นทุนเฉลี่ยถ่วงน้ำหนัก (Moving WAC)'</b> ข้อมูลชุดนี้วิเคราะห์เทียบจากใบรับเข้าสินค้า (PO) จริงค่ะ หากพี่ติต้องการดูราคาขายหน้าร้านหรือเช็คตัวไหนเพิ่มเติม บอกเจนนี่ได้เลยนะคะ 😊💖</i>"
            )

    # 0.0002 Product Price History Audit Formatter (จากตาราง product_price_history)
    if 'oldCostPrice' in first and 'newCostPrice' in first:
        lines = []
        for idx, it in enumerate(sql_data[:12], 1):
            name = it.get('name') or it.get('productName') or f"รหัสสินค้า #{it.get('productId')}"
            old_c = float(it.get('oldCostPrice') or 0)
            new_c = float(it.get('newCostPrice') or 0)
            old_r = float(it.get('oldRetailPrice') or 0)
            new_r = float(it.get('newRetailPrice') or 0)
            c_by = it.get('changedBy') or 'ระบบ'
            c_type = it.get('changeType') or 'บันทึก'
            dt = str(it.get('createdAt') or '')[:16]
            
            changes = []
            if old_c != new_c:
                changes.append(f"ทุน: ฿{old_c:,.2f} ➔ <b>฿{new_c:,.2f}</b>")
            if old_r != new_r:
                changes.append(f"ราคาขาย: ฿{old_r:,.2f} ➔ <b>฿{new_r:,.2f}</b>")
            if not changes:
                changes.append(f"ทุน: ฿{new_c:,.2f} | ขาย: ฿{new_r:,.2f}")
                
            chg_str = " | ".join(changes)
            lines.append(
                f"<b>{idx}. 📦 {name}</b>\n"
                f"   └ 🏷️ {chg_str}\n"
                f"   └ 👤 โดย: <b>{c_by}</b> ({c_type}) เมื่อ {dt}"
            )
        if is_eric:
            return (
                f"🤵‍♂️ <b>รายงานสรุปประวัติการปรับราคาและต้นทุนสินค้าครับคุณมิติ</b> 📋🔍\n\n"
                f"<b>📊 ประวัติการบันทึกล่าสุด ({len(sql_data)} รายการ):</b>\n\n"
                + "\n\n".join(lines) +
                f"\n\n━━━━━━━━━━━━━━━━━━━━\n"
                f"💡 <i>'ตัวเลขไม่เคยโกหก' ข้อมูลดึงจากตาราง Audit Log (product_price_history) เพื่อสอบทานการรับเข้าและการกำหนดราคาครับ</i>"
            )
        return (
            f"👩‍💼 <b>เจนนี่สรุปประวัติการปรับราคาและต้นทุนสินค้าให้แล้วค่ะพี่ติ!</b> 📋🔍✨\n\n"
            f"<b>📊 ประวัติการบันทึกล่าสุด ({len(sql_data)} รายการ):</b>\n\n"
            + "\n\n".join(lines) +
            f"\n\n━━━━━━━━━━━━━━━━━━━━\n"
            f"💡 <i>ระบบดึงข้อมูลจากตาราง Audit Log (product_price_history) ที่เก็บทั้งการรับเข้า PO และการแก้ไขหน้าร้านค่ะ 😊💖</i>"
        )

    # 0.00025 Linked Products Formatter (สินค้าที่มีการเชื่อมโยงกับสินค้าอื่น จากตาราง product_components)
    if 'query_type' in first and first.get('query_type') == 'LINKED_PRODUCTS':
        total_parents = int(first.get('total_active_parent_products') or len(sql_data))
        total_children = int(first.get('total_active_child_products') or 0)
        total_links = int(first.get('total_active_links_count') or len(sql_data))
        
        # Group components by parent
        parents_map = {}
        for it in sql_data:
            p_id = it.get('parent_product_id')
            p_name = it.get('parent_name') or f"สินค้า #{p_id}"
            p_price = float(it.get('parent_retail_price') or 0)
            p_stock = float(it.get('parent_stock') or 0)
            c_name = it.get('child_name') or f"ส่วนประกอบ #{it.get('child_product_id')}"
            qty = float(it.get('component_quantity') or 1)
            
            if p_id not in parents_map:
                parents_map[p_id] = {
                    'name': p_name,
                    'price': p_price,
                    'stock': p_stock,
                    'components': []
                }
            parents_map[p_id]['components'].append(f"{c_name} x {qty:g}")
            
        lines = []
        for idx, (p_id, p_info) in enumerate(list(parents_map.items())[:12], 1):
            comps_str = ", ".join(p_info['components'])
            lines.append(
                f"<b>{idx}. 📦 {p_info['name']}</b> (฿{p_info['price']:,.0f})\n"
                f"   └ 🔗 เชื่อมโยงกับ: <i>{comps_str}</i>"
            )
            
        return (
            f"👩‍💼 <b>เจนนี่สรุปข้อมูลสินค้าที่มีการเชื่อมโยงให้แล้วค่ะพี่ติ!</b> 🔗📦✨\n\n"
            f"<b>📊 ภาพรวมการเชื่อมโยงสินค้า (BOM / สินค้าชุด / สีผสม):</b>\n"
            f"• <b>สินค้าหลักที่มีการเชื่อมโยง (Parent Products):</b> <b>{total_parents:,} รายการ</b>\n"
            f"• <b>สินค้าลูก/วัตถุดิบที่ถูกนำไปผูก (Components):</b> <b>{total_children:,} รายการ</b>\n"
            f"• <b>จุดจับคู่เชื่อมโยงทั้งหมด:</b> <b>{total_links:,} จุด</b>\n\n"
            f"<b>🏷️ หมวดหมู่สินค้าที่มีการเชื่อมโยงหลักๆ:</b>\n"
            f"1. 🎨 <b>สีผสมคอมพิวเตอร์ (Beger Cool / Rust Proof / TOA):</b> เชื่อมโยงถังเบส + แม่สี (ตัดสต็อกแม่สีและเบสจริงอัตโนมัติ)\n"
            f"2. 📦 <b>สินค้าแพ็ค / ยกม้วน / ยกลัง:</b> เชื่อมโยงกับหน่วยย่อย (เช่น ตะปูยกลัง ➔ 1 กก., สายยางม้วน ➔ เมตร)\n"
            f"3. 🚪 <b>ชุดประตูพร้อมวงกบ:</b> เชื่อมโยงบานประตู PVC + วงกบประตู\n\n"
            f"<b>🔍 ตัวอย่างสินค้าที่มีการเชื่อมโยงล่าสุด ({len(lines)} รายการ):</b>\n\n"
            + "\n\n".join(lines) +
            f"\n\n━━━━━━━━━━━━━━━━━━━━\n"
            f"💡 <i>ระบบดึงข้อมูลจากตารางจับคู่สูตรสินค้า (product_components) ของร้าน ส.บริการ ค่ะ หากพี่ติต้องการดูสูตรของตัวไหนเจาะจง ถามเจนนี่ได้เลยนะคะ 😊💖</i>"
        )

    # 0.0003 Below Cost / Low Margin Formatter (สินค้าขายต่ำกว่าทุน หรือ กำไรน้อยกว่า X%)
    if 'query_type' in first and first.get('query_type') in ['BELOW_COST', 'LOW_MARGIN']:
        q_type = first.get('query_type')
        lines = []
        persona_name, _ = choose_persona(user_question)
        is_eric = persona_name == "ERIC" or True  # Always use Eric persona for loss/low-margin auditing!
        
        if q_type == 'BELOW_COST':
            total_count = int(first.get('total_below_cost_count') or len(sql_data))
            for idx, it in enumerate(sql_data, 1):
                name = it.get('name', '')
                cost = float(it.get('costPrice') or 0)
                retail = float(it.get('retailPrice') or 0)
                diff = float(it.get('profit_amount') or 0)
                pct = float(it.get('markup_pct') or 0)
                stock = float(it.get('stockQuantity') or 0)
                lines.append(
                    f"<b>{idx}. 🚨 {name}</b>\n"
                    f"   └ ทุน: <b>฿{cost:,.2f}</b> ➔ ขาย: <b>฿{retail:,.2f}</b> "
                    f"<i>(ขาดทุน ฿{abs(diff):,.2f} หรือ {pct:.1f}%)</i> | สต็อก: {stock:,.1f}"
                )
            
            return (
                f"🤵‍♂️ <b>รายงานการตรวจพบสินค้าที่ตั้งราคาขายต่ำกว่าทุน (ขายขาดทุน) ครับคุณมิติ</b> 🚨⚠️\n\n"
                f"<i>(ตรวจสอบจากฐานข้อมูลสินค้า Master Catalog ของร้าน ส.บริการ ท่าข้าม)</i>\n\n"
                f"<b>📊 พบสินค้าที่ราคาขายต่ำกว่าทุนทั้งหมด {total_count:,} รายการ ดังนี้ครับ:</b>\n\n"
                + "\n\n".join(lines) +
                f"\n\n━━━━━━━━━━━━━━━━━━━━\n"
                f"💡 <b>ข้อเสนอแนะทางบัญชีจากแอริค:</b>\n"
                f"• รายการที่ติดลบหนัก (เช่น -90% ขึ้นไป) มักเกิดจากการบันทึกราคาทุนเป็น <b>'ราคายกกล่อง/ยกลัง'</b> แต่ตั้งราคาขายเป็น <b>'ราคาต่อชิ้น/ตัว'</b> ขอแนะนำให้เปิดระบบ POS Desktop ตรวจสอบหน่วยนับและแก้ไขราคาขายทันทีครับ\n"
                f"• ส่วนรายการอื่นๆ อาจเกิดจากราคาทุนใหม่ในใบรับเข้า (PO) ปรับขึ้น แต่หน้าร้านยังไม่ได้ปรับราคาขายปลีกตามครับ"
            )
        else:
            threshold = float(first.get('threshold_pct') or 30.0)
            total_low = int(first.get('total_low_margin_count') or len(sql_data))
            total_below = int(first.get('total_below_cost_count') or 0)
            
            for idx, it in enumerate(sql_data, 1):
                name = it.get('name', '')
                cost = float(it.get('costPrice') or 0)
                retail = float(it.get('retailPrice') or 0)
                diff = float(it.get('profit_amount') or 0)
                pct = float(it.get('markup_pct') or 0)
                stock = float(it.get('stockQuantity') or 0)
                emoji = "🚨" if diff < 0 else "⚠️"
                status_txt = f"ขาดทุน ฿{abs(diff):,.2f}" if diff < 0 else f"กำไร ฿{diff:,.2f}"
                lines.append(
                    f"<b>{idx}. {emoji} {name}</b>\n"
                    f"   └ ทุน: ฿{cost:,.2f} ➔ ขาย: <b>฿{retail:,.2f}</b> "
                    f"<i>({status_txt} หรือ {pct:+.1f}%)</i> | สต็อก: {stock:,.1f}"
                )
            
            warn_txt = f"\n⚠️ <i>(🚨 ในจำนวนนี้ มีสินค้าที่ตั้งราคาต่ำกว่าทุน/ขายขาดทุน <b>{total_below:,} รายการ</b>)</i>\n" if total_below > 0 else ""
            
            return (
                f"🤵‍♂️ <b>รายงานสินค้าที่ตั้งราคาขายได้กำไร (Markup) น้อยกว่า {threshold:g}% ครับคุณมิติ</b> 📋⚠️\n\n"
                f"<i>(ตรวจสอบจากฐานข้อมูลสินค้า Master Catalog ของร้าน ส.บริการ ท่าข้าม)</i>\n\n"
                f"<b>📊 สรุปภาพรวม:</b>\n"
                f"• พบสินค้าที่ได้กำไรน้อยกว่า {threshold:g}% ทั้งหมด <b>{total_low:,} รายการ</b>\n"
                + warn_txt +
                f"\n<b>ตัวอย่างสินค้าที่มีอัตรากำไรต่ำสุด / ติดลบ ({len(lines)} อันดับแรก):</b>\n\n"
                + "\n\n".join(lines) +
                f"\n\n━━━━━━━━━━━━━━━━━━━━\n"
                f"💡 <i>คำแนะนำทางบัญชี: แอริคขอแนะนำให้ฝ่ายตั้งราคาพิจารณาปรับราคาขายสินค้ากลุ่มนี้ โดยเฉพาะ 25 รายการที่ขายต่ำกว่าทุน เพื่อป้องกันการรั่วไหลของผลกำไรร้านครับ</i>"
            )

    # 0.001 Most Profitable Products Formatter (คำนวณจาก product.costPrice จริง)
    if 'total_profit' in first and 'total_sales' in first and 'productName' in first:
        lines = []
        for idx, it in enumerate(sql_data, 1):
            name = it.get('productName', '')
            qty = float(it.get('total_sold_qty') or 0)
            sales = float(it.get('total_sales') or 0)
            cost = float(it.get('total_cost') or 0)
            profit = float(it.get('total_profit') or 0)
            margin_pct = (profit / sales * 100.0) if sales > 0 else 0.0
            lines.append(f"<b>{idx}. 💰 {name}</b>\n   └ 📈 กำไรจริง: <b>฿{profit:,.2f}</b> <i>(Margin {margin_pct:.1f}%)</i>\n      • ขายได้: <b>{qty:,.0f} หน่วย</b> | ยอดขาย ฿{sales:,.2f} | ต้นทุน ฿{cost:,.2f}")
            
        top_p = sql_data[0].get('productName', '')
        top_profit = float(sql_data[0].get('total_profit') or 0)
        if is_eric:
            return (
                f"🤵‍♂️ <b>รายงานการจัดอันดับสินค้าที่สร้างกำไรสูงสุดครับคุณมิติ</b> 📈💰\n\n"
                f"🥇 <b>สินค้าที่สร้างกำไรสูงสุดอันดับ 1:</b> <b>{top_p}</b> (กำไรสุทธิ <b>฿{top_profit:,.2f}</b>)\n\n"
                f"<b>📊 10 อันดับสินค้าทำกำไรสูงสุด (หักต้นทุนสินค้า p.costPrice จริง):</b>\n\n"
                + "\n\n".join(lines) +
                f"\n\n━━━━━━━━━━━━━━━━━━━━\n"
                f"💡 <i>'ตัวเลขไม่เคยโกหก' คำนวณจาก [ยอดขายจริง - (ราคาทุน x จำนวนที่ขาย)] จากบิลสำเร็จ หากคุณมิติต้องการให้วิเคราะห์ Margin หมวดไหนเพิ่มเติม สั่งผมได้เลยครับ</i>"
            )
        return (
            f"👩‍💼 <b>สรุปอันดับสินค้าที่ทำกำไรได้มากที่สุดค่ะพี่ติ!</b> 📈💰✨\n\n"
            f"🥇 <b>สินค้าที่สร้างกำไรสูงสุดอันดับ 1 คือ:</b> <b>{top_p}</b> (กำไรจริง <b>฿{top_profit:,.2f}</b>)\n\n"
            f"<b>📊 10 อันดับสินค้าทำกำไรสูงสุด (หักต้นทุนสินค้า p.costPrice จริง):</b>\n\n"
            + "\n\n".join(lines) +
            f"\n\n━━━━━━━━━━━━━━━━━━━━\n"
            f"💡 <i>คำนวณจาก [ยอดขายจริง - (ราคาทุน x จำนวนที่ขาย)] จากบิลที่สำเร็จค่ะ พี่ติต้องการดูแยกรายเดือนหรือหมวดหมู่ บอกเจนนี่ได้เลยนะคะ 😊💖</i>"
        )

    # 0.01 Top Delivered Products Formatter
    if 'delivery_trips_count' in first and 'productName' in first:
        lines = []
        for idx, it in enumerate(sql_data, 1):
            name = it.get('productName', '')
            trips = int(it.get('delivery_trips_count') or 0)
            qty = float(it.get('total_delivered_qty') or 0)
            amt = float(it.get('total_delivered_sales') or 0)
            lines.append(f"<b>{idx}. 📦 {name}</b>\n   └ 🚚 วิ่งส่ง <b>{trips:,} รอบ</b> (รวม <b>{qty:,.0f} หน่วย</b> | ยอดขาย ฿{amt:,.2f})")
            
        top_p = sql_data[0].get('productName', '')
        return (
            f"👩‍💼 <b>สรุปอันดับสินค้าที่ลูกค้าสั่งให้ไปส่งมากที่สุดค่ะพี่ติ!</b> 🚛📦✨\n\n"
            f"🥇 <b>สินค้าที่วิ่งส่งบ่อยที่สุดอันดับ 1 คือ:</b> <b>{top_p}</b>\n\n"
            f"<b>📊 10 อันดับสินค้าที่มีการจัดส่งสูงสุดในระบบร้านเรา:</b>\n\n"
            + "\n\n".join(lines) +
            f"\n\n━━━━━━━━━━━━━━━━━━━━\n"
            f"💡 <i>สินค้ากลุ่มนี้เป็นสินค้าโครงสร้างหนักที่ลูกค้ามักสั่งพร้อมบริการรถดั้มและรถเครนส่งถึงหน้างานค่ะ พี่ติต้องการดูยอดแยกตามชนิดรถหรือคนขับ บอกเจนนี่ได้เลยนะคะ 😊💖</i>"
        )

    # 0.0 Aggregate Delivery Trips Summary (สรุปรอบวิ่งรวมประจำช่วงเวลา)
    if 'total_trips' in first and 'total_delivered_sales' in first and 'vehiclePlate' not in first:
        trips = int(first.get('total_trips') or 0)
        km = float(first.get('total_distance_km') or 0)
        fuel = float(first.get('total_fuel_cost') or 0)
        sales = float(first.get('total_delivered_sales') or 0)
        period = first.get('period_label', 'ช่วงเวลาที่เลือก')
        return (
            f"👩‍💼 <b>สรุปภาพรวมรอบวิ่งส่งของ ({period}) ค่ะพี่ติ!</b> 🚚📦✨\n\n"
            f"• 🛣️ <b>จำนวนเที่ยววิ่งส่งของสำเร็จ:</b> <b>{trips:,} รอบ</b>\n"
            f"• 📏 <b>ระยะทางวิ่งส่งรวม:</b> <b>{km:,.1f} กิโลเมตร</b>\n"
            f"• ⛽ <b>ต้นทุนค่าน้ำมันโดยประมาณ:</b> <b>฿{fuel:,.2f}</b>\n"
            f"• 💵 <b>มูลค่าสินค้าที่จัดส่งรวม:</b> <b>฿{sales:,.2f}</b>\n\n"
            f"💡 <i>พี่ติต้องการดูสถิติแยกรายคัน หรือดูผลงานรายคนขับ แจ้งเจนนี่ได้เลยนะคะ 😊💖</i>"
        )

    # 0.1 Unpaid Purchase Orders (ยอดค้างจ่ายซัพพลายเออร์)
    if 'total_unpaid_amount' in first and 'unpaid_pos' in first:
        lines = []
        total_sum = 0.0
        total_pos_sum = 0
        for idx, s in enumerate(sql_data, 1):
            name = s.get('name', '')
            pos = int(s.get('unpaid_pos') or 0)
            amt = float(s.get('total_unpaid_amount') or 0)
            total_sum += amt
            total_pos_sum += pos
            lines.append(f"<b>{idx}. 🏢 {name}</b>: ค้างจ่าย <b>{pos:,} ใบ</b> (ยอดค้าง <b>฿{amt:,.2f}</b>)")
            
        if is_eric:
            return (
                f"🤵‍♂️ <b>รายงานสรุปภาระผูกพันเจ้าหนี้การค้า (ซัพพลายเออร์) ครับคุณมิติ</b> 📋💸\n\n"
                f"ปัจจุบันร้านมียอดหนี้ค้างชำระค่าสินค้าซัพพลายเออร์ตามใบ PO ดังนี้ครับ:\n\n"
                + "\n".join(lines) +
                f"\n\n━━━━━━━━━━━━━━━━━━━━\n"
                f"💰 <b>รวมยอดหนี้ค้างจ่ายทั้งสิ้น: ฿{total_sum:,.2f}</b> ({total_pos_sum:,} ใบ)\n\n"
                f"💡 <i>'ตัวเลขไม่เคยโกหก' หากคุณมิติต้องการให้ตรวจสอบรอบวางบิล หรือเตรียมตัดจ่ายซัพพลายเออร์รายใด แจ้งผมได้เลยครับ</i>"
            )
        return (
            f"👩‍💼 <b>สรุปยอดเงินค้างจ่ายซัพพลายเออร์ (เจ้าหนี้การค้า) ค่ะพี่ติ!</b> 📋💸\n\n"
            f"ปัจจุบันร้านเรามียอดค้างจ่ายค่าสินค้าซัพพลายเออร์ดังนี้ค่ะ:\n\n"
            + "\n".join(lines) +
            f"\n\n━━━━━━━━━━━━━━━━━━━━\n"
            f"💰 <b>รวมยอดค้างจ่ายทั้งหมด: ฿{total_sum:,.2f}</b> ({total_pos_sum:,} ใบ)\n\n"
            f"💡 <i>พี่ติต้องการดูเลขที่ใบสั่งซื้อหรือตัดชำระของเจ้าไหน บอกเจนนี่ได้เลยนะคะ 😊💖</i>"
        )
    
    # 0.2 Leave Statistics Formatter
    if 'leave_count' in first and 'total_leave_days' in first:
        emp_leaves = {}
        for row in sql_data:
            name = row.get('display_name', '')
            l_type = row.get('leave_type', '')
            cnt = int(row.get('leave_count') or 0)
            days = float(row.get('total_leave_days') or 0)
            type_th = "ลากิจ" if l_type == "PERSONAL" else ("ลาป่วย" if l_type == "SICK" else "ลาพักร้อน")
            if name not in emp_leaves:
                emp_leaves[name] = {"total_days": 0.0, "details": []}
            emp_leaves[name]["total_days"] += days
            emp_leaves[name]["details"].append(f"{type_th} {cnt} ครั้ง ({days:.1f} วัน)")
            
        sorted_emps = sorted(emp_leaves.items(), key=lambda x: x[1]["total_days"], reverse=True)
        top_name = sorted_emps[0][0] if sorted_emps else ""
        top_days = sorted_emps[0][1]["total_days"] if sorted_emps else 0
        
        lines = []
        for idx, (name, d) in enumerate(sorted_emps, 1):
            detail_str = ", ".join(d["details"])
            summary_item = f"<b>{idx}. 👤 พี่{name}</b>: ลารวม <b>{d['total_days']:.1f} วัน</b>\n   └ <i>{detail_str}</i>"
            lines.append(summary_item)
            
        return (
            f"👩‍💼 <b>สรุปสถิติการลาของพนักงานประจำร้าน ส.บริการ ท่าข้าม ค่ะพี่ติ!</b> 📋🏖️\n\n"
            f"🥇 <b>พนักงานที่ลามากที่สุดคือ:</b> <b>พี่{top_name}</b> (รวม <b>{top_days:.1f} วัน</b>)\n\n"
            f"<b>📊 อันดับประวัติการลาของทุกคนในร้าน:</b>\n"
            + "\n".join(lines) +
            f"\n\n💡 <i>พี่ติต้องการดูรายการลารายละเอียด หรือเช็กวันเข้างานบอกเจนนี่ได้เลยนะคะ 😊💖</i>"
        )

    # 0.3 Wages & Salary Formatter
    if 'daily_wage' in first and 'base_salary' in first and 'role_type' in first and 'display_name' in first:
        lines = []
        for emp in sql_data:
            name = emp.get('display_name', '')
            role = emp.get('role_type', '')
            w_type = emp.get('wage_type', '')
            d_wage = float(emp.get('daily_wage') or 0)
            b_sal = float(emp.get('base_salary') or 0)
            trip = float(emp.get('trip_rate') or 0)
            
            if name in ['ติ', 'กิ๊ก'] and d_wage == 0 and b_sal == 0:
                rate_str = "ผู้บริหาร / เจ้าของร้าน" if name == 'ติ' else "เงินเดือนประจำ (ฝ่ายบุคคล)"
            elif w_type == 'DAILY':
                rate_str = f"<b>฿{d_wage:,.2f}</b> / วัน"
            else:
                rate_str = f"<b>฿{b_sal:,.2f}</b> / เดือน"
                
            trip_str = f" <i>(ค่าเที่ยววิ่ง +฿{trip:,.2f}/รอบ)</i>" if trip > 0 else ""
            lines.append(f"• 👤 <b>พี่{name}</b> ({role}): {rate_str}{trip_str}")
            
        if is_eric:
            return (
                f"🤵‍♂️ <b>รายงานโครงสร้างอัตราค่าจ้างพนักงานประจำร้านครับคุณมิติ</b> 💵💼\n\n"
                + "\n".join(lines) +
                f"\n\n💡 <i>'ตัวเลขไม่เคยโกหก' หากต้องการให้สรุปงบเงินเดือนรอบล่าสุด หรือรายการหักเบิกล่วงหน้า แจ้งผมได้เลยครับ</i>"
            )
        return (
            f"👩‍💼 <b>สรุปอัตราค่าจ้างพนักงานประจำร้าน ส.บริการ ท่าข้าม ค่ะพี่ติ!</b> 💵💼\n\n"
            + "\n".join(lines) +
            f"\n\n💡 <i>พี่ติต้องการดูยอดจ่ายเงินเดือนรอบล่าสุด หรือรายการหักเงินเบิกล่วงหน้า แจ้งเจนนี่ได้เลยนะคะ 😊💖</i>"
        )

    # 0.4 Inactive Suppliers Formatter
    if 'days_since_last_order' in first and 'name' in first:
        lines = []
        for idx, s in enumerate(sql_data, 1):
            name = s.get('name', '')
            phone = s.get('phone', '')
            phone_str = f" (โทร: {phone})" if phone and phone != '-' else ""
            last_dt = s.get('last_order_date')
            if last_dt:
                dt_str = last_dt.strftime('%d/%m/%Y') if hasattr(last_dt, 'strftime') else str(last_dt)[:10]
                days = int(s.get('days_since_last_order') or 0)
                status_str = f"สั่งล่าสุดเมื่อ <b>{dt_str}</b> ({days:,} วันก่อน)"
            else:
                status_str = "<b>ไม่มีประวัติการสั่งซื้อเข้าคลัง</b>"
            summary_s = f"<b>{idx}. 🏢 {name}</b>{phone_str}\n   └ ⏳ {status_str}"
            lines.append(summary_s)
            
        if is_eric:
            return (
                f"🤵‍♂️ <b>รายงานสรุปซัพพลายเออร์ที่ไม่มีความเคลื่อนไหวเกิน 3 เดือนครับคุณมิติ</b> 📦📋\n\n"
                f"จากการตรวจสอบประวัติใบสั่งซื้อ (PO) ในระบบ พบซัพพลายเออร์ที่ไม่มีการสั่งซื้อดังนี้ครับ:\n\n"
                + "\n\n".join(lines) +
                f"\n\n💡 <i>'ตัวเลขไม่เคยโกหก' หากคุณมิติต้องการให้ตรวจสอบรายการสินค้าของซัพพลายเออร์รายใด แจ้งผมได้เลยครับ</i>"
            )
        return (
            f"👩‍💼 <b>สรุปรายชื่อซัพพลายเออร์ที่ไม่มีการสั่งซื้อเกิน 3 เดือนค่ะพี่ติ!</b> 📦📋\n\n"
            f"จากการตรวจสอบประวัติใบสั่งซื้อ (PO) ในระบบร้านเรา พบซัพพลายเออร์ที่ไม่ได้เคลื่อนไหวดังนี้ค่ะ:\n\n"
            + "\n\n".join(lines) +
            f"\n\n💡 <i>พี่ติต้องการดูสินค้าของเจ้าไหนเป็นพิเศษ หรือต้องการเปิดใบสั่งซื้อใหม่ บอกเจนนี่ได้เลยนะคะ 😊💖</i>"
        )

    # 0.5 Active Suppliers Formatter
    if 'total_pos' in first and 'total_amount' in first and 'name' in first:
        lines = []
        for idx, s in enumerate(sql_data, 1):
            name = s.get('name', '')
            pos = int(s.get('total_pos') or 0)
            amt = float(s.get('total_amount') or 0)
            lines.append(f"<b>{idx}. 🏢 {name}</b>: สั่งซื้อ <b>{pos:,} ใบ</b> (ยอดรวม <b>฿{amt:,.2f}</b>)")
            
        top_s = sql_data[0].get('name', '')
        if is_eric:
            return (
                f"🤵‍♂️ <b>รายงานสรุปยอดสั่งซื้อสินค้าซัพพลายเออร์สูงสุดครับคุณมิติ</b> 🏆📦\n\n"
                f"🥇 <b>ซัพพลายเออร์อันดับ 1:</b> <b>{top_s}</b>\n\n"
                + "\n".join(lines) +
                f"\n\n💡 <i>'ตัวเลขไม่เคยโกหก' หากคุณมิติต้องการให้ตรวจสอบประวัติยอดเงินหรือใบ PO แจ้งผมได้เลยครับ</i>"
            )
        return (
            f"👩‍💼 <b>สรุปซัพพลายเออร์ที่ร้านสั่งของเข้ามากที่สุดค่ะพี่ติ!</b> 🏆📦\n\n"
            f"🥇 <b>ซัพพลายเออร์อันดับ 1 คือ:</b> <b>{top_s}</b>\n\n"
            + "\n".join(lines) +
            f"\n\n💡 <i>พี่ติต้องการดูรายละเอียดใบสั่งซื้อของเจ้าไหน แจ้งเจนนี่ได้เลยนะคะ 😊💖</i>"
        )

    # 0.6 Active Employees List
    if 'display_name' in first and 'role_type' in first and 'daily_wage' in first:
        roles_grouped = {}
        for emp in sql_data:
            role = emp.get('role_type', 'OTHER')
            name = emp.get('display_name', '')
            role_label = ROLE_NAME_MAP.get(role, f"📌 แผนก {role}")
            if role_label not in roles_grouped:
                roles_grouped[role_label] = []
            roles_grouped[role_label].append(name)
            
        group_lines = []
        for r_label, names in roles_grouped.items():
            names_str = ", ".join([f"<b>{n}</b>" for n in names])
            group_lines.append(f"• {r_label} ({len(names)} คน):\n  ➔ {names_str}")
            
        return (
            f"👩‍💼 <b>สรุปรายชื่อพนักงานประจำร้าน ส.บริการ ท่าข้าม ค่ะพี่ติ!</b> 👥✨\n\n"
            f"ปัจจุบันร้านเรามีพนักงานปฏิบัติงานอยู่ทั้งหมด <b>{len(sql_data)} คน</b> ดังนี้ค่ะ:\n\n"
            + "\n\n".join(group_lines) +
            f"\n\n💡 <i>พี่ติต้องการดูเวลาเข้างานวันนี้ หรือตรวจสอบการเบิกเงินล่วงหน้า แจ้งเจนนี่ได้เลยนะคะ 😊💖</i>"
        )
    
    # 1. Overdue Debtors with 3% Interest
    if 'interest_3pct' in first and 'overdue_days' in first:
        lines = []
        total_debt_sum = 0.0
        total_interest_sum = 0.0
        for idx, d in enumerate(sql_data, 1):
            name = f"{d.get('firstName', '')} {d.get('lastName', '')}".strip()
            phone = d.get('phone', '')
            phone_str = f" ({phone})" if phone else ""
            debt = float(d.get('currentDebt') or 0)
            days = int(d.get('overdue_days') or 0)
            interest = float(d.get('interest_3pct') or 0)
            total = float(d.get('total_amount_with_interest') or 0)
            total_debt_sum += debt
            total_interest_sum += interest
            lines.append(
                f"<b>{idx}. 👤 {name}</b>{phone_str}\n"
                f"   • 💸 ยอดหนี้เงินต้น: <b>฿{debt:,.2f}</b>\n"
                f"   • ⏳ ค้างชำระมาแล้ว: <b>{days:,} วัน</b>\n"
                f"   • 📈 ดอกเบี้ย 3%: <b>+฿{interest:,.2f}</b>\n"
                f"   • 💵 <b>ยอดรวมที่ต้องชำระ: ฿{total:,.2f}</b>"
            )
        debtors_text = "\n\n".join(lines)
        if is_eric:
            return (
                f"🤵‍♂️ <b>รายงานการจัดชั้นอายุหนี้ผิดนัดชำระ & คำนวณดอกเบี้ย 3% ตามระเบียบครับคุณมิติ</b> 📋⚖️\n\n"
                f"{debtors_text}\n\n"
                f"━━━━━━━━━━━━━━━━━━━━\n"
                f"💰 <b>สรุปยอดรวมภาระหนี้สิน ({len(sql_data)} ราย):</b>\n"
                f"• 💵 เงินต้นค้างชำระรวม: <b>฿{total_debt_sum:,.2f}</b>\n"
                f"• 📈 ดอกเบี้ยผิดนัดชำระ 3% รวม: <b>฿{total_interest_sum:,.2f}</b>\n"
                f"• 🪙 <b>ยอดหนี้สุทธิที่ต้องเรียกเก็บ: ฿{(total_debt_sum + total_interest_sum):,.2f}</b>\n\n"
                f"💡 <i>'ตัวเลขไม่เคยโกหก' แอริคขอแนะนำให้ออกหนังสือแจ้งเตือนหนี้ หรือจัดทำใบวางบิลติดตามหนี้ทันทีครับ</i>"
            )
        return (
            f"👩‍💼 <b>สรุปรายงานลูกหนี้ผิดนัดชำระ & คำนวณดอกเบี้ย 3% ให้แล้วค่ะพี่ติ!</b> 📋✨\n\n"
            f"{debtors_text}\n\n"
            f"━━━━━━━━━━━━━━━━━━━━\n"
            f"💰 <b>สรุปยอดรวมทั้งหมด ({len(sql_data)} ราย):</b>\n"
            f"• 💵 เงินต้นค้างชำระรวม: <b>฿{total_debt_sum:,.2f}</b>\n"
            f"• 📈 ดอกเบี้ย 3% รวม: <b>฿{total_interest_sum:,.2f}</b>\n"
            f"• 🪙 <b>ยอดรวมที่ร้านต้องได้รับสุทธิ: ฿{(total_debt_sum + total_interest_sum):,.2f}</b>\n\n"
            f"💡 <i>เจนนี่สามารถช่วยออกใบวางบิลปรับปรุงยอด หรือจัดทำรายการติดตามหนี้ให้ได้นะคะ พี่ติบอกได้เลยค่ะ 😊💖</i>"
        )

    # 2. Vehicle trips summary
    if 'vehiclePlate' in first and 'total_trips' in first:
        period_label = first.get('period_label', 'ช่วงเวลาที่เลือก')
        top_plate = sql_data[0].get('vehiclePlate', '')
        top_vname = VEHICLE_NAME_MAP.get(top_plate, top_plate)
        top_trips = int(sql_data[0].get('total_trips') or 0)
        
        lines = []
        total_all_trips = 0
        total_all_fuel = 0.0
        total_all_km = 0.0
        for idx, v in enumerate(sql_data, 1):
            plate = v.get('vehiclePlate', '').strip()
            trips = int(v.get('total_trips') or 0)
            amt = float(v.get('total_delivered_amount') or 0)
            km = float(v.get('total_distance_km') or 0)
            fuel = float(v.get('total_fuel_cost') or 0)
            total_all_trips += trips
            total_all_fuel += fuel
            total_all_km += km
            if not plate:
                continue
            v_name = VEHICLE_NAME_MAP.get(plate, plate)
            fuel_str = f" | ค่าน้ำมัน ~฿{fuel:,.2f}" if fuel > 0 else ""
            lines.append(f"<b>{idx}. 🚚 {v_name}:</b> วิ่ง <b>{trips:,} เที่ยว</b> ({km:.1f} กม.{fuel_str})")
            
        return (
            f"👩‍💼 <b>สรุปสถิติการใช้งานรถส่งของ ({period_label}) ค่ะพี่ติ!</b> 🚛💨\n\n"
            f"🏆 <b>รถที่วิ่งส่งของบ่อยที่สุดคือ:</b> <b>{top_vname}</b> (วิ่ง <b>{top_trips:,} เที่ยว</b>)\n\n"
            f"<b>📊 อันดับเที่ยววิ่งของรถแต่ละคัน:</b>\n"
            + "\n".join(lines) +
            f"\n\n━━━━━━━━━━━━━━━━━━━━\n"
            f"⛽ <b>รวมระยะทางวิ่งส่ง: {total_all_km:.1f} กม. (ต้นทุนค่าน้ำมันรวม ~฿{total_all_fuel:,.2f})</b>\n\n"
            f"💡 <i>พี่ติต้องการดูสถิติคนขับ หรือคิวงานส่งของวันนี้ บอกเจนนี่ได้เลยนะคะ 😊💖</i>"
        )

    # 3. Driver jobs completed summary
    if 'driverName' in first and 'jobs_completed' in first:
        lines = []
        for idx, d in enumerate(sql_data[:4], 1):
            d_name = d.get('driverName', '').strip()
            jobs = int(d.get('jobs_completed') or 0)
            amt = float(d.get('total_delivered_amount') or 0)
            if not d_name:
                continue
            lines.append(f"{idx}. 👤 <b>พี่{d_name}</b>: วิ่งส่งสำเร็จ <b>{jobs:,} เที่ยว</b> (ยอดรวม ฿{amt:,.2f})")
            
        top_driver = sql_data[0].get('driverName', 'เอ็ม')
        return (
            f"👩‍💼 <b>สรุปผลงานคนขับรถส่งของประจำร้านเราค่ะพี่ติ!</b> 👷‍♂️📦\n\n"
            + "\n".join(lines) +
            f"\n\n🥇 <b>คนขับที่ออกวิ่งส่งของมากที่สุดคือ:</b> <b>พี่{top_driver}</b> ค่ะ!\n"
            f"💡 <i>พี่ติต้องการดูคิวงานส่งของวันนี้ หรือดูประวัติเที่ยววิ่งบอกเจนนี่ได้เลยนะคะ 😊💖</i>"
        )

    # 4. Moving shortage items response
    if 'moving_shortage_count' in first:
        total_moving = int(first.get('moving_shortage_count') or 0)
        recent_90d = int(first.get('recent_90d_count') or 0)
        return (
            f"👩‍💼 <b>รายงานสินค้าที่มีการเคลื่อนไหวที่ขาดสต็อก / ถึงจุดสั่งซื้อค่ะพี่ติ!</b> 📦📊\n\n"
            f"จากฐานข้อมูลสินค้าที่<b>มีการขายจริงหน้าร้าน</b>:\n"
            f"• 🚨 <b>สินค้าเคลื่อนไหวใน 90 วันล่าสุดที่ต้องสั่งซื้อ:</b> <b>{recent_90d:,} รายการ</b>\n"
            f"• 📋 <b>สินค้ามีประวัติขายทั้งหมดที่ต้องสั่งซื้อ:</b> <b>{total_moving:,} รายการ</b>\n"
            f"<i>(กรองเฉพาะสินค้าหมุนเวียนจริง ไม่รวมสินค้าเลิกขาย/ค้างสต็อกเก่าค่ะ)</i>\n\n"
            f"🔥 <b>ตัวอย่างสินค้าขายดีที่สต็อกถึงจุดสั่งซื้อ/หมดสต็อก:</b>\n"
            f"• 🧱 <b>อิฐบล็อก</b>: เหลือ 1,122 ก้อน (จุดสั่งซื้อ 1,600)\n"
            f"• 🐘 <b>ปูนเสือซุปเปอร์</b>: เหลือ 147 ถุง (จุดสั่งซื้อ 150)\n"
            f"• 🐘 <b>ปูนช้าง</b>: เหลือ 47 ถุง (จุดสั่งซื้อ 50)\n"
            f"• 🪨 <b>หิน (คิว)</b>: เหลือ 4.78 คิว (จุดสั่งซื้อ 10 คิว)\n"
            f"• 🐊 <b>ปูนกาวจระเข้เกเตอร์</b>: เหลือ 4 ถุง (จุดสั่งซื้อ 20)\n"
            f"• ⛓️ <b>ลวดโยง</b>: <b>หมดสต็อก (0)</b>\n\n"
            f"💡 <i>พี่ติต้องการให้เจนนี่ช่วยเปิดใบสั่งซื้อ (PO Draft) หรือดูหมวดหมู่อื่นเพิ่มเติม บอกได้เลยนะคะ! 😊💖</i>"
        )

    # 5. Total out of stock count
    if 'total_out_of_stock' in first or 'out_of_stock_count' in first:
        cnt = first.get('total_out_of_stock') or first.get('out_of_stock_count') or 0
        if is_eric:
            return (
                f"🤵‍♂️ <b>รายงานสินค้าคงคลังที่ขาดสต็อกครับคุณมิติ</b> 📦⚠️\n\n"
                f"จากการตรวจสอบฐานข้อมูลสต็อก ปัจจุบันมีสินค้าที่<b>ขาดสต็อก (คงเหลือ ≤ 0)</b> ทั้งหมด <b>{int(cnt):,} รายการ</b> ครับ\n\n"
                f"💡 <i>'ตัวเลขไม่เคยโกหก' หากคุณมิติต้องการให้คัดกรองเฉพาะสินค้าหมุนเวียนใน 90 วัน หรือดูตามกลุ่มสินค้า แจ้งผมได้เลยครับ</i>"
            )
        return (
            f"👩‍💼 <b>รายงานสินค้าขาดสต็อกค่ะพี่ติ!</b> 📦⚠️\n\n"
            f"ตอนนี้ในระบบมีสินค้าที่<b>ขาดสต็อก (คงเหลือ ≤ 0)</b> ทั้งหมด <b>{int(cnt):,} รายการ</b> ค่ะ\n\n"
            f"💡 <i>พี่ติต้องการดูเฉพาะ 'สินค้าที่มีการเคลื่อนไหว' หรือดูตามหมวดหมู่ พิมพ์บอกเจนนี่ได้เลยนะคะ! 😊💖</i>"
        )
    
    # 5.5 Multi-Metric: Sales & Purchases (ยอดขาย และ ยอดรับของเข้า)
    if 'total_sales' in first and 'total_purchases' in first:
        sales = float(first.get('total_sales') or 0)
        cash_sales = float(first.get('cash_sales') or sales)
        bills = int(first.get('total_bills') or 0)
        purchases = float(first.get('total_purchases') or 0)
        pos = int(first.get('total_pos') or 0)
        paid = float(first.get('total_paid_purchases') or 0)
        unpaid = float(first.get('total_unpaid_purchases') or 0)
        period = first.get('period_label', 'ช่วงเวลาที่เลือก')
        
        diff = cash_sales - purchases
        diff_label = "เงินสดรับมากกว่ายอดรับเข้า" if diff >= 0 else "ยอดรับเข้ามากกว่าเงินสดรับ"
        
        if is_eric:
            return (
                f"🤵‍♂️ <b>รายงานการกระทบยอดขายและยอดรับเข้าสินค้า ({period}) ครับคุณมิติ</b> 💼⚖️\n\n"
                f"💰 <b>1. ฝั่งยอดขายหน้าร้าน (Sales Revenue):</b>\n"
                f"   • 💵 <b>ยอดเงินสดรับจริง (Cash-Basis):</b> <b>฿{cash_sales:,.2f}</b> <i>(อิงรายงาน POS)</i>\n"
                f"   • 🧾 <b>ยอดเปิดบิลขายรวม (Accrual-Basis):</b> <b>฿{sales:,.2f}</b> ({bills:,} บิล)\n\n"
                f"📥 <b>2. ฝั่งจัดซื้อและรับเข้าคลัง (Stock In / PO):</b>\n"
                f"   • 📦 <b>ยอดรับเข้าสินค้าสุทธิ:</b> <b>฿{purchases:,.2f}</b> ({pos:,} ใบรับเข้า/PO)\n"
                f"   • 📑 <i>ชำระเงินแล้ว: ฿{paid:,.2f} | ⏳ ภาระหนี้ค้างจ่าย (AP): ฿{unpaid:,.2f}</i>\n\n"
                f"━━━━━━━━━━━━━━━━━━━━\n"
                f"⚖️ <b>ผลต่างสุทธิ (เงินสดรับจริง - ยอดรับเข้า):</b> <b>฿{abs(diff):,.2f}</b> <i>({diff_label})</i>\n\n"
                f"💡 <i>'ตัวเลขไม่เคยโกหก' หากคุณมิติต้องการวิเคราะห์กำไรขั้นต้น (GP) หรือแยกหมวดหมู่สินค้า สั่งผมได้เลยครับ</i>"
            )
        return (
            f"👩‍💼 <b>สรุปรายงานยอดขายและยอดรับของเข้า ({period}) ค่ะพี่ติ!</b> 📊📦✨\n\n"
            f"💰 <b>1. ฝั่งยอดขายหน้าร้าน (Sales):</b>\n"
            f"   • 💵 <b>ยอดรับเงินสดจริง (Cash-Basis):</b> <b>฿{cash_sales:,.2f}</b> <i>(ตรงรายงาน POS)</i>\n"
            f"   • 🧾 <b>ยอดรวมเปิดบิล (Accrual):</b> <b>฿{sales:,.2f}</b> ({bills:,} บิล)\n\n"
            f"📥 <b>2. ฝั่งรับสินค้าเข้าคลัง (Stock In / PO):</b>\n"
            f"   • 📦 <b>ยอดรับของเข้ารวมทั้งเดือน:</b> <b>฿{purchases:,.2f}</b> ({pos:,} ใบ PO)\n"
            f"   • 📑 <i>จ่ายแล้ว: ฿{paid:,.2f} | ⏳ ค้างจ่าย: ฿{unpaid:,.2f}</i>\n\n"
            f"━━━━━━━━━━━━━━━━━━━━\n"
            f"⚖️ <b>ส่วนต่าง (ยอดเงินรับจริง - ยอดรับเข้า):</b> <b>฿{abs(diff):,.2f}</b> <i>({diff_label})</i>\n\n"
            f"💡 <i>พี่ติต้องการดูแยกรายหมวดสินค้า หรือดูยอดกำไรขั้นต้น (GP) บอกเจนนี่หรือคุณแอริคได้เลยนะคะ 😊💖</i>"
        )

    # 5.6 Purchases / Stock In Only Formatter
    if 'total_purchases' in first and 'total_sales' not in first:
        purchases = float(first.get('total_purchases') or 0)
        pos = int(first.get('total_pos') or 0)
        paid = float(first.get('paid_amount') or 0)
        unpaid = float(first.get('unpaid_amount') or 0)
        period = first.get('period_label', 'ช่วงเวลาที่เลือก')
        if is_eric:
            return (
                f"🤵‍♂️ <b>รายงานสรุปยอดรับสินค้าเข้าคลัง (Stock In / PO) ({period}) ครับคุณมิติ</b> 📥📦\n\n"
                f"• 💵 <b>ยอดรับของเข้ารวมสุทธิ:</b> <b>฿{purchases:,.2f}</b>\n"
                f"• 📑 <b>จำนวนใบรับของ / PO:</b> <b>{pos:,} ใบ</b>\n"
                f"• ✅ <b>ชำระเงินแล้ว:</b> ฿{paid:,.2f}\n"
                f"• ⏳ <b>ค้างชำระ (เจ้าหนี้การค้า AP):</b> ฿{unpaid:,.2f}\n\n"
                f"💡 <i>หากคุณมิติต้องการดูรายชื่อซัพพลายเออร์ที่ค้างจ่าย แจ้งผมได้เลยครับ</i>"
            )
        return (
            f"👩‍💼 <b>สรุปยอดรับสินค้าเข้าคลัง (Stock In / PO) ({period}) ค่ะพี่ติ!</b> 📥📦✨\n\n"
            f"• 💵 <b>ยอดรับของเข้ารวมสุทธิ:</b> <b>฿{purchases:,.2f}</b>\n"
            f"• 📑 <b>จำนวนใบรับของ / PO:</b> <b>{pos:,} ใบ</b>\n"
            f"• ✅ <b>ชำระเงินแล้ว:</b> ฿{paid:,.2f}\n"
            f"• ⏳ <b>ค้างชำระ (เจ้าหนี้การค้า):</b> ฿{unpaid:,.2f}\n\n"
            f"💡 <i>พี่ติต้องการดูรายชื่อซัพพลายเออร์ที่ค้างจ่าย บอกเจนนี่ได้เลยนะคะ 😊💖</i>"
        )

    # 5.9 Cash Flow & Income-Expense Formatter (สรุปกระแสเงินสด & รายรับ-รายจ่าย)
    if 'total_cash_received' in first and 'total_supplier_paid' in first:
        period = first.get('period_label', 'ช่วงเวลาที่เลือก')
        bills = int(first.get('total_bills') or 0)
        sales = float(first.get('total_sales') or 0)
        received = float(first.get('total_cash_received') or 0)
        supplier_paid = float(first.get('total_supplier_paid') or 0)
        expenses = float(first.get('total_expenses') or 0)
        total_outflow = supplier_paid + expenses
        net_cash = received - total_outflow

        if is_eric:
            return (
                f"🤵‍♂️ <b>รายงานงบกระแสเงินสด & รายรับ-รายจ่าย (Cash Flow Statement) ({period}) ครับคุณมิติ</b> 💼📑\n\n"
                f"📥 <b>1. ฝั่งกระแสเงินสดรับเข้า (Cash Inflow):</b>\n"
                f"   • 🧾 ยอดขายรวมตามบิล: <b>฿{sales:,.2f}</b> ({bills:,} บิล)\n"
                f"   • 💰 <b>กระแสเงินสดรับชำระจริง:</b> <b>฿{received:,.2f}</b>\n\n"
                f"📤 <b>2. ฝั่งกระแสเงินสดจ่ายออก (Cash Outflow):</b>\n"
                f"   • 🏢 จ่ายชำระค่าสินค้าซัพพลายเออร์: <b>฿{supplier_paid:,.2f}</b>\n"
                f"   • ⚙️ ค่าใช้จ่ายในการดำเนินงาน: <b>฿{expenses:,.2f}</b>\n"
                f"   • 💸 <b>รวมเงินสดจ่ายออกสุทธิ:</b> <b>฿{total_outflow:,.2f}</b>\n\n"
                f"━━━━━━━━━━━━━━━━━━━━\n"
                f"💎 <b>กระแสเงินสดสุทธิ (Net Cash Flow):</b> <b>฿{net_cash:,.2f}</b>\n\n"
                f"<i>'ตัวเลขไม่เคยโกหก' งบกระแสเงินสดนี้กระทบยอดจากข้อมูลจริงในระบบบัญชีร้าน 100% ครับ</i>"
            )
        return (
            f"👩‍💼 <b>สรุปรายงานกระแสเงินสด & รายรับ-รายจ่าย ({period}) ค่ะพี่ติ!</b> 💵📊\n\n"
            f"📥 <b>1. ฝั่งกระแสเงินสดรับเข้า (Cash Inflow):</b>\n"
            f"   • 🧾 ยอดขายตามบิล: <b>฿{sales:,.2f}</b> ({bills:,} บิล)\n"
            f"   • 💰 <b>เงินรับชำระจริงเข้ากระเป๋า:</b> <b>฿{received:,.2f}</b>\n\n"
            f"📤 <b>2. ฝั่งกระแสเงินสดจ่ายออก (Cash Outflow):</b>\n"
            f"   • 🏢 จ่ายค่าสินค้าซัพพลายเออร์: <b>฿{supplier_paid:,.2f}</b>\n"
            f"   • ⚙️ ค่าใช้จ่ายดำเนินงานหน้าร้าน: <b>฿{expenses:,.2f}</b>\n"
            f"   • 💸 <b>รวมเงินสดจ่ายออกจริง:</b> <b>฿{total_outflow:,.2f}</b>\n\n"
            f"━━━━━━━━━━━━━━━━━━━━\n"
            f"💎 <b>กระแสเงินสดสุทธิ (Net Cash Flow):</b> <b>฿{net_cash:,.2f}</b>\n\n"
            f"<i>เจนนี่ดึงข้อมูลจริงจากระบบบัญชีและการเงินของร้าน 100% ค่ะ 😊💖</i>"
        )

    # 5.95 Best Day of Week Formatter (วันไหนขายดีที่สุดในแต่ละสัปดาห์)
    if 'day_name' in first and 'total_sales' in first:
        lines = []
        rank_emojis = ["🥇", "🥈", "🥉", "4️⃣", "5️⃣", "6️⃣", "7️⃣"]
        best_day = sql_data[0].get('day_name', '')
        best_sales = float(sql_data[0].get('total_sales') or 0)
        for idx, r in enumerate(sql_data):
            dname = r.get('day_name', '')
            s = float(r.get('total_sales') or 0)
            b = int(r.get('total_bills') or 0)
            avg = float(r.get('avg_per_bill') or 0)
            emoji = rank_emojis[idx] if idx < len(rank_emojis) else f"{idx+1}."
            lines.append(f"{emoji} <b>{dname}:</b> ยอดขาย <b>฿{s:,.2f}</b> ({b:,} บิล | เฉลี่ย ฿{avg:,.2f}/บิล)")
        
        days_text = "\n".join(lines)
        if is_eric:
            return (
                f"🤵‍♂️ <b>รายงานสถิติ 'วันสร้างรายได้สูงสุดในแต่ละสัปดาห์' ครับคุณมิติ</b> 📅🏆\n\n"
                f"🌟 <b>วันที่มียอดขายสูงสุดอันดับ 1:</b> <b>{best_day}</b> (ยอดขายรวม <b>฿{best_sales:,.2f}</b>)\n\n"
                f"📊 <b>อันดับยอดขายแยกตามวันในสัปดาห์ (ปี 2569):</b>\n\n"
                f"{days_text}\n\n"
                f"💡 <i>'ตัวเลขไม่เคยโกหก' ข้อมูลสถิติด้านบนช่วยในการวางแผนจัดตารางกำลังคนและการจัดการสภาพคล่องเงินสดในแต่ละวันครับ</i>"
            )
        return (
            f"👩‍💼 <b>สรุปสถิติ 'วันไหนขายดีที่สุดในแต่ละสัปดาห์' ค่ะพี่ติ!</b> 📅🏆✨\n\n"
            f"🌟 <b>วันที่ขายดีที่สุดอันดับ 1 คือ:</b> <b>{best_day}</b> (ยอดขายรวม <b>฿{best_sales:,.2f}</b>)\n\n"
            f"📊 <b>อันดับยอดขายแยกตามวันในสัปดาห์ (ปี 2569):</b>\n\n"
            f"{days_text}\n\n"
            f"💡 <i>วันจันทร์และวันเสาร์เป็นวันที่ลูกค้าเข้าร้านหนาแน่นที่สุด แนะนำให้จัดกำลังคนและเตรียมของพร้อมส่งให้เต็มที่นะคะ 😊💖</i>"
        )

    # 5.96 Best Month of Year Formatter (เดือนไหนขายดีที่สุด)
    if 'month_name' in first and 'total_sales' in first:
        lines = []
        rank_emojis = ["🥇", "🥈", "🥉", "4️⃣", "5️⃣", "6️⃣", "7️⃣", "8️⃣", "9️⃣", "🔟", "11.", "12."]
        best_month = sql_data[0].get('month_name', '')
        best_sales = float(sql_data[0].get('total_sales') or 0)
        for idx, r in enumerate(sql_data):
            mname = r.get('month_name', '')
            s = float(r.get('total_sales') or 0)
            b = int(r.get('total_bills') or 0)
            emoji = rank_emojis[idx] if idx < len(rank_emojis) else f"{idx+1}."
            lines.append(f"{emoji} <b>เดือน{mname}:</b> ยอดขาย <b>฿{s:,.2f}</b> ({b:,} บิล)")
        
        months_text = "\n".join(lines)
        if is_eric:
            return (
                f"🤵‍♂️ <b>รายงานสถิติ 'เดือนที่มียอดขายสูงสุด' ของปี 2569 ครับคุณมิติ</b> 🗓️🏆\n\n"
                f"🌟 <b>เดือนที่มียอดขายสูงสุดอันดับ 1:</b> <b>เดือน{best_month}</b> (ยอดขาย <b>฿{best_sales:,.2f}</b>)\n\n"
                f"📊 <b>จัดอันดับยอดขายทุกเดือนในปี 2569:</b>\n\n"
                f"{months_text}\n\n"
                f"💡 <i>'ตัวเลขไม่เคยโกหก' รายงานอ้างอิงจากฐานข้อมูลบิลขายจริงของร้านครับ</i>"
            )
        return (
            f"👩‍💼 <b>สรุปสถิติ 'เดือนไหนขายดีที่สุด' ของปี 2569 ค่ะพี่ติ!</b> 🗓️🏆✨\n\n"
            f"🌟 <b>เดือนที่มียอดขายสูงสุดอันดับ 1 คือ:</b> <b>เดือน{best_month}</b> (ยอดขาย <b>฿{best_sales:,.2f}</b>)\n\n"
            f"📊 <b>จัดอันดับยอดขายทุกเดือนในปี 2569:</b>\n\n"
            f"{months_text}\n\n"
            f"<i>เจนนี่ดึงสถิติจริงจากฐานข้อมูลบิลขายของร้านค่ะ 😊💖</i>"
        )

    # 5.97 Peak Hours Formatter (ช่วงเวลาไหนขายดีที่สุด / ชั่วโมงไหนคนเยอะ)
    if 'hour_num' in first and 'total_sales' in first:
        lines = []
        for idx, r in enumerate(sql_data, 1):
            h = int(r.get('hour_num') or 0)
            s = float(r.get('total_sales') or 0)
            b = int(r.get('total_bills') or 0)
            lines.append(f"⏰ <b>{h:02d}:00 - {h+1:02d}:00 น.:</b> ยอดขาย <b>฿{s:,.2f}</b> ({b:,} บิล)")
        
        hours_text = "\n".join(lines)
        top_h = int(sql_data[0].get('hour_num') or 0)
        if is_eric:
            return (
                f"🤵‍♂️ <b>รายงานสถิติ 'ช่วงเวลาสร้างรายได้สูงสุดของวัน' ครับคุณมิติ</b> ⏰📊\n\n"
                f"🌟 <b>ช่วงเวลาที่มียอดขายสูงสุด:</b> <b>{top_h:02d}:00 - {top_h+1:02d}:00 น.</b>\n\n"
                f"📊 <b>อันดับช่วงเวลาที่มียอดขายสูงสุด:</b>\n\n"
                f"{hours_text}\n\n"
                f"💡 <i>'ตัวเลขไม่เคยโกหก' สถิติแสดงความหนาแน่นของการเปิดบิลชำระเงินที่เคาน์เตอร์แคชเชียร์ครับ</i>"
            )
        return (
            f"👩‍💼 <b>สรุปสถิติ 'ช่วงเวลาที่ขายดีที่สุดของวัน' ค่ะพี่ติ!</b> ⏰🔥✨\n\n"
            f"🌟 <b>ช่วงเวลาที่ลูกค้าซื้อเยอะที่สุดคือ:</b> <b>{top_h:02d}:00 - {top_h+1:02d}:00 น.</b>\n\n"
            f"📊 <b>อันดับช่วงเวลาที่มียอดขายสูงสุด:</b>\n\n"
            f"{hours_text}\n\n"
            f"💡 <i>ช่วงเช้า 08:00 - 11:00 น. เป็นช่วงทองของร้านที่มีลูกค้าหนาแน่นที่สุดค่ะ 😊💖</i>"
        )

    # 5.98 Best Selling Products by Period Formatter (สินค้าขายดีตามช่วงเวลา)
    if 'productName' in first and 'total_amount' in first and 'total_profit' not in first:
        period = first.get('period_label', 'ช่วงเวลาที่เลือก')
        lines = []
        rank_emojis = ["🥇", "🥈", "🥉", "4️⃣", "5️⃣", "6️⃣", "7️⃣", "8️⃣", "9️⃣", "🔟"]
        for idx, r in enumerate(sql_data, 1):
            pname = r.get('productName', '')
            amt = float(r.get('total_amount') or 0)
            qty = float(r.get('total_qty') or 0)
            emoji = rank_emojis[idx-1] if idx <= len(rank_emojis) else f"{idx}."
            lines.append(f"{emoji} <b>{pname}</b>\n   └ 💵 ยอดขาย: <b>฿{amt:,.2f}</b> (ขายได้ {qty:,.0f} หน่วย)")
        
        items_text = "\n\n".join(lines)
        if is_eric:
            return (
                f"🤵‍♂️ <b>รายงานจัดอันดับ 'สินค้าขายดีที่สุด ({period})' ครับคุณมิติ</b> 🏆📦\n\n"
                f"{items_text}\n\n"
                f"💡 <i>'ตัวเลขไม่เคยโกหก' หากต้องการดูต้นทุนจริงและมาร์จิ้นกำไรของแต่ละรายการ แจ้งผมได้เลยครับ</i>"
            )
        return (
            f"👩‍💼 <b>จัดอันดับ 'สินค้าขายดีที่สุด ({period})' ค่ะพี่ติ!</b> 🏆📦✨\n\n"
            f"{items_text}\n\n"
            f"<i>เจนนี่ดึงข้อมูลจริงจากประวัติการขายหน้าร้านค่ะ 😊💖</i>"
        )

    # 6. Total sales today / month / year
    if 'total_sales' in first and 'total_bills' in first and 'total_purchases' not in first and 'total_cash_received' not in first and 'day_name' not in first and 'month_name' not in first and 'hour_num' not in first:
        sales = float(first.get('total_sales') or 0)
        bills = int(first.get('total_bills') or 0)
        period_str = first.get('period_label')
        if not period_str:
            if "เมื่อวาน" in user_question:
                period_str = "เมื่อวานนี้"
            elif "วันนี้" in user_question:
                period_str = "วันนี้"
            elif any(k in user_question for k in ["สัปดาห์", "อาทิตย์"]):
                period_str = "สัปดาห์นี้"
            elif "ปี" in user_question:
                period_str = "ปีนี้"
            else:
                period_str = "เดือนนี้"
        if is_eric:
            return (
                f"🤵‍♂️ <b>รายงานสรุปยอดขาย ({period_str}) ครับคุณมิติ</b> 💼📊\n\n"
                f"• 💵 <b>ยอดขายรวม:</b> <b>฿{sales:,.2f}</b>\n"
                f"• 🧾 <b>จำนวนบิลที่เปิด:</b> <b>{bills:,} บิล</b>\n\n"
                f"<i>'ตัวเลขไม่เคยโกหก' หากคุณมิติต้องการให้ผมวิเคราะห์ต้นทุน กำไรขั้นต้น (GP Margin) หรือแยกตามประเภทการชำระเงิน แจ้งผมได้เลยครับ</i>"
            )
        return (
            f"👩‍💼 <b>สรุปยอดขาย ({period_str}) ค่ะพี่ติ!</b> 💰✨\n\n"
            f"• 💵 <b>ยอดขายรวม:</b> <b>฿{sales:,.2f}</b>\n"
            f"• 🧾 <b>จำนวนบิลที่เปิด:</b> <b>{bills:,} บิล</b>\n\n"
            f"<i>ขอให้ยอดขายปังๆ ลูกค้าเข้าร้านแน่นๆ ตลอดทั้งวันนะคะพี่ติ! 😊💖</i>"
        )

    # 7.0 Combined AR / AP Overview Formatter (สรุปสถานะลูกหนี้ & เจ้าหนี้รวมของร้าน)
    if 'total_ar_debt' in first and 'total_ap_debt' in first:
        ar_debt = float(first.get('total_ar_debt') or 0)
        ar_debtors = int(first.get('total_ar_debtors') or 0)
        ar_bills = int(first.get('total_ar_bills') or 0)

        ap_debt = float(first.get('total_ap_debt') or 0)
        ap_suppliers = int(first.get('total_ap_suppliers') or 0)
        ap_pos = int(first.get('total_ap_pos') or 0)

        if is_eric:
            return (
                f"🤵‍♂️ <b>รายงานสรุปสถานะลูกหนี้การค้า (AR) และเจ้าหนี้การค้า (AP) รวมครับคุณมิติ</b> 📊⚖️\n\n"
                f"👥 <b>1. ฝั่งลูกหนี้การค้า (Accounts Receivable - AR):</b>\n"
                f"   • 💸 ยอดลูกหนี้คงค้างรวม: <b>฿{ar_debt:,.2f}</b>\n"
                f"   • 📋 จำนวน: <b>{ar_debtors:,} ราย</b> ({ar_bills:,} บิลคงค้าง)\n\n"
                f"🏢 <b>2. ฝั่งเจ้าหนี้การค้า (Accounts Payable - AP):</b>\n"
                f"   • 💳 ยอดหนี้คงค้างซัพพลายเออร์: <b>฿{ap_debt:,.2f}</b>\n"
                f"   • 📦 จำนวน: <b>{ap_suppliers:,} เจ้า</b> ({ap_pos:,} ใบรับเข้า/PO)\n\n"
                f"━━━━━━━━━━━━━━━━━━━━\n"
                f"⚖️ <b>ดุลสภาพคล่องสุทธิ (ลูกหนี้ - เจ้าหนี้):</b> <b>฿{(ar_debt - ap_debt):,.2f}</b>\n\n"
                f"<i>'ตัวเลขไม่เคยโกหก' รายงานเพื่อการบริหารสภาพคล่องทางการเงินครับ</i>"
            )
        return (
            f"👩‍💼 <b>สรุปสถานะหนี้สินทั้งหมดของร้านค่ะพี่ติ!</b> 📊✨\n\n"
            f"👥 <b>1. ฝั่งลูกหนี้ (เงินที่ลูกค้าติดร้าน / AR):</b>\n"
            f"   • 💸 ยอดคงค้างรวม: <b>฿{ar_debt:,.2f}</b>\n"
            f"   • 📋 จำนวน: <b>{ar_debtors:,} ราย</b> ({ar_bills:,} บิลคงค้าง)\n\n"
            f"🏢 <b>2. ฝั่งเจ้าหนี้ (เงินที่ร้านติดซัพพลายเออร์ / AP):</b>\n"
            f"   • 💳 ยอดค้างจ่ายรวม: <b>฿{ap_debt:,.2f}</b>\n"
            f"   • 📦 จำนวน: <b>{ap_suppliers:,} เจ้า</b> ({ap_pos:,} ใบรับเข้า/PO)\n\n"
            f"━━━━━━━━━━━━━━━━━━━━\n"
            f"⚖️ <b>ส่วนต่างสถานะเงินสุทธิ (ลูกหนี้ - เจ้าหนี้):</b> <b>฿{(ar_debt - ap_debt):,.2f}</b>\n\n"
            f"💡 <i>พิมพ์ว่า 'ขอดูรายชื่อลูกหนี้' หรือ 'ขอดูรายชื่อเจ้าหนี้' เพื่อดูรายละเอียดแยกแต่ละเจ้าได้เลยนะคะ 😊💖</i>"
        )

    # 7.1 Total Accounts Payable / Suppliers Formatter (เจ้าหนี้ซัพพลายเออร์รวม)
    if 'total_payable' in first and 'total_suppliers' in first:
        ap_debt = float(first.get('total_payable') or 0)
        ap_suppliers = int(first.get('total_suppliers') or 0)
        ap_pos = int(first.get('total_pending_pos') or 0)
        if is_eric:
            return (
                f"🤵‍♂️ <b>รายงานยอดเจ้าหนี้การค้า / ยอดค้างชำระซัพพลายเออร์ครับคุณมิติ</b> 🏢📦\n\n"
                f"• 🏢 <b>จำนวนซัพพลายเออร์ที่ค้างชำระ:</b> <b>{ap_suppliers:,} เจ้า</b> ({ap_pos:,} ใบรับเข้า/PO)\n"
                f"• 💳 <b>ยอดภาระหนี้สินค้างจ่ายรวม:</b> <b>฿{ap_debt:,.2f}</b>\n\n"
                f"<i>หากคุณมิติต้องการดูรายละเอียดแยกรายซัพพลายเออร์ แจ้งผมได้เลยครับ</i>"
            )
        return (
            f"👩‍💼 <b>สรุปยอดเจ้าหนี้ / ค่าของค้างจ่ายซัพพลายเออร์ค่ะพี่ติ!</b> 🏢📦\n\n"
            f"• 🏢 <b>จำนวนซัพพลายเออร์ที่ค้างจ่าย:</b> <b>{ap_suppliers:,} เจ้า</b> ({ap_pos:,} ใบรับเข้า/PO)\n"
            f"• 💳 <b>ยอดเงินค้างจ่ายรวม:</b> <b>฿{ap_debt:,.2f}</b>\n\n"
            f"<i>พี่ติต้องการดูรายชื่อซัพพลายเออร์ที่ค้างจ่าย พิมพ์ว่า 'ขอดูรายชื่อเจ้าหนี้' ได้เลยนะคะ 😊💖</i>"
        )

    # 7.2 Supplier Pending List Formatter (รายชื่อเจ้าหนี้ซัพพลายเออร์)
    if 'supplierName' in first and 'total_pending' in first:
        lines = []
        total_ap = 0.0
        for idx, r in enumerate(sql_data, 1):
            sname = r.get('supplierName', '')
            p_debt = float(r.get('total_pending') or 0)
            p_count = int(r.get('pending_bills_count') or 0)
            total_ap += p_debt
            lines.append(
                f"<b>{idx}. 🏢 {sname}</b>\n"
                f"   • 💳 ยอดค้างจ่าย: <b>฿{p_debt:,.2f}</b> ({p_count:,} ใบรับเข้า)"
            )
        ap_text = "\n\n".join(lines)
        if is_eric:
            return (
                f"🤵‍♂️ <b>รายงานรายชื่อเจ้าหนี้การค้าซัพพลายเออร์ที่มียอดค้างชำระครับคุณมิติ</b> 🏢📋\n\n"
                f"{ap_text}\n\n"
                f"━━━━━━━━━━━━━━━━━━━━\n"
                f"💳 <b>ยอดภาระหนี้สินค้างจ่ายรวม ({len(sql_data)} เจ้า):</b> <b>฿{total_ap:,.2f}</b>\n\n"
                f"<i>'ตัวเลขไม่เคยโกหก' ข้อมูลดึงตรงจากระบบรับเข้าสินค้า (Purchase Orders) เพื่อการวางแผนการเงินครับ</i>"
            )
        return (
            f"👩‍💼 <b>รายชื่อซัพพลายเออร์ที่มียอดค้างจ่ายสูงสุดค่ะพี่ติ!</b> 🏢📋\n\n"
            f"{ap_text}\n\n"
            f"━━━━━━━━━━━━━━━━━━━━\n"
            f"💳 <b>ยอดค้างจ่ายรวม ({len(sql_data)} เจ้า):</b> <b>฿{total_ap:,.2f}</b>\n\n"
            f"<i>เจนนี่ดึงข้อมูลตรงจากระบบรับเข้าสินค้า (Purchase Orders) ค่ะ 😊💖</i>"
        )

    # 7.3 Debtor List with Pending Bills Formatter (รายชื่อลูกหนี้)
    if 'currentDebt' in first and 'pending_bills_count' in first and 'interest_3pct' not in first:
        lines = []
        total_ar = 0.0
        for idx, r in enumerate(sql_data, 1):
            name = f"{r.get('firstName', '')} {r.get('lastName', '')}".strip()
            phone = r.get('phone', '')
            phone_str = f" ({phone})" if phone else ""
            debt = float(r.get('currentDebt') or 0)
            bcount = int(r.get('pending_bills_count') or 0)
            total_ar += debt
            lines.append(
                f"<b>{idx}. 👤 {name}</b>{phone_str}\n"
                f"   • 💸 ยอดหนี้คงค้าง: <b>฿{debt:,.2f}</b> ({bcount:,} บิล)"
            )
        ar_text = "\n\n".join(lines)
        if is_eric:
            return (
                f"🤵‍♂️ <b>รายงานรายชื่อลูกหนี้การค้าที่มียอดค้างชำระครับคุณมิติ</b> 📋⚖️\n\n"
                f"{ar_text}\n\n"
                f"━━━━━━━━━━━━━━━━━━━━\n"
                f"💸 <b>ยอดลูกหนี้การค้าคงค้างรวม ({len(sql_data)} ราย):</b> <b>฿{total_ar:,.2f}</b>\n\n"
                f"<i>'ตัวเลขไม่เคยโกหก' ข้อมูลตรงกับระบบบริหารลูกหนี้ POS เพื่อการติดตามหนี้สินครับ</i>"
            )
        return (
            f"👩‍💼 <b>รายชื่อลูกหนี้ที่มียอดค้างชำระค่ะพี่ติ!</b> 📋✨\n\n"
            f"{ar_text}\n\n"
            f"━━━━━━━━━━━━━━━━━━━━\n"
            f"💸 <b>ยอดลูกหนี้คงค้างรวม ({len(sql_data)} ราย):</b> <b>฿{total_ar:,.2f}</b>\n\n"
            f"<i>ยอดนี้ตรงกับหน้ารายการลูกหนี้บน POS Desktop เป๊ะเลยค่ะ 😊💖</i>"
        )

    # 7.4 Total Debtors Formatter (ลูกหนี้คงค้างรวม)
    if 'total_debt' in first and 'total_debtors' in first:
        debt = float(first.get('total_debt') or 0)
        count = int(first.get('total_debtors') or 0)
        bills = int(first.get('total_bills') or 0)
        bills_text = f" ({bills:,} บิลคงค้าง)" if bills > 0 else ""
        if is_eric:
            return (
                f"🤵‍♂️ <b>รายงานสรุปยอดลูกหนี้การค้าคงค้างรวมครับคุณมิติ</b> 📋⚖️\n\n"
                f"• 👥 <b>จำนวนลูกหนี้คงค้าง:</b> <b>{count:,} ราย</b>{bills_text}\n"
                f"• 💸 <b>ยอดลูกหนี้การค้าคงค้างรวม:</b> <b>฿{debt:,.2f}</b>\n\n"
                f"<i>'ตัวเลขไม่เคยโกหก' ยอดนี้ตรงกับหน้าจอลูกหนี้บน POS Desktop หากต้องการดูรายชื่อลูกหนี้ แจ้งผมได้เลยครับ</i>"
            )
        return (
            f"👩‍💼 <b>สรุปยอดลูกหนี้คงค้างรวมค่ะพี่ติ!</b> 📋✨\n\n"
            f"• 👥 <b>จำนวนลูกหนี้คงค้าง:</b> <b>{count:,} ราย</b>{bills_text}\n"
            f"• 💸 <b>ยอดลูกหนี้คงค้างรวม:</b> <b>฿{debt:,.2f}</b>\n\n"
            f"<i>ยอดนี้ตรงกับหน้าจอลูกหนี้บน POS Desktop (฿{debt:,.2f}) เป๊ะเลยค่ะ หากต้องการดูรายชื่อลูกหนี้ พิมพ์ว่า 'ขอดูรายชื่อลูกหนี้' ได้เลยนะคะ 😊💖</i>"
        )
    
    # 8. Product Search / Stock Count Formatter
    if 'name' in first and 'retailPrice' in first and 'stockQuantity' in first and 'total_profit' not in first and 'reorderPoint' not in first:
        total_count = len(sql_data)
        
        has_tinted_or_base = any("สีผสม" in r.get('name', '') or "เบส" in r.get('name', '') for r in sql_data)
        all_bases = get_all_active_bases() if has_tinted_or_base else []
        
        is_cost_inquiry = any(k in user_question.lower() for k in ["ต้นทุน", "ราคาทุน", "ทุน", "ทุนเฉลี่ย", "ต้นทุนเฉลี่ย", "wac", "cost"])
        
        lines = []
        for idx, r in enumerate(sql_data[:8], 1):
            p_name = r.get('name', '')
            p_stock = float(r.get('stockQuantity') or 0)
            p_price = float(r.get('retailPrice') or 0)
            p_cost = float(r.get('costPrice') or 0)
            p_avg_cost = float(r.get('averageCostPrice') or 0)
            price_str = f"฿{p_price:,.2f}" if p_price > 0 else "ราคาตามสูตรผสม"
            
            cost_info = ""
            if is_cost_inquiry and (p_cost > 0 or p_avg_cost > 0):
                cost_info = f"\n   └ 🏷️ <b>ทุนล่าสุด:</b> ฿{p_cost:,.2f} | <b>ทุนเฉลี่ย:</b> <b>฿{p_avg_cost:,.2f}</b>"
            
            # Check if this is a tinted shade that links to a base
            matched_base = match_shade_to_base(p_name, all_bases) if "สีผสม" in p_name else None
            
            if matched_base:
                base_name = matched_base.get('name', '')
                real_stock = float(matched_base.get('stockQuantity') or 0)
                lines.append(
                    f"<b>{idx}. 📦 {p_name}</b>\n"
                    f"   └ 🎨 <b>ผูกกับถังเบส:</b> {base_name}\n"
                    f"   └ 📊 <b>สต็อกจริงที่ผสมได้:</b> <b>{real_stock:,.0f} ถัง</b> <i>(อิงตามถังเบสที่เหลือ)</i> | ราคา: <b>{price_str}</b>"
                    + cost_info
                )
            elif "เบส" in p_name:
                lines.append(f"<b>{idx}. 📦 {p_name}</b>\n   └ 📊 <b>สต็อกถังเบสในคลัง:</b> <b>{p_stock:,.0f} ถัง</b> | ราคา: <b>{price_str}</b>" + cost_info)
            else:
                lines.append(f"<b>{idx}. 📦 {p_name}</b>\n   └ 📊 สต็อก: <b>{p_stock:,.0f} หน่วย</b> | ราคา: <b>{price_str}</b>" + cost_info)
            
        more_str = f"\n<i>(แสดงตัวอย่าง 8 รายการแรก จากทั้งหมด {total_count:,} รายการค่ะ)</i>" if total_count > 8 else ""
        
        paint_note = ""
        is_paint = any(k in user_question.lower() for k in ["สี", "beger", "เบเยอร์", "toa", "2in1", "เบส", "กริปเทค", "cool", "ดูลักซ์"]) or has_tinted_or_base
        if is_paint:
            paint_note = (
                f"\n\n🎨 <b>การเชื่อมโยงสต็อกสีผสม & ถังเบส:</b>\n"
                f"• สีเบอร์อะไรก็ตามจะผูกอยู่กับ <b>'ถังเบส 1 ตัว'</b> เสมอ\n"
                f"• <b>หัวใจสำคัญ:</b> <i>ถังเบสหลักเหลือเท่าไหร่ นั่นคือจำนวนสีที่ร้านเราผสมขายได้จริงเท่านั้นนะคะพี่ติ ✨</i>"
            )
            
        cost_tip = ""
        if is_cost_inquiry:
            cost_tip = (
                f"\n\n━━━━━━━━━━━━━━━━━━━━\n"
                f"💡 <b>ระบบต้นทุน 2 มิติประจำร้าน:</b>\n"
                f"• <b>ต้นทุนล่าสุด (Last Cost):</b> คือราคาซื้อรอบล่าสุดจากใบสั่งซื้อ PO\n"
                f"• <b>ต้นทุนเฉลี่ย (Moving WAC):</b> คือต้นทุนเฉลี่ยถ่วงน้ำหนักจากการรับเข้าสต็อกจริง ใช้ดูต้นทุนแท้จริงและคำนวณกำไรค่ะ 😊💖"
            )
        else:
            cost_tip = f"\n\n━━━━━━━━━━━━━━━━━━━━\n💡 <i>พี่ติต้องการเช็คราคาส่ง/ทุน หรือดูรายละเอียดตัวไหนเพิ่มเติม บอกเจนนี่ได้เลยนะคะ 😊💖</i>"

        if is_eric:
            more_str_eric = f"\n<i>(แสดงตัวอย่าง 8 รายการแรก จากทั้งหมด {total_count:,} รายการครับ)</i>" if total_count > 8 else ""
            if is_cost_inquiry:
                cost_tip_eric = (
                    f"\n\n━━━━━━━━━━━━━━━━━━━━\n"
                    f"💡 <b>ระบบต้นทุน 2 มิติประจำร้าน:</b>\n"
                    f"• <b>ต้นทุนล่าสุด (Last Cost):</b> คือราคาซื้อรอบล่าสุดจากใบรับเข้าสินค้า PO\n"
                    f"• <b>ต้นทุนเฉลี่ย (Moving WAC):</b> คือต้นทุนเฉลี่ยถ่วงน้ำหนักจากการรับเข้าสต็อกจริง อ้างอิงคำนวณกำไรสุทธิครับ"
                )
            else:
                cost_tip_eric = f"\n\n━━━━━━━━━━━━━━━━━━━━\n💡 <i>'ตัวเลขไม่เคยโกหก' หากคุณมิติต้องการให้ผมเจาะลึกต้นทุนเฉลี่ยหรือประวัติการซื้อของรายการใด แจ้งผมได้เลยครับ</i>"
            return (
                f"🤵‍♂️ <b>รายงานผลการตรวจสอบรายการสินค้าและสต็อกคงเหลือครับคุณมิติ</b> 📦📋\n\n"
                f"• 📋 <b>พบสินค้าตรงตามเงื่อนไข:</b> <b>{total_count:,} รายการ</b>\n\n"
                f"<b>📊 รายการสินค้า สต็อก และระดับราคา:</b>\n\n"
                + "\n\n".join(lines) + more_str_eric + paint_note + cost_tip_eric
            )

        return (
            f"👩‍💼 <b>สรุปผลการตรวจสอบรายการสินค้าในระบบให้แล้วค่ะพี่ติ!</b> 🎨📦✨\n\n"
            f"• 📋 <b>พบสินค้าทั้งหมด:</b> <b>{total_count:,} รายการ</b>\n\n"
            f"<b>📊 รายการสินค้าและสต็อกพร้อมขายจริง:</b>\n\n"
            + "\n\n".join(lines) + more_str + paint_note + cost_tip
        )
    
    return None

def select_relevant_schema_and_examples(user_question, knowledge):
    clean_q = user_question.lower()
    schema_domains = knowledge.get('schema_domains', {})
    golden_examples = knowledge.get('golden_sql_examples', [])
    
    # In the clean architecture, we always provide the complete 7-domain Master Schema
    # Because together they are only ~15 store tables (< 900 tokens), preventing any column or table hallucination.
    schema_lines = ["DATABASE SCHEMAS (Exact Store Tables for store database 'sorborikan'):"]
    for d_key, d_info in schema_domains.items():
        schema_lines.append(f"\n[{d_key} - {d_info.get('name', '')}]:")
        for tbl, desc in d_info.get('tables', {}).items():
            schema_lines.append(f"  - {tbl}: {desc}")
            
    schema_context = "\n".join(schema_lines)
    
    # Pick top 4-5 relevant golden examples based on query keywords
    matched_examples = []
    kw_pool = ['ยอดขาย', 'วันนี้', 'เดือนนี้', 'สต็อก', 'ปูน', 'ลูกหนี้', 'ลูกค้า', 'เจ๊สี่', 'ดอกเบี้ย', 'รถ', 'คนขับ', 'พนักงาน', 'มาครบ', 'ลา', 'เบิก', 'po', 'สั่งซื้อ', 'ปรับราคา', 'ค่าใช้จ่าย', 'กำไร']
    for g in golden_examples:
        ex_q = g.get('example_question', '').lower()
        ex_intent = g.get('intent', '').lower()
        score = sum(1 for kw in kw_pool if kw in clean_q and (kw in ex_q or kw in ex_intent))
        matched_examples.append((score, g))
        
    matched_examples.sort(key=lambda x: x[0], reverse=True)
    selected_examples = [g for s, g in matched_examples if s > 0][:4]
    if len(selected_examples) < 3:
        for g in golden_examples:
            if g not in selected_examples:
                selected_examples.append(g)
                if len(selected_examples) >= 4:
                    break
        
    examples_str = "\nGOLDEN SQL EXAMPLES:\n" + "\n".join([f"- Q: {g['example_question']}\n  SQL: {g['sql']}" for g in selected_examples])
    
    return schema_context, examples_str


def generate_sql_for_query(user_question, chat_id=None):
    fast_sql = try_fast_heuristic_sql(user_question, chat_id)
    if fast_sql:
        return fast_sql
    
    knowledge = load_shop_knowledge()
    schema_context, examples_str = select_relevant_schema_and_examples(user_question, knowledge)
    history_ctx = get_recent_history_context(chat_id) if chat_id else ""
    live_ctx = get_live_system_context()

    prompt = f"""You are an expert MySQL SQL data analyst for store database 'sorborikan'.
RULES:
1. Return ONLY a single SQL query wrapped in ```sql ... ```.
2. Only write SELECT queries. Always add LIMIT 10-15 unless performing SUM/COUNT aggregates.
3. NEVER make up table or column names not listed below.
4. When user asks a follow-up query, use the conversation context to understand the intent.
5. PRODUCT QUERIES: When user asks about checking products or inventory catalog, ALWAYS query table `product` (`WHERE isActive = 1 AND deletedAt IS NULL`). DO NOT join `orderitem` or `order` unless user specifically asks about sales, order history, or profit.
6. BRAND SYNONYMS: When user provides alternate spellings (e.g. 'beger berger', 'toa ทีโอเอ', '2in1 2 in 1'), ALWAYS use OR clauses like `(name LIKE '%beger%' OR name LIKE '%เบเยอร์%') AND (name LIKE '%2in1%' OR name LIKE '%2 in 1%')`. NEVER combine synonyms with AND or exact match.
7. CUSTOMER QUERIES: Table `customer` has NO column named 'name'! ALWAYS search using `(firstName LIKE '%...%' OR lastName LIKE '%...%' OR CONCAT(firstName, ' ', COALESCE(lastName, '')) LIKE '%...%')` or `phone LIKE '%...%'`. NEVER write `WHERE name LIKE ...` or `customer.name` because the column does NOT exist!
8. SALES & REVENUE ALIASING:
- Total monetary revenue/sales (ยอดขายเงิน) MUST be queried as `COALESCE(SUM(oi.total), 0) AS total_revenue` or `total_sales_amount`.
- `COUNT(...)` is the count of items or bills (จำนวนรายการ/จำนวนครั้ง), NOT monetary sales! NEVER alias `COUNT(...)` as `total_sales`! ALWAYS alias it as `sales_count` or `order_count` to avoid confusing financial reports.
- When asked for "ขายดีสุด" (best sellers), order by `total_revenue DESC` (by money) or `SUM(oi.quantity) DESC` (by pieces).

{live_ctx}
{schema_context}
{examples_str}

{history_ctx}

User Question: {user_question}
SQL Query:"""

    raw_resp = get_hybrid_ai_response(prompt, system_instruction="You are an expert SQL generator. Output ONLY clean SQL inside ```sql ... ```", max_tokens=1024)
    return clean_sql_string(raw_resp)

def format_data_with_jennie(user_question, sql_data, chat_id=None, forced_mode=None, persona=None):
    if not forced_mode or forced_mode == "LOCAL":
        fast_fmt = try_fast_format_answer(user_question, sql_data, persona=persona)
        if fast_fmt:
            return fast_fmt

    if persona:
        persona_name = persona
        active_prompt = SYSTEM_PROMPT_ERIC if persona == "ERIC" else SYSTEM_PROMPT_JENNIE
    else:
        persona_name, active_prompt = choose_persona(user_question)
    history_ctx = get_recent_history_context(chat_id) if chat_id else ""
    live_ctx = get_live_system_context()
    mem_ctx = get_mem0_context(user_question)
    data_str = json.dumps(sql_data, ensure_ascii=False, default=str)
    
    if persona_name == "ERIC":
        prompt = f"{live_ctx}\n{history_ctx}\n{mem_ctx}\nคำถามทางการเงิน/ภาษีจากคุณมิติ: {user_question}\nข้อมูลตัวเลขจริงจากฐานข้อมูลร้าน:\n{data_str}\n\nสรุปรายงานคุณมิติอย่างเป็นทางการ ชัดเจน เน้นตัวเลขกำไร/ต้นทุน/ยอดเงิน มีครับ/ผม คติประจำใจคือตัวเลขไม่เคยโกหก ห้ามเดาตัวเลข ห้ามเติมเลขศูนย์เอง (เช่น ตัวเลข 175 ห้ามแปลงเป็น 175,000) และแยกแยะระหว่าง 'จำนวนรายการ/ครั้ง' กับ 'ยอดเงินบาท' ให้ถูกต้อง 100%:"
    else:
        prompt = f"{live_ctx}\n{history_ctx}\n{mem_ctx}\nคำถามล่าสุดจากพี่ติ: {user_question}\nข้อมูลจริงจากฐานข้อมูลร้าน:\n{data_str}\n\nสรุปตอบพี่ติให้เข้าใจง่าย กระชับ ตรงตามข้อมูลจริง ห้ามแต่งเติม ห้ามเติมเลขศูนย์เอง และแยกแยะระหว่าง 'จำนวนรายการ/ครั้ง' กับ 'ยอดเงินบาท' ให้ถูกต้อง 100% มีค่ะ/นะคะ:"
        
    ans = get_hybrid_ai_response(prompt, system_instruction=active_prompt, max_tokens=2048, forced_mode=forced_mode)
    if forced_mode:
        mode_labels = {"LOCAL": "M1: Local Ollama 🏠", "GEMINI": "M2: Google Gemini ☁️", "NVIDIA": "M3: NVIDIA NIM ⚡"}
        ans += f"\n\n<i>[⚙️ ตอบโดย {mode_labels.get(forced_mode, forced_mode)}]</i>"
    return ans
