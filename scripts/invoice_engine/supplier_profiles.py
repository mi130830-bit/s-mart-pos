"""
Supplier Profiles & Domain Knowledge Registry
Contains supplier identification rules, core product categories, and parser bindings.
"""

SUPPLIER_PROFILES = {
    "THONGCHAI": {
        "id": 1,
        "key": "THONGCHAI",
        "name": "ร้านธงชัย (ธงไชยการไฟฟ้า)",
        "short_name": "ธงชัย",
        "tax_id": "",
        "aliases": [
            "ธงชัย", "ธงไชย", "thongchai", "ฝากพี่เล็ก"
        ],
        "core_categories": ["อุปกรณ์ไฟฟ้า", "หลอดไฟ", "สายไฟ"],
        "core_keywords": [
            "เบรกเกอร์", "ช้าง", "วายนัท", "แท่งกราวด์", "แหวกาว", "แท่งกราว", 
            "อิวาชิ", "iwachi", "ซีเบิร์ก", "zeberg", "zb", "ตู้ไฟ", "คอนซูมเมอร์"
        ],
        "parser_type": "handwritten",
        "default_terms": "เงินสด / เครดิต",
        "vat_mode": "none",
    },
    "RUANGPORN": {
        "id": 32,
        "key": "RUANGPORN",
        "name": "หจก. เรืองพรวัสดุ (เรืองพร)",
        "short_name": "เรืองพร",
        "tax_id": "",
        "aliases": [
            "เรืองพร", "เรืองพรวัสดุ", "ruangporn", "ใบฝากสินค้า", 
            "084-512-0809", "0845120809", "042-814888", "061-564-4566", "332-3-03140-5"
        ],
        "core_categories": ["เหล็ก", "เหล็กกล่อง", "กัลวาไนซ์"],
        "core_keywords": [
            "กล่องเหลี่ยมgi", "กล่องเหลี่ยม", "เหล็กกล่อง", "กัลวาไนซ์", "ม่วง", "gi"
        ],
        "parser_type": "standard",
        "default_terms": "เงินสด",
        "vat_mode": "none",
    },

    "SURASIT": {
        "id": 19,
        "key": "SURASIT",
        "name": "บจก. สุรสิทธิ์ค้าวัสดุ (ส.วัสดุ / พิจิตร)",
        "short_name": "ส.วัสดุ (สุรสิทธิ์ค้าวัสดุ)",
        "tax_id": "0665554000051",
        "aliases": [
            "สุรสิทธิ์", "กุลภัทร์", "ส.วัสดุ", "0665554000051", "0665549000051", 
            "ชมชีระเวช", "ทับคล้อ", "พิจิตร", "siv69", "iv69", "surasit", "kulaphat"
        ],
        "core_categories": ["ปูนซีเมนต์", "ไฟเบอร์ซีเมนต์", "ฝ้าเพดาน", "สมาร์ทบอร์ด", "ไม้ฝา"],
        "core_keywords": [
            "ปูน", "เสือ", "ช้าง", "สมาร์ทบอร์ด", "ไม้ฝา", "ระบายอากาศ", "SCG", "LC", 
            "ซีเมนต์", "แผ่น", "ซูเปอร์", "โครงสร้าง", "ฟรีสลิง", "ฟรี-สลิง"
        ],
        "parser_type": "surasit",
        "default_terms": "เครดิต 30 วัน",
        "vat_mode": "inclusive",
    },
    "WURTH": {
        "id": 3,
        "key": "WURTH",
        "name": "บริษัท เวือร์ท (ประเทศไทย) จำกัด (Wurth)",
        "short_name": "เวือร์ท (Wurth)",
        "tax_id": "0105533003389",
        "aliases": [
            "wurth", "wuerth", "เวือร์ท", "0105533003389", "4183619375", "130404336", "w-max"
        ],
        "core_categories": ["เคมีภัณฑ์ก่อสร้าง", "สีสเปรย์", "เครื่องมือช่าง"],
        "core_keywords": [
            "ซิลิโคน", "อะคลิลิค", "อะคริลิค", "สเปรย์", "w-max", "wurth", "ขาว", "ใส", "ดำ", "ซีลแลนท์"
        ],
        "parser_type": "standard",
        "default_terms": "เครดิต 30 วัน",
        "vat_mode": "exclusive", # 7% VAT added
    },
    "INCOSOURCE": {
        "id": 13,
        "key": "INCOSOURCE",
        "name": "บริษัท อินโคซอร์ส จำกัด (Incosource Co., Ltd.)",
        "short_name": "อินโคซอร์ส (Incosource)",
        "tax_id": "0115564025074",
        "aliases": [
            "incosource", "อินโคซอร์ส", "0115564025074", "inco"
        ],
        "core_categories": ["ฮาร์ดแวร์ทั่วไป", "ประปา", "สีและทินเนอร์", "เครื่องมือช่าง"],
        "core_keywords": [
            "ก๊อก", "ระดับน้ำ", "ลูกกลิ้ง", "ทินเนอร์", "ปากกา", "บุ้งกี๋", "sanwa", "deli", "somic", "ics"
        ],
        "parser_type": "standard",
        "default_terms": "เครดิต 30 วัน",
        "vat_mode": "exclusive", # 7% VAT added
    },
    "CHALUAY": {
        "id": 55,
        "key": "CHALUAY",
        "name": "ร้านฉลวยคอนกรีต (ดงขุย ชนแดน เพชรบูรณ์)",
        "short_name": "ฉลวยคอนกรีต",
        "tax_id": "",
        "aliases": [
            "ฉลวย", "ดงขุย", "056-769287", "096-769287", "chaluay", "กล้วย", "กล้วยคอนกรีต", "ร้านกล้วยคอนกรีต"
        ],
        "core_categories": ["คอนกรีตหล่อสำเร็จ", "อิฐบล็อก", "ท่อระบายน้ำ"],
        "core_keywords": [
            "บล็อก", "อิฐ", "วงบ่อ", "วง", "ฝาบ่อ", "คอนกรีต", "ท่อ", "ท่อระบายน้ำ", "ท่อระบาย", "ท่อ 60", "ท่อ60"
        ],
        "parser_type": "simple",
        "default_terms": "เงินสด / ส่งถึงร้าน",
        "vat_mode": "none",
    },
    "KING_BANGKOK": {
        "id": 34,
        "key": "KING_BANGKOK",
        "name": "บริษัท คิงบางกอก อินเตอร์เทรด จำกัด (King Bangkok / EUROX)",
        "short_name": "คิงบางกอก (EUROX)",
        "tax_id": "0105545012035",
        "aliases": [
            "คิงบางกอก", "kingbangkok", "k.b.i.", "eurox", "kbi", "0105545012035", "c-03144"
        ],
        "core_categories": ["อุปกรณ์ยึดติด", "เครื่องมือช่าง", "ใบตัดเพชร"],
        "core_keywords": [
            "ตะปู", "ปืน", "ใบตัด", "eurox", "st25", "f30", "f50", "เลื่อย", "กาพ่นสี"
        ],
        "parser_type": "standard",
        "default_terms": "เครดิต 60 วัน",
        "vat_mode": "exclusive",
    },
    "ODTHON": {
        "id": 2,
        "key": "ODTHON",
        "name": "ร้านอดทน (Odthon)",
        "short_name": "อดทน",
        "tax_id": "",
        "aliases": [
            "อดทน", "odthon", "orta69", "orta"
        ],
        "core_categories": ["อุปกรณ์งานปูน", "เครื่องมือช่าง", "ฮาร์ดแวร์ทั่วไป", "สีและเคมีภัณฑ์", "ตะปู สกรู"],
        "core_keywords": [
            "เกรียง", "กะบะปูน", "ถังปูน", "ขัดมัน", "ด้ามไม้",
            "พลั่ว", "ดินสอ", "หัวแร้ง", "ถ่าน", "ใบกบ", "ใบมีด", "ตะปู", "แลคเกอร์", "lobster"
        ],
        "parser_type": "simple",
        "default_terms": "เครดิต 30 วัน",
        "vat_mode": "none",
    },
    "BEGER": {
        "id": 5,
        "key": "BEGER",
        "name": "บริษัท เบเยอร์ จำกัด (Beger)",
        "short_name": "เบเยอร์ (Beger)",
        "tax_id": "0105547029156",
        "aliases": [
            "beger", "เบเยอร์", "0105547029156", "1026080", "f258e01"
        ],
        "core_categories": ["สีและเคมีภัณฑ์", "สีทาอาคาร"],
        "core_keywords": [
            "สี", "รองพื้น", "beger", "คูล", "ชิลด์", "ทินเนอร์"
        ],
        "parser_type": "standard",
        "default_terms": "เครดิต 30 วัน",
        "vat_mode": "exclusive",
    },
    "SIAM_GTG": {
        "id": 15,
        "key": "SIAM_GTG",
        "name": "สหมะขามสัก (Siam GTG)",
        "short_name": "สหมะขามสัก (Siam GTG)",
        "tax_id": "",
        "aliases": [
            "siam", "gtg", "สหมะขามสัก", "มีนารัตน์", "in6902118"
        ],
        "core_categories": ["ท่อและข้อต่อ", "PVC"],
        "core_keywords": [
            "ท่อ", "ข้อต่อ", "pvc", "กาวทาท่อ"
        ],
        "parser_type": "simple",
        "default_terms": "เครดิต 30 วัน",
        "vat_mode": "none",
    },
    "ATTA": {
        "id": 35,
        "key": "ATTA",
        "name": "บริษัทวงแหวนพิพัฒนา จำกัด (ATTA / AsiaTic)",
        "short_name": "วงแหวนพิพัฒนา (ATTA)",
        "tax_id": "",
        "aliases": [
            "วงแหวนพิพัฒนา", "วงแหวน", "atta", "asiatic", "asiaticsanitaire", "pnb069", "in260961"
        ],
        "core_categories": ["สุขภัณฑ์", "โถสุขภัณฑ์", "อุปกรณ์ห้องน้ำ"],
        "core_keywords": [
            "ชักโครก", "โถสุขภัณฑ์", "สุขภัณฑ์", "กดบน", "กดข้าง", "สองชิ้น", "ชิ้นเดียว",
            "ms1201", "ms2435", "ms2436", "asiatic", "atta"
        ],
        "parser_type": "standard",
        "default_terms": "เครดิต 30 วัน",
        "vat_mode": "none",
    },
}

