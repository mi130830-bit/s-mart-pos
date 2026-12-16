# S-Mart POS & S-Link Architecture Reference (Archive)

เอกสารอ้างอิงรายละเอียดโครงสร้างไฟล์, ฟีเจอร์ที่เสร็จแล้ว และประวัติจุดบกพร่องที่แยกออกมาจาก `AGENTS.md` / `GEMINI.md` เพื่อให้ไฟล์กฎหลักของบ๊อบกระชับและส่งบริบทเฉพาะทางให้ Subagent แต่ละตัวได้แม่นยำขึ้น

---

## 1. โครงสร้างเซิร์ฟเวอร์และ AI Co-Pilots
- **Proxmox VE Host (`192.168.1.200`)**: GMKtec M5 Ultra (Ryzen 7 7730U, 32GB RAM, 1TB NVMe, USB UPS `apcupsd`)
  - **LXC 100 (`192.168.1.201:3306`)**: MySQL 8.0 Master `sorborikan` (`innodb_buffer_pool_size=4G`, utf8mb4, Backup ทุก 6 ชม. เก็บ 14 วัน)
  - **LXC 101 (`192.168.1.202:8080`)**: Dart Shelf Native AOT (`/opt/pos_backend/`, service `smartpos-backend`)
  - **LXC 102 (`192.168.1.203`)**: Cloudflare Named Tunnel (`https://api.namecheap.work`)
  - **LXC 104 (`192.168.1.204:8000`)**: AI Secretary ("น้องเจนนี่" Manager & ConCal V19 + "คุณแอริค" Senior Accountant & Tax Guardian; Ollama `qwen2.5:14b` + `nomic-embed-text` + Qdrant Mem0; Strict Read-Only SQL `SELECT` LIMIT 15-20; 05:00 AM Briefing)
- **Standby PC (`ms`)**: `c:\pos_desktop\scripts\sync_backup_to_ms.ps1` -> `c:\pos_desktop\backup_standby\`
- **Telegram Routing**:
  - `PosGPS` (`chat_id: -5507041706`): แจ้งเตือนสถานะรถขนส่ง
  - `POS notfy` (`chat_id: -5576020223`): แจ้งเตือนยอดขาย/ลบบิล/ปิดกะ/สต็อกหมด

## 2. ฟีเจอร์หลักที่เปิดใช้งานอยู่ (Active Capabilities)
- **Centralized Branding & Printing**: `system_settings.setting_value` (`MEDIUMTEXT`) เก็บโลโก้/QR กลาง, `desktop_multi_window` จอลูกค้า, ลิ้นชัก (Driver/Serial/ESC-POS), Print lock `_isProcessing`, ใบกำกับภาษีเต็มรูป (`05-004`, 100 แผ่น/เล่ม, `issue_tax_invoice`, Reprint `(สำเนา)`)
- **Member Loyalty & Web Storefront (`/shop`)**: เทียร์ General (1%) / Contractor (2.5% หรือปูน 10 ถุง = 1 แต้ม), `LoyaltyAwardService` Idempotent Row Lock, ตัวคูณวันเกิด 2.5x, Relevance search
- **Delivery, Fleet & WorkLog**: กองรถ 5 คัน (ดั้มใหญ่, รถเครน, ดั้มเล็ก, โฟล์คลิฟท์, รถตัก), บันทึกประวัติ `delivery_history` ไม่นับรับเองหน้าร้าน, ตัดหนี้ COD อัตโนมัติ, แยกนำเข้าใบงาน S-Link 3 ประเภท (`material_used`, `production`, `stock_check`) พร้อมกฎห้ามสต๊อกติดลบ
- **LAN Connectivity**: ค้นเครื่องแม่ผ่าน DNS Hostname (`POS-SERVER.local`) ตัด IPv6 และไม่ fallback ไป `127.0.0.1`
- **Face Receptionist**: `scripts/face_watcher.py` + Neural TTS ผูก lifecycle กับ POS Desktop

## 3. โมดูลขนาดใหญ่ที่แยกย่อยแล้ว (Decomposed Modules)
- `lib/repositories/`: `stock_repository.dart`, `sales_repository.dart`, `product_repository.dart`, `debtor_repository.dart`, `customer_repository.dart` (แยก part/extension files)
- `lib/screens/`: `stock_in_create_page.dart`, `debtor_list_screen.dart`, `delivery_dashboard_screen.dart`, `quick_menu_dialog.dart`, `delivery_report_screen.dart`, `backup_settings_screen.dart`, `user_management_screen.dart`, `connection_settings_screen.dart`, `reward_management_screen.dart`, `payment_modal_controller.dart`, `online_orders_screen.dart`

## 4. โครงสร้างไดเรกทอรีโดยย่อ
- **POS Desktop (`c:\pos_desktop\lib\`)**: `controllers/`, `models/`, `repositories/` (`customer`, `debtor`, `hr`, `product`, `sales`, `stock`), `screens/` (`auth`, `customer_display`, `customers`, `dashboard`, `hr`, `online_orders`, `pos`, `products`, `promotions`, `reports`, `settings`, `stock`, `suppliers`, `users`), `services/` (`ai`, `backup`, `excel`, `firebase`, `firestore`, `hardware`, `hr`, `integration`, `mysql`, `pdf`, `printing`, `sales`, `system`, `tspl`, `utils`), `state/`, `theme/`, `utils/`, `widgets/`
- **Backend (`c:\pos_desktop\backend\`)**: `bin/` (`server.dart`, `gen_token.dart`), `lib/` (`api_router.dart`, `db_config.dart`, `env_config.dart`, `controllers/`, `middlewares/`, `services/`), `public/` (`bills`, `liff`, `rewards`, `shop`)
- **S-Link (`c:\s_link\lib\`)**: `core/` (`config`, `database`, `managers`, `providers`, `services`, `widgets`), `features/` (`admin`, `alerts`, `auth`, `chat`, `common`, `dashboard`, `home`, `hr`, `jobs`, `master_data`, `pos`, `settings`, `shop_log`), `services/`, `utils/`

## 5. แผนงานระยะถัดไป (Roadmap)
- Hardware Weight Scale (Serial Port ดึงน้ำหนักเข้าจอขาย)
- Closing Shift Drawer Reconciliation (กระทบยอดเงินสดปิดกะ)
- Driver Stats Offline Fallback (SQLite ท้องถิ่นเมื่อเน็ตหลุด)
- S-Link Refactoring (`JobDetailScreen` decomposition, `SettingsScreen` modularization, `pos_api_service.dart` extensions)
