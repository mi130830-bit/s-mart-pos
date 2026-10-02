# quotation_engine/quotation_builder.py
import os
import json
import re
import time
import uuid
import urllib.request
import telebot
from telebot import types
from core.config import DB_CONFIG, LOCAL_MODEL, OLLAMA_URL, logger, get_db_connection
from ai_engine.llm_client import call_gemini_vision

def find_customer_candidates(query_name):
    if not query_name:
        return []
    conn = get_db_connection()
    if not conn:
        return []
    try:
        with conn.cursor() as cur:
            clean = query_name.strip()
            clean = re.sub(r'(?:ครับ|ค่ะ|คะ|จ้า|นะ|น้า)$', '', clean).strip()
            if len(clean) < 2:
                return []
            
            clean_alt = clean.replace('คลุง', 'ขลุง') if 'คลุง' in clean else (clean.replace('ขลุง', 'คลุง') if 'ขลุง' in clean else clean)
            tokens = [t for t in re.split(r'\s+', clean) if len(t) >= 2]
            token1 = tokens[0] if tokens else clean
            token2 = tokens[1] if len(tokens) > 1 else ""

            cur.execute("""
                SELECT id, firstName, lastName, phone, address, line_user_id
                FROM customer
                WHERE (
                    firstName LIKE %s OR lastName LIKE %s OR phone LIKE %s OR address LIKE %s
                    OR firstName LIKE %s OR lastName LIKE %s OR address LIKE %s
                    OR firstName LIKE %s OR lastName LIKE %s
                )
                AND (isDeleted = 0 OR isDeleted IS NULL)
                ORDER BY 
                    CASE 
                        WHEN (firstName LIKE %s AND (address LIKE %s OR lastName LIKE %s)) THEN 0
                        WHEN (firstName LIKE %s AND (address LIKE %s OR lastName LIKE %s)) THEN 1
                        WHEN lastName = %s THEN 2
                        WHEN firstName = %s THEN 3
                        WHEN firstName LIKE %s THEN 4
                        WHEN lastName LIKE %s THEN 5
                        WHEN address LIKE %s THEN 6
                        ELSE 7 
                    END,
                    CASE WHEN line_user_id IS NOT NULL AND line_user_id != '' THEN 0 ELSE 1 END,
                    id ASC
                LIMIT 4;
            """, (
                f"%{clean}%", f"%{clean}%", f"%{clean}%", f"%{clean}%",
                f"%{clean_alt}%", f"%{clean_alt}%", f"%{clean_alt}%",
                f"%{token1}%", f"%{token1}%",
                f"%{token1}%", f"%{token2}%", f"%{token2}%",
                f"%{token1}%", f"%{clean_alt}%", f"%{clean_alt}%",
                clean, clean,
                f"{clean}%", f"{clean}%",
                f"%{clean}%"
            ))
            return cur.fetchall()
    except Exception as e:
        logger.error(f"Error in find_customer_candidates: {e}")
        return []
    finally:
        conn.close()

def find_customer_by_name(query_name):
    candidates = find_customer_candidates(query_name)
    return candidates[0] if candidates else None

def render_quotation_html(qt):
    doc_no = qt["doc_no"]
    display_cust_name = qt["customer_name"]
    phone_str = f" | 📞 {qt['phone']}" if qt.get('phone') else ""
    delivery_note = qt.get("deliveryAddress", "หน้าร้าน / ตามที่ระบุ")
    grand_total = qt["grand_total"]
    items_list = qt["items"]
    candidates = qt.get("candidates", [])
    
    lines = []
    for idx, it in enumerate(items_list, 1):
        lines.append(f"<b>{idx}. 📦 {it['name']}</b>\n   └ 📊 จำนวน: <b>{it['qty']:,.2f} {it['unit']}</b> @ ฿{it['price']:,.2f} = <b>฿{it['total']:,.2f}</b>")
        
    items_text = "\n\n".join(lines)
    
    cand_hint = ""
    if len(candidates) > 1:
        cand_hint = f"\n💡 <i>มีรายชื่อใกล้เคียง {len(candidates)} ท่าน แตะปุ่มรายชื่อด้านล่างเพื่อเปลี่ยนคนได้ค่ะ</i>\n"
    
    html = (
        f"📋 <b>รายการสั่งซื้อ/ใบเสนอราคา (ส่งเข้า POS)</b> 🛒✨\n"
        f"• 📑 <b>รหัสอ้างอิง:</b> <code>{doc_no}</code>\n"
        f"• 👤 <b>ลูกค้า:</b> <b>{display_cust_name}</b>{phone_str}\n"
        f"• 📍 <b>สถานที่จัดส่ง / หมายเหตุ:</b> {delivery_note}\n"
        f"• 📅 <b>วันที่:</b> {time.strftime('%d/%m/%Y %H:%M น.')}\n"
        f"━━━━━━━━━━━━━━━━━━━━\n\n"
        f"<b>รายการสินค้าที่ประเมินได้:</b>\n\n"
        f"{items_text}\n\n"
        f"━━━━━━━━━━━━━━━━━━━━\n"
        f"💰 <b>ยอดรวมทั้งสิ้นสุทธิ:</b> <b>฿{grand_total:,.2f}</b>\n"
        f"{cand_hint}\n"
        f"🛡️ <i>พี่ติตรวจสอบรายการ หากถูกต้องกดปุ่ม <b>[ 🛒 ยืนยันส่งเข้าจอ POS หน้าร้าน ]</b> ได้เลยค่ะ 😊💖</i>"
    )
    return html

