# paint_engine/paint_processor.py
import os
import json
import re
import time
import math
from core.config import PAINT_DRAFTS_FILE, logger, get_db_connection
from ai_engine.llm_client import call_gemini_vision

def get_paint_drafts():
    if os.path.exists(PAINT_DRAFTS_FILE):
        try:
            with open(PAINT_DRAFTS_FILE, 'r', encoding='utf-8') as f:
                return json.load(f)
        except Exception:
            return {}
    return {}

def save_paint_draft(draft_id, data):
    drafts = get_paint_drafts()
    drafts[draft_id] = data
    with open(PAINT_DRAFTS_FILE, 'w', encoding='utf-8') as f:
        json.dump(drafts, f, ensure_ascii=False, indent=2)

def update_paint_draft_status(draft_id, status, extra=None):
    drafts = get_paint_drafts()
    if draft_id in drafts:
        drafts[draft_id]['status'] = status
        drafts[draft_id]['updated_at'] = time.strftime('%Y-%m-%d %H:%M:%S')
        if extra:
            drafts[draft_id].update(extra)
        with open(PAINT_DRAFTS_FILE, 'w', encoding='utf-8') as f:
            json.dump(drafts, f, ensure_ascii=False, indent=2)
        return True
    return False

COLORANT_ID_MAP = {
    1: (4776, 'แม่สี1'),
    2: (4777, 'แม่สี2'),
    3: (4778, 'แม่สี3'),
    4: (4779, 'แม่สี4'),
    5: (4780, 'แม่สี5'),
    6: (4781, 'แม่สี6'),
    7: (4782, 'แม่สี7'),
    8: (4783, 'แม่สี8'),
    9: (4784, 'แม่สี9'),
    10: (4785, 'แม่สี10'),
    11: (4786, 'แม่สี11'),
    12: (4787, 'แม่สี12'),
}

def extract_text_multi_pass(img_path):
    try:
        import pytesseract
        from PIL import Image, ImageEnhance
        img = Image.open(img_path)
        w, h = img.size
        img_2x = img.resize((w * 2, h * 2), Image.Resampling.LANCZOS)
        gray = img_2x.convert('L')
        
        t1 = pytesseract.image_to_string(img_2x, lang='tha+eng')
        
        enhancer = ImageEnhance.Contrast(gray)
        enhanced = enhancer.enhance(2.5)
        bw1 = enhanced.point(lambda x: 255 if x > 140 else 0)
        t2 = pytesseract.image_to_string(bw1, lang='tha+eng')
        
        bw2 = enhanced.point(lambda x: 255 if x > 90 else 0)
        t3 = pytesseract.image_to_string(bw2, lang='tha+eng')
        
        return f"{t1}\n{t2}\n{t3}"
    except Exception as e:
        logger.error(f"Error in extract_text_multi_pass: {e}")
        return ""

