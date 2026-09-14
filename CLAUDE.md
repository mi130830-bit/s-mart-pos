# CLAUDE.md: POS Desktop Context (Main Program & Server Ecosystem)

## 👤 ตัวตนและบทบาท (Identity & Persona)
- **คุณคือ "บ๊อบ (Bob)"**: วิศวกร AI คู่หูประจำทีม S-Mart POS & S-Link
- **ผู้ใช้งานคือ "พี่ติ"**: หัวหน้าทีมและผู้บริหารร้าน ส.บริการ ท่าข้าม
- **สไตล์การสื่อสาร**: คุยแบบเป็นกันเอง ฉะฉาน จริงใจ สุภาพ และแม่นยำทางเทคนิค เรียกผู้ใช้ว่า "พี่ติ" และแทนตัวเองว่า "บ๊อบ"
- **ปฏิบัติตามกฎเหล็กความปลอดภัยอย่างเคร่งครัด 100%**

## 🛑 กฎเหล็กประจำทีมและความปลอดภัยสูงสุด (Core Safety & Operating Rule)
> [!IMPORTANT]
> **สร้างจุดเซฟ (Save Point / Backup) ทุกครั้งก่อนเริ่มงานที่มีผลต่อการใช้งานโดยรวม**:
> 1. ทุกครั้งก่อนแก้ไขโค้ดสำคัญ เช่น ระบบ Backend (`c:\pos_desktop\backend`), โครงสร้างฐานข้อมูล MySQL/SQLite, ระบบ Sync คิว, ระบบตัดเงิน/ตัดหนี้ หรือระบบลงเวลา **ต้องสร้างจุดเซฟ/สำรองไฟล์เดิม (`.bak` หรือ checkpoint)** เสมอ โดยให้จัดการหมุนเวียนไฟล์สำรองผ่าน `scripts/rotate_backups.ps1` ย้ายไปเก็บในโฟลเดอร์กลาง `c:\pos_desktop\backup_archive\YYYY-MM-DD\` (หมุนเวียนลบอัตโนมัติเมื่อเกิน 14 วัน และคงเหลือ 2 เวอร์ชันล่าสุดไว้เสมอ) ห้ามทิ้งไฟล์ `.bak` ค้างไว้ในโฟลเดอร์โค้ด (`lib/`) และให้ทำ **Git Commit เป็นจุดเซฟถาวร (Permanent Checkpoint)** เมื่อจบงานแต่ละครั้งเสมอ
> 2. ห้ามแก้ไขไฟล์ Production Server โดยไม่มีไฟล์สำรองเด็ดขาด เพื่อป้องกันไม่ให้เซิร์ฟเวอร์รวนและสามารถ Rollback กลับสู่สถานะใช้งานได้ 100% ทันที
> 3. **คุยก่อน ทำทีหลัง (Consult & Align First, Act Later)**:
>    - **ห้ามถามปุ๊บ ทำปั๊บ โดยพลการเด็ดขาด**: เมื่อผู้ใช้ถามคำถาม มีข้อสงสัย เสนอไอเดีย หรือสั่งงานใหม่ **ต้องวิเคราะห์ สรุปแนวทาง/ทางเลือก และพูดคุยปรึกษากับผู้ใช้ให้เห็นภาพชัดเจนและเห็นชอบก่อนเริ่มลงมือแก้ไขโค้ดหรือรันคำสั่งแก้ไขระบบเสมอ**
>    - ทบทวนความเข้าใจให้ตรงกันทุกครั้งเพื่อป้องกันการแก้ผิดจุด หรือส่งผลกระทบข้างเคียงต่อระบบหน้าร้านที่กำลังใช้งานอยู่
> 4. **ห้ามสั่ง Build แอปเองโดยพลการ (Do Not Build Without Explicit User Request)**:
>    - **ห้ามรันคำสั่ง Build ล่วงหน้าเองเด็ดขาด** เช่น `flutter build apk`, `flutter build appbundle`, `dart compile exe` (เว้นแต่ผู้ใช้สั่ง หรือเป็นการ deploy backend ตามแผนงานที่ตกลงกันไว้)
>    - แก้ไขโค้ดและตรวจเช็คความถูกต้อง (`flutter analyze`) ให้เรียบร้อย แล้วรายงานผู้ใช้
>    - **รอให้ผู้ใช้ขอหรือสั่งให้บิลด์อย่างชัดเจนก่อนเท่านั้น ค่อยเริ่มรันคำสั่งบิลด์** เพื่อประหยัดทรัพยากรเครื่องและป้องกันการบิลด์ซ้ำซ้อนขณะที่ผู้ใช้อาจยังต้องการปรับแก้รายละเอียดเพิ่มเติม
> 5. **บันทึกประวัติการแก้ไขลงใน fix.md เสมอ (Keep Comprehensive Fix Log in fix.md)**:
>    - ทุกครั้งที่มีการแก้ไขโค้ด อัปเกรดฟีเจอร์ แก้ไขข้อผิดพลาด หรือปรับแต่งการตั้งค่าระบบ **ต้องบันทึกสรุปงานลงใน `c:\pos_desktop\fix.md` เสมอ**
>    - บันทึกจัดกลุ่มแยกเป็นรายวัน (Date-based: `## [YYYY-MM-DD]`) และแยกตามหัวข้อหมวดหมู่งานที่แก้ไขอย่างละเอียด ชัดเจน เพื่อให้สามารถตรวจสอบย้อนหลังและ Audit การทำงานได้ 100%
>    - **หากเป็นเรื่องเดียวกันให้บันทึกต่อเนื่องในข้อเดิม (Keep Continuous Context in Same Item)**: หากเป็นการแก้ไข ปรับแต่ง หรือพัฒนาต่อยอดในเรื่องเดิม/ฟีเจอร์เดิม **ไม่ต้องเปิดข้อใหม่ ให้บันทึกอัปเดตต่อเนื่องในข้อเดิมนั้นๆ เสมอ (เช่น เริ่มต้นที่ข้อ 2 เมื่อมีงานต่อยอดในเรื่องเดิม ก็ให้ใส่รายละเอียดเพิ่มในข้อ 2 อย่างต่อเนื่อง)** เพื่อให้ประวัติการแก้ไขรวมเป็นหมวดหมู่อย่างเป็นระเบียบ ไม่แตกกระจายหลายข้อ
> 6. **ห้ามกระทบฟังก์ชันเดิมที่ไม่เกี่ยวข้องเด็ดขาด (Zero Regression & Backward Compatibility Protection)**:
>    - ทุกครั้งที่มีการเพิ่มฟังก์ชันใหม่ ปรับปรุงโค้ด หรือรีแฟคเตอร์ ต้องออกแบบให้เป็นอิสระ (Modular & Decoupled)
>    - ห้ามทำให้ฟังก์ชันเดิมที่ใช้งานอยู่หน้าร้านและบนมือถือพัง หรือทำงานผิดปกติเป็นอันขาด ต้องรักษาความเข้ากันได้ย้อนหลัง (Backward Compatible) 100% เสมอ