def make_quotation_markup(qt_id, candidates, selected_id):
    markup = types.InlineKeyboardMarkup(row_width=1)
    
    # Candidate Buttons (if 2 or more candidates found)
    if candidates and len(candidates) > 1:
        for idx, c in enumerate(candidates, 1):
            fullname = f"{c['firstName']} {c['lastName'] or ''}".strip()
            phone = f" ({c['phone'][-4:]})" if c.get('phone') and len(c['phone']) >= 4 else ""
            is_active = (c['id'] == selected_id)
            icon = "✅" if is_active else "👤"
            markup.add(types.InlineKeyboardButton(
                f"{icon} {idx}. {fullname}{phone}",
                callback_data=f"set_cust:{qt_id}:{c['id']}"
            ))
            
        is_guest = (selected_id == 0 or selected_id is None)
        g_icon = "✅" if is_guest else "👤"
        markup.add(types.InlineKeyboardButton(
            f"{g_icon} ลูกค้าทั่วไป (ไม่ระบุคน)",
            callback_data=f"set_cust:{qt_id}:0"
        ))
        
    markup.add(types.InlineKeyboardButton("🛒 ยืนยันส่งเข้าจอ POS หน้าร้าน", callback_data=f"pos_push:{qt_id}"))
    markup.add(types.InlineKeyboardButton("📱 ส่งใบเสนอราคาเข้า LINE ลูกค้า", callback_data=f"line_push:{qt_id}"))
    markup.add(types.InlineKeyboardButton("❌ ยกเลิก", callback_data=f"line_cancel:{qt_id}"))
    return markup

