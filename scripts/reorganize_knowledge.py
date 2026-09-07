import json
import os
import shutil
from datetime import datetime

# Load existing knowledge as base
KNOWLEDGE_PATH = "/opt/smartpos_ai/shop_knowledge.json"
BACKUP_PATH = f"/opt/smartpos_ai/shop_knowledge.json.bak_clean_{datetime.now().strftime('%Y%m%d_%H%M%S')}"

if os.path.exists(KNOWLEDGE_PATH):
    shutil.copy2(KNOWLEDGE_PATH, BACKUP_PATH)
    print(f"Created backup: {BACKUP_PATH}")
    with open(KNOWLEDGE_PATH, "r", encoding="utf-8") as f:
        old_data = json.load(f)
else:
    old_data = {}

new_knowledge = {
    "shop_info": {
        "name": "ร้าน ส.บริการ ท่าข้าม",
        "location": "ตำบลท่าข้าม อำเภอชนแดน จังหวัดเพชรบูรณ์",
        "coordinates": "16.160189, 100.802307",
        "business": "จำหน่ายวัสดุก่อสร้าง อุปกรณ์ประปา ไฟฟ้า สี ปูน ทราย หิน เหล็ก หลังคา ฝ้า เสารั้ว ไม้ฝา ฮาร์ดแวร์ครบวงจร",
        "fleet_vehicles": [
            {"plate": "81-3250", "type": "ดั้มใหญ่", "description": "รถบรรทุกดั้มพ์ใหญ่ ส่งหิน ทราย ปูน อิฐ งานหนัก"},
            {"plate": "82-0686", "type": "รถเครน", "description": "รถบรรทุกติดเครน ยกสินค้าหนัก เสารั้ว แผ่นพื้น"},
            {"plate": "81-2812", "type": "ดั้มเล็ก", "description": "รถบรรทุกดั้มพ์เล็ก เข้าซอยแคบ ส่งงานด่วน"},
            {"plate": "0001", "type": "โฟล์คลิฟท์", "description": "รถยกโฟล์คลิฟท์ประจำโกดัง"},
            {"plate": "0002", "type": "รถตัก", "description": "รถตักหินตักทรายหน้าร้าน"},
            {"plate": "1104", "type": "รถตู้", "description": "รถตู้ประจำร้าน"}
        ],
        "employees": [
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
        ],
        "key_suppliers": [
            {"id": 19, "name": "ส.วัสดุ (บจก. กุลภัทร์วัสดุ พิจิตร)", "keywords": ["ส.วัสดุ", "กุลภัทร์", "วัสดุพิจิตร"]},
            {"id": 3, "name": "เวือร์ท (บจก. เวือร์ท ประเทศไทย / Wurth)", "keywords": ["เวือร์ท", "wurth", "วูร์ท", "หวือ"]},
            {"id": 13, "name": "อินโคซอร์ส (Incosource)", "keywords": ["อินโค", "อินโคซอร์ส", "incosource", "inco"]},
            {"name": "เบเยอร์ (Beger)", "keywords": ["เบเยอร์", "beger", "berger"]},
            {"name": "ชนะยนต์", "keywords": ["ชนะยนต์"]},
            {"name": "สหปลื้ม", "keywords": ["สหปลื้ม"]},
            {"name": "ธงชัย", "keywords": ["ธงชัย"]},
            {"name": "ฉลวย", "keywords": ["ฉลวย"]},
            {"name": "TN", "keywords": ["tn", "ทีเอ็น"]},
            {"name": "ไทยเจริญฯ", "keywords": ["ไทยเจริญ"]},
            {"name": "อดทน", "keywords": ["อดทน"]},
            {"name": "เรืองพร", "keywords": ["เรืองพร"]}
        ]
    },

    "server_infrastructure": {
        "host": {
            "model": "GMKtec M5 Ultra Mini PC",
            "cpu": "AMD Ryzen 7 7730U (8 Cores / 16 Threads สูงสุด 4.5 GHz)",
            "ram_total": "32GB DDR4",
            "storage": "1TB NVMe PCIe 3.0 SSD",
            "os": "Proxmox VE 9.x (Debian Linux Base)",
            "power_protection": "USB UPS ต่อพ่วง apcupsd ป้องกันไฟกระชากและไฟดับอัตโนมัติ 100%"
        },
        "storage_allocation": {
            "container_pool_local_lvm": {
                "total_gb": 816,
                "used_gb": 56,
                "free_gb": 760,
                "free_pct": 93.1,
                "desc": "พูลฮาร์ดดิสก์หลักสำหรับเก็บ Containers ทั้งหมด เหลือพื้นที่ว่างจริงมากถึง 760 GB (ว่างกว่า 93%)"
            },
            "pve_root": {
                "total_gb": 94,
                "used_gb": 69,
                "free_gb": 22,
                "desc": "พื้นที่ระบบปฏิบัติการ Proxmox Host"
            }
        },
        "containers": [
            {"vmid": 100, "name": "mysql-db", "ip": "192.168.1.201", "port": 3306, "disk_gb": 98, "disk_used_gb": 2.0, "disk_free_gb": 91, "role": "MySQL 8.0 Database Master (ฐานข้อมูล sorborikan)"},
            {"vmid": 101, "name": "backend-api", "ip": "192.168.1.202", "port": 8080, "disk_gb": 49, "disk_used_gb": 2.3, "disk_free_gb": 45, "role": "Dart Shelf Backend API Server (Native AOT Binary)"},
            {"vmid": 102, "name": "cloudflare-tunnel", "ip": "192.168.1.203", "disk_gb": 8, "disk_used_gb": 0.8, "disk_free_gb": 7.2, "role": "Cloudflare Named Tunnel Ingress (https://api.namecheap.work)"},
            {"vmid": 104, "name": "local-ai", "ip": "192.168.1.204", "port": 8000, "disk_gb": 246, "disk_used_gb": 28, "disk_free_gb": 207, "ram_gb": 20, "role": "AI Secretary น้องเจนนี่ & คุณแอริค (Ollama Qwen 2.5 14B + Mem0)"},
            {"vmid": 105, "name": "n8n-hub", "ip": "192.168.1.205", "port": 5678, "disk_gb": 16, "disk_used_gb": 3.5, "disk_free_gb": 12.5, "role": "n8n Workflow Automation Hub"}
        ],
        "standby_server": {
            "device_name": "เครื่อง PC 'ms' (User: msiri)",
            "role": "เครื่องสำรองฉุกเฉินประจำร้าน (Cold Standby Server) รับซิงค์จุดเซฟทุก 6 ชั่วโมง พร้อมสลับเป็นเครื่องแม่เปิดบิลขายของต่อได้ทันที 100%"
        }
    },

    "schema_domains": {
        "SALES": {
            "name": "การขาย บิล รายการสินค้า และการชำระเงิน",
            "keywords": ["ยอดขาย", "ขาย", "บิล", "ใบเสร็จ", "เงินสด", "โอน", "กำไร", "รายได้", "ขายดี", "ชำระเงิน", "วางบิล", "วิธีชำระ", "ยอดขายวันนี้", "ยอดขายเดือนนี้", "บิลขาย"],
            "tables": {
                "`order`": "บิลขายสินค้าหน้าร้าน (id, orderNumber, customerId, grandTotal, received, changeAmount, paymentMethod['CASH','TRANSFER','CREDIT'], status['COMPLETED','PENDING','CANCELLED'], branchId, createdAt). *กฎเหล็ก: กรองบิลที่สำเร็จด้วย status != 'CANCELLED' เสมอ",
                "orderitem": "รายการสินค้าในแต่ละบิล (id, orderId, productId, productName, quantity, price, costPrice, total). *กำไรขั้นต้นของรายการ = total - (costPrice * quantity)",
                "order_payment": "ประวัติการรับชำระเงินในบิล (id, orderId, paymentMethod['CASH','TRANSFER','CREDIT'], amount, createdAt)",
                "online_orders": "รายการสั่งซื้อออนไลน์จาก LINE OA / Web LIFF (id, orderNumber, customerName, customerPhone, grandTotal, status['PENDING','APPROVED','REJECTED'], deliveryType, deliveryAddress, createdAt)",
                "shift_summary": "สรุปกะแคชเชียร์ประจำวัน (id, branchId, cashierId, openingCash, closingCash, totalSales, createdAt)"
            }
        },

        "INVENTORY": {
            "name": "สต็อกสินค้า สินค้าขาดสต็อก จุดสั่งซื้อ และสมุดคุมสต็อก",
            "keywords": ["สต็อก", "สต๊อก", "สินค้า", "ของหมด", "ขาดสต็อก", "จุดสั่งซื้อ", "เคลื่อนไหว", "หมวดหมู่", "ราคา", "ราคาทุน", "ราคาขาย", "ต้นทุนล่าสุด", "ต้นทุนเฉลี่ย", "ทุนเฉลี่ย", "ทุนล่าสุด", "wac", "moving wac", "bom", "สินค้าเชื่อมโยง", "สินค้าชุด", "ผูกสินค้า", "ส่วนประกอบ"],
            "tables": {
                "product": "ข้อมูลสินค้าหลัก 7,000+ รายการ (id, barcode, name, retailPrice[ราคาขายปลีก], wholesalePrice[ราคาส่ง], memberRetailPrice, memberWholesalePrice, costPrice[ต้นทุนล่าสุด Last Cost จาก PO ล่าสุด], averageCostPrice[ต้นทุนเฉลี่ยถ่วงน้ำหนัก Moving WAC ใช้คำนวณกำไรแท้จริง], stockQuantity[จำนวนคงเหลือ], reorderPoint[จุดสั่งซื้อ], overstockPoint, categoryId, supplierId, unitId, shelfLocation, isActive[1=ขายปกติ, 0=ปิดใช้งาน], deletedAt[NULL=ใช้งาน]). *กฎเหล็ก: สินค้าที่ขายจริงต้องมี isActive = 1 AND deletedAt IS NULL เสมอ",
                "product_components": "ตารางเชื่อมโยงสูตรประกอบ / BOM สินค้า (id, parent_product_id[รหัสสินค้าแม่/สีผสม/สินค้าชุด], child_product_id[รหัสสินค้าลูก/ถังเบส/แม่สี/ชิ้นส่วน], quantity[อัตราส่วนการใช้/จำนวนชิ้น]). ใช้ตรวจสอบว่าสินค้าใดมีสูตรเชื่อมโยงกับสินค้าอื่นบ้าง หรือสีผสมใช้เบสตัวไหน",
                "product_barcode": "บาร์โค้ดเพิ่มเติม/หลายหน่วยนับของสินค้า (id, productId, barcode, unitName)",
                "stockledger": "สมุดบันทึกการเคลื่อนไหวสต็อกสินค้า (id, productId, transactionType['SALE','STOCK_IN','ADJUSTMENT','DAMAGE'], quantityChange[บวก=รับเข้า, ลบ=ตัดขาย], orderId, note, createdAt)",
                "category": "หมวดหมู่สินค้า 82 หมวด (id, name)",
                "unit": "หน่วยนับสินค้า (id, name: ถุง, ก้อน, คิว, เส้น, แผ่น, แกลลอน, กล่อง, มัด, ปาก, อัน)",
                "shelf": "ที่ตั้งชั้นวางสินค้าในโกดังและหน้าร้าน (id, name, location)"
            }
        },

        "CUSTOMERS": {
            "name": "ลูกค้า บัญชีลูกหนี้ แต้มสะสม และประวัติชำระหนี้",
            "keywords": ["ลูกค้า", "ลูกหนี้", "หนี้", "ค้างชำระ", "แต้ม", "คะแนน", "สมาชิก", "ช่าง", "ผู้รับเหมา", "ตัดหนี้", "ชำระหนี้", "ทวงหนี้", "ดอกเบี้ย", "เกินกำหนด", "ยอดหนี้"],
            "tables": {
                "customer": "ข้อมูลลูกค้าและสมาชิก (id, memberCode, firstName, lastName, phone, currentDebt[ยอดหนี้คงค้าง], totalSpending, currentPoints, creditLimit, isDeleted[0=ใช้งาน], deletedAt[NULL=ใช้งาน]). ⚠️ *กฎเหล็กความปลอดภัย: ตารางนี้ 'ไม่มีคอลัมน์ name' โดยจัดเก็บแยกเป็น firstName และ lastName ห้ามเขียน WHERE name LIKE ... เด็ดขาด ให้ใช้ CONCAT(firstName, ' ', COALESCE(lastName, '')) LIKE ... หรือ (firstName LIKE ... OR lastName LIKE ...)",
                "debtor_transaction": "ประวัติการเพิ่มหนี้/ชำระหนี้ลูกหนี้ (id, customerId, orderId, transactionType['INCREASE','PAYMENT','ADJUSTMENT'], amount, balanceBefore, balanceAfter, note, createdAt)",
                "billing_notes": "ใบวางบิลค้างชำระ (id, documentNo, customerId, totalAmount, dueDate, status['PENDING','PAID','CANCELLED'], createdAt)",
                "point_ledger": "สมุดบันทึกความเคลื่อนไหวแต้มสมาชิก (id, customerId, pointsChange, balanceBefore, balanceAfter, reason, orderId, createdAt)",
                "member_tier": "ระดับสมาชิกและสิทธิประโยชน์ (id, name, discountPercent, pointMultiplier)"
            }
        },

        "PROCUREMENT": {
            "name": "การจัดซื้อ ใบสั่งซื้อ (PO) ผู้แทนจำหน่าย และประวัติการปรับราคาต้นทุน",
            "keywords": ["สั่งซื้อ", "ใบสั่งซื้อ", "po", "ซัพพลายเออร์", "ผู้ผลิต", "รับของเข้า", "ซื้อสินค้า", "ปรับราคา", "ขึ้นราคา", "ลดราคา", "ราคาขึ้น", "ราคาลง", "ประวัติราคา", "ประวัติต้นทุน", "ปรับต้นทุน", "ต้นทุนขึ้น", "ต้นทุนลง", "ทุนขึ้น", "ทุนลง", "ต้นทุนเปลี่ยน"],
            "tables": {
                "supplier": "ข้อมูลผู้แทนจำหน่าย/คู่ค้า (id, code, name, phone, address, creditDays)",
                "purchase_order": "ใบสั่งซื้อสินค้าและใบรับเข้า (id, documentNo, supplierId, totalAmount, status['DRAFT','ORDERED','RECEIVED','CANCELLED'], isPaid, note, createdAt)",
                "purchase_order_item": "รายการสินค้าในใบสั่งซื้อ (id, poId, productId, productName, quantity, costPrice[ต้นทุนรับเข้า], total, receivedQuantity)",
                "product_price_history": "ประวัติการปรับราคาและต้นทุนสินค้า (id, productId, oldCostPrice, newCostPrice, oldRetailPrice, newRetailPrice, changedBy, changeType['MANUAL_EDIT','PO_STOCK_IN'], referenceId, createdAt)"
            }
        },

        "LOGISTICS": {
            "name": "งานจัดส่งสินค้า กองรถ 6 คัน และการเก็บเงินปลายทาง (COD)",
            "keywords": ["ส่งของ", "จัดส่ง", "คิวรถ", "คนขับ", "รถ", "ทะเบียน", "ขนส่ง", "cod", "ปลายทาง", "วิ่ง", "รอบวิ่ง", "ส่งที่ไหน", "ค่าน้ำมัน"],
            "tables": {
                "delivery_jobs": "รายการคิวงานจัดส่งสินค้าปัจจุบัน (id, orderId, driverId, status['PENDING','APPROVED','IN_TRANSIT','DELIVERED','CANCELLED'], createdAt)",
                "delivery_history": "ประวัติงานจัดส่งที่ปิดงานสำเร็จแล้ว (id, orderId, driverName, vehiclePlate, customerName, totalAmount, status, completedAt, distanceKm, slipImageUrl, note)",
                "vehicle_settings": "ข้อมูลรถประจำร้าน 6 คัน (id, vehicle_plate, vehicle_type, fuel_efficiency, note)"
            }
        },

        "HR": {
            "name": "ฝ่ายบุคคล พนักงาน ลงเวลาทำงาน เงินเบิก และเงินเดือน",
            "keywords": ["พนักงาน", "ลูกจ้าง", "ลงเวลา", "เข้างาน", "สาย", "ขาด", "ลา", "ไม่ลา", "มาครบ", "กี่วัน", "วันทำงาน", "เข้างานกี่วัน", "ใครมา", "ใครไม่ลา", "ใครลา", "สถิติการมา", "มาทำงาน", "ขาดงาน", "มาสาย", "วันลา", "ประวัติการลา", "เงินเบิก", "เบิกล่วงหน้า", "เบิก", "เงินเดือน", "ค่าจ้าง", "สลิป"],
            "tables": {
                "employee_profile": "ข้อมูลพนักงานประจำร้าน 10 คนตัวจริง (id, user_id, employee_code, display_name[ชื่อพนักงาน], phone, position, role_type, daily_wage, base_salary, is_active[1=พนักงานปัจจุบัน]). *กรองเฉพาะพนักงานปัจจุบันด้วย is_active = 1 เสมอ",
                "attendance_log": "บันทึกเวลาเข้า-ออกงานประจำวัน (id, employee_id, date, clock_in, clock_out, status, note)",
                "advance_payment": "บันทึกการขอเบิกเงินล่วงหน้า (id, employee_id, amount, remaining_amount[ยอดค้างหัก], status['PENDING','APPROVED','DEDUCTED','PARTIAL','REJECTED'], request_date, reason)",
                "payroll_record": "สลิปเงินเดือน/ค่าจ้างรายงวด (id, employee_id, period_start, period_end, base_salary, daily_wage_total, advance_deductions, net_pay[ยอดรับสุทธิ], status['DRAFT','CONFIRMED','PAID'], paid_at)",
                "leave_request": "ประวัติการขอลาหยุดงาน (id, employee_id, leave_type['SICK','BUSINESS','VACATION'], start_date, end_date, total_days, status['PENDING','APPROVED','REJECTED'], reason)"
            }
        },

        "FINANCIAL": {
            "name": "รายจ่ายทั่วไปของร้าน กำไรสุทธิ และราคาน้ำมัน",
            "keywords": ["รายจ่าย", "ค่าใช้จ่าย", "จ่าย", "ค่าน้ำมัน", "ค่าซ่อม", "ค่าไฟ", "ค่าจิปาถะ", "กำไรสุทธิ", "กระแสเงินสด"],
            "tables": {
                "expense": "บันทึกรายจ่ายร้าน (id, title, amount, category['ค่าน้ำมัน','ค่าซ่อมบำรุง','สาธารณูปโภค','ค่าใช้จ่ายทั่วไป'], type['EXPENSE'], expenseDate, note, createdAt)",
                "fuel_prices": "ราคาน้ำมันที่ใช้คำนวณต้นทุนการวิ่งรถ (id, fuel_type, price, effective_date)"
            }
        }
    },

    "specialized_modules": {
        "paint_tinting": {
            "name": "ระบบผสมสีคอมพิวเตอร์ (Computerized Paint Tinting)",
            "description": "วิเคราะห์ภาพหน้าจอเครื่องผสมสี ถอดสูตรแม่สี (ml) และตรวจสอบการผูกสต็อกถังเบสหลัก (Base A, B, C, D) ขนาด 1 กล. และ 2.5 กล.",
            "core_rule": "กฎเหล็กการเชื่อมโยงสต็อกสีผสม: ปริมาณสีผสมที่ร้านสามารถผสมขายได้จริงถูกจำกัดด้วยสต็อกคงเหลือของ 'ถังเบสหลัก (Base A/B/C/D)' ตัวนั้นๆ เสมอ (ถังเบสเหลือเท่าไหร่ เราก็ผสมขายได้เท่านั้น)",
            "base_mapping": {
                "Base A": "สำหรับสีโทนอ่อน/สีขาว (White/Light Shades)",
                "Base B": "สำหรับสีโทนพาสเทล/สีปานกลาง (Medium/Pastel Shades)",
                "Base C": "สำหรับสีโทนเข้ม/สด (Deep/Accent Shades)",
                "Base D": "สำหรับสีโทนเข้มจัด/สีดำ (Dark/Intense Shades)"
            },
            "store_bases": [
                {"id": 344, "name": "เบเยอร์คูล 2in1 เบสA 1กล."},
                {"id": 340, "name": "เบเยอร์คูล 2in1 เบสA 2.5กล."},
                {"id": 343, "name": "เบเยอร์คูล 2in1 เบสB 1กล."},
                {"id": 339, "name": "เบเยอร์คูล 2in1 เบสB 2.5กล."},
                {"id": 342, "name": "เบเยอร์คูล 2in1 เบสC 1กล."},
                {"id": 338, "name": "เบเยอร์คูล 2in1 เบสC 2.5กล."},
                {"id": 341, "name": "เบเยอร์คูล 2in1 เบสD 1กล."},
                {"id": 337, "name": "เบเยอร์คูล 2in1 เบสD 2.5กล."},
                {"id": 372, "name": "เบเยอรรัสพรูฟกริปเทค 2in1 เบส B 2.5กล."},
                {"id": 371, "name": "เบเยอรรัสพรูฟกริปเทค 2in1 เบส C"}
            ]
        },

        "po_stock_in": {
            "name": "ระบบรับสินค้าเข้า / ใบสั่งซื้อ (PO & Stock-in Copilot)",
            "description": "สแกนรูปภาพบิลส่งของ/ใบกำกับภาษีจากซัพพลายเออร์ สกัดรายการสินค้า จำนวน ราคาทุน คำนวณ Moving WAC และร่างเป็น PO ในระบบ POS ให้กดยืนยัน",
            "moving_wac_formula": "((สต็อกเดิม x ทุนเฉลี่ยเดิม) + (จำนวนรับใหม่ x ทุนใหม่)) / (สต็อกเดิม + จำนวนรับใหม่)",
            "workflow": "รับภาพ ➔ Gemini Vision OCR ➔ จับคู่สินค้า & ซัพพลายเออร์ ➔ คำนวณยอดเงินและส่วนต่างราคา ➔ ส่งการ์ดพร้อมปุ่ม [📋 อนุมัติสร้าง PO ใน POS] ➔ เมื่อยืนยัน บันทึกลงตาราง purchase_order และ purchase_order_item"
        },

        "order_extractor": {
            "name": "ระบบสร้างออเดอร์จากกระดาษลายมือและข้อความแชท (Handwritten Paper & Text Order Engine)",
            "description": "สแกนรูปถ่ายกระดาษจดรายการของลายมือช่าง หรือก๊อปข้อความแชทลูกค้ามาวาง ถอดรายการสินค้า จำนวน และสร้างปุ่มส่งเข้าหน้าจอขายของ POS Desktop ทันที",
            "input_modes": [
                "รูปถ่ายกระดาษจดรายการของ / ลายมือช่าง (Gemini Vision OCR)",
                "รูปภาพแคปหน้าจอแชท LINE ที่ลูกค้าสั่งของ",
                "ข้อความแชทตัวหนังสือที่ก๊อปปี้มาวาง (เช่น 'ปูนเสือ 10 ถุง, ทราย 1 คิว ส่งบ้านช่างศักดิ์ 0812345678')"
            ],
            "workflow": "รับภาพ/ข้อความ ➔ สกัด (สินค้า, จำนวน, หน่วย, ลูกค้า, ที่ส่ง) ➔ smart_find_product จับคู่สต็อกจริง ➔ find_customer_candidates ค้นหาชื่อช่าง/ลูกค้า ➔ สร้างตั๋ว PENDING_QUOTATIONS ➔ แสดงการ์ดพร้อมปุ่ม [🛒 ยืนยันส่งเข้าหน้าขาย POS] ➔ บันทึกลง online_orders ให้แคชเชียร์กดดึงลงหน้าขาย POS ได้ในคลิกเดียว"
        }
    },

    "vernacular_terms": {
        "ปูนโครงสร้าง/ปูนแดง": "ปูนซีเมนต์ปอร์ตแลนด์ประเภท 1 สำหรับงานเทคอนกรีต เสา คาน พื้น (เช่น ช้างแดง, TPI แดง, อินทรีแดง)",
        "ปูนก่อฉาบ/ปูนเขียว/เสือซูเปอร์": "ปูนซีเมนต์ผสมสำหรับงานก่ออิฐและฉาบผนัง เช่น ปูนเสือซุบเปอร์ (ID: 2520), อินทรีเขียว, ดอกบัว",
        "ปูนกาว/กาวซีเมนต์": "ปูนกาวปูกระเบื้อง เช่น ปูนกาวจระเข้เขียว, จระเข้เกเตอร์ (ID: 1702), ปูนกาวเสือ",
        "อิฐบล็อก": "อิฐบล็อกมาตรฐาน 7 ซม. (ID: 4587, ผนัง 1 ตร.ม. ใช้ 13 ก้อน)",
        "อิฐมอญ/อิฐแดง": "อิฐมอญ 2 รู/4 รู (ผนัง 1 ตร.ม. ก่อครึ่งแผ่นใช้ 135 ก้อน)",
        "ทรายหยาบ/ทรายละเอียด": "ทรายผสมคอนกรีตเทพื้น / ทรายฉาบ (1 คิว = ประมาณ 50-60 บุ้งกี๋)",
        "หิน 3/4/หิน 1/หิน 2": "หินเบอร์ 3/4 หรือ หิน 1 ผสมคอนกรีตเทพื้น",
        "เหล็กกล่องกัลวาไนซ์/ซิ้งค์": "เหล็กกล่องกันสนิม ขนาดมาตรฐาน 1.5x3, 2x2, 2x4 นิ้ว",
        "ท่อขาว/ท่อเหลือง/ท่อฟ้า": "ท่อร้อยสายไฟ (ท่อขาว ZB / ท่อเหลือง) และท่อประปา PVC (ท่อฟ้า ตราช้าง/ท่อน้ำไทย)",
        "ไวร์เมช/wiremesh": "ตะแกรงเหล็กไวร์เมชปูพื้นก่อนเทคอนกรีต ขนาด 2x30 ม. หรือ 2x50 ม.",
        "แบรนด์สีพ้องเสียง": "beger = เบเยอร์, berger = เบเยอร์, toa = ทีโอเอ, 2in1 = 2 in 1"
    },

    "concal_v19_formulas": {
        "concrete_1_2_4": "คอนกรีต 1 คิว (กว้าง x ยาว x หนา/100 x 1.05) = ปูนแดง 7 ถุง + ทรายหยาบ 0.5 คิว + หิน 3/4 0.9 คิว + ไวร์เมช",
        "wall_block": "ผนังอิฐบล็อก: อิฐ 13 ก้อน/ตร.ม. + ปูนก่อ 1 ถุง/12 ตร.ม. + ปูนฉาบ 1 ถุง/1 ตร.ม. (ฉาบ 2 ด้าน)",
        "wall_red_brick": "ผนังอิฐมอญ: อิฐ 135 ก้อน/ตร.ม. + ปูนก่อ 1 ถุง/5 ตร.ม. + ปูนฉาบ 1 ถุง/1 ตร.ม.",
        "ceiling_cline": "ฝ้าฉาบเรียบ: แผ่นยิปซั่ม 1.2x2.4 (พื้นที่/2.88) + โครง C-Line 4ม. (พื้นที่ x 1.25) + ปูนฉาบยิปซั่ม + ผ้าเทป",
        "roof_metalsheet": "หลังคาเมทัลชีท: ความกว้างแนวลาด / 0.76ม. = จำนวนแผ่น (สกรูยึด 4 ตัว/ตร.ม.)",
        "paint_coverage": "สีรองพื้น: 1 แกลลอนทาได้ 35 ตร.ม. / สีทับหน้า (ทา 2 เที่ยว): 1 แกลลอนทาได้ 17.5 ตร.ม."
    },

    "financial_formulas": {
        "dual_cost_system": "ระบบต้นทุน 2 มิติของร้าน: 1) product.costPrice = ต้นทุนล่าสุด (Last Cost จากใบรับเข้า PO ล่าสุด ใช้ตั้งราคาขายหน้าร้าน) 2) product.averageCostPrice = ต้นทุนเฉลี่ยถ่วงน้ำหนักเคลื่อนที่ (Moving WAC คำนวณอัตโนมัติจากการรับเข้าสต็อก ใช้คำนวณกำไรแท้จริง Real GP และตีมูลค่าสต็อก)",
        "gross_profit": "กำไรขั้นต้น = ยอดขายสินค้า (oi.total) - ราคาทุนสินค้า (oi.costPrice * oi.quantity)",
        "net_profit": "กำไรสุทธิ = กำไรขั้นต้น - ค่าใช้จ่ายร้านทั้งหมด (SUM(amount) จากตาราง expense ที่ type='EXPENSE')",
        "cash_flow": "กระแสเงินสดหมุนเวียนสุทธิ = (ยอดขายเงินสด + รับชำระหนี้เงินสด) - (รายจ่ายร้าน + เงินเบิกพนักงาน + เงินเดือนจ่ายแล้ว)",
        "sold_below_cost": "สินค้าขายขาดทุน/ต่ำกว่าทุน = รายการใน orderitem ที่ price < costPrice และ costPrice > 0"
    },

    "golden_sql_examples": [
        {
            "domain": "SALES",
            "intent": "ยอดขายวันนี้ พร้อมจำนวนบิลและยอดเงิน",
            "example_question": "ยอดขายวันนี้ได้เท่าไหร่ มีกี่บิล",
            "sql": "SELECT COUNT(id) as total_bills, COALESCE(SUM(grandTotal), 0) as total_sales FROM `order` WHERE DATE(createdAt) = CURDATE() AND status != 'CANCELLED';"
        },
        {
            "domain": "SALES",
            "intent": "ยอดขายเดือนนี้แยกตามวิธีชำระเงิน",
            "example_question": "เดือนนี้ขายได้เท่าไหร่ แยกเงินสด เงินโอน เครดิต",
            "sql": "SELECT paymentMethod, COUNT(id) as total_bills, COALESCE(SUM(grandTotal), 0) as total_sales FROM `order` WHERE MONTH(createdAt) = MONTH(CURDATE()) AND YEAR(createdAt) = YEAR(CURDATE()) AND status != 'CANCELLED' GROUP BY paymentMethod;"
        },
        {
            "domain": "SALES",
            "intent": "สินค้าขายดี 10 อันดับแรกตลอดกาล หรือในเดือนนี้",
            "example_question": "สินค้าอะไรขายดีที่สุด 10 อันดับ",
            "sql": "SELECT oi.productName, SUM(oi.quantity) as total_qty, SUM(oi.total) as total_sales FROM orderitem oi JOIN `order` o ON oi.orderId = o.id WHERE o.status != 'CANCELLED' GROUP BY oi.productId, oi.productName ORDER BY total_qty DESC LIMIT 10;"
        },
        {
            "domain": "SALES",
            "intent": "ยอดขายรายวันย้อนหลัง 7 วันล่าสุด",
            "example_question": "ขอยอดขายย้อนหลัง 7 วันล่าสุด",
            "sql": "SELECT DATE(createdAt) as sale_date, COUNT(id) as bills, SUM(grandTotal) as daily_sales FROM `order` WHERE status != 'CANCELLED' AND createdAt >= DATE_SUB(CURDATE(), INTERVAL 7 DAY) GROUP BY DATE(createdAt) ORDER BY sale_date DESC;"
        },
        {
            "domain": "INVENTORY",
            "intent": "ค้นหาสินค้าตามชื่อและเช็คสต็อก",
            "example_question": "ปูนเสือซูเปอร์เหลือสต็อกเท่าไหร่",
            "sql": "SELECT id, barcode, name, stockQuantity, retailPrice, costPrice, averageCostPrice FROM product WHERE isActive = 1 AND deletedAt IS NULL AND name LIKE '%ปูนเสือ%' LIMIT 10;"
        },
        {
            "domain": "INVENTORY",
            "intent": "สินค้าที่มีการเคลื่อนไหวที่ขาดสต็อกหรือถึงจุดสั่งซื้อ",
            "example_question": "สินค้าที่มีการเคลื่อนไหว ที่ขาดสต๊อก หรือที่ถึงจุดสั่งซื้อมีกี่รายการ",
            "sql": "SELECT COUNT(DISTINCT p.id) as moving_shortage_count, COUNT(DISTINCT CASE WHEN o.createdAt >= DATE_SUB(NOW(), INTERVAL 90 DAY) THEN p.id END) as recent_90d_count FROM product p JOIN orderitem oi ON p.id = oi.productId JOIN `order` o ON oi.orderId = o.id WHERE p.isActive = 1 AND p.deletedAt IS NULL AND o.status != 'CANCELLED' AND (p.stockQuantity <= 0 OR (p.reorderPoint > 0 AND p.stockQuantity <= p.reorderPoint));"
        },
        {
            "domain": "INVENTORY",
            "intent": "สินค้าที่ถึงจุดสั่งซื้อ (Reorder Point)",
            "example_question": "สินค้าที่ถึงจุดสั่งซื้อมีอะไรบ้าง",
            "sql": "SELECT name, stockQuantity, reorderPoint, retailPrice, costPrice FROM product WHERE reorderPoint > 0 AND stockQuantity <= reorderPoint AND isActive = 1 AND deletedAt IS NULL ORDER BY (stockQuantity / reorderPoint) ASC LIMIT 15;"
        },
        {
            "domain": "INVENTORY",
            "intent": "ประวัติการเคลื่อนไหวสต็อกสินค้าล่าสุด (Stock Ledger)",
            "example_question": "ดูประวัติการเคลื่อนไหวสต็อกของ ปูนเสือซุบเปอร์",
            "sql": "SELECT sl.createdAt, sl.quantityChange, sl.transactionType, sl.note, p.name FROM stockledger sl JOIN product p ON sl.productId = p.id WHERE p.name LIKE '%ปูนเสือซุบเปอร์%' ORDER BY sl.createdAt DESC LIMIT 10;"
        },
        {
            "domain": "INVENTORY",
            "intent": "สินค้าที่มีการเชื่อมโยงกับสินค้าอื่น หรือ สินค้าชุด BOM",
            "example_question": "สินค้าที่มีการเชื่อมโยงกับสินค้าอื่นมีกี่รายการ",
            "sql": "SELECT COUNT(DISTINCT pc.parent_product_id) as total_active_parents, COUNT(DISTINCT pc.child_product_id) as total_active_children, COUNT(*) as total_links FROM product_components pc JOIN product p1 ON pc.parent_product_id = p1.id JOIN product p2 ON pc.child_product_id = p2.id WHERE p1.isActive = 1 AND p1.deletedAt IS NULL;"
        },
        {
            "domain": "CUSTOMERS",
            "intent": "ค้นหาข้อมูลลูกค้าตามชื่อหรือนามสกุล (ป้องกันบั๊ก name)",
            "example_question": "ขอรายละเอียดลูกค้าชื่อ เจ๊สี่ หน่อย",
            "sql": "SELECT id, memberCode, firstName, lastName, phone, address, currentDebt, totalSpending, currentPoints, creditLimit FROM customer WHERE (firstName LIKE '%เจ๊สี่%' OR lastName LIKE '%เจ๊สี่%' OR CONCAT(firstName, ' ', COALESCE(lastName, '')) LIKE '%เจ๊สี่%') AND (isDeleted = 0 OR isDeleted IS NULL) LIMIT 5;"
        },
        {
            "domain": "CUSTOMERS",
            "intent": "สรุปลูกหนี้คงค้างทั้งหมดและยอดรวม",
            "example_question": "ลูกหนี้ทั้งหมดมีกี่คน ยอดหนี้รวมเท่าไหร่",
            "sql": "SELECT COUNT(id) as total_debtors, COALESCE(SUM(currentDebt), 0) as total_debt FROM customer WHERE currentDebt > 0 AND (isDeleted = 0 OR isDeleted IS NULL);"
        },
        {
            "domain": "CUSTOMERS",
            "intent": "รายชื่อลูกหนี้ที่มียอดค้างชำระสูงสุด 10 อันดับแรก",
            "example_question": "ใครติดหนี้เยอะที่สุด 10 คนแรก",
            "sql": "SELECT id, firstName, lastName, phone, currentDebt, totalSpending FROM customer WHERE currentDebt > 0 AND (isDeleted = 0 OR isDeleted IS NULL) ORDER BY currentDebt DESC LIMIT 10;"
        },
        {
            "domain": "CUSTOMERS",
            "intent": "ประวัติการชำระหนี้ล่าสุด",
            "example_question": "ช่วงนี้มีใครมาชำระหนี้บ้าง",
            "sql": "SELECT dt.createdAt, c.firstName, c.lastName, dt.amount, dt.balanceBefore, dt.balanceAfter, dt.note FROM debtor_transaction dt JOIN customer c ON dt.customerId = c.id WHERE dt.transactionType = 'PAYMENT' ORDER BY dt.createdAt DESC LIMIT 10;"
        },
        {
            "domain": "CUSTOMERS",
            "intent": "คำนวณลูกหนี้ผิดนัดชำระและคิดดอกเบี้ยปรับ 3%",
            "example_question": "ลูกหนี้ที่ผิดนัดจ่ายแต่ละคนเกินมากี่วันแล้ว ถ้าคิดดอกเบี้ย 3% แต่ละคนต้องจ่ายเพิ่มเท่าไหร่",
            "sql": "SELECT c.id, c.firstName, c.lastName, c.phone, c.currentDebt, DATEDIFF(CURDATE(), MAX(dt.createdAt)) as overdue_days, ROUND(c.currentDebt * 0.03, 2) as interest_3pct, ROUND(c.currentDebt * 1.03, 2) as total_amount_with_interest FROM customer c LEFT JOIN debtor_transaction dt ON c.id = dt.customerId WHERE c.currentDebt > 0 AND (c.isDeleted = 0 OR c.isDeleted IS NULL) GROUP BY c.id, c.firstName, c.lastName, c.phone, c.currentDebt ORDER BY c.currentDebt DESC LIMIT 10;"
        },
        {
            "domain": "LOGISTICS",
            "intent": "สรุปสถิติการวิ่งส่งของแยกตามทะเบียนรถ 6 คัน",
            "example_question": "รถแต่ละคันวิ่งส่งของไปกี่รอบแล้ว",
            "sql": "SELECT vehiclePlate, COUNT(id) as total_trips, SUM(totalAmount) as total_delivered_amount FROM delivery_history GROUP BY vehiclePlate ORDER BY total_trips DESC;"
        },
        {
            "domain": "LOGISTICS",
            "intent": "สรุปผลงานคนขับแต่ละคน",
            "example_question": "คนขับคนไหนส่งของเยอะที่สุด",
            "sql": "SELECT driverName, COUNT(id) as jobs_completed, SUM(totalAmount) as total_delivered_amount FROM delivery_history GROUP BY driverName ORDER BY jobs_completed DESC;"
        },
        {
            "domain": "HR",
            "intent": "สรุปการลงเวลาเข้างานประจำวัน",
            "example_question": "วันนี้พนักงานมาทำงานกี่คน มีใครมาบ้าง",
            "sql": "SELECT ep.display_name, al.clock_in, al.clock_out, al.status FROM attendance_log al JOIN employee_profile ep ON al.employee_id = ep.id WHERE al.date = CURDATE() ORDER BY al.clock_in ASC;"
        },
        {
            "domain": "HR",
            "intent": "สถิติวันทำงานและวันลาประจำสัปดาห์นี้ ใครมาครบ 6 วัน ใครไม่ลา",
            "example_question": "อาทิตย์นี้ใครมาครบ 6 วันบ้าง ใครไม่ลาบ้าง",
            "sql": "SELECT e.id, e.display_name, COALESCE(att.days_worked, 0) as days_worked, COALESCE(lv.total_leave_days, 0) as total_leave_days, 'WEEKLY_ATTENDANCE' as query_type FROM employee_profile e LEFT JOIN (SELECT employee_id, COUNT(DISTINCT date) as days_worked FROM attendance_log WHERE date >= DATE_SUB(CURDATE(), INTERVAL WEEKDAY(CURDATE()) DAY) AND date <= DATE_ADD(DATE_SUB(CURDATE(), INTERVAL WEEKDAY(CURDATE()) DAY), INTERVAL 5 DAY) GROUP BY employee_id) att ON e.id = att.employee_id LEFT JOIN (SELECT employee_id, SUM(total_days) as total_leave_days FROM leave_request WHERE status = 'APPROVED' AND start_date >= DATE_SUB(CURDATE(), INTERVAL WEEKDAY(CURDATE()) DAY) AND start_date <= DATE_ADD(DATE_SUB(CURDATE(), INTERVAL WEEKDAY(CURDATE()) DAY), INTERVAL 5 DAY) GROUP BY employee_id) lv ON e.id = lv.employee_id WHERE e.is_active = 1 ORDER BY days_worked DESC, total_leave_days ASC;"
        },
        {
            "domain": "HR",
            "intent": "รายการพนักงานที่ขอเบิกเงินล่วงหน้าและยอดคงเหลือ",
            "example_question": "มีพนักงานคนไหนเบิกเงินไปบ้าง ยอดค้างหักเท่าไหร่",
            "sql": "SELECT ep.display_name, ap.amount, ap.remaining_amount, ap.status, ap.request_date FROM advance_payment ap JOIN employee_profile ep ON ap.employee_id = ep.id WHERE ap.status IN ('APPROVED', 'PARTIAL') ORDER BY ap.remaining_amount DESC;"
        },
        {
            "domain": "PROCUREMENT",
            "intent": "ใบสั่งซื้อสินค้าล่าสุดและสถานะ",
            "example_question": "มีใบสั่งซื้ออะไรค้างอยู่บ้าง",
            "sql": "SELECT po.id, po.documentNo, s.name as supplierName, po.totalAmount, po.status, po.createdAt FROM purchase_order po LEFT JOIN supplier s ON po.supplierId = s.id WHERE po.status IN ('DRAFT', 'ORDERED') ORDER BY po.createdAt DESC LIMIT 10;"
        },
        {
            "domain": "PROCUREMENT",
            "intent": "สินค้าที่มีการปรับราคาทุนขึ้นย้อนหลัง จากใบรับเข้าสินค้า (PO)",
            "example_question": "ขอรายการสินค้าที่มีการปรับราคาขึ้นในช่วง 2 เดือนที่ผ่านมาหน่อย",
            "sql": "SELECT poi.productName, MIN(poi.costPrice) as min_po_cost, MAX(poi.costPrice) as max_po_cost, ROUND(MAX(poi.costPrice) - MIN(poi.costPrice), 2) as diff_amount, ROUND(((MAX(poi.costPrice) - MIN(poi.costPrice)) / MIN(poi.costPrice)) * 100, 1) as diff_pct FROM purchase_order_item poi JOIN purchase_order po ON poi.poId = po.id WHERE po.createdAt >= DATE_SUB(CURDATE(), INTERVAL 2 MONTH) AND poi.costPrice > 0 GROUP BY poi.productId, poi.productName HAVING max_po_cost > min_po_cost ORDER BY diff_amount DESC LIMIT 20;"
        },
        {
            "domain": "FINANCIAL",
            "intent": "สรุปรายจ่ายของร้านประจำเดือนนี้แยกตามหมวดหมู่",
            "example_question": "เดือนนี้ร้านมีค่าใช้จ่ายอะไรบ้าง รวมเท่าไหร่",
            "sql": "SELECT category, COUNT(id) as count, SUM(amount) as total_expense FROM expense WHERE (type = 'EXPENSE' OR type IS NULL) AND MONTH(expenseDate) = MONTH(CURDATE()) AND YEAR(expenseDate) = YEAR(CURDATE()) GROUP BY category ORDER BY total_expense DESC;"
        },
        {
            "domain": "FINANCIAL",
            "intent": "กำไรสุทธิประจำเดือน (หักค่าใช้จ่ายร้านแล้ว)",
            "example_question": "เดือนนี้ร้านได้กำไรสุทธิเท่าไหร่ หลังหักค่าใช้จ่าย",
            "sql": "SELECT (COALESCE(SUM(oi.total - (oi.costPrice * oi.quantity)), 0) - (SELECT COALESCE(SUM(amount), 0) FROM expense WHERE (type = 'EXPENSE' OR type IS NULL) AND MONTH(expenseDate) = MONTH(CURDATE()) AND YEAR(expenseDate) = YEAR(CURDATE()))) as net_profit, COALESCE(SUM(oi.total), 0) as total_sales, (SELECT COALESCE(SUM(amount), 0) FROM expense WHERE (type = 'EXPENSE' OR type IS NULL) AND MONTH(expenseDate) = MONTH(CURDATE()) AND YEAR(expenseDate) = YEAR(CURDATE())) as total_expense FROM orderitem oi JOIN `order` o ON oi.orderId = o.id WHERE o.status != 'CANCELLED' AND MONTH(o.createdAt) = MONTH(CURDATE()) AND YEAR(o.createdAt) = YEAR(CURDATE());"
        }
    ]
}

# Write reorganized knowledge
with open(KNOWLEDGE_PATH, "w", encoding="utf-8") as f:
    json.dump(new_knowledge, f, ensure_ascii=False, indent=2)

print(f"Successfully reorganized and saved: {KNOWLEDGE_PATH}")
print(f"Total domains: {len(new_knowledge['schema_domains'])}")
print(f"Total specialized modules: {len(new_knowledge['specialized_modules'])}")
print(f"Total golden examples: {len(new_knowledge['golden_sql_examples'])}")
