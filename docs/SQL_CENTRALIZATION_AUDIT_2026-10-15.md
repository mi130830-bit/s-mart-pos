# ตรวจการรวมข้อมูล POS / S-Link เข้า SQL — 2026-10-15

## ขอบเขตและสถานะ

ผู้ใช้อนุมัติให้ SQL เป็นแหล่งข้อมูลธุรกิจหลัก และให้ตรวจย้อนทุกเส้นทางที่ยังใช้ Firebase
ตรวจโค้ด POS, Backend, S-Link พร้อมอ่านฐานข้อมูล MySQL จริง และ Firestore โปรเจกต์ `fir-link-a8266` ผ่านบัญชีที่ POS ตั้งค่าไว้
ยังไม่ได้สลับ Production ไปใช้โค้ดใหม่หรือบิลด์แอป และยังไม่ได้ย้าย/รวมทะเบียนลูกค้าหรือรถอัตโนมัติ

## จำนวนข้อมูลที่ตรวจพบ

| กลุ่ม | MySQL | Firebase |
|---|---:|---:|
| พนักงาน / บัญชี | employee_profile 10 / user 14 | users 16 / deliverers 4 |
| รถ | vehicle_settings 6 | cars 6 |
| ลูกค้า | customer 1,274 | customers 796 |
| งานส่งของ | delivery_jobs 648 / delivery_history 566 | jobs 1 |
| ลงเวลา | attendance_log 728 | attendance_logs 0 |
| ใบลา | leave_request 93 | holiday_logs 0 |
| เบิกเงิน | advance_payment 9 | advance_money_requests 0 |
| งานหน้าร้าน | shop_work_logs 5 | shop_work_logs 0 |
| แจ้งเตือนสินค้าขาด | ไม่ได้นับในรอบแรก | stock_alerts 560 ก่อนล้าง |
| คิวคำสั่ง / การตั้งค่า | มีระบบ SQL บางส่วน | commands 1 / config 1 / app_settings 2 |

จำนวนเป็น snapshot ระหว่างตรวจ ไม่ใช่ยอดรับรองว่าทั้งสองระบบเท่ากัน

## จุดเชื่อมและลำดับย้าย