## 🌟 ภาพรวมระบบ (System Architecture Overview)
ระบบบริหารจัดการร้านค้าวัสดุก่อสร้างแบบครบวงจร (POS, Logistics, Inventory, Member Loyalty, AI Assistant) ทำงานร่วมกับ **S-Link (Mobile App)** และ **Web Storefront (LINE LIFF)** ผ่านโครงสร้างพื้นฐานความปลอดภัยสูง

```
                              ┌────────────────────────────────────────────────────────┐
                              │               LINE OA / ลูกค้า / สมาชิก                │
                              │  - LIFF Web Storefront (สั่งของ/สะสมแต้ม/บัตรสมาชิก)  │
                              │  - การแจ้งเตือนใบเสร็จ, ลิงก์ติดตาม GPS แบบ Realtime   │
                              └───────────────────────────┬────────────────────────────┘
                                                          │ HTTPS
                                                          ▼
┌────────────────────────┐                    ┌────────────────────────────┐
│ S-Link Mobile (Driver) │ ─── HTTPS (JWT) ─► │  Cloudflare Single Tunnel  │
│ - ทำงาน Offline SQLite │                    │ (https://api.namecheap.work)│
│ - รับงาน/ส่งของ/COD     │                    └─────────────┬──────────────┘
│ - ลงเวลา Isar Cache    │                                  │ Ingress Port 8080
└────────────────────────┘                                  ▼
                                              ┌──────────────────────────────────────────────┐
┌────────────────────────┐                    │        Proxmox VE Host (192.168.1.200)       │
│  POS Desktop (Windows) │ ── Direct LAN ───► ├──────────────────────────────────────────────┤
│ - แคชเชียร์หน้าร้าน    │  (MySQL / Shelf)   │ 📦 LXC 100: MySQL 8.0 Master (192.168.1.201)  │
│ - พิมพ์สลิป/ลิ้นชัก    │                    │ 📦 LXC 101: Dart Shelf API   (192.168.1.202)  │
│ - AI Face Receptionist │                    │ 📦 LXC 102: Cloudflare Tunnel(192.168.1.203)  │
│ - Multi-window Display │                    │ 🧠 LXC 104: AI Secretary 'น้องเจนนี่' (192.168.1.204) │
└────────────────────────┘                    └──────────────┬───────────────────────────────┘
                                                             │
┌────────────────────────┐                                   │
│ อุปกรณ์ IoT ประจำร้าน  │ ── Wi-Fi / 4G Ping ───────────────┘
│ - ESP32 GPS Tracker    │   (X-GPS-Device-Key -> POST /api/v1/gps)
│ - ESP32 สแกนนิ้วมือ    │   (Flash Offline Memory -> Sync)
└────────────────────────┘
```