def parse_paint_screens(image_paths):
    try:
        if isinstance(image_paths, str):
            image_paths = [image_paths]

        # 1. PRIMARY: Gemini 3.8 Flash Multimodal Vision
        gem_data = None
        try:
            vision_prompt = """
คุณคือผู้ช่วย AI วิเคราะห์ภาพหน้าจอเครื่องผสมสี Beger ของร้านค้าวัสดุก่อสร้าง
มีภาพหน้าจอเครื่องผสมสี:
- หน้าต่างคำนวณราคา (Price Dialog)
- หน้าจอสูตรสี (Recipe Screen)

จงอ่านข้อมูลทั้งหมดจากทั้งสองภาพอย่างแม่นยำ 100% และตอบกลับเป็น JSON format เท่านั้น:
{
  "color_code": "รหัสเฉดสี เช่น 103-4",
  "color_name": "ชื่อสี เช่น Orange Frappe",
  "product_series": "ชื่อผลิตภัณฑ์ เช่น BC 2In1Plus กึ่งเงา",
  "base_letter": "ตัวอักษรเบส เช่น A, B, C หรือ D",
  "can_size_raw": "ขนาดที่แสดงบนจอ เช่น 9 L หรือ 1 GL หรือ 1/4 GL",
  "can_size_standard": "ขนาดมาตรฐาน เช่น 2.5 GL (ถ้า 9L) หรือ 1 GL (ถ้า 3.5L) หรือ 1/4 GL (ถ้า 0.9L)",
  "price_base": ตัวเลขราคาเบส (float),
  "price_colorant": ตัวเลขราคาแม่สี (float),
  "price_subtotal": ตัวเลขราคารวมก่อนภาษี (float),
  "price_vat": ตัวเลขภาษี 7% (float),
  "price_total": ตัวเลขราคาสุทธิทั้งหมด (float),
  "colorants": [
    {
      "code": "รหัสแม่สี เช่น 3RF, 7OB, 10YC",
      "number": หมายเลขแม่สี เช่น 3, 7, 10 (int),
      "ml": ปริมาตรเป็น ml (float)
    }
  ]
}
ตอบเฉพาะ JSON เท่านั้น
"""
            raw_json = call_gemini_vision(image_paths, vision_prompt, is_json=True)
            if raw_json:
                gem_data = json.loads(raw_json)
        except Exception as ge:
            logger.warning(f"Gemini Vision for paint screens error: {ge}")

        if gem_data and gem_data.get('color_code'):
            logger.info("Using Gemini 3.8 Flash Vision result for paint screen")
            color_code = str(gem_data['color_code']).strip()
            color_code = re.sub(r'^[^\d]+', '', color_code)
            raw_size = str(gem_data.get('can_size_raw', ''))
            std_size = str(gem_data.get('can_size_standard', ''))
            
            if '9' in raw_size or '2.5' in std_size:
                can_size = '2.5 GL'
                size_display = '2.5 กล. (9 L)'
            elif '18' in raw_size or '5' in std_size:
                can_size = '5 GL'
                size_display = '5 กล. (18 L)'
            elif '1' in std_size and '4' not in std_size:
                can_size = '1 GL'
                size_display = '1 กล. (~3.5 L)'
            else:
                can_size = '1/4 GL'
                size_display = '1/4 กล. (~0.9 L)'

            base_letter = str(gem_data.get('base_letter', 'B')).strip().upper()
            if base_letter in ['0', 'O']:
                base_letter = 'D'
            if base_letter not in ['A', 'B', 'C', 'D']:
                base_letter = 'B'

            base_price = float(gem_data.get('price_base', 0.0))
            col_price = float(gem_data.get('price_colorant', 0.0))
            total_price = float(gem_data.get('price_total', 0.0))
            if total_price == 0.0 and base_price > 0.0:
                total_price = (base_price + col_price) * 1.07
            # ปัดเศษสตางค์ลงเป็นจำนวนเต็มบาทเสมอตามคำสั่งพี่ติ (เฉพาะสีผสม Beger เท่านั้น ห้ามกระทบสินค้าอื่น)
            if total_price > 0:
                total_price = float(math.floor(total_price))
            cost_price = round((base_price * 0.7) + col_price, 2)

            # Map Colorants accurately to COLORANT_ID_MAP
            recipe_items = []
            for col in gem_data.get('colorants', []):
                c_code = str(col.get('code', '')).strip()
                c_num = col.get('number')
                if not c_num:
                    num_m = re.match(r'(\d+)', c_code)
                    if num_m:
                        c_num = int(num_m.group(1))
                c_ml = float(col.get('ml', 0.0))
                if c_num in COLORANT_ID_MAP:
                    cid, cname = COLORANT_ID_MAP[c_num]
                    recipe_items.append({
                        'code': c_code,
                        'id': cid,
                        'name': cname,
                        'ml': c_ml,
                        'qty': round(c_ml / 1000.0, 5)
                    })

            recipe_str = ", ".join([f"{r['name']} ({r['code']}) {r['ml']:.1f}ml" for r in recipe_items]) if recipe_items else ""
            total_ml = sum([r['ml'] for r in recipe_items]) if recipe_items else 0.0

            # Product Name & BOM Mapping
            if can_size == '1/4 GL':
                prod_name = f"สีผสม Beger Cool {color_code} 1/4 กล."
                base_map = {
                    'A': (1767, "เบเยอร์คูลA 1/4กล."),
                    'B': (1766, "เบเยอร์คูลB 1/4กล."),
                    'C': (1765, "เบเยอร์คูลC 1/4กล."),
                    'D': (1764, "เบเยอร์คูลD 1/4กล.")
                }
            elif can_size == '1 GL':
                prod_name = f"สีผสม Beger Cool 2in1 (กึ่งเงา) {color_code} 1 กล."
                base_map = {
                    'A': (344, "เบเยอร์คูล 2in1 เบสA 1กล."),
                    'B': (343, "เบเยอร์คูล 2in1 เบสB 1กล."),
                    'C': (342, "เบเยอร์คูล 2in1 เบสC 1กล."),
                    'D': (341, "เบเยอร์คูล 2in1 เบสD 1กล.")
                }
            elif can_size == '2.5 GL':
                prod_name = f"สีผสม Beger Cool 2in1 (กึ่งเงา) {color_code} 2.5 กล."
                base_map = {
                    'A': (340, "เบเยอร์คูล 2in1 เบสA 2.5กล."),
                    'B': (339, "เบเยอร์คูล 2in1 เบสB 2.5กล."),
                    'C': (338, "เบเยอร์คูล 2in1 เบสC 2.5กล."),
                    'D': (337, "เบเยอร์คูล 2in1 เบสD 2.5กล.")
                }
            else:
                prod_name = f"สีผสม Beger Cool 2in1 (กึ่งเงา) {color_code} 5 กล."
                base_map = {
                    'A': (340, "เบเยอร์คูล 2in1 เบสA 2.5กล."),
                    'B': (339, "เบเยอร์คูล 2in1 เบสB 2.5กล."),
                    'C': (338, "เบเยอร์คูล 2in1 เบสC 2.5กล."),
                    'D': (337, "เบเยอร์คูล 2in1 เบสD 2.5กล.")
                }

            base_id, base_name = base_map.get(base_letter, base_map['B'])

            return {
                'color_code': color_code,
                'can_size': can_size,
                'size_display': size_display,
                'base_letter': base_letter,
                'prod_name': prod_name,
                'base_price': base_price,
                'col_price': col_price,
                'total_price': total_price,
                'cost_price': cost_price,
                'base_id': base_id,
                'base_name': base_name,
                'recipe_items': recipe_items,
                'recipe_str': recipe_str,
                'total_ml': total_ml
            }

        # 2. FALLBACK: Tesseract Multi-pass OCR Heuristics
        all_texts = [extract_text_multi_pass(p) for p in image_paths]
        combined_text = "\n---\n".join(all_texts)
        
        # 1. Extract Color Code
        color_m = re.search(r'(?:เบอร์เฉดสี\s*)?([0-9A-Za-z]+-[0-9A-Za-z]+(?:-[0-9A-Za-z]+)?)', combined_text)
        color_code = color_m.group(1) if color_m else '146-5'
        color_code = re.sub(r'^[^\d]+', '', color_code)
        
        # 2. Extract Size in Liters or Gallons
        if re.search(r'\b(?:9\s*L|9L|2\.5\s*GL|2\.5\s*กล)\b', combined_text, re.IGNORECASE):
            can_size = '2.5 GL'
            size_display = '2.5 กล.'
        elif re.search(r'\b(?:3\.5\s*L|3\.5L|1\s*GL|1\s*กล)\b', combined_text, re.IGNORECASE):
            can_size = '1 GL'
            size_display = '1 กล.'
        elif re.search(r'\b(?:18\s*L|18L|5\s*GL|5\s*กล)\b', combined_text, re.IGNORECASE):
            can_size = '5 GL'
            size_display = '5 กล.'
        else:
            can_size = '1/4 GL'
            size_display = '1/4 กล.'
            
        # 3. Extract Base Price (เบส)
        base_m = re.search(r'เบส[^\d\n]*[:\s]*([0-9\.\,]+)', combined_text)
        base_price = float(base_m.group(1).replace(',', '')) if base_m else 0.0
        
        # 4. Extract Colorant Price (แม่สี)
        col_m = re.search(r'(?:เเม่สี|แม่สี|แผ่สี|เเน่สี|เม่สี|แม่)[^\d\n]*[:\s]*([0-9\.\,]+)', combined_text)
        if col_m:
            col_price = float(col_m.group(1).replace(',', ''))
        else:
            floats = [float(x) for x in re.findall(r'\b\d+\.\d{2}\b', combined_text)]
            floats = [x for x in floats if x not in [7.0, 7.00, base_price]]
            col_price = floats[0] if floats else 0.0
            
        # 5. Extract Total Price (ทั้งหมด)
        tot_m = re.search(r'(?:ทั้งหมด|รวมทั้งสิ้น|ยอดรวม)[^\d\n]*[:\s]*([0-9\.\,]+)', combined_text)
        if tot_m:
            total_price = float(tot_m.group(1).replace(',', ''))
        elif base_price > 0:
            subtotal = base_price + col_price
            vat = round(subtotal * 0.07, 2)
            total_price = round(subtotal + vat, 2)
        else:
            total_price = 0.0

        # ปัดเศษสตางค์ลงเป็นจำนวนเต็มบาทเสมอตามคำสั่งพี่ติ (เฉพาะสีผสม Beger เท่านั้น ห้ามกระทบสินค้าอื่น)
        if total_price > 0:
            total_price = float(math.floor(total_price))
            
        # 6. Extract Base Letter (A, B, C, D)
        base_letter_m = re.search(r'เบส\s*(?:BC\s*2in1Plus\s*กึ่งเงา\s*)?([ABCD0O])', combined_text, re.IGNORECASE)
        if base_letter_m:
            raw_b = base_letter_m.group(1).upper()
            base_letter = 'D' if raw_b in ['D', '0', 'O'] else raw_b
        else:
            shade_num = int(color_code.split('-')[-1]) if '-' in color_code and color_code.split('-')[-1].isdigit() else 3
            if shade_num <= 2:
                base_letter = 'A'
            elif shade_num == 3:
                base_letter = 'B'
            elif shade_num in [4, 5]:
                base_letter = 'C'
            else:
                base_letter = 'D'
                
        if abs(base_price - 1239.00) < 1.0:
            base_letter = 'D'
                
        cost_price = round((base_price * 0.7) + col_price, 2)
        
        # 7. Extract Recipe Colorant ML & Map to แม่สี 1 - 12
        recipe_matches = re.findall(r'(\d+[A-Z]{2})\s*[:\s]*([0-9\.]+)\s*(?:ml|มล)?', combined_text)
        recipe_dict = {}
        for code, ml_str in recipe_matches:
            ml_val = float(ml_str)
            code_clean = code
            if 'WA' in code:
                code_clean = '1WA'
            elif 'YB' in code:
                code_clean = '6YB'
            elif 'GA' in code:
                code_clean = '8GA'
            elif 'KA' in code:
                code_clean = '11KA'
                
            num_m = re.match(r'(\d+)', code_clean)
            if num_m:
                num = int(num_m.group(1))
                if num in COLORANT_ID_MAP:
                    cid, cname = COLORANT_ID_MAP[num]
                    recipe_dict[num] = {
                        'code': code_clean,
                        'id': cid,
                        'name': cname,
                        'ml': ml_val,
                        'qty': round(ml_val / 1000.0, 5)
                    }
        recipe_items = list(recipe_dict.values())
        recipe_str = ", ".join([f"{r['name']} ({r['code']}) {r['ml']:.1f}ml" for r in recipe_items]) if recipe_items else ""
        total_ml = sum([r['ml'] for r in recipe_items]) if recipe_items else 0.0
        
        # Product Name & BOM Mapping
        if can_size == '1/4 GL':
            prod_name = f"สีผสม Beger Cool {color_code} 1/4 กล."
            base_map = {
                'A': (1767, "เบเยอร์คูลA 1/4กล."),
                'B': (1766, "เบเยอร์คูลB 1/4กล."),
                'C': (1765, "เบเยอร์คูลC 1/4กล."),
                'D': (1764, "เบเยอร์คูลD 1/4กล.")
            }
        elif can_size == '1 GL':
            prod_name = f"สีผสม Beger Cool 2in1 (กึ่งเงา) {color_code} 1 กล."
            base_map = {
                'A': (344, "เบเยอร์คูล 2in1 เบสA 1กล."),
                'B': (343, "เบเยอร์คูล 2in1 เบสB 1กล."),
                'C': (342, "เบเยอร์คูล 2in1 เบสC 1กล."),
                'D': (341, "เบเยอร์คูล 2in1 เบสD 1กล.")
            }
        elif can_size == '2.5 GL':
            prod_name = f"สีผสม Beger Cool 2in1 (กึ่งเงา) {color_code} 2.5 กล."
            base_map = {
                'A': (340, "เบเยอร์คูล 2in1 เบสA 2.5กล."),
                'B': (339, "เบเยอร์คูล 2in1 เบสB 2.5กล."),
                'C': (338, "เบเยอร์คูล 2in1 เบสC 2.5กล."),
                'D': (337, "เบเยอร์คูล 2in1 เบสD 2.5กล.")
            }
        else:
            prod_name = f"สีผสม Beger Cool 2in1 (กึ่งเงา) {color_code} 5 กล."
            base_map = {
                'A': (337, "เบเยอร์คูล 2in1 เบสD 2.5กล."),
                'B': (337, "เบเยอร์คูล 2in1 เบสD 2.5กล."),
                'C': (337, "เบเยอร์คูล 2in1 เบสD 2.5กล."),
                'D': (337, "เบเยอร์คูล 2in1 เบสD 2.5กล.")
            }

        base_id, base_name = base_map.get(base_letter, base_map['D'])

        return {
            'color_code': color_code,
            'can_size': can_size,
            'size_display': size_display,
            'base_letter': base_letter,
            'prod_name': prod_name,
            'base_price': base_price,
            'col_price': col_price,
            'total_price': total_price,
            'cost_price': cost_price,
            'base_id': base_id,
            'base_name': base_name,
            'recipe_items': recipe_items,
            'recipe_str': recipe_str,
            'total_ml': total_ml
        }
    except Exception as e:
        logger.error(f"Error in parse_paint_screens: {e}")
        return None

def get_all_active_bases():
    conn = get_db_connection()
    if not conn:
        return []
    try:
        with conn.cursor() as cur:
            sql = "SELECT id, name, stockQuantity, retailPrice FROM product WHERE (name LIKE '%เบส%' OR name LIKE '%base%') AND isActive = 1 AND deletedAt IS NULL"
            cur.execute(sql)
            return cur.fetchall()
    except Exception as e:
        logger.error(f"Error fetching bases: {e}")
        return []
    finally:
        conn.close()

def match_shade_to_base(shade_name, all_bases=None):
    if all_bases is None:
        all_bases = get_all_active_bases()
    if not all_bases:
        return None
        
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