def find_product_by_keyword(keyword, unit_hint=None, qty=1.0):
    conn = get_db_connection()
    if not conn:
        return None
    try:
        with conn.cursor() as cur:
            clean = keyword.strip()
            unit = (unit_hint or '').strip().lower()

            # --- 1. ตะปู (Nails) ---
            if 'ตะปู' in clean and 'กาว' not in clean and 'สกรู' not in clean:
                is_fat = 'อ้วน' in clean or '3*8' in clean
                size_match = re.search(r'(\d+(?:\.\d+)?)', clean)
                size = size_match.group(1) if size_match else '3'
                
                if size == '3':
                    target_prefix = "ตะปู3*8 อ้วน" if is_fat else "ตะปู3*10"
                elif size == '4':
                    target_prefix = "ตะปู4*7"
                elif size == '5':
                    target_prefix = "ตะปู5*5"
                elif size == '2.5':
                    target_prefix = "ตะปูเฟอร์นิเจอร์ 2.5*10"
                elif size == '2':
                    target_prefix = "ตะปูเฟอร์นิเจอร์ 2\""
                else:
                    target_prefix = f"ตะปู{size}"

                cur.execute("""
                    SELECT id, name, retailPrice, stockQuantity 
                    FROM product 
                    WHERE name LIKE %s AND isActive = 1 AND deletedAt IS NULL
                    ORDER BY CASE WHEN name LIKE %s THEN 0 ELSE 1 END, stockQuantity DESC
                    LIMIT 1
                """, (f"%{target_prefix}%", f"{target_prefix}%"))
                res = cur.fetchone()
                if res: return res

            # --- 2. ลวดผูกเหล็ก (Tie Wire) ---
            if any(k in clean for k in ['ลวดผูกเหล็ก', 'ลวดดำ', 'ลวดผูก', 'ลวดเบอร์18']):
                if any(k in clean for k in ['1กก', '1 กก', '1กิโล', 'โลละ', 'ขดเล็ก']) or unit in ['กก', 'กิโล', 'กิโลกรัม']:
                    cur.execute("SELECT id, name, retailPrice, stockQuantity FROM product WHERE (id = 4591 OR name LIKE '%ลวดดำ1กก%') AND isActive = 1 LIMIT 1")
                else:
                    cur.execute("SELECT id, name, retailPrice, stockQuantity FROM product WHERE (id = 2650 OR name LIKE '%ลวดผูกเหล็ก เบอร์18%') AND isActive = 1 LIMIT 1")
                res = cur.fetchone()
                if res: return res

            # --- 3. ทราย & หิน (Sand & Gravel) ---
            if 'ทราย' in clean:
                is_bag = any(k in clean for k in ['ถุง', 'กระสอบ']) or unit in ['ถุง', 'กระสอบ']
                if 'หยาบ' in clean:
                    cur.execute("SELECT id, name, retailPrice, stockQuantity FROM product WHERE id = %s AND isActive = 1", (1684 if is_bag else 2314,))
                elif 'ละเอียด' in clean:
                    cur.execute("SELECT id, name, retailPrice, stockQuantity FROM product WHERE id = %s AND isActive = 1", (4471 if is_bag else 2315,))
                elif 'ถม' in clean:
                    cur.execute("SELECT id, name, retailPrice, stockQuantity FROM product WHERE id = 2316 AND isActive = 1")
                else:
                    cur.execute("SELECT id, name, retailPrice, stockQuantity FROM product WHERE id = %s AND isActive = 1", (1684 if is_bag else 2314,))
                res = cur.fetchone()
                if res: return res

            if 'หิน' in clean and 'เจียร' not in clean and 'ตัด' not in clean:
                is_bag = any(k in clean for k in ['ถุง', 'กระสอบ']) or unit in ['ถุง', 'กระสอบ']
                if any(k in clean for k in ['3/4', 'สามสี่', 'หิน1']):
                    cur.execute("SELECT id, name, retailPrice, stockQuantity FROM product WHERE id = %s AND isActive = 1", (1683 if is_bag else 2318,))
                elif any(k in clean for k in ['คลุก', 'หินคลุก']):
                    cur.execute("SELECT id, name, retailPrice, stockQuantity FROM product WHERE id = 2317 AND isActive = 1")
                elif any(k in clean for k in ['ฝุ่น', 'หินฝุ่น']):
                    cur.execute("SELECT id, name, retailPrice, stockQuantity FROM product WHERE id = 2320 AND isActive = 1")
                elif any(k in clean for k in ['เกล็ด', 'หินเกล็ด']):
                    cur.execute("SELECT id, name, retailPrice, stockQuantity FROM product WHERE id = 2319 AND isActive = 1")
                else:
                    cur.execute("SELECT id, name, retailPrice, stockQuantity FROM product WHERE id = %s AND isActive = 1", (1683 if is_bag else 2318,))
                res = cur.fetchone()
                if res: return res

            # --- 4. ปูนซีเมนต์ (Cement) ---
            if 'ปูน' in clean or 'เสือ' in clean or 'อินทรี' in clean:
                if any(k in clean for k in ['เสือซุปเปอร์', 'เสือซูเปอร์', 'เสือมอร์ตาร์สูตรสำเร็จ']):
                    cur.execute("SELECT id, name, retailPrice, stockQuantity FROM product WHERE id = 4726 AND isActive = 1 LIMIT 1")
                elif any(k in clean for k in ['เสือพลัส', 'เสือซูเปอร์พลัส']):
                    cur.execute("SELECT id, name, retailPrice, stockQuantity FROM product WHERE id = 4727 AND isActive = 1 LIMIT 1")
                elif any(k in clean for k in ['ฉาบสูตรพิเศษ', 'เสือฉาบพิเศษ']):
                    cur.execute("SELECT id, name, retailPrice, stockQuantity FROM product WHERE id = 4728 AND isActive = 1 LIMIT 1")
                elif any(k in clean for k in ['ก่อบล็อก', 'ก่ออิฐมวลเบา']):
                    cur.execute("SELECT id, name, retailPrice, stockQuantity FROM product WHERE id = 4729 AND isActive = 1 LIMIT 1")
                elif 'ปูนเขียว' in clean:
                    cur.execute("SELECT id, name, retailPrice, stockQuantity FROM product WHERE id = 4726 AND isActive = 1 LIMIT 1")
                elif any(k in clean for k in ['ปูนแดง', 'ช้างแดง', 'ปูนโครงสร้าง']):
                    cur.execute("SELECT id, name, retailPrice, stockQuantity FROM product WHERE (name LIKE '%ช้างแดง%' OR name LIKE '%ปูนช้าง%') AND isActive = 1 LIMIT 1")
                else:
                    cur.execute("SELECT id, name, retailPrice, stockQuantity FROM product WHERE (id = 4726 OR name LIKE '%ปูนเสือ%') AND isActive = 1 LIMIT 1")
                res = cur.fetchone()
                if res: return res

            # --- 5. อิฐบล็อก (Concrete Blocks) ---
            if 'อิฐบล็อก' in clean or 'อิฐบล็อค' in clean or 'บล็อก' in clean:
                cur.execute("SELECT id, name, retailPrice, stockQuantity FROM product WHERE (id = 2651 OR name LIKE '%อิฐบล็อก%') AND isActive = 1 LIMIT 1")
                res = cur.fetchone()
                if res: return res

            cur.execute("""
                SELECT id, name, retailPrice, stockQuantity
                FROM product
                WHERE name LIKE %s AND isActive = 1 AND deletedAt IS NULL
                ORDER BY CASE WHEN name = %s THEN 0 WHEN name LIKE %s THEN 1 ELSE 2 END, stockQuantity DESC, id ASC
                LIMIT 1
            """, (f"%{clean}%", clean, f"{clean}%"))
            return cur.fetchone()
    except Exception as e:
        logger.error(f"Error in find_product_by_keyword: {e}")
        return None
    finally:
        conn.close()