def detect_supplier_profile(text: str, image_path: str = "") -> dict:
    """
    Detects which supplier profile matches the OCR text and image name.
    Returns the profile dict or a default generic profile.
    """
    text_lower = (text or "").lower()
    img_lower = str(image_path or "").lower()

    # Priority 1: Tax IDs (exact match)
    for key, prof in SUPPLIER_PROFILES.items():
        tax_id = prof.get("tax_id")
        if tax_id and tax_id in text:
            return prof

    # Priority 2: Distinct Aliases in OCR text
    scores = {}
    for key, prof in SUPPLIER_PROFILES.items():
        score = 0
        for alias in prof["aliases"]:
            alias_lower = alias.lower()
            if alias_lower in text_lower:
                score += 3
            if alias_lower in img_lower:
                score += 2
        if score > 0:
            scores[key] = score

    if scores:
        best_key = max(scores, key=scores.get)
        return SUPPLIER_PROFILES[best_key]

    # Fallback to SURASIT if common keywords found, else INCOSOURCE
    if "วงแหวน" in text or "atta" in text_lower or "asiatic" in text_lower:
        return SUPPLIER_PROFILES["ATTA"]
    if "กุล" in text or "ส.วัสดุ" in text or "ปูน" in text:
        return SUPPLIER_PROFILES["SURASIT"]
    if "wurth" in text_lower or "เวือร์ท" in text:
        return SUPPLIER_PROFILES["WURTH"]
        
    return SUPPLIER_PROFILES["SURASIT"]
