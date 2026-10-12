import re
import pymysql

SYNONYM_MAP = {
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
}

def parse_product_search(text):
    clean = text.lower()
    
    # 1. Match clusters
    matched_clusters = []
    for cluster_id, synonyms in SYNONYM_MAP.items():
        sorted_syns = sorted(synonyms, key=len, reverse=True)
        found_in_cluster = False
        for syn in sorted_syns:
            if syn in clean:
                found_in_cluster = True
                break
        if found_in_cluster:
            matched_clusters.append(cluster_id)
            # Remove ALL synonyms of this cluster from text
            for syn in sorted_syns:
                clean = clean.replace(syn, ' ')

    # 2. Clean stopwords
    stopwords = [
        'ตรวจสอบ', 'เช็ค', 'ค้นหา', 'รายการ', 'ให้หน่อย', 'ส่วนที่เป็น', 'ส่วนที่เป้น', 
        'มีทั้งหมด', 'มีกี่รายการ', 'กี่รายการ', 'กี่ชิ้น', 'กี่อัน', 'กี่ถุง', 'กี่กระป๋อง', 
        'กี่กล.', 'กี่คิว', 'กี่แผ่น', 'กี่เส้น', 'กี่', 'ทั้งหมด', 'หน่อย', 'ช่วย', 'ครับ', 
        'ค่ะ', 'พี่ติ', 'ในร้าน', 'ในคลัง', 'สต็อก', 'สต๊อก', 'ราคา', 'ค้นหา', 'มีไหม', 
        'มีอะไรบ้าง', 'มี', 'บ้าง', 'อะไร', 'เป็น', 'เป้น', 'ส่วน', 'ที่', 'ให้', 'ดู', 
        'ของ', 'ตัว', 'แบบ', 'ชนิด', 'สี', 'ปูน', 'ว่า', 'เท่าไหร่', 'เท่าไร'
    ]
    for sw in stopwords:
        clean = clean.replace(sw, ' ')

    clean = re.sub(r'[^\w\s\.\-]', ' ', clean)
    tokens = [t.strip() for t in clean.split() if len(t.strip()) > 1]
    
    clauses = []
    for c_id in matched_clusters:
        syns = SYNONYM_MAP[c_id]
        or_parts = [f"name LIKE '%{s}%'" for s in syns]
        clauses.append(f"({' OR '.join(or_parts)})")
        
    for tok in tokens:
        clauses.append(f"name LIKE '%{tok}%'")
        
    if not clauses:
        return None
        
    where_sql = ' AND '.join(clauses)
    return f"SELECT id, name, retailPrice, stockQuantity FROM product WHERE isActive = 1 AND deletedAt IS NULL AND {where_sql} ORDER BY stockQuantity DESC, name ASC LIMIT 30;"

def main():
    test_queries = [
        "ตรวจสอบรายการสีให้หน่อย ส่วนที่เป้น beger berger 2in1 มีทั้งหมดกี่รายการ",
        "เช็คสต็อกปูนเสือซุปเปอร์",
        "มีสี TOA 4Seasons กี่รายการ",
        "เช็คราคาเมทัลชีท มีอะไรบ้าง",
        "มีกริปเทค 2in1 กี่รายการ",
        "ตรวจสอบ จระเข้ เกเตอร์ มีของไหม",
        "เช็คสต็อกสีดูลักซ์"
    ]
    
    conn = pymysql.connect(
        host='192.168.1.201',
        user='admin',
        password='1234',
        database='sorborikan',
        charset='utf8mb4',
        cursorclass=pymysql.cursors.DictCursor
    )
    
    with conn.cursor() as cur:
        for q in test_queries:
            sql = parse_product_search(q)
            print(f"\n===============================")
            print(f"Query: {q}")
            print(f"Generated SQL: {sql}")
            if sql:
                cur.execute(sql)
                rows = cur.fetchall()
                print(f"Result count: {len(rows)} items")
                for r in rows[:4]:
                    print(f"  - [{r['id']}] {r['name']} | Stock: {r['stockQuantity']} | Price: ฿{r['retailPrice']}")
    conn.close()

if __name__ == '__main__':
    main()