def extract_order_items_llm(user_text):
    """Uses Qwen 2.5 14B on LXC 104 to accurately parse customer, location, and items as clean JSON"""
    prompt = (
        "คุณคือระบบผู้ช่วยร้านวัสดุก่อสร้าง สกัดข้อมูลจากข้อความสั่งของให้อยู่ในรูปแบบ JSON อย่างเคร่งครัด\n"
        f"ข้อความ: \"{user_text}\"\n\n"
        "กฎการแยกข้อมูล:\n"
        "1. customer: ดึงชื่อลูกค้าและสถานที่ เช่น 'สิงห์ ซับคลุง', 'ช่างโชค' (ถ้าไม่ระบุให้เป็น null)\n"
        "2. delivery_address: สถานที่จัดส่ง เช่น 'ซับคลุง', 'โคกยาว' (ถ้าไม่ระบุให้เป็น 'หน้าร้าน / ตามที่ระบุ')\n"
        "3. items: รายการสินค้าทั้งหมด แต่ละรายการระบุ:\n"
        "   - name: ชื่อสินค้า เช่น ทรายหยาบ, หิน, ปูนเสือ, ปูนเสือซุปเปอร์, เสือพลัส, เสือฉาบ, เสือก่อ, ลวดดำ, ลวดดำ1กก, อิฐบล็อก\n"
        "   - qty: ตัวเลขจำนวน เช่น 1, 3, 5, 60 (ต้องเป็นตัวเลข float หรือ int เท่านั้น)\n"
        "   - unit: หน่วยนับ เช่น คิว, ถุง, ลูก, ก้อน, แผ่น, เส้น, กิโล, กก, มัด (ถ้าไม่มีให้ใส่ 'หน่วย')\n\n"
        "ตอบเฉพาะ JSON เท่านั้นในรูปแบบนี้:\n"
        "{\n"
        "  \"customer\": \"ชื่อลูกค้าหรือสถานที่\",\n"
        "  \"delivery_address\": \"สถานที่ส่ง\",\n"
        "  \"items\": [\n"
        "    {\"name\": \"ชื่อสินค้า\", \"qty\": 1.0, \"unit\": \"หน่วย\"}\n"
        "  ]\n"
        "}"
    )
    payload = {
        "model": LOCAL_MODEL,
        "prompt": prompt,
        "stream": False,
        "format": "json",
        "keep_alive": "24h",
        "options": {
            "num_thread": 8,
            "temperature": 0.1,
            "num_predict": 400
        }
    }
    try:
        req = urllib.request.Request(
            OLLAMA_URL,
            data=json.dumps(payload).encode('utf-8'),
            headers={'Content-Type': 'application/json'}
        )
        with urllib.request.urlopen(req, timeout=12) as resp:
            data = json.loads(resp.read().decode('utf-8'))
            raw_json = data.get("response", "").strip()
            parsed = json.loads(raw_json)
            if isinstance(parsed, dict) and "items" in parsed and len(parsed["items"]) > 0:
                logger.info(f"Ollama 14B successfully extracted {len(parsed['items'])} items: {parsed}")
                return parsed
    except Exception as e:
        logger.warning(f"Ollama 14B order extraction error: {e}")
    return None