| ส่วนงาน | เส้นทางที่ยังใช้ Firebase | ทางไป SQL / เงื่อนไขก่อนสลับ |
|---|---|---|
| รายชื่อ HR | S-Link `user_service.getAllUsers`, `admin_leave_management_screen` | เพิ่ม `/employees/hr-directory` จาก employee_profile และเปลี่ยนสามหน้า HR แล้วใน source |
| ลงเวลา | ธุรกรรมใช้ `/hr/attendance` แล้ว แต่ `attendance_service.getStoreConfig` ยังอ่าน config | ย้ายพิกัดร้าน/รัศมีไป system_settings พร้อม API; POS AttendanceSyncService เป็น no-op แล้ว อย่านับเป็นตัว sync ที่ยังใช้งาน |
| ใบลา | หน้าอนุมัติใช้ `/hr/leaves` แต่ `driver_holiday_log_screen` และ `export_provider` อ่าน holiday_logs | เปลี่ยนรายงานให้ใช้ SQL พร้อมรักษาสถานะและช่วงวันลา; provider เก่า `admin_leave_provider` ยังมีโค้ด Firestore แต่ไม่พบจุดสร้างใช้งานในการค้น |
| เบิกเงิน | หน้าเบิกอ่าน SQL แต่เลือกผู้ใช้จาก Firebase; POS `AdvanceSyncService` ยังถูกเริ่มจาก main | รายชื่อแก้แล้ว; ปิด legacy importer หลังตรวจ client เก่าและยอดคงเหลือ ห้ามล้าง SQL advance_payment |
| ทีมส่งของ | บางหน้าดึง `/employees/drivers`; `MasterDataService` ยัง CRUD deliverers และ UserService ยัง CRUD users | ใช้ employee_profile พร้อม mapping user_id/firebase_uid/รหัสพนักงาน; ห้ามนำ employee ID ไปใช้แทน account ID ใน assignment โดยไม่เปลี่ยน resolver |
| รถ | MasterDataService CRUD cars; POS delivery_coordinator, delivery_report_screen, VehicleNormalizer อ่าน cars | vehicle_settings เป็นค่าต้นทุนรถ ไม่ใช่ทะเบียนครบรูปแบบ: ยังไม่มี legacy ID, active/available; ต้องเพิ่มทะเบียน/ฟิลด์และ mapping ก่อนสลับ |
| ลูกค้า | MasterDataProvider ค้น/บันทึก/แก้พิกัดใน Firestore; POS FirebaseService ส่งสำเนาลูกค้าไป Cloud | หน้า POS search ใช้ SQL แล้ว; ต้องเพิ่ม mapping และ API เขียนลูกค้าพร้อม validation แยกจากเพียง endpoint ค้นหา |
| งานส่งของสด | JobService, JobProvider, JobDetailScreen, SyncService อ่าน/เขียน jobs; POS FirebaseService สร้าง/แก้/ลบ | ต้องย้าย lifecycle และ subscription ไป SQL/API พร้อม polling/SSE, atomic claim, version check, offline retry; `/jobs/active` เดิมไม่ได้แทน field ของ Firestore ครบ |
| ประวัติส่งของ | SQL เก็บชื่อคนขับ/ทะเบียน/ชื่อลูกค้าเป็นข้อความ; สถิติ group by ชื่อ | เพิ่มรหัสอ้างอิงคน/รถ/ลูกค้าและเก็บ snapshot เดิม; หลีกเลี่ยง name LIKE ใน JobController สำหรับอัปเดตระยะทางลูกค้า |
| งานหน้าร้าน/เช็คสต็อก | เส้นทางหลักใช้ WorkLogSyncService + SQL; StockCheckScreen._importLogs ยังเรียก AlertLogService อ่าน Firestore | ย้าย import report ไป API ที่คืนรายการครบและมี pagination; ห้ามถือ snapshot 200 รายการเป็นประวัติครบ |
| สินค้าขาด | SQL repository มีอยู่แล้ว แต่ POS ShortageRepository ยังส่ง stock_alerts เป็นสำเนา | ตรวจ consumers ก่อนปิด writer; ทำความสะอาดข้อมูลเก่าตามขอบเขตที่อนุมัติได้ |
| สั่งพิมพ์ | S-Link PaymentSuccessDialog ส่ง commands; POS CommandService และ Backend PrintBridgeService อ่าน | SQL มีคิวรองรับบางส่วน ต้องใช้ request id, atomic claim และ acknowledgement ป้องกันพิมพ์ซ้ำ; มีงานอื่นแก้ไฟล์เหล่านี้อยู่ จึงไม่แก้ทับ |
| การตั้งค่า | app_settings/api_config, version_control, config/mobile_app และ config ร้าน | ย้ายไป system_settings + API; bootstrap URL ต้องมีค่าในเครื่องเพื่อหา API ได้ก่อนอ่าน config |
| FCM token | notification_service ยังเขียน users แม้มี `/employees/fcm-token` SQL แล้ว | ตัด Firestore token writer หลังยืนยันทุกทางใช้ SQL endpoint และ logout รองรับแล้ว |

### Firebase ที่ไม่ใช่ฐานข้อมูลธุรกิจ

- Auth: S-Link ล็อกอิน POS/JWT แล้ว แต่ยัง dual-login Firebase เพื่อเข้าถึง Firestore; ถอดขั้น Firebase หลังเลิกใช้ Firestore ครบเท่านั้น
- FCM: เป็นช่องส่งแจ้งเตือน เก็บ token/สิทธิ์/ประวัติใน SQL ได้ แต่ SQL ไม่ได้ส่ง push แทน FCM
- Storage: รูปบิล/หลักฐานมี Firebase Storage; ย้ายเป็นไฟล์หรือ object storage และเก็บ URL ใน SQL ไม่ควรแปลงทุกไฟล์เป็นแถวข้อมูลฐานข้อมูล
- Backend `firebase_config.dart` ระบุ `opsmate-3dde2` แต่ PrintBridge ใช้ `fir-link-a8266` และใช้ singleton Firedart ร่วมกัน ต้องยืนยันว่ามีการใช้โปรเจกต์ใดจริงก่อนปิด integration; inventory รอบนี้ไม่ได้รับรองข้อมูลใน opsmate

## ความกำกวมที่ห้ามรวมโดยเดา