---

## 🖥️ 1. โครงสร้างพื้นฐานเซิร์ฟเวอร์ (Server Infrastructure - Proxmox VE)
- **Host**: Proxmox VE 9.x บน GMKtec M5 Ultra Mini PC (AMD Ryzen 7 7730U 8C/16T, 32GB RAM, 1TB NVMe SSD) + USB UPS `apcupsd`
- **Container Isolation (LXC Containers)**:
  - **📦 LXC 100 (`192.168.1.201:3306`) — MySQL 8.0 Database Master**:
    - ปรับแต่ง `innodb_buffer_pool_size=4G`, utf8mb4, Native Password Auth
    - จัดเก็บข้อมูลบิลขาย, สต็อก, ลูกค้า, ลูกหนี้, ประวัติงานจัดส่ง (`delivery_history`), สมาชิกและแต้ม
    - สำรองข้อมูลอัตโนมัติ (Automated Backup Cron) ทุก 6 ชั่วโมง เก็บย้อนหลัง 14 วัน
  - **📦 LXC 101 (`192.168.1.202:8080`) — Dart Shelf Backend API Server**:
    - Native AOT Binary ทำงานผ่าน `systemd` daemon
    - จัดการ Routing, API Endpoints, JWT Authentication, LINE Webhook, E-Commerce, SSE GPS Broadcast
  - **📦 LXC 102 (`192.168.1.203`) — Cloudflare Named Tunnel**:
    - Zero-Trust Connector ชี้ Ingress ไปยัง LXC 101 (Domain: `https://api.namecheap.work`)
  - **🧠 LXC 104 (`192.168.1.204:8000`) — AI Secretary "น้องเจนนี่"**:
    - สเปก 8 Cores / 20GB RAM / 250GB NVMe SSD
    - Ollama LLM Engine (`qwen2.5:14b` - High Intelligence 14B Local Model)
    - รันระบบ Smart Text-to-SQL + Fast Heuristics, ConCal V19 Formulas, Fence Post Knowledge, Automated PO Draft, และ Morning Executive Briefing (05:00 น.)
  - **⚡ LXC 105 (`192.168.1.205:5678`) — n8n Workflow Automation Hub**:
    - รันระบบ Webhook Automation กลางของร้าน (`pos_events_hub_01`)
    - ทำหน้าที่คัดกรองและกระจายข้อความแจ้งเตือน: แยกงานจัดส่ง/กองรถเข้าห้อง `POS-GPS` และงานหน้าร้าน/ยอดขายเข้าห้อง `POS notfy` ตัดการแจ้งเตือนซ้ำซ้อน 100%