def smart_find_product(raw_name, unit='หน่วย', qty=1.0):
    clean = raw_name.strip()
    
    # 0. Concrete Products Resolver First (ร้านฉลวยคอนกรีต & สินค้าช่าง)
    try:
        conn = get_db_connection()
        if conn:
            with conn.cursor() as cur:
                # 1. วงบ่อซีเมนต์ (ไม่เอาฝา)
                if "ฝา" not in clean:
                    vong_m = re.search(r'วง\s*([0-9]{2,3})', clean)
                    if vong_m:
                        size = vong_m.group(1)
                        cur.execute("SELECT id, name, retailPrice, stockQuantity FROM product WHERE name LIKE %s AND name NOT LIKE '%%ฝา%%' AND isActive = 1 LIMIT 1", (f"%วงบ่อ{size}%",))
                        res = cur.fetchone()
                        if res: return res

                # 2. ท่อระบายน้ำคอนกรีต (ข้ามถ้าเป็น PVC, กาว, หรือ ใยหิน)
                if "pvc" not in clean.lower() and "กาว" not in clean and "ใยหิน" not in clean:
                    tho_m = re.search(r'ท่อ\s*(?:ระบายน้ำ)?\s*([0-9]{2,3})', clean)
                    if tho_m:
                        size = tho_m.group(1)
                        cur.execute("SELECT id, name, retailPrice, stockQuantity FROM product WHERE name LIKE %s AND isActive = 1 LIMIT 1", (f"%ท่อระบายน้ำ{size}%",))
                        res = cur.fetchone()
                        if res: return res

                # 3. เสารั้ว
                if "เสารั้ว" in clean:
                    if "มีรู" in clean or "ลวดหนาม" in clean:
                        cur.execute("SELECT id, name, retailPrice, stockQuantity FROM product WHERE name LIKE '%เสารั้วมีรู%' AND isActive = 1 LIMIT 1")
                    else:
                        cur.execute("SELECT id, name, retailPrice, stockQuantity FROM product WHERE id = 4737 AND isActive = 1 LIMIT 1")
                    res = cur.fetchone()
                    if res: return res

                # 4. เสาสำเร็จรูป (แยกประเภท: บ่าเดี่ยว / บ่าคู่ / เหล็กโผล่)
                sao_m = re.search(r'เสา\s*([0-9])\s*[*xX]\s*([0-9])', clean)
                if sao_m:
                    w_sao, l_sao = sao_m.group(1), sao_m.group(2)
                    subtype = None
                    if "บ่าคู่" in clean or "คู่" in clean:
                        subtype = "บ่าคู่"
                    elif "เหล็กโผล่" in clean or "โผล่" in clean or "เหล็ก" in clean:
                        subtype = "เหล็กโผล่"
                    elif "บ่าเดี่ยว" in clean or "เดี่ยว" in clean:
                        subtype = "บ่าเดี่ยว"

                    if subtype:
                        cur.execute("SELECT id, name, retailPrice, stockQuantity FROM product WHERE name LIKE %s AND name LIKE %s AND isActive = 1 LIMIT 1", (f"เสา{w_sao}*{l_sao}%", f"%{subtype}%"))
                        res = cur.fetchone()
                        if res: return res

                    cur.execute("SELECT id, name, retailPrice, stockQuantity FROM product WHERE name LIKE %s AND name LIKE '%%บ่าเดี่ยว%%' AND isActive = 1 LIMIT 1", (f"เสา{w_sao}*{l_sao}%",))
                    res = cur.fetchone()
                    if res: return res

                    cur.execute("SELECT id, name, retailPrice, stockQuantity FROM product WHERE name LIKE %s AND isActive = 1 ORDER BY id ASC LIMIT 1", (f"เสา{w_sao}*{l_sao}%",))
                    res = cur.fetchone()
                    if res: return res
    except Exception as e:
        logger.error(f"Error in concrete resolver: {e}")
    finally:
        try:
            if conn: conn.close()
        except: pass

    p = find_product_by_keyword(raw_name, unit, qty)
    if p:
        return p
        
    conn = get_db_connection()
    if not conn:
        return None
    try:
        with conn.cursor() as cur:
            clean = raw_name.strip()
            
            # 1. Multi-word search
            keywords = []
            if "ซิลิโคน" in clean:
                keywords.append("ซิลิโคน")
            if "ขาว" in clean:
                keywords.append("ขาว")
            elif "ใส" in clean:
                keywords.append("ใส")
            elif "ดำ" in clean:
                keywords.append("ดำ")
                
            if len(keywords) >= 2:
                cur.execute("""
                    SELECT id, name, retailPrice, stockQuantity
                    FROM product
                    WHERE name LIKE %s AND name LIKE %s AND isActive = 1 AND deletedAt IS NULL
                    LIMIT 1
                """, (f"%{keywords[0]}%", f"%{keywords[1]}%"))
                res = cur.fetchone()
                if res:
                    return res

            # 2. Fallback word search
            words = [w for w in re.split(r'[\s\-_/]+', clean) if len(w) >= 3 and not w.isdigit()]
            for w in words:
                cur.execute("""
                    SELECT id, name, retailPrice, stockQuantity
                    FROM product
                    WHERE name LIKE %s AND isActive = 1 AND deletedAt IS NULL
                    ORDER BY stockQuantity DESC
                    LIMIT 1
                """, (f"%{w}%",))
                res = cur.fetchone()
                if res:
                    return res
    finally:
        conn.close()
    return None

