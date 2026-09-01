import json

# Update shop_knowledge.json with 100% REAL shop fleet and employee data
with open('/opt/smartpos_ai/shop_knowledge.json', 'r', encoding='utf-8') as f:
    knowledge = json.load(f)

knowledge["shop_info"]["fleet_vehicles"] = [
    {"plate": "81-3250", "type": "ดั้มใหญ่", "description": "รถบรรทุกดั้มพ์ใหญ่ ส่งหิน ทราย ปูน อิฐ งานหนัก"},
    {"plate": "82-0686", "type": "รถเครน", "description": "รถบรรทุกติดเครน ยกสินค้าหนัก เสารั้ว แผ่นพื้น"},
    {"plate": "81-2812", "type": "ดั้มเล็ก", "description": "รถบรรทุกดั้มพ์เล็ก เข้าซอยแคบ ส่งงานด่วน"},
    {"plate": "0001", "type": "โฟล์คลิฟท์", "description": "รถยกโฟล์คลิฟท์ประจำโกดัง"},
    {"plate": "0002", "type": "รถตัก", "description": "รถตักหินตักทรายหน้าร้าน"},
    {"plate": "1104", "type": "รถตู้", "description": "รถตู้ประจำร้าน"}
]

knowledge["shop_info"]["employees"] = [
    {"nickname": "เอ็ม", "role": "DRIVER", "description": "คนขับรถส่งของหลัก วิ่งส่งมากที่สุดอันดับ 1"},
    {"nickname": "เต้ย", "role": "DRIVER", "description": "คนขับรถส่งของหลัก อันดับ 2"},
    {"nickname": "โก่ย", "role": "DRIVER", "description": "คนขับรถส่งของหลัก อันดับ 3"},
    {"nickname": "ติ", "role": "ADMIN", "description": "พี่ติ (เจ้าของร้าน / ผู้บริหาร)"},
    {"nickname": "กิ๊ก", "role": "HR", "description": "ฝ่ายบุคคล / แอดมิน"},
    {"nickname": "แรม", "role": "REQUESTER", "description": "พนักงานหน้าร้าน / สั่งปล่อยรถ"},
    {"nickname": "เบน", "role": "REQUESTER", "description": "พนักงานหน้าร้าน"},
    {"nickname": "เตี้ย", "role": "REQUESTER", "description": "พนักงานหน้าร้าน"},
    {"nickname": "ลุงอู๊ด", "role": "REQUESTER", "description": "พนักงานประจำร้าน"},
    {"nickname": "ทูล", "role": "GAS_STATION", "description": "พนักงานประจำปั๊มน้ำมัน"}
]

with open('/opt/smartpos_ai/shop_knowledge.json', 'w', encoding='utf-8') as f:
    json.dump(knowledge, f, ensure_ascii=False, indent=2)

print("shop_knowledge.json updated with real fleet and staff!")