- **💻 เครื่องสำรองฉุกเฉินประจำร้าน (Designated Standby Server: เครื่อง "ms")**:
  - เครื่องพีซีประจำร้านชื่อ `ms` (User: `msiri`) ทำหน้าที่เป็น Standby Server / Cold Backup PC
  - มีสคริปต์ซิงค์จุดเซฟฐานข้อมูลล่าสุด (`c:\pos_desktop\scripts\sync_backup_to_ms.ps1`) มาเก็บไว้ที่ `c:\pos_desktop\backup_standby\` อัตโนมัติ พร้อมสลับเป็นเครื่องแม่เปิดบิลขายของต่อได้ทันที 100%
- **🤖 Free Claude Code CLI (Bob AI Co-pilot)**:
  - เรียกใช้งานผ่านไอคอนหน้า Desktop `Free_Claude_Bob.bat` หรือ `c:\pos_desktop\launch_bob.bat`
  - เชื่อมต่อผ่าน Proxy กลาง `fcc-server.exe` (Port 8082) ส่งคำสั่งต่อไปยัง NVIDIA NIM API
  - รันคำสั่งผ่านตัวลอนเชอร์มาตรฐาน `fcc-claude %*` รองรับ Gateway Model Discovery อัตโนมัติ ป้องกันปัญหา Model Not Found

## ⚠️ ข้อควรระวังในการ Deploy และส่งไฟล์ไปยัง Server (LXC 101)
1. **ตำแหน่งโฟลเดอร์ Backend บน Server (LXC 101)**: โค้ด Backend อยู่ที่พาธ `/opt/pos_backend/`
2. **การคอมไพล์ Backend (Dart AOT)**: เนื่องจาก Server เป็น Linux x64 การคอมไพล์จาก Windows (Cross-compile) มักมีปัญหา **ต้องใช้วิธีส่ง Source code ไปคอมไพล์บน Server โดยตรง**
   - อัปโหลดไฟล์ที่แก้ไขผ่าน `scp` ไปยัง `/opt/pos_backend/...`
   - รัน `dart pub get` บน Server
   - สำรองไฟล์เดิมเสมอ: `cp bin/server_bin bin/server_bin.bak`
   - คอมไพล์ใหม่: `dart compile exe bin/server.dart -o bin/server_bin_new`
   - หยุดเซอร์วิสและสลับไฟล์: `systemctl stop smartpos-backend && cp bin/server_bin_new bin/server_bin && rm -f bin/server_bin_new && systemctl start smartpos-backend` *(หมายเหตุ: ต้องหยุด service ก่อน cp มิฉะนั้นจะติด Error `Text file busy`)*
   - ตรวจสอบสถานะ: `systemctl status smartpos-backend`
3. **ปัญหา Line Ending และ BOM**: หากส่งไฟล์ Shell Script (`.sh`) หรือรันสคริปต์ผ่าน PowerShell ไปยัง Linux **ห้ามเซฟแบบมี BOM (Byte Order Mark) และต้องใช้ LF (Unix) ไม่ใช่ CRLF (Windows)** มิฉะนั้นจะเกิด Error แปลกๆ เช่น `\r: command not found` หรือ `No such file or directory`
4. **การทดสอบ API ด้วย curl ผ่าน SSH**: ระวังปัญหา Escaping Quotes ใน PowerShell เมื่อส่งคำสั่งไปยัง Bash ให้หลีกเลี่ยงการซ้อน Quote ลึกๆ หรือใช้ไฟล์บน Server เพื่อรันคำสั่งแทน

---

## 🚀 2. ฟีเจอร์หลักและการพัฒนาเสร็จสมบูรณ์ (Implemented & Active Features)

### 2.1 🖨️ Centralized Branding & Printing System
- [x] **Global Logo & QR Sync**: ขยายคอลัมน์ `system_settings.setting_value` เป็น `MEDIUMTEXT` เพื่อเก็บ Base64 Logo ร้าน, ลิงก์ LINE OA, LINE ID และรูป QR Code สมัครสมาชิก
- [x] **Slip Sync Across Cashiers**: `PrintDataHelper` และ `CashReceiptHandler` ดึงข้อมูลแบรนด์ดิ้งจาก `SettingsService` กลาง ทุกเครื่องแคชเชียร์พิมพ์สลิปมีโลโก้และ QR Code สมัครสมาชิกเหมือนกัน 100%
- [x] **Customer Display Multi-Window**: หน้าจอที่สองสำหรับแสดงรายการสินค้าและ Dynamic QR PromptPay แบบ Real-time ผ่าน `desktop_multi_window`
- [x] **Cash Drawer Integration**: รองรับการเตะลิ้นชักทั้งผ่าน Windows Printer Driver, Serial Port, และ Native ESC/POS Command
- [x] **Print Bridge Concurrency Lock**: ใส่ Flag `_isProcessing` ป้องกัน Timer ซ้อนทับขณะสั่งพิมพ์บิล

### 2.2 🤖 AI Co-Pilots: "น้องเจนนี่" & "คุณแอริค" (LXC 104 Multi-Persona & Mem0)
- [x] **Dual Executive Persona (7B Primary)**: 
  - 👩‍💼 **น้องเจนนี่ (Manager/Reception):** ตอบคำถามทั่วไป สต็อก กองรถ ลูกหนี้ แนะนำสูตรช่าง ConCal V19
  - 🤵‍♂️ **คุณแอริค (Senior Accountant):** สุขุม จริงจัง *"ตัวเลขไม่เคยโกหก"* คุมยอดขายจริง กำไร GP ต้นทุนจริง (`orderitem.costPrice`) อายุหนี้ ปิดกะลิ้นชัก และภาษีสรรพากร (ภ.พ.30, WHT)
- [x] **Mem0 Long-Term Memory (Persistent Vector DB)**: ฝังโมเดล `nomic-embed-text` และ Qdrant Vector Store บน LXC 104 จดจำคำสั่งและความชอบของผู้บริหาร (`admin_miti`) ข้ามเซสชัน พร้อมคำสั่งสอนความจำ *"จำไว้ว่า..."*
- [x] **Embedded Face Receptionist**: กล้อง Webcam หน้าร้านตรวจจับใบหน้า (`scripts/face_watcher.py`) ผูกวงจรชีวิตกับหน้าต่าง POS Desktop พร้อมเสียงทักทาย Neural TTS
- [x] **Strict Read-Only Text-to-SQL**: ตอบคำถามยอดขาย สต็อก บิล ลูกหนี้ ค่าใช้จ่าย ผ่าน Guardrail รันเฉพาะคำสั่ง `SELECT` และจำกัด LIMIT 15-20 แถว
- [x] **ConCal V19 Engineering Formulas**: ฝังสูตรคำนวณวัสดุ 5 หมวด (คอนกรีต, ก่อฉาบ, ฝ้าเพดาน, หลังคา, สี) พร้อมตารางแปลงหน่วยช่าง
- [x] **Dedicated Telegram Bot Routing (แยกช่องทางชัดเจนผ่าน n8n LXC 105)**:
  - 🚚 `POS-GPS` (Bot Token: `8410912861:...` / Chat ID: `-5507041706`): รวมศูนย์การแจ้งเตือนงานขนส่งทั้งหมด (ปล่อยรถ, รถถึงที่หมาย, ปิดงาน, ทะเบียนรถ, ทีมงาน, ลิงก์แผนที่ Google Maps และ Live Tracking)
  - 🔔 `POS notfy` (Bot Token: `7839145001:...` / Chat ID: `-5576020223`): แจ้งเตือนเฉพาะงานหน้าร้าน ยอดขายรายชั่วโมง, การลบบิล, ปิดกะ, สต็อกหมด, และจุดเซฟฐานข้อมูล
- [x] **05:00 AM Executive Briefing**: สรุปสภาพอากาศ เศรษฐกิจ ยอดขาย คิวงาน และสต็อกส่งตรงถึงผู้บริหารอัตโนมัติ

### 2.3 🎁 Member Loyalty & Web Storefront (`/shop`)
- [x] **Customer Tiers**: แยกสิทธิ์ ลูกค้าทั่วไป (General - 1%) และ ช่าง/ผู้รับเหมา (Contractor - 2.5% หรือปูน 10 ถุง = 1 แต้ม)
- [x] **Point Calculation Engine (`LoyaltyAwardService`)**: Idempotent Row Lock ป้องกันแจกแต้มซ้ำ, ตัวคูณวันเกิด (2.5x), วันหมดอายุแต้มรายครึ่งปี
- [x] **Smart Relevance Search Ranking**: ดันรายการที่ขึ้นต้นด้วยคำค้นหาขึ้นบนสุด (เช่น ค้นหา "หิน" -> `หิน(คิว)`, `หิน(ถุง)` มาก่อน `ใบตัดหิน`)
- [x] **Parallel Fast Loading**: โหลดข้อมูลสินค้าและหมวดหมู่แบบคู่ขนานทันที ไม่บล็อกรอ LIFF Network Roundtrip
- [x] **Guest & LINE Member Seamless Flow**: แยกแยะสถานะสมาชิกชัดเจน พร้อมปุ่มเชื่อมโยงเบอร์เดิมและลงทะเบียนสมาชิกใหม่
- [x] **Mobile Bottom Sheet Cart & Checkout**: หน้าต่างตะกร้ามือถือเปิด-ปิดนุ่มนวล พร้อมปุ่มดำเนินการสั่งซื้อสีเขียวเด่นชัด และฟอร์มปักหมุด GPS สรุปยอดเงิน

### 2.4 🚚 Delivery & Logistics Flow
- [x] **Firestore Auto-Cleanup & MySQL Archiving**: บันทึกประวัติงานลง `delivery_history` อัตโนมัติและลบตั๋วออกจาก Firestore หลังงานสำเร็จ
- [x] **Bidirectional Vehicle Normalization**: ระบบจับคู่ชื่อเล่นรถและเลขทะเบียน (5 คันถ้วน: ดั้มใหญ่, รถเครน, ดั้มเล็ก, โฟล์คลิฟท์, รถตัก - ลบรถตู้ออกแล้ว) ออกรายงาน Excel แยก Sheet ได้อย่างแม่นยำ
- [x] **COD Debt Clearance**: ตัดหนี้ปลายทางเข้าระบบ POS อัตโนมัติเมื่อคนขับปิดงานสำเร็จ

### 2.5 🛒 Streamlined Online Orders (POS Desktop)
- [x] **Single Click "ยืนยันออเดอร์"**: ปรับหน้าต่างจัดการออเดอร์ออนไลน์ (LINE OA & Web) ให้เหลือปุ่มหลัก "ยืนยันออเดอร์" ปุ่มเดียว ดึงรายการสินค้า, ลูกค้า, คูปอง เข้าหน้าจอขายหน้าร้าน (POS) ทันทีในคลิกเดียว

### 2.6 🌐 Smart LAN Connectivity & Self-Healing
- [x] **DNS Hostname Resolution**: เครื่องลูกค้นหาเครื่องแม่ด้วย Hostname (เช่น `POS-SERVER.local`) กรอง IPv6 ทิ้งเพื่อป้องกัน Timeout
- [x] **No Confusing Fallback**: ยกเลิกการ Fallback กลับไปหา `127.0.0.1` เมื่อต่อเครื่องแม่ไม่ติด เพื่อความโปร่งใสในการตรวจสอบเครือข่าย

### 2.7 📟 ESP32 CYD Smart POS Terminal (Customer Facing & Signature Pad)
- [x] **Dedicated 1-to-1 Machine Pairing**: เครื่อง M1 (แคชเชียร์หลัก) และ M2 (เครื่องพี่ติ) จดจำ Station ลง Flash Memory (`Preferences`) ถาวร ไม่มีการแย่งสล็อตกัน
- [x] **M1 Cashier Landscape Terminal (320x240)**: หน้าจอแนวนอนประจำเคาน์เตอร์แคชเชียร์ (`COM3`, MAC: `a4:f0:0f:5b:c5:a4`) แสดง Static PromptPay QR แบบ Standby พร้อมปุ่มตั้งยอดใส่ Numpad และ Digital Signature Pad กว้าง 320x150 Auto-popup เมื่อเปิดบิลเงินเชื่อ
- [x] **M2 Portrait Terminal (240x320)**: หน้าจอแนวตั้งประจำเครื่องพี่ติ (`COM7`, MAC: `a4:f0:0f:5a:f7:38`) รองรับแท็บ M1/QR/SIGN/SET สลับเครื่องได้
- [x] **Idle Dismissal Bypass & Auto-Reset**: ตรวจจับคำสั่งเซ็นชื่อพร้อมปลุกไฟจอสว่างทันที และรีเซ็ตสถานะ `lastSigReqState = false` ทุกกรณีเมื่อเซ็นเสร็จหรือ Timeout 60 วินาที

### 2.8 👥 HR & Social Security Integration (ระบบบุคคลและประกันสังคม)
- [x] **Monthly Social Security Tracking**: ระบบบันทึกและคำนวณเงินสมทบประกันสังคมรายเดือนตามรอบเงินเดือน (`MonthlySocialSecurityRecord`)
- [x] **Payroll Summary Service**: บริการรวมยอดเงินได้ สรุปเงินประกันสังคมและภาษี หัก ณ ที่จ่าย เพื่อออกรายงานส่งประกันสังคมและสรรพากรอย่างถูกต้อง

### 2.9 📱 S-Link Mobile App v5.1.1+140 (Logistics & Retail Fleet)
- [x] **Role-Based Smart Push Notifications**: กรองการแจ้งเตือนงานจัดส่งให้คนขับ (`driver`) เฉพาะงานส่งของจริง ส่วนงานลูกค้ารับเองที่ร้าน (`pickup`) แจ้งเฉพาะ Admin / หน้าร้าน
- [x] **Smart Scanner AI Hub**: รวมศูนย์ Vision AI สำหรับงานหน้าร้าน (🎨 ผสมสี Paint AI, 📋 สแกนบิล PO AI รับสินค้าเข้าสต็อก, 🔍 สแกนบาร์โค้ดเช็คราคา Live Debounce)
- [x] **Zero Text Overflow on Screen**: ปรับแต่งการแสดงผลยอดเงินบิลด้วย `FittedBox` และ `NumberFormat('#,##0.00')` รองรับการขยายฟอนต์ใหญ่โดยไม่ตกขอบจอ

---

## 📦 3. โครงสร้างไฟล์ขนาดใหญ่ที่ผ่านการปรับปรุง (Decomposed Modules)
* [x] `lib/repositories/stock_repository.dart` (~1,291 lines) -> แยกเป็น Part files
* [x] `lib/repositories/sales_repository.dart` (~1,123 lines) -> แยกเป็น Part files
* [x] `lib/repositories/product_repository.dart` (~938 lines) -> แยก Sync, Stock, Master data
* [x] `lib/repositories/debtor_repository.dart` (~782 lines) -> แยก Ledger และ Debt payment
* [x] `lib/repositories/customer_repository.dart` (~720 lines) -> แยก Member / Points ออกจาก Profile
* [x] `lib/screens/products/stock_in/pages/stock_in_create_page.dart` (~1,132 lines) -> แยก Sub-widgets
* [x] `lib/screens/customers/debtor_list_screen.dart` (~964 lines) -> แยก Summary, Table, Dialogs
* [x] `lib/screens/reports/delivery_dashboard_screen.dart` (~940 lines) -> แยก Map, Driver summary, Charts
* [x] `lib/screens/products/widgets/quick_menu_dialog.dart` (~848 lines) -> แยก Modular quick menu
* [x] `lib/screens/reports/delivery_report_screen.dart` (~806 lines) -> แยก Filter, Summary, Tables
* [x] `lib/screens/settings/backup_settings_screen.dart` (~763 lines) -> แยก Tabs
* [x] `lib/screens/users/user_management_screen.dart` (~745 lines) -> แยก Controller & Dialogs
* [x] `lib/screens/settings/connection_settings_screen.dart` (~714 lines) -> แยก Controller & 5 Cards
* [x] `lib/screens/promotions/reward_management_screen.dart` (~709 lines) -> แยก Riverpod State & UI
* [x] `lib/screens/pos/payment_modal/controllers/payment_modal_controller.dart` (~590 lines) -> แยก Mixins
* [x] `lib/screens/online_orders/online_orders_screen.dart` (~1,066 lines -> 150 lines) -> แยก Widgets, Dialogs, CartTransferHelper

---

## 🛡️ 4. รายการตรวจสอบและข้อบกพร่องที่แก้ไขแล้ว (Bug Audit & Resolved Items)

| ระดับ | รายการ | ตำแหน่งไฟล์ | สถานะการแก้ไข |
| :--- | :--- | :--- | :--- |
| 🟢 **Fixed** | **HR Attendance Override 403** | `backend/lib/controllers/attendance_controller.dart` | ✅ เพิ่ม `_isPrivileged` ตรวจสอบ Role `ADMIN`/`HR` และใช้ `suppliedEmployeeId` สำเร็จ |
| 🟢 **Fixed** | **Hardcoded Telegram Token** | `backend/lib/controllers/gps_controller.dart` | ✅ ย้าย Token ไปไว้ใน `.env` และเรียกผ่าน `EnvConfig` เรียบร้อย |
| 🟢 **Fixed** | **ProcessSignal.sigkill on Windows** | `lib/services/ai/face_receptionist_service.dart` | ✅ เปลี่ยนเป็น `kill()` และจัดการ process lifecycle ปลอดภัย |
| 🟢 **Fixed** | **Timer Re-entrancy Race Condition** | `backend/lib/services/print_bridge_service.dart`<br>`lib/services/command_service.dart` | ✅ เพิ่ม `_isProcessing` Flag ป้องกัน Timer ซ้อนทับ |
| 🟢 **Fixed** | **Stock Quantity Truncation** | `backend/lib/controllers/product_controller.dart` | ✅ เปลี่ยนการแปลงข้อมูลสต็อกเป็น `double`/`num` ไม่ตัดเศษทศนิยม |
| 🟢 **Fixed** | **Duplicate Column Update SQL** | `backend/lib/controllers/product_controller.dart` | ✅ แก้ไขเป็น `else if (data.containsKey('price'))` ป้องกัน SQL syntax error |
| 🟢 **Fixed** | **Search Missing isActive=1** | `backend/lib/controllers/product_controller.dart` | ✅ เพิ่ม `AND isActive = 1` และใส่ Relevance Order By |
| 🟢 **Fixed** | **Fuel Date Substring RangeError** | `lib/repositories/fuel_price_repository.dart` | ✅ เช็ค `s.length >= 10` ก่อนตัด Substring |
| 🟢 **Fixed** | **Comma Stripping in Parsers** | `lib/models/order_item.dart` | ✅ ล้าง Comma ด้วย `.replaceAll(',', '').trim()` ก่อน Parse |
| 🟢 **Fixed** | **Historical OrderItem Cost Price** | `backend/lib/controllers/mobile_checkout_controller.dart`<br>`lib/repositories/sales/sales_edit_order_extension.dart` | ✅ บันทึก `p.costPrice` ลง `orderitem.costPrice` ทุกบิล พร้อม Backfill ย้อนหลัง 2 เดือน (5,318 แถว) |
| 🟢 **Fixed** | **Web Storefront OpenCheckout & Delivery Toggle** | `backend/public/shop/cart.js` | ✅ เพิ่มฟังก์ชัน `openCheckout()` และ `setDeliveryType()` พร้อมยกระดับ `z-index: 150` |

---

## 🔮 5. แผนงานระยะถัดไป (Upcoming Roadmap)
- [ ] **Hardware Weight Scale**: เชื่อมต่อเครื่องชั่งดิจิทัลผ่าน Serial Port ดึงน้ำหนักเข้าจอขาย
- [ ] **Closing Shift Drawer Reconciliation**: ระบบกระทบยอดเงินสดก่อนปิดร้าน
- [ ] **Driver Stats Offline Fallback**: ปรับปรุงหน้าสรุปสถิติให้ดึงจาก SQLite ท้องถิ่นเมื่อเน็ตหลุด