def build_smart_quotation(user_prompt):
    text = user_prompt.strip()
    text = re.sub(r'^(?:or|/or|สข|/สข|order|/order|สั่งของ|ออเดอร์|เปิดบิล|เปิดออเดอร์)\s+', '', text, flags=re.IGNORECASE).strip()
    
    # 1. Customer Name Extraction & Candidate Search
    cust_match = re.search(r'(?:ให้ลูกค้าชื่อ|ลูกค้าชื่อ|ให้ช่าง|ช่าง|ให้|ของ|ลูกค้า)\s*([ก-๙a-zA-Z0-9_]{2,15})', text)
    cust_name = cust_match.group(1).strip() if cust_match else None
    
    if cust_name in ['ชื่อ', 'ลูกค้า', 'ช่าง', 'หน่อย', 'ใคร', 'ร้าน', 'ผม', 'เรา', 'ใบเสนอราคา', 'ใบสเนอ']:
        cust_name = None
        
    candidates = find_customer_candidates(cust_name) if cust_name else []
    cust_info = candidates[0] if candidates else None

    # Fallback customer search from text beginning before first product starter
    if not cust_info:
        prod_starters = ['ทราย', 'หิน', 'ปูน', 'เสือ', 'อิฐ', 'ลวด', 'เหล็ก', 'ตะปู', 'สกรู', 'ไม้', 'สี', 'ซีลาย', 'ยิปซั่ม', 'ยิบซั่ม']
        split_m = re.search(r'^(.*?)(?=(?:' + '|'.join(prod_starters) + r'))', text)
        if split_m and len(split_m.group(1).strip()) >= 2:
            potential_cust = split_m.group(1).strip()
            cands = find_customer_candidates(potential_cust)
            if cands:
                candidates = cands
                cust_info = cands[0]
                text = text[len(split_m.group(1)):].strip()

    # 2. Extract Delivery Location
    deliv_match = re.search(r'(?:ส่งที่|ส่ง|ไปที่|หน้างาน|ปลายทาง)\s*([ก-๙a-zA-Z0-9_\s]{2,20})', text)
    delivery_address = deliv_match.group(1).strip() if deliv_match else (cust_info.get('address') if cust_info and cust_info.get('address') else "หน้าร้าน / ตามที่ระบุ")

    # 3. Item Extraction with LLM or Heuristics
    parsed_order = extract_order_items_llm(text)
    items_to_match = []
    
    if parsed_order and "items" in parsed_order and len(parsed_order["items"]) > 0:
        if parsed_order.get("customer") and not cust_info:
            cands = find_customer_candidates(parsed_order["customer"])
            if cands:
                candidates = cands
                cust_info = cands[0]
        if parsed_order.get("delivery_address") and delivery_address == "หน้าร้าน / ตามที่ระบุ":
            delivery_address = parsed_order["delivery_address"]
        items_to_match = parsed_order["items"]
    else:
        # Heuristic Pattern Fallback
        pattern = r'([ก-๙a-zA-Z0-9_\.\-\*\"]+?)\s*(\d+(?:\.\d+)?)\s*([ก-๙a-zA-Z]+)?'
        matches = re.findall(pattern, text)
        for m in matches:
            p_name = m[0].strip()
            qty_val = float(m[1])
            u_name = m[2].strip() if m[2] else 'หน่วย'
            if p_name not in ['เบอร์', 'โทร', 'ส่ง', 'ให้', 'วันที่', 'คัน']:
                items_to_match.append({"name": p_name, "qty": qty_val, "unit": u_name})

    if not items_to_match:
        return {"success": False, "error": "ไม่สามารถสกัดรายการสินค้าและจำนวนจากข้อความได้ค่ะพี่ติ"}

    matched_items = []
    grand_total = 0.0

    for item in items_to_match:
        raw_name = item.get("name", "")
        qty = float(item.get("qty", 1.0))
        unit = item.get("unit", "หน่วย")
        
        prod = smart_find_product(raw_name, unit, qty)
        if prod:
            price = float(prod.get("retailPrice") or 0.0)
            subtotal = round(price * qty, 2)
            grand_total += subtotal
            matched_items.append({
                "productId": prod["id"],
                "name": prod["name"],
                "qty": qty,
                "unit": unit,
                "price": price,
                "total": subtotal,
                "stock": float(prod.get("stockQuantity") or 0.0)
            })
        else:
            matched_items.append({
                "productId": None,
                "name": f"{raw_name} (⚠️ ไม่พบในระบบ)",
                "qty": qty,
                "unit": unit,
                "price": 0.0,
                "total": 0.0,
                "stock": 0.0
            })

    doc_no = f"QT-AI-{datetime.now().strftime('%y%m%d%H%M')}"
    return {
        "success": True,
        "doc_no": doc_no,
        "customer_name": f"{cust_info['firstName']} {cust_info['lastName'] or ''}".strip() if cust_info else (cust_name or "ลูกค้าหน้าร้าน"),
        "customerId": cust_info["id"] if cust_info else None,
        "phone": cust_info.get("phone") if cust_info else "",
        "line_user_id": cust_info.get("line_user_id") if cust_info else None,
        "deliveryAddress": delivery_address,
        "items": matched_items,
        "grand_total": round(grand_total, 2),
        "candidates": candidates
    }