- SQL ไม่พบ employee user_id หรือ firebase_uid ซ้ำในข้อมูลปัจจุบัน
- SQL มีชื่อลูกค้าซ้ำ 13 กลุ่ม
- เทียบ Firebase customers 796 รายกับ SQL ที่ยังไม่ถูกลบ โดยใช้ **ชื่อเต็มและเบอร์ตรงกัน**: พบ candidate เดียว 179 ราย, ไม่พบ 615 ราย, พบหลาย candidate 2 ราย
- ตัวเลข 179 เป็น candidate สำหรับตรวจ ไม่ใช่หลักฐานยืนยันตัวตน และ 615 ไม่ได้แปลว่าเป็นลูกค้าใหม่ทั้งหมด (ชื่อ/เบอร์อาจต่างกันหรือว่าง)
- delivery_history 46 รายการ join order ไม่พบ อาจเป็นงานไม่มีบิลหรือประวัติเก่า ไม่สรุปว่าเสีย และไม่ลบทิ้งอัตโนมัติ
- เก็บรหัสเก่าและข้อมูล ณ วันทำรายการไว้; ปิดใช้งานทะเบียนแทนการลบเพื่อไม่ให้ประวัติขาด

## การล้างข้อมูลที่ได้รับอนุมัติ

- ช่วง 2026-01-01 00:00 +07:00 ถึงก่อน 2026-08-01 00:00 +07:00 เฉพาะ Firebase
- ไม่พบ completed jobs หรือ shop_work_logs ในช่วงนี้
- stock_alerts 426 รายการสถานะ pending ผู้ใช้ยืนยันให้ล้างกลุ่มนี้โดยตรงแล้ว
- สำรองเอกสารแบบ Firestore REST พร้อม name, fields, createTime, updateTime ก่อนลบ และใช้ currentDocument.updateTime ป้องกันลบเอกสารที่มีผู้แก้ระหว่างทาง
- เก็บ ส.ค.–ต.ค., ทะเบียน users/deliverers/cars/customers, งานค้าง, commands และข้อมูล SQL ไว้
- สำเนาและบันทึกผลอยู่ `backup_archive/2026-10-15/firebase_sql_inventory/` (ไม่ commit ข้อมูลส่วนบุคคล)
- ลบสำเร็จ 426 รายการ ตรวจซ้ำ stock_alerts เหลือ 134 รายการ และช่วง ม.ค.–ก.ค. เหลือ 0; จำนวนทะเบียนหลักและงานค้างเท่าเดิม
- ไฟล์ `customer_match_review.csv` มี 796 แถวให้ตรวจชื่อ/เบอร์และ candidate SQL IDs โดยยังไม่เปลี่ยนข้อมูลลูกค้า

## งาน source ที่ทำในรอบนี้

- HR directory ใช้ employee_profile active ทุกตำแหน่ง รองรับคนไม่มีบัญชี
- หน้าเข้างานแทน/ใบลา/เบิกเงินใช้ directory ใหม่พร้อมแสดง error แทนรายชื่อว่างเมื่อโหลดล้มเหลว
- ใช้ reference `employee:<id>` สำหรับ HR เพื่อแยกรหัสพนักงานออกจากรหัสบัญชีและ Firebase UID โดยเก็บรูปแบบเก่าให้ client เดิมยังใช้ได้
- Attendance list เพิ่ม employee_id ให้ UI จับคู่ประวัติกับคนถูกต้อง
- ปฏิเสธลงเวลาแทนเมื่อหาเป้าหมายไม่พบ แทน fallback ไปลงให้ผู้กด
- การสร้างใบลา/เบิกเงินตรวจว่าผู้ส่งเป็น ADMIN/HR หรือเจ้าของ employee_id
- มีสคริปต์ read-only SQL audit, Firebase inventory/backup/cleanup และ regression tests สำหรับ directory/identity
- ตรวจ static analysis ไฟล์ที่แก้ทั้ง Backend/S-Link ผ่าน; tests employee directory/override identity และ FCM เดิมรวม 11 กรณีผ่าน

## เกณฑ์ก่อนเปิดใช้รวมศูนย์ครบ

1. ทุก read/write ของข้อมูลธุรกิจใช้ SQL หรือ cache ที่ตรวจ revision กับ SQL; ไม่มี silent fallback สร้างทะเบียนอีกชุด
2. จับคู่ลูกค้า/คน/รถพร้อมรายการ unresolved ที่ผู้ใช้ตรวจได้ และทดสอบกับงานจริง 1 รายการที่ยังค้าง
3. ประวัติที่คงไว้ต้องเทียบจำนวน ยอดเบิก ยอดหนี้ และความสัมพันธ์ก่อน–หลัง
4. offline queue ส่งซ้ำแล้วไม่สร้างธุรกรรมซ้ำ; เปลี่ยนชื่อ/ปิดใช้ทะเบียนแล้วประวัติยังค้นได้
5. deploy Backend แบบสำรองและ rollback ได้ก่อนเปิด client ใหม่; บิลด์ S-Link/POS เฉพาะเมื่อผู้ใช้สั่ง