def create_online_order_from_quote(quote_data):
    conn = get_db_connection()
    if not conn:
        return {"success": False, "error": "Cannot connect to database"}
    try:
        with conn.cursor() as cur:
            order_num = f"ON-{time.strftime('%Y%m%d')}-{uuid.uuid4().hex[:8].upper()}"
            client_req_id = str(uuid.uuid4())
            
            items_json = json.dumps([
                {
                    "productId": it.get("productId", 0),
                    "name": it["name"],
                    "quantity": float(it["qty"]),
                    "price": float(it["price"]),
                    "subtotal": float(it["total"])
                }
                for it in quote_data["items"]
            ], ensure_ascii=False)
            
            cur.execute("""
                INSERT INTO online_orders (
                    orderNumber, customerId, customerName, customerPhone,
                    lineUserId, lineDisplayName, deliveryType, deliveryAddress,
                    totalAmount, grandTotal, itemsJson, notes, status,
                    clientRequestId, createdAt, updatedAt
                ) VALUES (
                    %s, %s, %s, %s,
                    %s, %s, %s, %s,
                    %s, %s, %s, %s, 'PENDING',
                    %s, NOW(), NOW()
                )
            """, (
                order_num,
                quote_data.get("customerId"),
                quote_data.get("customer_name", "ลูกค้าหน้าร้าน"),
                quote_data.get("phone", ""),
                quote_data.get("line_user_id"),
                quote_data.get("customer_name", ""),
                "delivery" if quote_data.get("deliveryAddress") and quote_data.get("deliveryAddress") != "หน้าร้าน / ตามที่ระบุ" else "pickup",
                quote_data.get("deliveryAddress", "หน้าร้าน / ตามที่ระบุ"),
                quote_data["grand_total"],
                quote_data["grand_total"],
                items_json,
                f"สร้างผ่าน Telegram AI Assistant โดย พี่ติ (อ้างอิง {quote_data.get('doc_no', '')})",
                client_req_id
            ))
            conn.commit()
            order_id = cur.lastrowid
            return {"success": True, "orderId": order_id, "orderNumber": order_num}
    except Exception as e:
        logger.error(f"Error creating online order from quote: {e}")
        if conn:
            conn.rollback()
        return {"success": False, "error": str(e)}
    finally:
        conn.close()

def push_quotation_to_line(line_user_id, text_message):
    try:
        url = "http://192.168.1.202:8080/api/v1/line/push-message"
        payload = json.dumps({"lineUserId": line_user_id, "message": text_message}).encode('utf-8')
        req = urllib.request.Request(url, data=payload, headers={'Content-Type': 'application/json'})
        with urllib.request.urlopen(req, timeout=10) as resp:
            return resp.status == 200
    except Exception as e:
        logger.error(f"Error pushing LINE quotation: {e}")
        return False

def process_order_photo(chat_id, photo_path, caption="", bot=None, pending_store=None):
    prompt = """คุณคือผู้ช่วยร้านวัสดุก่อสร้าง ส.บริการ ให้แกะรายการสั่งสินค้าจากภาพนี้ (อาจเป็นภาพแคปหน้าจอแชท LINE, กระดาษจดลายมือ, หรือบิลรายการของ)
สกัดข้อมูลสินค้าและจำนวนที่ลูกค้าสั่ง รวมถึงชื่อลูกค้า เบอร์โทร หรือสถานที่ส่งถ้ามี
คืนค่าเป็น JSON format เท่านั้น:
{
  "customer_name": "ชื่อลูกค้าหรือช่าง (ถ้ามี)",
  "phone": "เบอร์โทร (ถ้ามี)",
  "address": "สถานที่ส่ง/หน้างาน (ถ้ามี)",
  "items": [
    {"name": "ชื่อสินค้าทั่วไป", "qty": 1.0, "unit": "หน่วยนับ"}
  ]
}
"""
    raw_json = call_gemini_vision(photo_path, prompt, is_json=True)
    if not raw_json:
        if bot:
            bot.send_message(chat_id, "⚠️ ขออภัยค่ะ ไม่สามารถอ่านรายการสินค้าจากภาพได้ชัดเจน รบกวนถ่ายใหม่หรือพิมพ์ข้อความสั่งแทนนะคะ")
        return None
    try:
        data = json.loads(raw_json)
        cust_name = data.get("customer_name")
        address = data.get("address")
        items = data.get("items", [])
        
        # Build textual prompt and feed into smart quotation
        simulated_text = f"สั่งของ ให้ลูกค้าชื่อ {cust_name or 'ลูกค้า'} "
        if address:
            simulated_text += f"ส่งที่ {address} "
        for it in items:
            simulated_text += f"{it.get('name')} {it.get('qty', 1)} {it.get('unit', 'หน่วย')} "
            
        qt = build_smart_quotation(simulated_text)
        if qt.get("success"):
            if pending_store is not None:
                pending_store[qt["doc_no"]] = qt
            html = render_quotation_html(qt)
            markup = make_quotation_markup(qt["doc_no"], qt.get("candidates", []), qt.get("customerId"))
            if bot:
                bot.send_message(chat_id, html, parse_mode="HTML", reply_markup=markup)
            return qt
        else:
            if bot:
                bot.send_message(chat_id, f"⚠️ ไม่สามารถประเมินรายการได้: {qt.get('error')}")
            return None
    except Exception as e:
        logger.error(f"Error processing order photo: {e}")
        if bot:
            bot.send_message(chat_id, "⚠️ เกิดข้อผิดพลาดในการประมวลผลรูปสั่งของค่ะ")
        return None
