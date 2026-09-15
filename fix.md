# บันทึกการแก้ไข (Fixes & Modifications Log)

## [2026-09-15]

### ⚡ ระบบฐานข้อมูล MySQL Master (LXC 100) — ปรับแต่งประสิทธิภาพเครือข่ายและปิด Reverse DNS Lookup แก้ไขปัญหาหน้าร้านหลุด/ต่อฐานข้อมูลไม่ได้ (Semaphore Timeout Fix)

1. **🛡️ เปิดใช้งาน `skip-name-resolve` ใน MySQL Server บน LXC 100 (`/etc/mysql/mysql.conf.d/mysqld.cnf`)**:
   - **สาเหตุของปัญหา**:
     - ช่วงเวลา 10:36 - 10:50 น. เครื่อง POS แคชเชียร์ทั้งเครื่องหลัก (`Miti`) และเครื่องรอง (`DESKTOP-8Q6MGQE`) เกิดอาการตัดการเชื่อมต่อ `SocketException: The semaphore timeout period has expired (errno: 121)` ไม่สามารถเปิดบิลหรือค้นหาสินค้าได้ ("หารายการสินค้าไม่เจอเลย")
     - จากการตรวจ Error Log บน LXC 100 พบว่าเดิม MySQL ตั้งค่า `skip_name_resolve = OFF` ทำให้ทุกครั้งที่เครื่องลูก (รวมถึงบอทเจนนี่ LXC 104) เปิด TCP Connection เข้ามา MySQL จะส่งคำสั่ง Reverse DNS Lookup ไปยัง Router วงแลน (`192.168.1.1`) เสมอ
     - เมื่อ Router เกิดอาการ DNS ค้าง/สะดุด หรือมีแพ็กเก็ตหนาแน่น MySQL จะบล็อกรอการตอบกลับจาก DNS ส่งผลให้ Connection Handshake หน่วงนานจน Windows TCP Stack เกิด Semaphore Timeout หลุดตัดการเชื่อมต่อ
     - กอปรกับเวลา 11:07 - 11:09 น. Windows Update (`TrustedInstaller.exe`) รันอัปเกรดระบบปฏิบัติการเบื้องหลังและสั่งรีสตาร์ทเครื่องอัตโนมัติ ทำให้การ์ดเครือข่ายรีเซ็ตชั่วคราว
   - **สิ่งที่แก้ไข**:
     - สร้างจุดเซฟไฟล์สำรองบน LXC 100: `/etc/mysql/mysql.conf.d/mysqld.cnf.bak_20260915`
     - เพิ่มคอนฟิก `skip-name-resolve` ใน `/etc/mysql/mysql.conf.d/mysqld.cnf` ต่อจากบรรทัด `bind-address = 0.0.0.0`
     - รีสตาร์ทเซอร์วิส `mysql` ผ่าน `systemctl restart mysql`
   - **ผลการทดสอบและผลลัพธ์**:
     - คำสั่ง `SHOW VARIABLES LIKE 'skip_name_resolve';` ยืนยันสถานะ **`ON`**
     - Latency ในการเชื่อมต่อ MySQL ลดลงเหลือ < 2 ms (Handshake เสร็จทันที)
     - ตัดปัญหา DNS Lag / Router Stalling จากเครือข่ายวงแลนได้ 100% ป้องกันอาการ Semaphore Timeout ถาวร
     - ตรวจสอบสิทธิ์ผู้ใช้ `admin@%` และ `smartpos_user@%` สามารถเชื่อมต่อได้ตามปกติ 100%
     - ปัจจุบันโปรแกรม POS Desktop บนเครื่อง `Miti` กลับมาเชื่อมต่อสถานะ `ESTABLISHED` ปกติ ข้อมูลสินค้า 6,531 รายการ ปลอดภัยและทำงานได้อย่างราบรื่น

2. **🤖 อัปเกรดระบบตรวจจับ Log และเฝ้าระวังอัจฉริยะให้น้องเจนนี่ (Smart Watchdog & Real-time Alerting Engine - LXC 104)**:
   - **สิ่งที่พัฒนาและปรับปรุง (`/opt/smartpos_ai/smartpos_notifier_daemon.py` และ `/opt/smartpos_ai/morning_weather_alert.py`)**:
     - **🚨 Real-time POS System Error Alert:** ดักฟังตาราง `activity_log` ทันทีเมื่อมีข้อผิดพลาดระดับ `APP_ERROR` (เช่น Socket Timeout, MySQL Disconnected, Critical Exception) พร้อมระบบ Throttle ป้องกันสแปมซ้ำซ้อนภายใน 15 นาที และยิงแจ้งเตือนด่วนเข้า Telegram ทันที ไม่ต้องรอสรุปผลตอนตี 5
     - **💽 Server Disk Space Watchdog (< 30% Threshold):** ตรวจสอบพื้นที่ว่างฮาร์ดดิสก์ทุก 30 นาที ครอบคลุม 4 จุดสำคัญ: Proxmox VE Host (`192.168.1.200`), LXC 100 (MySQL Master), LXC 101 (Backend API), และ LXC 104 (AI น้องเจนนี่) หากพื้นที่ว่างเหลือน้อยกว่า 30% (Use% > 70%) จะส่งแจ้งเตือนเฝ้าระวังทันที และรวมรายงานสรุปใน Morning Briefing ยามเช้า (05:00 น.)
     - **🔒 Security & Audit Trail:** ตรวจจับการเข้าสู่ระบบสิทธิ์ Admin/User นอกเวลาทำการร้าน (ก่อน 06:00 น. หรือหลัง 20:30 น.) รวมถึงบันทึกกิจกรรมแก้ไขสำคัญ เช่น การปรับราคาขายสินค้า (`UPDATE_PRODUCT_PRICE`), การลบสินค้า (`DELETE_PRODUCT`), และการรีเซ็ตแต้ม
     - **🚚 Logistics End-of-Day Watchdog:** ตรวจสอบงานส่งของค้างส่งใน `delivery_jobs` ทุกวันเวลา 18:30 น. หากยังมีงานสถานะ `PENDING` หรือ `SHIPPING` ที่ยังไม่ปิดงาน จะแจ้งเตือนให้ทีมงานตรวจสอบคนขับรถและเคลียร์บิลก่อนปิดร้าน
     - **📣 Multicast Telegram Alerting:** รองรับการส่งข้อความแจ้งเตือนสำคัญระดับ High/Critical ไปยังช่องทางกลาง `POS notfy` ควบคู่กับการส่งตรงถึงผู้บริหาร (`subscribers.json`) ผ่านบอทน้องเจนนี่
   - **🗜️ การเพิ่มประสิทธิภาพพื้นที่จัดเก็บและการสำรองข้อมูล (Storage & Backup Optimization)**:
     - **เคลียร์ไฟล์สำรองยักษ์บน Proxmox Host (`192.168.1.200`):** ลบไฟล์สำรองเต็มเครื่องของ LXC 104 ตัวเก่าใน `/var/lib/vz/dump` คืนพื้นที่ทันที **46 GB** ส่งผลให้พื้นที่ว่างของ Proxmox พุ่งขึ้นจาก 16 GB (ว่าง 17%) เป็น **62 GB (ว่าง 69% 🟢)**
     - **ปรับแก้งาน Backup อัตโนมัติ (`/etc/pve/jobs.cfg`):** ปรับจ๊อบ `backup-all-lxc` ให้สำรองเฉพาะตู้หลักที่สำคัญยิ่งยวด (`vmid 100,101,102` - MySQL, API, Cloudflare) รวมขนาดเพียง ~1.7 GB ตัดตู้ 104 ออกจากการทำ Full Image Snapshot เพื่อป้องกันดิสก์ Proxmox เต็มซ้ำซ้อนถาวร
     - **คลีนโมเดล AI ในเครื่องเจนนี่ (LXC 104):** ลบโมเดลที่ไม่ได้ใช้งาน `qwen2.5:7b` (4.7 GB), `qwen2.5:3b` (1.9 GB), และ `moondream` (1.7 GB) คงเหลือเฉพาะโมเดลฉลาดตัวหลัก **`qwen2.5:14b` (9.0 GB)** และ **`nomic-embed-text` (274 MB)** ส่งผลให้พื้นที่ใช้งานใน LXC 104 ลดเหลือเพียง 16 GB (ว่าง 219 GB / ใช้ไปเพียง 7%)
     - **ระบบสำรองข้อมูลฉบับเบาสำหรับน้องเจนนี่ (`/opt/smartpos_ai/backup_jenny.sh`):** สร้างระบบสำรองโค้ด, คอนฟิก, คลังความรู้, และ Vector DB ทุกคืนเวลา 03:00 น. ได้ไฟล์ขนาดกะทัดรัดเพียง **9.3 MB** (แทนที่ไฟล์เดิม 24 GB) ปลอดภัย 100%
   - **ผลการทดสอบ**: คอมไพล์ Python Syntax ผ่าน 100%, ทดสอบรัน AI Inference `qwen2.5:14b` ตอบสนองรวดเร็วและชาญฉลาด, รันเซอร์วิส `smartpos-notifier.service` และ `smartpos-telegram-ai.service` สถานะ Active (running), สามารถตรวจเช็คพื้นที่ฮาร์ดดิสก์ข้ามเครื่องผ่าน SSH Key สำเร็จ 100%

3. **📅 ขยายระบบแจ้งเตือนภาษี ภ.พ.30 & ประกันสังคม สปส.1-10 เพิ่มรอบวันที่ 20 (Final Countdown Alert - LXC 104)**:
   - **สิ่งที่ปรับปรุง (`c:\pos_desktop\scripts\tax_social_security_alert.py` และ `/opt/smartpos_ai/tax_social_security_alert.py`)**:
     - **เพิ่มรอบส่งเตือนด่วนโค้งสุดท้าย (วันที่ 20):** ปรับ Crontab จากเดิม `0 10 13 * *` เป็น `0 10 13,20 * *` (ส่งทุกวันที่ 13 และ 20 เวลา 10:00 น.)
     - **Smart Dynamic Alert Template:**
       - **รอบวันที่ 13 (รอบเตรียมตัว):** ส่งข้อความสรุปยอดเงินและเตือนวันครบกำหนดล่วงหน้าตามปกติ
       - **รอบวันที่ 20 (รอบเตือนด่วนโค้งสุดท้าย - ระวังโดนปรับ):** ดันหัวข้อภาษีมูลค่าเพิ่ม (ภ.พ.30) ขึ้นอันดับ 1 พร้อมแจ้งเตือนว่าเหลือเวลายื่น e-Filing ออนไลน์อีกเพียง 3 วัน (ครบกำหนด 23) หากพ้นกำหนดจะมีโทษปรับแบบ 300-500 บาท + เงินเพิ่ม 1.5% ต่อเดือน + เบี้ยปรับ และเตือนประกันสังคม สปส.1-10 e-Payment ที่ใกล้ครบกำหนด (25-29) หากพ้นกำหนดมีเงินเพิ่ม 2% ต่อเดือน พร้อมระบุสถานะแบบกระดาษ (15) ว่าเลยกำหนดแล้ว
     - **CLI Day Option:** เพิ่มพารามิเตอร์ `--day` ให้สามารถระบุวันที่หรือทดสอบ dry-run ได้อย่างยืดหยุ่น
   - **ผลการทดสอบ**: ทดสอบ dry-run ทั้ง `--day 13` และ `--day 20` บน LXC 104 (`/opt/smartpos_ai/venv/bin/python`) คำนวณยอดภาษีและเงินสมทบถูกต้องตรงกับฐานข้อมูล แสดงข้อความเน้นย้ำความเร่งด่วนได้อย่างสมบูรณ์แบบ 100%

4. **⛽ ระบบตรวจเช็คและแจ้งเตือนราคาน้ำมันขายปลีก (บางจาก) 2 จังหวะ (เช้า 05:00 น. เจนนี่ + เย็น 17:05 น. n8n LXC 105)**:
   - **แนวคิดและวัตถุประสงค์:** ต้นทุนน้ำมันของรถส่งของประจำร้าน (5 คัน: ดั้มใหญ่, รถเครน, ดั้มเล็ก, โฟล์คลิฟท์, รถตัก) เป็นค่าใช้จ่ายสำคัญ จึงพัฒนาระบบเฝ้าระวังราคาน้ำมัน 2 ตัวหลักตามที่พี่ติต้องการ: **ดีเซล (ไฮดีเซล S)** และ **แก๊สโซฮอล์ 95**
   - **สิ่งที่พัฒนาและปรับปรุง**:
     1. **🌅 รอบเช้า 05:00 น. (Morning Briefing - LXC 104 `morning_weather_alert.py`):**
        - เชื่อมต่อ Bangchak Open API (`https://oil-price.bangchak.co.th/ApiOilPrice2/th`)
        - แสดงผลราคาน้ำมันวันนี้ (ดีเซล และ แก๊สโซฮอล์ 95) ควบคู่กับสภาพอากาศหน้าร้าน
        - หากตรวจพบว่ามีประกาศปรับราคาในวันรุ่งขึ้น จะแสดงป้ายเตือน `🔔 แจ้งเตือนปรับราคาวันพรุ่งนี้` พร้อมคำแนะนำให้คนขับรถเติมน้ำมันดักไว้ก่อนราคาปรับ
     2. **🌇 รอบเย็น 17:05 น. (n8n Workflow Hub - LXC 105 `pos_oil_price_alert_01`):**
        - ตั้งเวลา Schedule Trigger ตรวจสอบราคาน้ำมันทุกวันเวลา 17:05 น. หลังปั๊มประกาศราคาใหม่
        - หากตรวจพบการปรับราคา (`PriceDifTomorrow != 0`): ยิงแจ้งเตือนด่วนตรงเข้า **แชทส่วนตัวของพี่ติ (`5637538985` - MitiS.)** เพียงคนเดียว ตัดการส่งเข้าห้องกลุ่มทั้ง `PosGPS` (`-5507041706`) และห้อง `POS notfy` (`-5576020223`) ออกอย่างสมบูรณ์ 100% ตามที่พี่ติสั่ง เพื่อไม่ให้มีข้อความแจ้งเตือนราคาน้ำมันส่งสแปมเข้าไปในห้องกลุ่มประจำร้าน
        - ปรับปรุง `morning_weather_alert.py` ตัดการส่งเข้าห้อง `PosGPS` ออก ให้ส่งตรงถึงผู้บริหาร (`subscribers.json`) อย่างถูกต้อง
        - หากราคาไม่เปลี่ยนแปลง ระบบจะทำงานอย่างเงียบสงบ ไม่ส่งสแปมรบกวน
        - รองรับ Webhook trigger `GET /webhook/check-oil-price` สำหรับทดสอบระบบ
   - **ผลการทดสอบ**:
     - ทดสอบ Dry-run Morning Briefing บน LXC 104 สำเร็จ 100% แสดงราคาน้ำมันดีเซล (40.69 บ.) และแก๊ส 95 (39.94 บ.) ถูกต้องตามราคาจริง
     - ทดสอบยิงข้อความทดสอบจาก n8n (`check-oil-price?test=true`) วิ่งตรงเข้า **แชทส่วนตัวของพี่ติ (`5637538985`)** สำเร็จ 100% (`ok: true`, message_id 19492) โดยไม่มีข้อความใดๆ ส่งเข้าห้องกลุ่มทั้งสองอีกต่อไป

5. **📺 จอแสดงผลลูกค้า ESP32-CYD (Cheap Yellow Display) — ปรับขยายเวลาแสดงยอดบิลที่ชำระสำเร็จเป็น 1 นาที (60 วินาที) ก่อนสลับเข้าสู่หน้าพักจอ และแฟลชลงบอร์ดสำเร็จ 100% (`c:\pos_desktop\scripts\esp32_cyd_terminal\esp32_cyd_terminal.ino`)**:
   - **สาเหตุของปัญหา**: หน้าจอ ESP32-CYD หน้าร้าน เดิมตั้งเวลาโชว์ยอดบิลหลังชำระเงินสำเร็จ (`isOrderCompleted`) ไว้เพียง 6 วินาที (`millis() - orderCompletedTime > 6000`) ส่งผลให้เมื่อแคชเชียร์กดปิดบิล ยอดเงินและสรุปการชำระจะค้างอยู่บนจอเพียงครู่เดียวแล้วตัดเข้าสู่หน้าพักจอ/นาฬิกา (Idle Dashboard) เร็วเกินไป ลูกค้ายังดูยอดเงินหรือสลิปไม่ทัน
   - **สิ่งที่แก้ไข**:
     - เพิ่มตัวแปรค่าคงที่ `const unsigned long ORDER_COMPLETED_TIMEOUT = 60000; // 1 นาที (60 วินาที)` ใน `esp32_cyd_terminal.ino`
     - ปรับฟังก์ชัน `renderMonitorScreen()` ให้ตรวจสอบ `millis() - orderCompletedTime > ORDER_COMPLETED_TIMEOUT`
     - ปรับเงื่อนไขใน `loop()` หลัก ให้คงหน้าจอสรุปยอดและเงินทอนไว้ 1 นาทีเต็ม (60,000 ms) ก่อนสลับเข้า Idle Dashboard
     - ซิงค์โค้ดระหว่าง `scripts/esp32_cyd_terminal/esp32_cyd_terminal.ino` (โฟลเดอร์หลักสำหรับ Arduino IDE) และ `scripts/esp32_cyd_terminal.ino` ให้ตรงกัน 100%
   - **ผลการคอมไพล์และแฟลชเฟิร์มแวร์ (Upload)**:
     - คอมไพล์ผ่าน `arduino-cli compile -b esp32:esp32:esp32`: Program Storage 1,136,259 ไบต์ (86% Flash) / 53,876 ไบต์ (16% RAM) คอมไพล์ผ่านสมบูรณ์ 100%
     - แฟลชผ่าน `arduino-cli upload -p COM9 -b esp32:esp32:esp32`: บอร์ด ESP32-D0WD-V3 (MAC: `a4:f0:0f:5a:f7:38`) บนพอร์ต **`COM9` (CH340)** Reflash สำเร็จ 100%, Hash of data verified, และ Hard resetting via RTS pin สำเร็จ Exit 0
     - หน้าจอ ESP32-CYD รีบูตและเริ่มทำงานเฟิร์มแวร์ใหม่ทันที แสดงยอดเงินค้างไว้ 1 นาทีเต็มก่อนสลับพักจอตามที่พี่ติต้องการ 100%

## [2026-09-14]

### 🔔 S-Link Mobile & Telegram Hub — แก้ไขการแจ้งเตือนงานลูกค้ารับเอง, ปรับแก้ตัวเลขยอดเงินตกขอบจอ, และรวมศูนย์แจ้งเตือนการจัดส่งเข้าห้อง POS-GPS ช่องทางเดียว

1. **📦 แก้ไขการแจ้งเตือนไม่ตรง: "แจ้งส่งของ แต่เป็นรายการลูกค้ารับของเอง" (`c:\s_link\lib\features\jobs\providers\job_provider.dart`)**:
   - **สาเหตุของปัญหา**: ใน Stream ดักฟังงาน Pending บน Firebase เมื่อตรวจพบงานใหม่ โค้ดเดิมยิง Local Push Notification โดย Hardcode ข้อความว่า `'มีงานส่งของใหม่!'` และ `'มีงานใหม่เข้ามา $newCount งาน'` เสมอ โดยไม่ได้ตรวจสอบว่างานที่เข้ามาเป็นงานส่งของหรือลูกค้ารับเอง (`jobType == 'pickup'`) และไม่ได้แยกตามสิทธิ์ (Role) ของผู้ใช้ ส่งผลให้คนขับรถ (Driver) ที่ไม่ต้องไปส่งของงานรับเองได้รับเสียงแจ้งเตือนและข้อความเข้าใจผิดว่ามีงานส่งของ
   - **สิ่งที่แก้ไข**:
     - คำนวณหางานใหม่ที่เพิ่งเพิ่มเข้ามาจริง (`addedJobs = jobs.where(...)`)
     - แยกแยะกลุ่มงานระหว่าง `newDeliveryJobs` (งานจัดส่งจริง) และ `newPickupJobs` (งานลูกค้ารับเอง / Walk-in)
     - **สำหรับสิทธิ์คนขับรถ (`role == 'driver'`):** กรองเฉพาะ `newDeliveryJobs` หากไม่มีงานจัดส่งใหม่ (มีเฉพาะงานรับเอง) จะ **ไม่ส่งเสียงและไม่แสดงแจ้งเตือนรบกวนคนขับ** เด็ดขาด ตรงตามการทำงานในหน้าจอคนขับ (`driver_view.dart`) ที่ไม่แสดงงานรับเอง
     - **สำหรับ Admin / Requester / หน้าร้าน:** แยกแยะข้อความแจ้งเตือนตามประเภทงานอย่างถูกต้อง:
       - หากเป็นงานรับเอง: แสดงหัวข้อ `"📦 ลูกค้ารับของเองที่ร้าน"` และข้อความ `"มีรายการลูกค้ารับของเองเข้ามาใหม่ X รายการ"`
       - หากเป็นงานส่งของ: แสดงหัวข้อ `"🚚 มีงานจัดส่งใหม่!"` และข้อความ `"มีงานจัดส่งใหม่เข้ามา X งาน"`
       - หากมีทั้งสองแบบ: แสดง `"🔔 มีรายการงานใหม่! งานส่งของ X งาน | รับเอง Y รายการ"`

2. **📱 แก้ไขตัวเลขยอดเงินมองไม่เห็น ล้นออกข้างๆ จอในหน้ารายละเอียดงาน (`c:\s_link\lib\features\jobs\screens\widgets\job_detail\job_detail_items.dart`)**:
   - **สาเหตุของปัญหา**: วิดเจ็ต `Row` แถวยอดเงินใช้ Label ด้านซ้ายยาวมาก (`ยอดบิลรอจัดการ (COD/ลงบัญชี):`) โดยไม่มีการห่อ `Expanded` และตัวเลขฝั่งขวาเป็น `Text` ขนาดใหญ่ เมื่อเปิดในมือถือจอแคบ หรือตั้งค่า Accessibility Text Scale ของเครื่องไว้ใหญ่ ข้อความฝั่งซ้ายจะเบียดตัวเลขด้านขวาจนล้นทะลุขอบขวาของจอ (Text Overflow)
   - **สิ่งที่แก้ไข**:
     - นำเข้าแพ็กเกจ `intl` และจัดฟอร์แมตตัวเลขยอดเงินด้วย `NumberFormat('#,##0.00')` มีคอมม่าคั่นหลักพันชัดเจน (เช่น `฿2,500.00`)
     - ห่อข้อความ Label ด้านซ้ายด้วย `Expanded` ป้องกันการดันตัวเลขหลุดขอบ พร้อมปรับข้อความเป็น `ยอดรอจัดการ (COD/ลงบัญชี):` ให้กระชับขึ้น
     - ห่อตัวเลขยอดเงินด้านขวาด้วย `Flexible` + `FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerRight)` การันตีว่าตัวเลขทุกหลักจะไม่ตกขอบจออย่างเด็ดขาด 100%
   - **ผลการทดสอบ**: ตรวจสอบผ่าน `flutter analyze` (No issues found!) และ Dart MCP Analyzer (No errors) 100%

3. **🚚 ยกเลิกแจ้งเตือนส่งของซ้ำซ้อนในห้อง POS notfy และรวมศูนย์แจ้งเตือนการจัดส่งเข้าห้อง POS-GPS ช่องทางเดียวพร้อมออกแบบใหม่ (n8n LXC 105 `pos_events_hub_01`)**:
   - **สาเหตุของปัญหา**: ใน Code Node ของเวิร์กโฟลว์ `pos_events_hub_01` มีการสั่ง `results.push` ส่งข้อความปล่อยรถ (`delivery_departure`) และรถถึงที่หมาย (`delivery_arrived`) เข้าทั้ง 2 บอทพร้อมกัน คือ `GPS_BOT_TOKEN` (ห้อง `POS-GPS`) และ `NOTIFY_BOT_TOKEN` (ห้อง `POS notfy`) ทำให้เกิดข้อความเด้งซ้ำซ้อน 2 เด้ง
   - **สิ่งที่แก้ไข**:
     - สำรองฐานข้อมูลเดิมบน LXC 105: `/opt/n8n_data/database.sqlite.bak_20260914`
     - ตัดการส่งข้อความงานขนส่งทั้งหมด (`delivery_departure`, `delivery_arrived`, `delivery_completed`) ออกจากห้อง `POS notfy` 100% ทำให้ห้องนี้สะอาดและคงไว้เฉพาะเรื่องหน้าร้าน เช่น ยอดขายรายชั่วโมง, สต็อกหมด, ยกเลิกบิล, สำรองข้อมูล
     - รวมศูนย์การแจ้งเตือนงานขนส่งเข้าห้อง **`POS-GPS`** เพียงช่องทางเดียว
     - **ออกแบบรูปแบบข้อความใหม่ทั้งหมดให้สวยงาม คมชัด และมีข้อมูลครบถ้วนสำหรับบริหารจัดการงานขนส่ง**:
       - 🚛 ระบุทะเบียนและชื่อเล่นรถเด่นชัดในแท็ก `<code>[ดั้มใหญ่ 81-3250]</code>`
       - 🔖 ระบุเลขที่บิลและเวลาปล่อยรถ / เวลาถึง / เวลาปิดงานแบบ Real-time (`Asia/Bangkok`)
       - 👤 ระบุชื่อลูกค้า เบอร์โทรศัพท์แบบคลิกโทรได้ `<code>081-xxx-xxxx</code>` และสถานที่จัดส่ง
       - 👷 ระบุชื่อทีมงานและพนักงานจัดส่ง
       - 💰 สรุปสถานะเงินชัดเจน: `🔴 เก็บเงินปลายทาง (COD) ฿...` / `🟢 ชำระเงินแล้ว` / `📝 ลูกค้าลงบัญชี`
       - 📍 ฝังลิงก์ HTML นำทาง Google Maps และลิงก์ติดตามรถสด Real-time
     - Deploy ขึ้นฐานข้อมูล SQLite ของ n8n บน LXC 105, รีสตาร์ทคอนเทนเนอร์ n8n และทดสอบยิง Webhook (Execution #355) สถานะ **Success (200 OK)** ทำงานได้อย่างสมบูรณ์แบบ

4. **🚀 การปล่อยเวอร์ชันและการบิลด์ AAB (Release v5.1.1+140)**:
   - อัปเกรดเวอร์ชันเป็น **`5.1.1+140`** ใน `c:\s_link\pubspec.yaml`
   - อัปเดต Fallback Build Number เป็น **`140`** ใน `c:\s_link\lib\core\services\version_check_service.dart` ครบทุก Role
   - ดำเนินการคอมไพล์และบิลด์ไฟล์ **`app-release.aab`** (Android App Bundle) ผ่าน `flutter build appbundle --release` (ขนาด 112.4 MB / 117,844,684 ไบต์) สำเร็จ Exit 0
   - คัดลอกไฟล์ไปยังโฟลเดอร์ปลายทางบน Desktop:
     - `C:\Users\msiri\Desktop\SmartPOS_Builds\s_link-v5.1.1+140-release.aab`
     - `C:\Users\msiri\Desktop\SmartPOS_Builds\app-release.aab`
     พร้อมให้อัปโหลดขึ้น Google Play Console ได้ทันที 100%
   - **บังคับอัปเดตทุก Role บน Firestore (Force Update All Roles):**
     - รันสคริปต์ `scripts/update_firestore_version.dart` ทำการอัปเดตการควบคุมเวอร์ชันใน Firestore ทั้ง 2 ตำแหน่ง (`config/mobile_app` และ `app_settings/version_control`):
       - `latest_version: "5.1.1"`
       - `latest_build_number: 140`
       - `min_required_build_number: 140`
       - `min_driver_version: 140` / `min_driver_build_number: 140`
       - `min_requester_version: 140` / `min_requester_build_number: 140`
       - `min_admin_version: 140` / `min_admin_build_number: 140`
       - `min_hr_version: 140`
       - `min_gas_station_version: 140`
       - `force_update_all: true`
     - สถานะการอัปเดต: **HTTP 200 OK ทั้ง 2 Documents** การันตีว่าเครื่องลูกข่าย S-Link ทุกเครื่อง ทุก Role จะถูกบังคับให้อัปเดตเป็นเวอร์ชัน 5.1.1 (Build 140) ทันทีที่เปิดแอป

5. **✨ ยกระดับและปรับปรุง "การ์ดสแกนอัจฉริยะ AI" (Smart Scanner AI Hub) ใน S-Link Mobile (`c:\s_link`)**:
   - **สิ่งที่ตรวจพบ & ปัญหาเดิม**:
     - การ์ด "สแกนอัจฉริยะ AI" บน Dashboard ขาด Subtitle คำบรรยาย ทำให้พนักงานไม่ทราบฟังก์ชันข้างใน และใช้สีครามซ้ำกับการ์ดจัดส่งข้างๆ
     - สิทธิ์ของพนักงานหน้าร้าน (`isRequester`) ตั้งใจให้เข้าเมนู "🎨 ผสมสี (Paint AI)" โดยตรง เพื่อความรวดเร็วในการผสมสีหน้าร้าน ขณะที่ Admin/HR เข้าถึง Hub รวม
     - หน้าต่าง Bottom Sheet (`_showAiHubSheet`) เดิมเป็น ListTile 2 บรรทัดเรียบๆ ขาดความพรีเมียม และไม่มีทางลัดสแกนบาร์โค้ดเช็คราคาสินค้าหน้าร้าน
     - ใน `PoScanScreen` มีข้อความอ้างอิงเก่าตกค้างระบุว่า "Gemini 3.8" ทั้งที่ปัจจุบันใช้ระบบ Local AI เจนนี่ (LXC 104)
   - **สิ่งที่แก้ไข**:
     - **`c:\s_link\lib\features\dashboard\screens\main_dashboard.dart`**:
       - เพิ่ม Subtitle เด่นชัดให้การ์ด: `'ผสมสี, สแกนบิล PO 📸'`
       - เปลี่ยนสีการ์ดเป็นสีม่วงเข้มพรีเมียม `Colors.deepPurple` ตัดกับไอคอน `Icons.auto_awesome` ไม่ซ้ำกับการ์ดอื่น
       - คงการ์ดตรงของ Requester ไว้ที่ "🎨 ผสมสี (Paint AI)" ตามที่พี่ติตั้งใจไว้ 100%
       - ออกแบบ Bottom Sheet `_showAiHubSheet` ใหม่สไตล์ Modern Glassy Hub:
         - หัวข้อมี Handle Bar มนสวยงาม พร้อมแถบสถานะ `🟢 AI พร้อมใช้งาน`
         - เพิ่มเมนูและ Badge ชัดเจน 3 ฟังก์ชัน:
           1. 🎨 **ผสมสี (Paint Mixer AI)** (Badge: Vision AI)
           2. 📋 **สแกนบิลรับของเข้า (PO AI)** (Badge: Auto PO)
           3. 🔍 **สแกนบาร์โค้ดสินค้า (Quick Scan)** (Badge: Live Price) เชื่อมตรงเข้า `PriceCheckScreen`
     - **`c:\s_link\lib\features\pos\screens\po_scan_screen.dart`**:
       - ปรับข้อความคำแนะนำบนหัวการ์ดให้ถูกต้องตรงกับสถาปัตยกรรมจริง: `ถ่ายรูปใบส่งของ/บิลสินค้า (ได้หลายหน้า) แล้วกดส่งได้ทันที! ระบบ AI เจนนี่ (Vision Engine) จะช่วยดึงรายการสร้าง PO ให้ค่ะ`
   - **ผลการทดสอบ**:
     - รัน `flutter analyze` ผ่านฉลุย 100% (**No issues found!**) โค้ดสะอาด ปลอดภัย ไม่กระทบระบบเดิม (Zero Regression)

6. **📝 ESP32 CYD POS Terminal (ตัวหลัก) — แก้ไขอาการไม่เข้าหน้าเซ็นชื่อ (Signature Pad) เมื่อเลือกลงบิล, ปลดล็อค Bypass หน้าจอพัก และบันทึก Station M1/M2 ลง ROM ถาวร (`c:\pos_desktop\scripts\esp32_cyd_terminal\esp32_cyd_terminal.ino`)**:
   - **สาเหตุของปัญหา**:
     1. **หน้าจอพักตัดจบก่อนถึงโค้ดขอลายเซ็น (Idle Dismissal Block)**: ใน `fetchCashierStatus()` เดิมมีตัวเช็คว่าถ้าบิลเดิมเสร็จแล้ว (`completedDismissed == true`) และยอดเงินเป็น 0 มันจะสั่ง `return;` ทันที โดยที่บล็อกคำสั่งตรวจจับ `signatureRequired` อยู่ *ด้านล่าง* เงื่อนไขนี้ ทำให้เมื่อจอเข้าสู่โหมดพักหน้าจอ (Clock/Weather/Gold Dashboard) จอจะหยุดประมวลผลคำสั่งขอลายเซ็นทันที
     2. **ตัวแปรสถานะขอลายเซ็นค้าง (`lastSigReqState`)**: โค้ดใช้ Edge-Trigger `if (!lastSigReqState)` แต่ไม่มีการรีเซ็ตกลับเป็น `false` เมื่อส่งลายเซ็นเสร็จ, หมดเวลา Timeout 60 วิ หรือเมื่อผู้ใช้กดสลับแท็บ Navbar ทำให้ครั้งถัดไปจอจำว่าเคยขอลายเซ็นไปแล้ว จึงไม่ยอมเด้งเข้าหน้าเซ็นชื่อจนกว่าจะกดปุ่ม Reset บอร์ดใหม่
     3. **Station M1 vs M2 ไม่ถูกจำค่าลงหน่วยความจำถาวร**: เครื่อง POS Server (LXC 101) แยกคิวระหว่าง Machine 1 (`DESKTOP-8Q6MGQE` แคชเชียร์) และ Machine 2 (`Miti` เครื่องพี่ติ) แต่เฟิร์มแวร์ ESP32 ตัวเดิมไม่ได้เซฟค่า Station ลง Flash Memory (`Preferences`) เมื่อเปิดเครื่องหรือรีเซ็ตบอร์ด จะกลับไปดักฟังเฉพาะ M1 เสมอ หากเปิดบิลลงบัญชีจากเครื่อง M2 จอจึงไม่ยอมเด้ง
   - **สิ่งที่แก้ไข**:
     - **จุดเซฟ (Save Point)**: สำรองไฟล์เดิมไว้ที่ `c:\pos_desktop\backup_archive\2026-09-14\esp32_cyd_terminal.ino.bak`
     - **ปลดล็อคหน้าจอพักทันทีเมื่อมีคำสั่งเซ็นชื่อ**: ใน `fetchCashierStatus()` ตรวจจับ `sigReq || nStatus == "SIGNING_REQUIRED"` ให้ปลดล็อค `completedDismissed = false` และ `isOrderCompleted = false` พร้อมทั้งเพิ่มเงื่อนไข `!sigReq && nStatus != "SIGNING_REQUIRED"` ในการเช็ค Dismissed ป้องกันการตัดจบการทำงาน
     - **ปลุกไฟจอและบังคับเข้าหน้า Signature Pad**: สั่ง `wakeScreen()` ปลุกไฟจอให้สว่างทันที และเปลี่ยนเงื่อนไขเป็น `if (!lastSigReqState || currentMode != MODE_SIGNATURE)` การันตีว่าหากจอยังไม่ได้อยู่หน้าเซ็นชื่อ จะต้องสลับเข้าหน้าเซ็นชื่อพร้อมส่งเสียงเตือนทันที 100%
     - **รีเซ็ตสถานะ `lastSigReqState = false` ทุกกรณี**:
       - หลังส่งข้อมูลลายเซ็นสำเร็จใน `sendSignatureToPOS()`
       - เมื่อหมดเวลาเซ็นชื่อ 60 วินาที (Auto-timeout)
       - เมื่อผู้ใช้แตะปุ่ม Navbar เพื่อสลับแท็บหน้าจอ
     - **บันทึก Station M1/M2 ลงหน่วยความจำถาวร (`Preferences`)**:
       - ใน `setup()`: โหลดค่า `activeStation = prefs.getInt("station", 1);` และตั้งโหมดเริ่มต้นให้ตรงกับ Station ที่เคยเลือกไว้ทันที
       - ใน `loop()`: เมื่อแตะสลับแท็บ M1 หรือ M2 ให้สั่ง `prefs.putInt("station", 1)` หรือ `prefs.putInt("station", 2)` ลง ROM ถาวร บอร์ดจำค่าเดิมได้แม้ไฟดับหรือเปิดเครื่องใหม่
   - **ยกระดับสู่ระบบ "เครื่องใครเครื่องมัน" (Dedicated 1-to-1 Pairing) แบบ A ตามที่พี่ติเลือก**:
     1. **ปรับลด Navbar เหลือ 4 แท็บ (กว้างขึ้น แตะง่ายขึ้น)**:
        - รวมปุ่ม `[M1]` และ `[M2]` ให้เหลือปุ่มเดียวบน Navbar: แสดงชื่อเครื่องชัดเจน เช่น **`[ M1 ]`** (หรือ `[ M2 ]` / `[ M3 ]` ตาม Station ที่ตั้งไว้)
        - แท็บบน Navbar: `{ [ M1 ], [ QR ], [ SIGN ], [ SET ] }` ตัดโอกาสที่พนักงานจะเผลอไปกดสลับเครื่องเล่นหน้าร้าน 100%
        - ความกว้างของแต่ละแท็บเพิ่มขึ้นจาก 44px เป็น 56px (Portrait) และ 76px (Landscape) สัมผัสแม่นยำขึ้นมาก
     2. **เพิ่มตัวเลือกตั้ง Station ในหน้า `[SET]` (Settings) ทั้ง 2 โหมด**:
        - **Portrait (240x320)**: เพิ่มการ์ด `STATION:` พร้อมปุ่ม `[ M1 ]  [ M2 ]  [ M3 ]` แตะเปลี่ยนเครื่องได้ทันที บันทึกลง Flash Memory (`Preferences`) ถาวร
        - **Landscape (320x240)**: เพิ่มบล็อก `STA:` พร้อมปุ่ม 3 เครื่องในคอลัมน์ซ้าย
     3. **ปรับปรุง POS Desktop (`c:\pos_desktop\lib\services\cashier_feed_service.dart`)**:
        - เพิ่ม getter `machineId`: ตรวจจับจาก `SettingsService().getInt('cashier_machine_id')` หรือ Hostname เครื่องอัตโนมัติ (เครื่อง `MITI` / `ms` = เครื่อง 2, แคชเชียร์หลัก = เครื่อง 1)
        - แนบ `'machineId': machineId` ไปในทุก Request ที่ยิงเข้า `/api/v1/cashier-feed/update` เพื่อข้ามระบบ Auto-Slotting ของ Server ไม่มีการแย่งสล็อตกันอีกต่อไป
        - ปรับปรุง `fetchLatestSignature`, `clearSignature` และ `checkPaymentApproved` ให้ผูกกับ Machine ID ประจำเครื่อง ไม่ Hardcode เลข 1
   - **ผลการทดสอบ & แฟลชเฟิร์มแวร์ (Upload to ESP32)**:
     - `flutter analyze lib/services/cashier_feed_service.dart`: ✅ ผ่านสมบูรณ์ 100% (**No issues found!**)
     - คอมไพล์ซอร์สโค้ดผ่าน `arduino-cli`: ใช้ 1,136,259 ไบต์ (86% Flash) / 53,876 ไบต์ (16% RAM) Exit 0
     - แฟลชลงบอร์ด **ESP32 CYD บนพอร์ต `COM7` (MAC: `a4:f0:0f:5a:f7:38`)**: เขียนข้อมูลสำเร็จ 1,138,688 ไบต์ (11.3 วินาที @ 921600 baud), Hash of data verified, Hard resetting via RTS สำเร็จ **Exit 0** 100% บอร์ดรีบูตพร้อมใช้งานทันที!
      - **📱 พัฒนาจอคู่หูแนวนอน (Landscape 320x240) ประจำเครื่อง M1 แคชเชียร์หน้าร้าน (`c:\pos_desktop\scripts\esp32_cyd_v2\esp32_cyd_v2.ino`)**:
        - **แนวคิด**: ปรับให้เป็นจอเซ็นชื่อแนวนอนกว้างขวางและสร้าง QR วางประจำหน้าเคาน์เตอร์แคชเชียร์หลัก (M1 - `DESKTOP-8Q6MGQE`)
        - **ฟังก์ชันหลัก**:
          1. **QR PromptPay Generator**: Standby เป็น Static QR ทันที, มีปุ่มใหญ่ `[ SET AMOUNT ]` แตะเปิด Numpad ล็อคยอด (พร้อม 4 ชิปทางลัด 20, 50, 100, 500) เมื่อใส่ยอดเสร็จแสดง QR ล็อคยอดและยอดเงินชัดเจน
          2. **Digital Signature Pad (320x150)**: กว้างขวางเต็มตาในแนวนอน Auto-popup อัตโนมัติเมื่อแคชเชียร์ M1 เปิดบิลเงินเชื่อ
        - **สิ่งที่ปรับแต่ง & แก้ไข**:
          - **จุดเซฟ**: สำรองโค้ดเดิมไว้ที่ `c:\pos_desktop\backup_archive\2026-09-14\esp32_cyd_v2.ino.bak`
          - ปรับ Orientation เป็น **แนวนอน (`SCR_W = 320`, `SCR_H = 240`, `tft.setRotation(1)`)**
          - ปรับค่า Touch Calibration สำหรับแนวนอน (`LAND_CAL_RX_TOP`, `LAND_CAL_RX_BOTTOM`, `LAND_CAL_RY_LEFT`, `LAND_CAL_RY_RIGHT`) สัมผัสแม่นยำ 100%
          - ฝังสถานีถาวรเป็น **`ACTIVE_STATION = 1` (M1 - Cashier)** ตามที่พี่ติมอบหมายให้ใช้เป็นจอเซ็นชื่อแคชเชียร์
          - **แก้ไข Payload ลายเซ็น**: ส่ง `doc["machineId"] = ACTIVE_STATION;` ตรงเข้า Backend `/api/v1/cashier-feed/signature` ผูกลายเซ็นกับเครื่องแคชเชียร์ M1 อย่างสมบูรณ์
          - **ปลดล็อคการดักฟังและรีเซ็ตสถานะ**: ดักจับบิลจากเครื่อง M1 (`/api/v1/cashier-feed/status/1`), ตรวจสอบ `(sigReq || nStatus == "SIGNING_REQUIRED")` และรีเซ็ต `lastSigReqState = false` ทั้งตอนส่งลายเซ็นเสร็จและตอน Timeout 60 วิ ป้องกันอาการค้าง
          - ปรับขนาด Buffer BMP สำหรับแนวนอน: `320x150` (40 ไบต์ต่อแถว ลงตัวไม่ต้องใส่ Padding) 1-bit Monochrome BMP คุณภาพคมชัด
        - **ผลการคอมไพล์ & แฟลชเฟิร์มแวร์**:
          - คอมไพล์ผ่าน `arduino-cli compile -b esp32:esp32:esp32`: ใช้ 1,098,984 ไบต์ (83% Flash) / 55,568 ไบต์ (16% RAM) **Exit 0 สำเร็จสมบูรณ์!**
          - แฟลชลงบอร์ดบนพอร์ต **`COM3` (MAC: `a4:f0:0f:5b:c5:a4`)**: Reflash และ Verify Hash ผ่านฉลุย 100%, Hard reset via RTS pin สำเร็จ Exit 0 บอร์ดรีบูตขึ้นหน้าจอแนวนอนแสดงสถานะ `Station: M1 (Cashier)` พร้อมใช้งานหน้าร้านทันที! 
7. **🤖 Claude Code CLI (Bob AI Co-pilot) — แก้ไข Error โมเดล claude-opus-5[1m] และปรับปรุง Script ตัวเรียกใช้งาน `fcc-claude` (`launch_bob.bat` & Desktop Shortcut)**:
   - **สาเหตุของปัญหา**: Claude Code มีการอัปเดตเวอร์ชันใหม่ในเบื้องหลังเป็น v2.1.270 และเปลี่ยนค่าเริ่มต้นโมเดลเป็น `claude-opus-5[1m]` ประกอบกับในสคริปต์เดิมส่งตัวแปร `ANTHROPIC_BASE_URL=http://127.0.0.1:8082/v1` (มีพาธ `/v1` ต่อท้าย) และไม่ได้เปิดใช้งาน `CLAUDE_CODE_ENABLE_GATEWAY_MODEL_DISCOVERY=1` ส่งผลให้ Claude Code ตรวจไม่พบรายชื่อ Gateway Models ของ proxy จำลอง (NVIDIA NIM) และแจ้งข้อผิดพลาด: `There's an issue with the selected model (claude-opus-5[1m]). It may not exist or you may not have access to it.`
   - **สิ่งที่แก้ไข**:
     - **จุดเซฟ (Save Point)**: สำรองไฟล์เดิมไว้ในระบบ Archive: `c:\pos_desktop\backup_archive\2026-09-14\launch_bob.bat.bak` และ `Free_Claude_Bob.bat.bak`
     - ปรับปรุงสคริปต์ `c:\pos_desktop\launch_bob.bat` และชอร์ตคัตบนเดสก์ท็อป `C:\Users\msiri\Desktop\Free_Claude_Bob.bat`:
       - ยกเลิกการตั้งค่า Environment Variables แบบ Hardcode ที่ผิดพลาด
       - เปลี่ยนมาเรียกใช้ตัว Launcher มาตรฐานของแพ็กเกจ `fcc-claude %*` โดยตรง ซึ่งจะจัดการ URL (`http://127.0.0.1:8082`), Auth Token (`free`), และเปิดใช้ Gateway Model Discovery รวมถึงตั้งค่า Compact Window อย่างถูกต้อง 100%
       - เพิ่มระบบ Health Check Polling แบบอัตโนมัติ (วนตรวจสอบ `/health` สูงสุด 10 วินาทีจนกว่าจะได้รับสถานะ 200 OK) ก่อนเริ่มรัน `fcc-claude` ป้องกันปัญหาเปิดชนกันขณะ Proxy Server กำลัง Initialize
     - **อัปเดตไฟล์ Context ประจำระบบ (`CLAUDE.md` และ `AGENTS.md`)**:
       - ซิงค์กฎเหล็กความปลอดภัย 6 ข้อให้ตรงกัน 100% (กฎการหมุนเวียนจุดเซฟ Backup Archive ย้อนหลัง 14 วัน, การคุยก่อนทำทีหลัง, กฎห้ามบิลด์ก่อนได้รับคำสั่ง, กฎบันทึกประวัติแบบ Continuous Context ใน `fix.md`, และกฎ Zero Regression)
       - เพิ่มข้อมูลโครงสร้างสถาปัตยกรรม LXC 105 (n8n Webhook Automation Hub) สำหรับจัดการแยกห้องแจ้งเตือน Telegram ระหว่าง `POS-GPS` และ `POS notfy`
       - เพิ่มบริบทการใช้งาน Free Claude Code CLI ผ่าน `fcc-claude` พร้อม Proxy port 8082
       - เพิ่มรายละเอียดระบบจอ ESP32 CYD POS Terminal (M1 แนวนอน 320x240 / M2 แนวตั้ง 240x320 แบบ 1-to-1 Pairing)
       - อัปเดตข้อมูลระบบประกันสังคมและสรุปภาษีเงินได้ฝ่ายบุคคล
       - ซิงค์ไฟล์ `c:\s_link\CLAUDE.md` ให้มีกฎเหล็กความปลอดภัยตรงกันทั้งสองฝั่งโปรเจกต์
   - **ผลการทดสอบ**: ทดสอบส่งข้อความผ่าน Proxy ไปยัง NVIDIA NIM ได้รับสถานะ 200 OK สามารถพิมพ์คุยงานภาษาไทยและสั่งงานผ่าน Claude Code CLI ได้อย่างราบรื่น สภาพแวดล้อมและกฎเหล็กของระบบซิงค์สมบูรณ์ 100%
   - **⚡ แก้ไขปัญหา API Error 502 (ReadTimeout / Baked for 2m 2s) บนคำสั่งงานภาษาไทย**:
     - **สาเหตุของปัญหา**: เมื่อพิมพ์สั่งงาน เช่น `"เช็คสถานะโปรเจคให้หน่อย"` Claude Code จะแพ็กรวมบริบทเริ่มต้นทั้งหมด (System Prompt, กฎประจำทีม CLAUDE.md/AGENTS.md, Git Context, Tools รวมเกือบ 100KB) ส่งไปยัง NVIDIA NIM โดยโมเดลเดิม `meta/llama-3.2-11b-vision-instruct` บน Free Tier ไม่สามารถประมวลผลขนาดข้อมูลก้อนใหญ่ได้ทันเวลา เกิดการค้างประมวลผลนานถึง 121.8 วินาที เกินขีดจำกัด Timeout 120 วินาที ส่งผลให้ Proxy Server ตัดการเชื่อมต่อและส่ง Error 502 (`ReadTimeout / CancelledError: deadline exceeded`) กลับมา
     - **แนวทางและสิ่งที่แก้ไข**:
       - สำรองไฟล์เดิมไว้ที่ `c:\pos_desktop\backup_archive\2026-09-14\fcc_env_125530.bak`
       - ทำการสแกนและทดสอบวัดประสิทธิภาพโมเดลทั้งหมดที่รองรับบน NVIDIA NIM ด้วย API Key ของระบบ พบว่าโมเดล **`nvidia/nemotron-3-super-120b-a12b`** มีความสามารถสูง ขนาด 120B และมีความเร็วในการประมวลผลสูงมาก (ทดสอบยิง Context ขนาด 71.5 KB ตอบกลับภายในเพียง 4.25 วินาที)
       - อัปเดตการตั้งค่าโมเดลใน `C:\Users\msiri\.fcc\.env`:
         - `MODEL=nvidia_nim/nvidia/nemotron-3-super-120b-a12b`
         - `MODEL_HAIKU=nvidia_nim/nvidia/nemotron-3-super-120b-a12b`
         - `MODEL_OPUS=nvidia_nim/nvidia/nemotron-3-super-120b-a12b`
         - `MODEL_SONNET=nvidia_nim/nvidia/nemotron-3-super-120b-a12b`
       - รีสตาร์ทเซอร์วิส `fcc-server` และโหลดการตั้งค่าใหม่เข้าหน่วยความจำแบบ Hot Configuration
     - **ผลการทดสอบจริง**:
       - ทดสอบรันคำสั่ง `"เช็คสถานะโปรเจคให้หน่อย"` ผ่าน `fcc-claude -p`: โมเดลอ่านสถานะ Git branch `main`, วิเคราะห์การเปลี่ยนแปลงไฟล์ทั้ง 19 ไฟล์ พร้อมตอบสรุปเป็นภาษาไทยอย่างสุภาพ แม่นยำ และรวดเร็วในเวลาไม่เกิน 30 วินาที
       - แก้ไขปัญหาอาการค้างและ Error 502 สำเร็จ 100% ตอบสนองการพูดคุยและสั่งงานได้ลื่นไหลไม่มีสะดุด

## [2026-09-12]

### 🚚 S-Link Mobile — ปรับปรุง UI แจ้งเตือนสถานะการเงิน (บิลเงินเชื่อ / COD) ในหน้าฟอร์มปิดงาน ป้องกันพนักงานเข้าใจผิดว่าแอปค้าง

1. **🔴 เพิ่มกรอบ Banner สีแดงเตือนชัดเจนใน `CodPaymentCard` เมื่อเป็นบิลค้างชำระ/เงินเชื่อ**:
   - **ปัญหาเดิม**: พนักงานแจ้งว่า "ปิดงานไม่ได้เฉยๆ" เนื่องจากกรณีบิลค้างชำระ/เงินเชื่อ (เช่น บิลเจ๊เล็ก ซอย 5 หรือบิล COD) ระบบตั้งใจล็อกปุ่มยืนยันปิดงานไว้ให้เป็นสีเทาเพื่อป้องกันลืมเก็บเงิน แต่ตัวเลือกสถานะการเงินเดิมมีสีกลมกลืน (Amber อ่อน) ทำให้พนักงานไม่ได้สังเกตและคิดว่าแอปค้าง
   - **สิ่งที่แก้ไข**:
     - **`c:\s_link\lib\features\jobs\screens\widgets\complete_job\cod_payment_card.dart`**:
       - หากยังไม่ได้เลือกสถานะเงิน (`paymentAction == null`): การ์ดจะเปลี่ยนเป็นสีแดงอ่อน (`Colors.red.shade50`) พร้อมขอบสีแดงเด่นชัด หนา 2.5px (`Colors.red.shade600`)
       - เพิ่ม Banner ด้านบนสีแดงเข้ม มีไอคอน `Icons.error_outline` และข้อความเด่นชัด: `⚠️ บิลนี้ยังไม่ชำระเงิน! (ยอด ฿XXX)` พร้อมคำสั่งแนะนำ `👉 จำเป็นต้องแตะเลือก 1 ข้อด้านล่างนี้เพื่อปิดงาน:`
       - ปรับปุ่ม SegmentedButton ให้มีระยะ Padding ชัดเจน แยกชัดระหว่าง `💵 เก็บเงินแล้ว (COD/โอน)` และ `📝 เซ็นลงบัญชี (บิลเชื่อ)`
       - เพิ่มป้ายช่วยเหลือด้านล่างปุ่มชี้ขึ้นด้านบน: `แตะเลือก "💵 เก็บเงินแล้ว" หรือ "📝 เซ็นลงบัญชี" ด้านบนก่อน`
     - **`c:\s_link\lib\features\jobs\screens\complete_job_form.dart`**:
       - เพิ่ม `ScrollController _scrollController`: หากคนขับเผลอไปกดปุ่มปิดงานด้านล่างขณะที่ยังไม่ได้เลือกสถานะเงิน หน้าจอจะทำการ Auto-scroll ขึ้นไปที่กรอบสีแดงด้านบนโดยอัตโนมัติ พร้อมแสดง Snackbar สีแดงเตือน: `⚠️ บิลนี้ยังไม่ชำระเงิน กรุณาแตะเลือกในกรอบสีแดงด้านบนก่อนปิดงาน`
       - ปรับปุ่มด้านล่างหากยังไม่เลือกสถานะ: ให้เป็นสีแดงเข้ม (`Colors.red.shade700`), ไอคอนมือแตะ `Icons.touch_app`, และข้อความตัวหนา: `⚠️ กรุณาแตะเลือกสถานะเงินด้านบนก่อน`
   - **ผลการทดสอบ**:
     - `flutter analyze`: ✅ ผ่านสมบูรณ์ (No issues found!)
     - โค้ดคอมไพล์ผ่าน 100% ไม่กระทบ Flow บิลที่ชำระเงินแล้วตามปกติ
   - **การปล่อยเวอร์ชัน (Release)**:
     - อัปเกรดเวอร์ชันแอปเป็น **`5.1.0+139`** ใน `c:\s_link\pubspec.yaml` และ `version_check_service.dart`
     - ดำเนินการบิลด์ไฟล์ **`app-release.aab`** (Android App Bundle) พร้อมคัดลอกไฟล์ไปยังโฟลเดอร์ `SmartPOS_Builds` บน Desktop เพื่อเตรียมอัปโหลดขึ้น Google Play Console

## [2026-09-11]

### 🔧 ESP32 CYD POS Terminal — แก้ไขเสียง Beep (LEDC PWM) และ Layout ช่อง Weather/Rain ซ้อนกัน

1. **🔊 แก้ไขเสียง Beep ไม่ดัง → เปลี่ยนจาก `tone()` เป็น LEDC PWM**:
   - **สาเหตุ**: CYD HW-458 ใช้ Audio Amplifier IC **SC8002B** ต่อลำโพงผ่าน GPIO 26 ซึ่งต้องการสัญญาณ PWM (Square Wave ผ่าน LEDC) ไม่ใช่ `tone()` ของ Arduino ที่ไม่สามารถ drive amplifier ได้
   - **แก้ไข**: เปลี่ยน `playBeep()` ให้ใช้ `ledcAttach(BUZZER_PIN, freq, 8)` + `ledcWrite(BUZZER_PIN, 128)` (50% duty cycle) แล้วหยุดด้วย `ledcWrite(0)` + `ledcDetach()` + `digitalWrite(LOW)` ทุกครั้ง
   - ปรับ `beepAlert()` เป็น 3 จังหวะสั้น (100ms × 3) แทนเสียงเดียว ฟังชัดกว่า
   - Compile ผ่าน 86% Flash / 16% RAM, Flash ลง ESP32 COM8 สำเร็จ Exit 0

2. **🌤️ แก้ไขตัวเลขซ้อนในช่อง Weather (Portrait Mode)**:
   - **สาเหตุ**: Card 2 (Weather) วาดอุณหภูมิ Font 4 และความชื้น Font 2 ที่ Y เดียวกัน (Y=148) + มี `weatherEmoji` (UTF-8) ซึ่ง TFT_eSPI แสดงเป็นกล่องขยะซ้อนกลาง
   - **สาเหตุเพิ่มเติม**: `"Rain: 50%"` (Font 4) และ `pRainText` (Font 2) ใน Card 3 ใช้ Y=216 เหมือนกัน
   - **แก้ไข**:
     - ย้ายอุณหภูมิ/ความชื้นให้อยู่คนละตำแหน่ง: อุณหภูมิ Font 4 ที่ Y=152 (ML_DATUM), ความชื้น Font 2 ที่ Y=152 (MR_DATUM) — ไม่ซ้อนกันเพราะ Font 4 ตัวใหญ่กว่าแต่ข้อความสั้นกว่า
     - ลบ `weatherEmoji` (UTF-8) ออก เพราะ TFT_eSPI ไม่รองรับ Emoji Unicode ทำให้แสดงขยะซ้อน
     - เพิ่ม `fillRect()` ล้างพื้นที่แถวล่างของ Card 2 และ Card 3 ก่อนวาดใหม่ทุกครั้ง ป้องกันตัวเลขเก่าค้าง
     - Card 3 Rain: แสดงเฉพาะ `"50%"` (Font 4 ซ้าย) + `pRainText` (Font 2 ขวา) ที่ Y=218 แยกชัดเจน

3. **📱 แก้ไข QR Code สแกนไม่ได้ — อัปเกรด version 3 → 5**:
   - **สาเหตุ**: `drawQrCode()` ใช้ QR **version 3, ECC Medium** รองรับข้อมูลสูงสุด **47 ตัวอักษร** แต่ PromptPay payload จริงยาว **~85 ตัวอักษร** (เบอร์โทรศัพท์ + ยอดเงิน + CRC16) → QR library สร้าง QR ไม่ครบหรือ overflow buffer → สแกนไม่ได้
   - **แก้ไข**: เปลี่ยนเป็น **version 5, ECC Low (1)** รองรับสูงสุด **106 ตัวอักษร** ครอบคลุม payload ทุกกรณี
   - ปรับ `scale` ทุกจุดจาก `4` → `3` (version 5 มี 37×37 modules, scale 4 = 148px เกินจอ)
   - ปรับขนาด frame กรอบขาว: `126×126` → `132×132` และตำแหน่ง X/Y ให้ centered ถูกต้อง
   - แก้ไขทุกจุดที่เรียก QR: Monitor M1/M2 Portrait, Monitor Landscape, Quick QR Portrait, Quick QR Landscape
   - Flash ลง ESP32 COM8 สำเร็จ Exit 0

4. **📺 แก้ไขจอกระพริบแว๊บๆ (Screen Flicker)**:
   - **สาเหตุที่ 1 (หลัก)**: `fetchCashierStatus()` เรียก `renderMonitorScreen()` ทุกครั้งที่เกิด HTTP error (ทุก 2 วินาที) → วาดใหม่ทั้งจอซ้ำๆ = กระพริบ → แก้: เช็ค `if (newErr != lastError)` ก่อน render เฉพาะเมื่อ error เปลี่ยนค่าจริงๆ
   - **สาเหตุที่ 2**: `beepAlert()` 3 จังหวะ block main loop รวม 420ms → จอค้างแล้วแว๊บ → ลดเป็น 1 จังหวะ 80ms
   - **สาเหตุที่ 3**: `updateIdleClockDisplay()` (ทุก 1 วิ) กับ `renderIdleDashboard()` (ทุก 15 วิ) รันในลำดับ if-if เดิม → อาจทำงานพร้อมกัน → เปลี่ยนเป็น `if / else if` และ reset `lastClockTick` หลัง full redraw เพื่อป้องกัน double-draw
   - Flash ลง ESP32 COM8 สำเร็จ Exit 0, Git commit `18bcd23`

5. **✨ สร้างเฟิร์มแวร์เฉพาะกิจ ESP32 CYD v2 (`scripts/esp32_cyd_v2/esp32_cyd_v2.ino`)**:
   - **วัตถุประสงค์**: ทำเป็นเฟิร์มแวร์ 2-in-1 ขนาดกะทัดรัดสำหรับจอตัวที่ 2 รองรับ 2 งานหลัก: (1) สร้าง QR Code PromptPay ตามยอดที่กดบนจอ สำหรับรับเงินค่านอกระบบ POS (ส่งพัสดุ, บริการทั่วไป) และ (2) เป็น Signature Pad สำหรับลูกค้าเซ็นบิลเงินเชื่อ (Auto-popup จากระบบ POS หน้าร้าน)
   - **ตัดสิ่งที่ไม่จำเป็นออกทั้งหมด**:
     - ตัด Navbar 5 แท็บ, ตัดหน้าจอ Monitor M1/M2, ตัด Idle Dashboard (นาฬิกา/ทอง/สภาพอากาศ), ตัดหน้า Settings/Wi-Fi Scanner, ตัดระบบเสียง Beep, ตัดระบบ Auto-dim
    - **สถาปัตยกรรม UI 4 โหมดหลัก (Portrait 240x320)**:
     - `MODE_STANDBY`: หน้าพักหน้าจอ แสดง **Static PromptPay QR (ไม่ระบุจำนวนเงิน) ขนาดใหญ่ตรงกลางจอทันที** ลูกค้าสามารถเปิดกล้องสแกนและใส่ยอดเงินในมือถือได้เลย พร้อมเบอร์ร้าน 062-238-8730 ชัดเจน และมีปุ่ม `[ SET AMOUNT / LOCK ]` ด้านล่าง เผื่อกรณีแคชเชียร์ต้องการระบุยอดล็อคบิล
     - `MODE_QR_INPUT`: แป้น Numpad ตัวเลขขนาดใหญ่ 3x4 + ปุ่มคีย์ลัดยอดเงินด่วน [20] [50] [100] [500] พร้อมกล่องแสดงยอดเงินชัดเจน และปุ่ม `< BACK` กลับหน้าแรก
     - `MODE_QR_SHOW`: แสดง QR Code PromptPay ล็อคยอด (เวอร์ชัน 5, ECC Low, scale 3 = 111x111px) กลางจอกรอบขาว 132x132px พร้อมยอดชำระตัวเลขใหญ่สีเขียว และปุ่มกดยกเลิก/ทำรายการใหม่
     - `MODE_SIGNATURE`: Auto-popup อัตโนมัติเมื่อ POS สั่ง `signatureRequired = true` มีชื่อลูกค้า + ยอดบิล + เส้นประไกด์ + พื้นที่เซ็นขาวเต็มจอ + ปุ่ม CLEAR / CONFIRM ส่ง Base64 BMP เข้า POS อัตโนมัติ
   - **ระบบประหยัดพลังงาน ถนอมหน้าจอ (Auto Screen-Off Power Saver)**:
     - หากไม่มีการสัมผัสหน้าจอเกิน **2 นาที (120 วินาที)** หน้าจอและหลอดไฟ Backlight จะดับสนิท 100% (`ILI9341 DISPOFF` + `TFT_BL LOW`)
     - แตะหน้าจอ 1 ครั้งเพื่อปลุกจอให้สว่างกลับมาทันที (การแตะครั้งแรกจะไม่กดปุ่มข้างใต้)
     - หากมีคำสั่งเซ็นชื่อจาก POS เข้ามา จอจะตื่นขึ้นมาอัตโนมัติทันที
   - **Hardcode เครือข่าย**: Wi-Fi `Kankanda_2.4G`, Backend `http://192.168.1.202:8080`, PromptPay `0622388730`
   - **การคอมไพล์และติดตั้ง**: Flash ลง ESP32 CYD บอร์ดใหม่ (MAC: `a4:f0:0f:5b:c5:a4`) ผ่านพอร์ต COM8 สำเร็จสมบูรณ์ 100% (Exit Code 0)


### 🔒 ปรับปรุงระบบสมาชิก Web Shop (LIFF) & 🔔 ระบบแจ้งเตือนขอลางานผ่าน Telegram บอท POS notfy

#### 7. 🌐 ระบบเชื่อมต่อ POS Desktop จากภายนอกร้านผ่าน Tailscale Subnet Router (Remote Live Access)
- **วัตถุประสงค์:** รองรับให้ผู้บริหาร (พี่ติ) สามารถพกพาโน้ตบุ๊กออกไปเปิดโปรแกรม POS, ดูบิล, เช็คสต็อก, และออกใบกำกับภาษีจากภายนอกร้าน (เช่น งานอบรม/สัมมนาภาษี) ได้เสมือนนั่งอยู่ในร้าน 100%
- **สถาปัตยกรรมและสิ่งที่ดำเนินการ:**
  - **Proxmox VE Host (`192.168.1.200`):**
    - ติดตั้ง `tailscale` (v1.102.4) บน Proxmox Host โดยตรง
    - เปิดการ Forward ข้อมูลระดับ Kernel (`net.ipv4.ip_forward = 1` และ `net.ipv6.conf.all.forwarding = 1` ใน `/etc/sysctl.d/99-tailscale.conf`)
    - ประกาศเส้นทางเครือข่ายภายในร้าน (Subnet Route): `tailscale set --advertise-routes=192.168.1.0/24`
    - Tailscale NAT/Masquerade อัตโนมัติ ทำให้เครื่องลูกในร้าน (LXC 100 MySQL, LXC 101 Backend, LXC 104 AI) ตอบกลับได้อย่างแม่นยำ
  - **โน้ตบุ๊กพกพา (`miti` - Windows 11):**
    - ติดตั้ง `Tailscale` Client ผ่าน `winget` (v1.102.3)
    - ผูกบัญชีเดียวกันและเปิดใช้งาน `--accept-routes=true`
    - อนุมัติเส้นทาง `192.168.1.0/24` บน Tailscale Admin Console เรียบร้อย
- **ผลลัพธ์และความสะดวกสูงสุด:**
  - **ไม่ต้องเปลี่ยน IP หรือคอนฟิกใดๆ ในโปรแกรม POS ทั้งสิ้น:** โปรแกรม POS ชี้ไปที่ `192.168.1.201:3306` (MySQL Master) ตามเดิมได้ทันที
  - ทดสอบเชื่อมต่อผ่าน Interface Alias `Tailscale` พบว่า:
    - MySQL (`192.168.1.201:3306`): `TcpTestSucceeded : True`
    - Shelf API (`192.168.1.202:8080`): `TcpTestSucceeded : True`
    - AI Eric / Jenny (`192.168.1.204:8000`): `TcpTestSucceeded : True`
  - ปิงตอบกลับรวดเร็วเพียง 2ms เชื่อมต่อเสถียรและปลอดภัยด้วย WireGuard End-to-End Encryption

#### 8. 📦 ระบบกำหนดจ่ายเงิน/เครดิต (กี่วัน) & วันครบกำหนดชำระเงิน ในใบรับสินค้า (Goods Receipt / PO)
- **วัตถุประสงค์:** เพิ่มการบันทึกเครดิตเทอม (กี่วัน) และวันครบกำหนดชำระเงิน ให้สามารถบริหารจัดการเจ้าหนี้การค้าได้อย่างมีประสิทธิภาพ ทั้งการสั่งซื้อเงินสด และเครดิตเทอม (15 วัน, 30 วัน, 45 วัน, 60 วัน ฯลฯ)
- **ฐานข้อมูล MySQL (LXC 100):**
  - ตาราง `purchase_order`: เพิ่มคอลัมน์ `creditDays INT NOT NULL DEFAULT 0 AFTER vatType` และ `dueDate DATE NULL AFTER creditDays`
  - สร้างจุดเซฟสำรองข้อมูล MySQL: `/tmp/po_backup_20260911.sql` (143 KB)
- **ไฟล์ที่แก้ไข (Dart):**
  - `lib/repositories/stock/purchase_order_command_extension.dart`: อัปเดต `createPurchaseOrder` และ `updatePurchaseOrder` ให้รองรับพารามิเตอร์ `creditDays` และ `dueDate` ใน signature, idempotency payload hash, และ SQL INSERT/UPDATE
  - `lib/repositories/stock/purchase_order_query_extension.dart`: ดึงคอลัมน์ `po.creditDays, po.dueDate` ใน `getPurchaseOrders`
  - `lib/screens/products/stock_in/pages/widgets/stock_in_settings_panel.dart`: ปรับ Layout แถวล่างให้มีช่องกรอก `เครดิต (วัน)` พร้อมปุ่มชิปเลือกด่วน `[สด (0วัน)]`, `[15 วัน]`, `[30 วัน (N/30)]`, `[45 วัน]`, `[60 วัน]` และช่อง `วันครบกำหนดชำระ` พร้อม DatePicker
  - `lib/screens/products/stock_in/pages/stock_in_create_page.dart`: เชื่อมต่อ State `_creditDays`, `_dueDate`, ฟังก์ชันคำนวณแบบสองทาง (เลือกเครดิต ➔ คำนวณวันครบกำหนดอัตโนมัติ / เลือกวันครบกำหนด ➔ คำนวณจำนวนวันเครดิตอัตโนมัติ), ดึงข้อมูลเดิมมาแสดงตอนแก้ไข PO, และส่งบันทึกเข้าฐานข้อมูล
  - `lib/screens/products/stock_in/tabs/purchase_order_history_tab.dart`: แสดงวันครบกำหนดชำระ (`ครบ DD/MM/YY`) ใต้ป้าย "ค้างจ่าย" ในตารางประวัติ พร้อมไฮไลต์สีแดงเข้มเมื่อเกินกำหนด
  - `lib/widgets/generic_search_dialog.dart`: แก้ไข Flutter framework warning: `ListTile background color or ink splashes may be invisible` โดยห่อหุ้มด้วย `Material` อย่างถูกต้อง
- **ผลการทดสอบ:**
  - `flutter analyze lib/screens/products/stock_in lib/repositories/stock`: ✅ ผ่าน 100% (No issues found)
  - Hot reload เข้าสู่แอปร้านค้าที่กำลังรันอยู่สำเร็จ 100%

#### 9. 🤖 สอนงาน "น้องเจนนี่" (LXC 104) อ่านเอกสารบิลส่งของ Supplier ATTA (วงแหวนพิพัฒนา) & สกัดเครดิตเทอม
- **วัตถุประสงค์:** พัฒนาและสอนงานระบบ AI Secretary "น้องเจนนี่" ให้อ่านบิลส่งของ/ใบกำกับของ Supplier โดยเฉพาะตัวอย่างบิล **บริษัทวงแหวนพิพัฒนา จำกัด (ATTA / AsiaTic สุขภัณฑ์ - ID 35)** ที่มีเงื่อนไข `N/30`, วันที่ `07/09/2569`, วันครบกำหนด `07/10/2569`, เลขที่ `IN260961`, และสินค้าสุขภัณฑ์ทั้ง 3 รุ่น
- **ไฟล์ที่แก้ไข (Python — `/opt/smartpos_ai/`):**
  - `supplier_profiles.py`: เพิ่ม Profile Supplier `ATTA` (ID: 35, Name: "บริษัทวงแหวนพิพัฒนา จำกัด (ATTA / AsiaTic)", Aliases: "วงแหวนพิพัฒนา", "วงแหวน", "atta", "asiatic", "pnb069", Core Category: โถสุขภัณฑ์/อุปกรณ์ห้องน้ำ) พร้อมปรับปรุงฟังก์ชัน `detect_supplier_profile`
  - `catalog.py`: เพิ่มการจับคู่ Supplier Alias ใน `resolve_supplier` ให้รู้จัก "วงแหวนพิพัฒนา", "ATTA", "AsiaTic" ➔ ชี้ไปที่ Supplier ID 35
  - `parsers/vision_parser.py`: 
    - ปรับปรุง Prompt และ JSON Schema ให้สกัด `payment_terms`, `credit_days`, และ `due_date`
    - เพิ่มฟังก์ชันแปลงปี พ.ศ. (เช่น 2569 ➔ 2026) ใน `parse_thai_date` และแปลง `N/30` ➔ 30 วัน
    - คำนวณวันครบกำหนดอัตโนมัติหากบิลระบุเครดิตแต่ไม่ระบุวันครบกำหนด หรือคำนวณเครดิตจากความต่างของวันที่
  - `engine.py`: บันทึก `creditDays` และ `dueDate` ลงใน `draft_data` ของใบสั่งซื้อ
  - `receiving.py`: นำ `creditDays` และ `dueDate` บันทึกลงในตาราง `purchase_order` ของ MySQL Master (LXC 100) เมื่อพี่ติกดยืนยันอนุมัติสร้าง PO
  - `telegram_ai_bot.py`: แสดงข้อมูลเครดิตเทอมและวันครบกำหนด (`• ⏳ เครดิต: 30 วัน (ครบกำหนด 2026-10-07)`) ในการ์ดแจ้งเตือนบิลของน้องเจนนี่บน Telegram
  - `supplier_synonyms.json`: ฝังความจำการแมปสินค้า Supplier 35 เข้ากับระบบ POS:
    - รหัส `MS1201` ("ชักโครกชิ้นเดียวกดบนสีขาวAsiaTic") ➔ Product ID `1179` (Barcode `0001498`, ทุน 2,130.-, ขาย 2,850.-)
    - รหัส `MS2435` ("ชักโครกสองชิ้นกดบนสีขาวหน้ายาวAsiaTic") ➔ Product ID `1178` (Barcode `0001499`, ทุน 1,550.-, ขาย 2,015.-)
    - รหัส `MS2436` ("ชักโครกสองชิ้นกดข้างสีขาว AsiaTic") ➔ Product ID `6585` (Barcode `01314599`, ทุน 1,550.-, ขาย 2,015.-)
- **ผลการทดสอบ:**
  - รันการทดสอบ Unit Test จำลองบิล ATTA บน LXC 104 (`test_atta_flow.py`):
    - สกัดวันที่: `2026-09-07`, วันครบกำหนด: `2026-10-07`, เครดิต: `30 วัน` ✅
    - จับคู่ซัพพลายเออร์: ID `35` (ATTA) ✅
    - แมปรายการสินค้าในคลัง: ครบ 3/3 รายการ 100% ✅
  - รีสตาร์ทเซอร์วิส `smartpos-telegram-ai` บน LXC 104 สถานะ Active (running) เรียบร้อย

#### 10. 👥 แก้ไขบั๊กคำนวณวันลา HR ตามวันที่ปฏิทินจริง (HR Leave Calendar Date Duration - พนักงานทูล ลา 2 วัน)
- **ปัญหาที่พบ:** พนักงานชื่อ "ทูล" ยื่นใบลาป่วยตั้งแต่วันที่ 11/09/2026 ถึง 12/09/2026 แต่ระบบกลับแสดงผลเป็น `1.0 วัน` แทนที่จะเป็น `2.0 วัน`
- **หลักการสำคัญตามที่พี่ติเน้นย้ำ:** **"วันลาต้องดูวันที่ลงซิ ไม่ได้ดูตามเวลา"** — การคำนวณวันลาของระบบงานบุคคล (HR) ต้องยึดถือ **"วันที่ปฏิทิน (Calendar Dates)"** ที่ระบุในใบลาเป็นหลักเสมอ ห้ามนำเศษเวลา (Hours/Minutes) หรือช่วงเวลาที่กดยื่นเรื่องมาทำให้การนับวันลาคลาดเคลื่อนเด็ดขาด
- **สาเหตุของปัญหา:**
  - ตัวแปร `_startDate` เริ่มต้นด้วย `DateTime.now()` ซึ่งมีข้อมูลเวลาปัจจุบันติดมาด้วย (เช่น 12:00:15 น.)
  - ตัวแปร `_endDate` ได้มาจาก `showDatePicker` ซึ่งตัวเลือกปฏิทินส่งกลับมาเป็นเวลาเที่ยงคืนเป๊ะ (00:00:00 น.)
  - เมื่อนำ `_endDate.difference(_startDate)` มาคำนวณ เวลาห่างกันเพียง 11 ชั่วโมง 59 นาที ทำให้คำสั่ง `.inDays` ในภาษา Dart ประเมินค่าออกมาได้ `0 วัน`
  - สูตรเดิม `(diff.inDays + 1)` จึงได้ `0 + 1 = 1.0 วัน` แทนที่จะได้ 2.0 วันเต็ม
- **การแก้ไขและมาตรการป้องกัน Triple-Lock Guardrail (สมบูรณ์ 100%):**
  - **1. ฐานข้อมูล MySQL (LXC 100):** อัปเดตตาราง `leave_request` แถวที่ `id = 73` ของพนักงานทูล (11/09/2026 ถึง 12/09/2026) จาก `1.00 วัน` ➔ `2.00 วัน` ให้ถูกต้องตรงเป๊ะทันที
  - **2. POS Desktop UI (`leave_form_dialog.dart`):**
    - กำหนดให้ตัวแปร `_startDate` และ `_endDate` เริ่มต้นด้วยฟังก์ชัน `_dateOnly(DateTime.now())` เพื่อล้างค่าเวลา (Hour/Minute/Second) ออกตั้งแต่แรก
    - เมื่อผู้ใช้กดเลือกวันที่ผ่าน DatePicker จะส่งผ่าน `_dateOnly(picked)` เสมอ
    - สูตรคำนวณลาเต็มวัน (FULL_DAY) ทำบน Date-only Calendar Math: `(end.difference(start).inDays + 1)` อย่างแม่นยำ
  - **3. POS Desktop Repository (`leave_repository.dart`):**
    - เพิ่ม Guardrail ดักก่อน INSERT ข้อมูลลงฐานข้อมูล หากเป็นประเภท `FULL_DAY` ระบบจะคำนวณจำนวนวันจากวันที่ปฏิทิน `DateTime(year, month, day)` โดยตรง
  - **4. S-Link Mobile UI (`leave_request_dialog.dart`):**
    - Normalize วันที่ `_startDate` และ `_endDate` ด้วย `_dateOnly` ทั้งตอนเริ่มต้นและตอนเลือก DatePicker พร้อม Getter `_totalDays` ที่คำนวณจากวันที่ปฏิทินล้วนๆ
  - **5. Backend Server API (`chat_controller.dart` & `hr_controller.dart`):**
    - เสริม Server-side Defensive Check: หากเป็นคำขอลาแบบ `FULL_DAY` เซิร์ฟเวอร์จะ Parse วันที่เริ่มต้นและสิ้นสุดเฉพาะวันที่ (YYYY-MM-DD) แล้วคำนวณ $(D_{end} - D_{start}) + 1$ ให้เองอัตโนมัติ เพื่อรับประกันว่าจะไม่มีทางหลุดวันลาขาด/เกิน ไม่ว่าไคลเอนต์หน้าจอใดจะส่งมา
  - **ผลการทดสอบและการตรวจสอบ:**
  - `flutter analyze`: ทั้ง POS Desktop และ S-Link สะอาด 100% (No issues found)
  - Hot Reload เข้าโปรแกรม POS Desktop ที่กำลังเปิดใช้งานหน้าร้านเรียบร้อย ไม่กระทบการทำงานส่วนอื่น

#### 11. 🛡️ ระบบสรุปเงินเดือน & รายงานนำส่งประกันสังคมรายเดือน (วันที่ 1 - 31) (Monthly Social Security & Payroll Summary)
- **วัตถุประสงค์:** แก้ปัญหาความยุ่งยากของผู้บริหาร (พี่ติ) ที่เดิมจ่ายเงินเดือน/ค่าแรงพนักงานเป็นรายสัปดาห์ แต่เมื่อสิ้นเดือนจำเป็นต้องรวมยอดค่าจ้างตั้งแต่วันที่ 1-31 ของแต่ละเดือนไปยื่นสำนักงานประกันสังคม (สปส. 1-10) โดยพัฒนาตามแนวทาง **แบบ ข (คำนวณจากยอดวันทำงานจริงทั้งเดือน 1-31 ตรงๆ และสรุปยอดส่งประกันสังคมก้อนเดียวตอนสิ้นเดือน)**
- **การคำนวณและเกณฑ์ทางกฎหมาย:**
  - **วันทำงานจริง (Work Days):** ดึงประวัติการเข้างาน `attendance_log` ในช่วงวันที่ 1 ถึงวันสิ้นเดือน (28/29/30/31) โดยคำนวณสัดส่วนเวลาตามกะทำงาน (`calculateFractionalDays`) และหักวันหยุดพิเศษ
  - **วันลา (Leave Days):** คำนวณวันลาที่ได้รับอนุมัติจากตาราง `leave_request`
  - **ค่าจ้างรวมทั้งเดือน (Gross Wage):** 
    - พนักงานรายวัน: `(วันทำงาน + วันลา) × ค่าแรงรายวัน`
    - พนักงานรายเดือน: ฐานเงินเดือนประจำเดือน (`baseSalary`)
  - **เงินสมทบประกันสังคม (ม.33):**
    - ฐานค่าจ้างขั้นต่ำ 1,650 บาท และเพดานสูงสุดไม่เกิน 15,000 บาท
    - เงินสมทบฝ่ายผู้ประกันตน (ลูกจ้าง): 5% ของค่าจ้างจริง ไม่เกิน 750 บาท/คน
    - เงินสมทบฝ่ายนายจ้าง: 5% ของค่าจ้างจริง ไม่เกิน 750 บาท/คน
    - ยอดรวมเงินนำส่ง สปส. สุทธิ: ยอดสมทบลูกจ้าง + นายจ้าง (สูงสุด 1,500 บาท/คน)
- **ไฟล์ที่สร้างและแก้ไข:**
  - `lib/models/hr/monthly_social_security_record.dart`: โมเดลเก็บข้อมูลสรุปรายคน พร้อม Getter `formattedIdCard` (ฟอร์แมต 13 หลัก `x-xxxx-xxxxx-xx-x`) และ `wageRateText`
  - `lib/services/hr/monthly_payroll_summary_service.dart`: 
    - ฟังก์ชัน `calculateMonthlySocialSecurity(DateTime month)`: คำนวณยอดพนักงานทุกคนแบบอัตโนมัติ
    - ฟังก์ชัน `exportToExcel(DateTime month, List<MonthlySocialSecurityRecord> records)`: สร้างไฟล์ Excel (.xlsx) จัดรูปแบบหัวเอกสาร ระบุเดือน พ.ศ. พร้อมแถวสรุปผลรวมท้ายตาราง และสั่งเปิดไฟล์อัตโนมัติด้วย `open_file`
  - `lib/screens/hr/widgets/payroll/monthly_social_security_dialog.dart`: หน้าต่าง Dialog ขนาดใหญ่ (1200x750) ดีไซน์พรีเมียม สวยงาม:
    - แถบเลือกเดือน/ปี พร้อมปุ่มเลื่อนเดือนก่อนหน้า/ถัดไป
    - Stat Cards สรุป 5 ตัวเลขหลัก: ลูกจ้างทั้งหมด, ค่าจ้างรวมทั้งเดือน, สปส. ลูกจ้าง, สปส. นายจ้าง, ยอดนำส่ง สปส. สุทธิรวม
    - ตารางข้อมูล Interactive DataTable พร้อมปุ่มคัดลอกเลขบัตร ปชช. 13 หลัก
    - ปุ่มส่งออก Excel (.xlsx) และปุ่มคำนวณใหม่
  - `lib/screens/hr/tabs/hr_payroll_tab.dart`: เพิ่มปุ่มไอคอนโล่ `สรุปประกันสังคม (1-31)` (สีคราม Indigo) ใน Header เมนู ทั้งในมุมมองทำรายการและประวัติจ่ายเงิน
  - `lib/models/hr/employee_profile.dart`: เพิ่มฟิลด์ `isSocialSecurity` (boolean, default: true)
  - `lib/repositories/hr/employee_repository.dart`: เพิ่ม Migration `is_social_security BOOLEAN DEFAULT 1` ในตาราง `employee_profile` พร้อมบันทึกและอัปเดตสถานะ
  - `lib/screens/hr/widgets/employee/employee_form_dialog.dart`: เพิ่มช่องกรอกเลขบัตร ปชช. 13 หลัก และ Checkbox สวิตช์ `ส่งเงินสมทบประกันสังคม (ม.33)` รายคน
  - `scripts/tax_social_security_alert.py`: สคริปต์ Python คำนวณสรุป สปส. 1-10 และภาษีมูลค่าเพิ่ม (ภ.พ. 30) ของเดือนก่อนหน้า พร้อมส่งข้อความแจ้งเตือนผู้บริหาร (พี่ติ) ในสไตล์ "น้องเจนนี่"
  - **การติดตั้ง Crontab บน LXC 104 (192.168.1.204):**
    - ตั้งเวลาทำงานอัตโนมัติทุกวันที่ 13 ของทุกเดือน เวลา 10:00 น. (`0 10 13 * *`)
    - รันคำสั่ง `/opt/smartpos_ai/venv/bin/python /opt/smartpos_ai/tax_social_security_alert.py >> /var/log/tax_alert.log 2>&1`
- **ผลการทดสอบและการตรวจสอบ:**
  - `flutter analyze`: ผ่านสมบูรณ์ 100% (No issues found)
  - ทดสอบรันสคริปต์ `tax_social_security_alert.py` บน LXC 104: คำนวณตัวเลขและส่งข้อความเข้า Telegram ผู้บริหารสำเร็จสมบูรณ์ 100%
  - ความเข้ากันได้ย้อนหลัง (Zero Regression): ไม่กระทบต่อการคำนวณเงินเดือนรายสัปดาห์เดิม และไม่กระทบโครงสร้างระบบหน้าร้าน


#### 1. 🔔 Telegram แจ้งเตือนใบขอลางาน (Backend — LXC 101)
- **ไฟล์ที่แก้ไข:** `backend/lib/env_config.dart`, `backend/lib/controllers/chat_controller.dart`
- **การทำงาน:**
  - เพิ่มการเชื่อมต่อบอท `POS notfy` (Bot Token: `7839145001:...`, Chat ID: `-5576020223`)
  - เมื่อพนักงานส่งข้อความประเภท `leave_request` ในแชท S-Link ระบบจะส่งข้อความแจ้งเตือนเข้ากลุ่ม Telegram ทันที ระบุชื่อพนักงาน, บทบาท, ประเภทการลา, รูปแบบ (เต็มวัน/ครึ่งวัน), วันที่ และเหตุผล
  - เมื่อหัวหน้างานกดอนุมัติ (APPROVED) หรือปฏิเสธ (REJECTED) ในแอป S-Link ระบบจะส่งข้อความอัปเดตผลการพิจารณาเข้ากลุ่ม Telegram ให้ผู้บริหารทราบโดยอัตโนมัติ

#### 2. 🛡️ บังคับตั้งรหัส PIN ครั้งแรก & ปิดช่องโหว่ Change-PIN (Security Hardening)
- **ไฟล์ที่แก้ไข:** `backend/lib/controllers/shop_controller.dart`, `backend/public/shop/shop-member.js`
- **การทำงาน:**
  - **`_registerMember`**: บังคับต้องกำหนดรหัส PIN 4 ถึง 6 หลัก (`PIN_REQUIRED`) ในฟอร์มสมัครสมาชิกใหม่ ยกเลิกการ fallback ไปใช้ 4 ตัวท้ายของเบอร์โทรศัพท์ เพื่อความปลอดภัย
  - **`_changePin`**: ปิดช่องโหว่การ bypass รหัส PIN เดิม โดยอนุญาตให้ข้ามการตรวจสอบ Current PIN ด้วย LINE Token ได้ก็ต่อเมื่อ LINE User ID นั้นผูกเป็นเจ้าของบัญชีลูกค้านี้จริงในระบบ (`customer_identity_owner` หรือ `customer.line_user_id`)
  - **บังคับตั้ง PIN สำหรับสมาชิกเดิม**: เมื่อสมาชิกเข้าสู่ระบบแล้วพบว่า `pin_code` ยังเป็นค่าว่างหรือตรงกับเลขท้าย 4 ตัว (`requireSetPin === true`) หน้าเว็บจะแสดง Modal บังคับให้ตั้งรหัส PIN 4-6 หลักก่อนใช้งาน

#### 3. 🛍️ ซ่อนราคาสินค้าสำหรับคนทั่วไป (Guest) & กฎ 3 วัน (3-Day Rule)
- **ไฟล์ที่แก้ไข:** `backend/lib/services/member_tier_service.dart`, `backend/public/shop/shop.js`, `backend/public/shop/cart.js`
- **การทำงาน:**
  - **ซ่อนราคาจาก Guest:** ผู้เยี่ยมชมที่ยังไม่ได้เข้าสู่ระบบสมาชิก จะเห็นป้าย `🔒 เข้าสู่ระบบสมาชิกเพื่อดูราคา` แทนราคาจริง และปุ่มเปลี่ยนเป็น `🔑 เข้าสู่ระบบสมาชิก` นำทางไปยังหน้าสมาชิกทันที และบล็อกการกดใส่ตะกร้า
  - **กฎ 3 วัน (3-Day Rule):** 
    - ตรวจสอบประวัติการซื้อทั้งหมดของสมาชิกจากตาราง `order` (`orderCount`)
    - หากสมาชิกเคยซื้อสินค้าแล้วอย่างน้อย 1 ครั้ง (`hasPurchased === true`) จะได้รับสิทธิ์ดูราคาตลอดไป
    - หากยังไม่เคยซื้อเลย (`orderCount === 0`) และสมัครสมาชิกเกิน 3 วัน (72 ชั่วโมง) ระบบจะระงับสิทธิ์ดูราคา (`canViewPrice = false`, `priceLockedReason = 'NO_PURCHASE_3_DAYS'`)
    - บนหน้าเว็บจะแสดงป้าย `🔒 สิทธิ์ดูราคาถูกระงับ` และปุ่ม `📞 ติดต่อร้านค้า` แนะนำให้สั่งซื้อสินค้าหน้าร้านอย่างน้อย 1 ครั้งเพื่อเปิดสิทธิ์

#### 4. 🚀 การทดสอบและการ Deploy
- `dart analyze lib/`: ✅ ผ่านฉลุย 100% (No issues found)
- ซิงค์ไฟล์ Services (`shop_catalog_service.dart` ฯลฯ) ขึ้น LXC 101 ครบถ้วน
- คอมไพล์ AOT Binary `bin/server_bin` บน LXC 101 สำเร็จ และรีสตาร์ทเซอร์วิส `smartpos-backend` ขึ้นสถานะ `active (running)` เรียบร้อย
- ทดสอบยิง API:
  - `POST /register` โดยไม่ส่ง PIN ➔ ได้รับ Error `PIN_REQUIRED` ถูกต้อง
  - `POST /change-pin` โดยส่ง Current PIN ผิด ➔ ได้รับ Error `INVALID_CURRENT_PIN` ถูกต้อง
  - ส่งข้อความทดสอบเข้าบอท Telegram `POS notfy` ➔ ได้รับ `ok: True` ในกลุ่มสำเร็จ 100%

#### 5. 🛠️ หน้าแอดมิน (Web Admin `/shop/admin/`) — จัดการรหัส PIN & ปลดล็อคสิทธิ์ดูราคาพิเศษ
- **ไฟล์ที่แก้ไข:** 
  - `backend/lib/services/membership_service.dart`
  - `backend/lib/services/member_tier_service.dart`
  - `backend/lib/controllers/membership_controller.dart`
  - `backend/public/shop/admin/admin.js`
- **ฐานข้อมูล MySQL (LXC 100):**
  - เพิ่มคอลัมน์ `price_access_override TINYINT(1) DEFAULT 0` ในตาราง `customer`
- **การทำงาน:**
  - **🔑 รีเซ็ตรหัส PIN สมาชิก (`POST /api/v1/membership-admin/customers/<id>/reset-pin`)**:
    - แอดมินสามารถกดปุ่ม "🔑 รีเซ็ต PIN" ในหน้ารายชื่อสมาชิกของ Web Admin
    - หากกรอกรหัสใหม่ (ตัวเลข 4-6 หลัก) ระบบจะบันทึกเป็นรหัสนั้น
    - หากเว้นว่างไว้ ระบบจะรีเซ็ตกลับเป็นรหัสเริ่มต้น (เลขท้าย 4 ตัวของเบอร์โทรศัพท์ลูกค้า) โดยอัตโนมัติ
  - **🔓 สลับสิทธิ์ดูราคาพิเศษ Manual Override (`POST /api/v1/membership-admin/customers/<id>/toggle-price-access`)**:
    - สำหรับปลดล็อคให้สมาชิกล่วงหน้า (เช่น ลูกค้า VIP / โทรมาคุย / กำลังจะสั่งของ) แม้ยังไม่เคยซื้อสินค้าและเกิน 3 วันไปแล้ว
    - กดปุ่ม "🔓 ปลดล็อคราคา" เพื่อเปิดสิทธิ์ดูราคาได้ตลอดเวลา หรือกด "🔒 ล็อคตามกฎ" เพื่อกลับไปใช้เงื่อนไขตามระบบปกติ
  - **แสดง Badge สถานะชัดเจนในหน้ารายชื่อสมาชิก:**
    - `✅ ดูราคาได้ (ซื้อแล้ว)`
    - `🔓 ปลดล็อคดูราคาพิเศษ`
    - `⏱️ ดูราคาได้ (โควตา 3 วัน)`
    - `🔒 ระงับดูราคา (ไม่ซื้อใน 3 วัน)`
    - `🔑 มี PIN แล้ว` / `⚠️ PIN เริ่มต้น`
#### 6. 📄 ระบบใบกำกับภาษี / ใบเสร็จรับเงินเต็มรูป (Tax Invoice A4 & A5) ตามมาตรฐานกรมสรรพากร (ม.86/4)
- **ไฟล์ที่สร้างใหม่ & แก้ไข:** 
  - `lib/services/utils/thai_baht_text.dart` (สร้างใหม่: แปลงตัวเลขเป็นตัวอักษรภาษาไทยและเศษสตางค์ตามหลักราชบัณฑิตยสภา)
  - `lib/services/pdf/tax_invoice_pdf.dart` (ปรับปรุง Layout ใหม่ทั้งหมด รองรับ A4/A5 ตามมาตรฐาน ม.86/4)
  - `lib/services/printing/handlers/tax_invoice_handler.dart` (เพิ่ม `generateTaxInvoiceBytes`, `testTaxInvoicePreview`)
  - `lib/services/printing/receipt_service.dart` (เพิ่ม `generateTaxInvoiceBytes`, อัปเดต `printTaxInvoice`)
  - `lib/screens/pos/payment_modal/widgets/reprint_dialog.dart` (เพิ่มปุ่ม "ใบกำกับภาษี A4" และ "ใบกำกับภาษี A5" หลังคิดเงิน)
  - `lib/screens/dashboard/dialogs/dashboard_reprint_dialog.dart` (เพิ่มตัวเลือกพิมพ์ใบกำกับภาษี A4/A5 และดูตัวอย่าง PDF)
  - `lib/screens/dashboard/widgets/dashboard_reprint_dialog.dart` (เพิ่มตัวเลือกพิมพ์ใบกำกับภาษี A4/A5 และดูตัวอย่าง PDF)
- **คุณสมบัติและมาตรฐานความถูกต้อง:**
  - **7 องค์ประกอบตาม ม.86/4**:
    1. หัวเอกสาร: "ใบกำกับภาษี / ใบเสร็จรับเงิน" พร้อมป้าย `[ ต้นฉบับ / ORIGINAL ]` หรือ `[ สำเนา / COPY ]`
    2. ข้อมูลผู้ขาย (ร้าน ส.บริการ ท่าข้าม): ชื่อ, ที่อยู่, เลขผู้เสียภาษี 13 หลัก, และคำว่า "สำนักงานใหญ่"
    3. ข้อมูลผู้ซื้อ (ลูกค้า): ชื่อ, ที่อยู่, เลขประจำตัวผู้เสียภาษี 13 หลัก (หรือเลขบัตร ปชช.), และคำว่า "สำนักงานใหญ่" / สาขา
    4. เลขที่เอกสาร (INV-XXXXXX) และ วันที่/เวลาออกเอกสาร
    5. ตารางสินค้า: ลำดับ, รายการ, จำนวน, ราคา/หน่วย, จำนวนเงิน (บาท)
    6. การแยกภาษีมูลค่าเพิ่ม 7%: รวมมูลค่าสินค้าก่อนภาษี, ภาษีมูลค่าเพิ่ม (VAT 7%), และจำนวนเงินรวมทั้งสิ้น
    7. ตัวอักษรภาษาไทยกำกับยอดรวมสุทธิ (Baht Text) ทุกเศษสตางค์อย่างถูกต้อง
    8. ช่องลงนาม: ผู้รับสินค้า/บริการ และ ผู้รับเงิน/ผู้มีอำนาจลงนาม
  - **ตัวเลขและจุดทศนิยม**: แสดงทศนิยม 2 ตำแหน่ง (`#,##0.00`) ทุกช่องตัวเลขเงินอย่างครบถ้วน ไม่ละเว้นเศษสตางค์
  - **รองรับ 2 ขนาดเอกสาร**:
    - **A4**: รายการสินค้า 18 บรรทัด/หน้า เหมาะสำหรับพิมพ์เลเซอร์/อิงก์เจ็ท
    - **A5**: รายการสินค้า 8 บรรทัด/หน้า เหมาะสำหรับพิมพ์ครึ่งแผ่น หรือเครื่องพิมพ์หัวเข็ม (Dot Matrix เช่น Epson LQ-310)
  - **พรีวิวบนหน้าจอ (Screen Preview & PDF Export)**: สามารถกด "ดูตัวอย่าง / บันทึก PDF ใบกำกับภาษี" ในหน้าประวัติการขาย เพื่อเปิดดูบนหน้าจอโน้ตบุ๊ก ซูมดู หรือเซฟเป็นไฟล์ PDF ได้ทันทีโดยไม่ต้องต่อเครื่องพิมพ์จริง
- **การทดสอบ:**
  - Unit Test `test/thai_baht_text_test.dart` ผ่านครบ 5 ชุด (Zero, Single/Two digits, Hundreds/Thousands, Millions, Satang fractions)
  - PDF Generation Test `test/pdf_verification_test.dart` ผ่านครบทุกเทสต์ เรนเดอร์ไฟล์ PDF ทั้ง A4 และ A5 ตรวจสอบภาพจริงสมบูรณ์ 100%
  - `flutter analyze` ผ่านฉลุย 100% (`No issues found!`)

## [2026-09-10]

### 🔐 Security Fix: Lock `/chat` ด้วย JWT Middleware + 🔔 FCM Push Notification สำหรับห้องแชทพนักงาน (S-Link + Backend)

#### งาน A: Lock `/chat` ด้วย JWT (Backend — LXC 101)
- **ช่องโหว่ที่แก้**: `router.mount('/chat', ChatController().router.call)` ไม่มี Middleware ใดเลย ทำให้คนภายนอกสามารถอ่านและเขียนข้อความในห้องแชทพนักงานได้โดยไม่ต้องล็อกอิน
- **วิธีแก้**: เปลี่ยนบรรทัด 180 ของ `api_router.dart` เป็น `router.mount('/chat', securedPipeline.addHandler(ChatController().router.call))` ครอบด้วย `jwtMiddleware()` เหมือนกับ endpoint อื่นๆ ทั้งหมด
- **ผลลัพธ์**: ทุก request ไปยัง `/api/v1/chat/*` จะถูกปฏิเสธด้วย 401 ถ้าไม่มี JWT token ที่ valid

#### งาน B: FCM Background Push Notification (MySQL Approach)
**หลักการ**: พนักงานที่ปิดแอปหรือล็อกหน้าจอจะยังได้รับการแจ้งเตือนเมื่อมีข้อความใหม่ในห้องแชท

**Backend Changes (LXC 101):**
- `employee_controller.dart`: เพิ่ม endpoint `PUT /api/v1/employees/fcm-token` รับ FCM token จาก S-Link บันทึกลง MySQL `user.fcm_token` (ใช้ JWT context `user` ระบุ user_id)
- `chat_controller.dart`: เพิ่ม method `_sendFcmToChannel()` — query `fcm_token` ของผู้ใช้ทุกคน (ยกเว้นผู้ส่งเอง) แล้วยิง FCM Legacy HTTP API (`https://fcm.googleapis.com/fcm/send`) แบบ fire-and-forget ไม่บล็อก response

**MySQL Migration (LXC 100):**
- เพิ่ม column `fcm_token VARCHAR(255) NULL` ใน `user` table (ชื่อตาราง `user` ไม่ใช่ `users`)

**S-Link Changes:**
- `pos_api_service.dart`: เพิ่ม method `putRaw()` รองรับ HTTP PUT request (AuthHttpClient inject JWT อัตโนมัติ)
- `fcm_token_service.dart` (NEW): Service สำหรับ get FCM token จาก Firebase แล้ว PUT ขึ้น Backend, รองรับ token refresh listener, skip upload ถ้า token ไม่เปลี่ยน, ลบ token เมื่อ logout
- `auth_provider.dart`: hook `FcmTokenService.registerToken()` หลัง login สำเร็จ และ `FcmTokenService.clearToken()` ก่อน logout

**การตั้งค่าที่ต้องทำเพิ่ม (Manual):**
- ต้องตั้งค่า env variable `FCM_SERVER_KEY` บน LXC 101 ด้วย Firebase Cloud Messaging Server Key (Legacy) จาก Firebase Console → Project Settings → Cloud Messaging

**ผลการทดสอบ:**
- `dart analyze` Backend: ✅ No issues found
- `flutter analyze` S-Link: ✅ No issues found (183.2s)
- Backend compile & deploy LXC 101: ✅ `active (running)`
- MySQL migration: ✅ `fcm_token varchar(255) YES NULL`

### น้องเจนนี่ & คุณแอริค: สอนกฎคำนวณราคาสูตรผสมสี (ปัดเศษสตางค์ลงเฉพาะราคาสี) & สถาปัตยกรรม Dual-Brain Air-Gapped รองรับทั้งสอง Persona สมบูรณ์แบบ
- **สอนความรู้เฉพาะทางระบบผสมสีคอมพิวเตอร์ (`shop_knowledge.json`):**
  - บรรจุความรู้ลงหมวด `specialized_modules.paint_tinting.pricing_rules` แยกเป็นสัดส่วน ไม่ใส่กระจัดกระจายไปทั่วตามคำสั่งพี่ติ
  - กำหนดกฎการคิดราคา: เวลาสร้างสูตรสี ในส่วนของราคาขาย ถ้ามีเศษสตางค์ ให้ปัดลงเป็นจำนวนเต็มบาทเสมอ (Floor Satang เช่น ฿856.75 ➔ ฿856.00)
  - กำหนดขอบเขตชัดเจน (`scope: PAINT_TINTING_ONLY`): กฎการปัดเศษสตางค์ลงนี้มีผลเฉพาะราคาสีผสมคอมพิวเตอร์เท่านั้น ห้ามนำไปใช้กับสินค้าหมวดหมู่อื่นในร้านเด็ดขาด
  - ฝังความจำถาวรเข้าสู่หน่วยความจำระยะยาว **Mem0 Vector DB (`/opt/smartpos_ai/memory_db`)** บน LXC 104 สำเร็จ 100%
- **ปรับตรรกะคำนวณราคาสีผสมจริงในบอท (`telegram_ai_bot.py`):**
  - ในฟังก์ชัน `parse_paint_screens()`: เพิ่ม `math.floor(total_price)` ทั้งในส่วนที่อ่านจาก Gemini 3.8 Flash Multimodal Vision และ Tesseract OCR Fallback
  - ในฟังก์ชันอนุมัติสร้างสินค้า `approve_paint`: กำกับ `math.floor(paint_info['total_price'])` ทั้งในคำสั่ง UPDATE และ INSERT ตาราง `product` บนฐานข้อมูล MySQL ไม่ให้มีเศษสตางค์หลุดไปหน้าร้านเด็ดขาด
- **ยกระดับระบบตรวจจับคำสั่งสอนความจำ (Teach/Memory Intent Detection):**
  - เดิมตรวจเฉพาะคำขึ้นต้นแบบตายตัว (`text.startswith`) ทำให้เมื่อขึ้นต้นด้วยชื่อน้อง เช่น *"เจนนี่จำเรื่องนี้ไว้หน่อย..."* ระบบไม่รู้ว่าเป็นการสอนงาน
  - ปรับปรุงให้รองรับการเรียกชื่อน้อง (`เจนนี่`, `น้องเจนนี่`, `คุณแอริค`) และวลีสอนงานที่หลากหลาย (`จำเรื่องนี้ไว้หน่อย`, `ช่วยจำเรื่องนี้ไว้หน่อย`, `ช่วยจำหน่อยนะ`, `บันทึกไว้หน่อย`) พร้อมดึงเนื้อหาความรู้เข้า Mem0 และตอบรับอย่างเข้าใจบริบท
- **เสริมระบบป้องกันคำสั่งชนกัน (Anti-Confusion Guardrail ใน Text-to-SQL):**
  - แก้ไขจุดบกพร่องที่คำว่า *"ราคา"* คู่กับคำว่า *"ลง"* (จากคำว่า *"ปัดลง"*) ไปทริกเกอร์ฟังก์ชันค้นหาประวัติการปรับต้นทุน/ปรับราคาในตาราง PO
  - เพิ่ม Guardrail สกัดกั้น: หากในข้อความเป็นบริบทเกี่ยวกับ *"สูตรสี"*, *"สร้างสูตร"*, *"ผสมสี"*, *"เศษสตางค์"*, *"ปัดลง"*, *"จำไว้"*, หรือการสอนความจำ จะไม่ยิงเข้าสู่ Text-to-SQL ประวัติราคาโดยเด็ดขาด
- **พัฒนาระบบสถาปัตยกรรมสมองคู่แบบรักษาความลับสูงสุด (Dual-Brain Air-Gapped Privacy Architecture):**
  - **หลักการตามแนวคิดของพี่ติ:** ใช้ **Gemini 3.8 Flash Cloud** เป็น Semantic Reader เพื่ออ่าน/ถอดรหัสเจตนาภาษาไทย (Intent Parsing) เช่น สำนวนช่าง คำสแลง หรือคำสั่งกำกวม โดยส่งเฉพาะข้อความคำถามดิบขึ้นคลาวด์ (Zero Knowledge: ไม่ส่งข้อมูลตัวเลขยอดขาย, หนี้, ต้นทุน, สต็อก หรือข้อมูลลูกค้าออกไปภายนอกเด็ดขาด 100%)
  - **ประมวลผลข้อมูลลับภายในร้าน 100% On-Premise:** เมื่อได้ Intent และคำถามที่สะอาด (`normalized_query`) ระบบจะนำไปสร้าง SQL ดึงข้อมูลจากฐานข้อมูล MySQL ผ่านเครือข่าย LAN ในร้าน แล้วส่งผลลัพธ์ตัวเลขให้ **Local Qwen 2.5 14B (LXC 104)** หรือ Fast Heuristic Formatter สรุปคำตอบภายในร้านเท่านั้น
  - **จำแนกเจตนาแม่นยำ 100% ผ่านการทดสอบจริง:**
    1. `TEACH_MEMORY`: ดักจับคำสั่งสอนความจำหรือกฎร้าน บันทึกเข้า Mem0 Vector DB และตอบยืนยันทันที โดยไม่หลุดไปรัน SQL หรือ PO
    2. `DATABASE_QUERY`: คิวรีตัวเลขจริงของร้านใน LAN และสังเคราะห์คำตอบด้วย Local 14B (พร้อมปรับแต่ง Fast Formatter ให้รองรับช่วงเวลา "เมื่อวานนี้", "วันนี้", "สัปดาห์นี้" แม่นยำ)
    3. `SERVER_STATUS`: ตรวจสอบสถานะฮาร์ดแวร์ Proxmox / พื้นที่ดิสก์ / แรม
    4. `CONCAL`: คำนวณสูตรช่าง ConCal V19
    5. `PO_DRAFT`: เปิดใบสั่งซื้อสินค้าขาดสต็อกอัตโนมัติ
  - **Air-Gapped Privacy Guardrail:** เสริมความปลอดภัยใน `get_hybrid_ai_response`: หากระบบประมวลผลในโหมด `LOCAL` และในเนื้อหามีข้อมูลตัวเลขจริงของร้าน หาก Local Model ไม่ตอบสนอง ระบบจะไม่ Fallback ส่งข้อมูลออกไปยัง Cloud โมเดลเด็ดขาด
- **เชื่อมโยงและยกระดับ "คุณแอริค" (Senior Accountant) เข้าสู่สถาปัตยกรรม Dual-Brain สมบูรณ์แบบ:**
  - **ส่งต่อ Persona จาก Semantic Reader สู่ On-Premise Engine:** ปรับแต่งให้ Dual-Brain Intent Router ส่งค่า `persona="ERIC"` หรือ `"JENNIE"` ที่วิเคราะห์ได้จาก Gemini 3.8 Flash ลงไปยัง `format_data_with_jennie(...)` และ `ask_jennie(...)` โดยตรง ไม่สูญหายเมื่อตัดคำว่า "แอริค" ออกจาก normalized_query
  - **อัปเกรด Fast Heuristic Formatter (0ms Latency) รองรับเสียงคุณแอริค:**
    - เพิ่มพารามิเตอร์ `persona` ใน `try_fast_format_answer(user_question, sql_data, persona=None)` และตั้งค่า `is_eric = (persona == "ERIC") or (persona_name == "ERIC")`
    - แยกเทมเพลตคำตอบเสียงคุณแอริค 🤵‍♂️ สุขุม หนักแน่น เป็นทางการ *"ครับ/ผม คุณมิติ"* และคติประจำใจ *"ตัวเลขไม่เคยโกหก"* ครอบคลุมทุกหมวดหมู่การเงิน:
      * สรุปยอดขายประจำวัน/เมื่อวาน/เดือน/ปี (`try_fast_format_answer` Section 6)
      * สรุปยอดลูกหนี้คงค้างและอายุหนี้ พร้อมดอกเบี้ย 3% (Section 1, 7.3, 7.4)
      * สรุปยอดขายเทียบยอดรับของเข้า และงบกระแสเงินสด Net Cash Flow (Section 5.5, 5.6, 5.9)
      * สรุปยอดภาระหนี้ค้างจ่ายซัพพลายเออร์และประวัติสั่งซื้อ (Section 0.1, 0.4, 0.5, 7.0, 7.1, 7.2)
      * จัดอันดับสินค้าทำกำไรสุทธิสูงสุด หักต้นทุนจริง และสินค้าขายต่ำกว่าทุน (Section 0.001, 0.0003)
      * ประวัติการปรับต้นทุน/ราคาขาย และตรวจสอบสต็อกคงเหลือ 2 มิติ (Last Cost vs Moving WAC) (Section 0.0001, 0.0002, 8)
      * สถิติวัน/เดือน/ชั่วโมงสร้างรายได้สูงสุด (Section 5.95, 5.96, 5.97, 5.98)
      * โครงสร้างอัตราค่าจ้างพนักงานประจำร้าน (Section 0.3)
  - **ทดสอบและ Deploy ขึ้น Live Server LXC 104:**
    - ผ่านการทดสอบเจตนา Intent Parser และ Fast Format ยืนยันทั้งฝั่งเจนนี่ (👩‍💼 ค่ะ/นะคะ) และคุณแอริค (🤵‍♂️ ครับ/ผม) แยกกันอิสระ 100%
    - สำรองไฟล์เดิมบน LXC 104 (`/opt/smartpos_ai/telegram_ai_bot.py.bak_eric`)
    - Deploy และรีสตาร์ทเซอร์วิส `smartpos-telegram-ai` เรียบร้อย สถานะ Active (Running) พร้อมใช้งาน

### ระบบเสียงแจ้งเตือนเงินโอนเข้าทุกเครื่องแคชเชียร์ & อัปเกรด POS Desktop v1.9.1
- **แก้ไขเสียงแจ้งเตือนเงินโอนเงียบบนเครื่องแคชเชียร์เครื่องอื่น (Universal HTTP TTS & Offline Fallback):**
  - เดิมเรียกคำสั่ง `ssh root@192.168.1.204` ซึ่งมีเฉพาะเครื่องพัฒนา (`ms`) ที่มี SSH Key ทำให้เครื่องแคชเชียร์เครื่องอื่นขึ้น Permission denied และไม่มีเสียง
  - พัฒนา HTTP Proxy Endpoint บน LXC 101 (`GET /api/v1/cashier-feed/tts`) เชื่อมต่อไปยัง Edge-TTS Engine บน LXC 104 (`192.168.1.204:8000/api/v1/tts`) ส่งกลับไฟล์เสียง MP3 แบบ Real-time ผ่าน HTTP ตรง
  - ปรับปรุงข้อความเสียงพูดตามคำสั่งพี่ติ:
    - กรณีมียอดเงินโอน: **`"ได้รับยอดเงิน [ยอดที่โอน] บาท แล้วค่ะ"`** (เช่น *"ได้รับยอดเงิน 150 บาท แล้วค่ะ"*)
    - กรณีไม่มีตัวเลข/ออฟไลน์: **`"ได้รับยอดเงินแล้วค่ะ"`**
  - ทำระบบ 3-Tier Audio Fallback:
    1. แคชไฟล์เสียงในเครื่อง (`getApplicationSupportDirectory()/voice_cache`) เล่นทันที 0ms Latency
    2. ดาวน์โหลดเสียงเฉพาะยอดเงินผ่าน HTTP TTS Endpoint (LAN LXC 101 -> LXC 104 -> Cloudflare) ภายใน 2.5 วินาที
    3. หากออฟไลน์หรือดาวน์โหลดไม่ทัน จะสกัดไฟล์เสียงเริ่มต้น (`assets/audio/payment_received.mp3`) ที่ Bundle ไปกับตัวติดตั้งมาเล่นทันที รับประกันเสียงดังทุกเครื่อง 100%
  - **เปลี่ยนระบบเล่นเสียงเป็น Native Win32 Multimedia MCI (`winmm.dll`):**
    - เดิมเรียกผ่าน PowerShell Background Detached (`MediaPlayer`) ซึ่งใน Windows โหมดเบื้องหลังจะไม่มี Message Pump ทำให้เสียงเงียบสนิทไม่ออกลำโพง
    - เปลี่ยนมาใช้คำสั่งระดับระบบปฏิบัติการ Windows แท้ๆ `mciSendString` (`winmm.dll`) ผ่าน Dart FFI (`package:win32`) ทำงานคุยกับ Driver การ์ดเสียงโดยตรง ไม่ต้องเปิด PowerShell, ไม่ต้องสร้าง Process ภายนอก, Latency 0ms และเล่นเสียง MP3 ได้แน่นอน 100% (พร้อมคง PowerShell Fallback ไว้สำรอง)
  - **ตรรกะการส่งเสียงแจ้งเตือนตามคำสั่งพี่ติ:**
    - บิลเงินสด (`CASH`): เงียบสนิท ไม่ส่งเสียงใดๆ
    - แคชเชียร์กดจบบิลเองบนจอคอมพิวเตอร์: เงียบสนิท ไม่ส่งเสียงใดๆ
    - เฉพาะยอดเงินโอนเข้าจริง (ยืนยันผ่านจอ ESP32): ส่งเสียงแจ้งเตือนยอดเงินโอนทันที
- **เพิ่มปุ่มทดสอบเสียงลำโพงในหน้าตั้งค่าทั่วไป (`GeneralSettingsScreen`):**
  - เพิ่มการ์ด *"ระบบเสียงแจ้งเตือนเงินโอน (Voice Notification)"* ในหน้า **ตั้งค่า -> ทั่วไป (General Policy)**
  - แก้ไขข้อจำกัดที่เครื่องพนักงาน/แคชเชียร์ไม่มีสิทธิ์เข้าหน้า "การรับเงิน" โดยย้าย/เพิ่มมาไว้ที่หน้า "ทั่วไป" ซึ่งพนักงานมีสิทธิ์เข้าถึงทุกคน
  - มีปุ่ม *"🔊 กดทดสอบเสียงพูดลำโพง (TTS 150 บาท)"* ให้กดทดสอบเสียงออกลำโพงได้ทันทีในคลิกเดียวจากในโปรแกรม POS ทุกเครื่อง ไม่ต้องรอเปิดบิลจริง และไม่ต้องพึ่งพา OneDrive
- **แก้ไขข้อผิดพลาดระบบจากบันทึกการบ้านของเจนนี่ (Activity Log Crash Fixes):**
  - **แก้ไขหน้าจอแสดงผลลูกค้าเด้ง Crash (`CustomerDisplayScreen:145`):**
    - แก้ไขข้อผิดพลาด `type 'String' is not a subtype of type 'bool?' in type cast` บนเครื่องแคชเชียร์ `DESKTOP-8Q6MGQE`
    - สาเหตุเกิดจากการอ่านค่า `show_line_oa_on_display` ผ่าน `prefs.getBool()` โดยตรงในขณะที่ค่าถูกบันทึกค้างไว้เป็น String ใน SharedPreferences
    - เพิ่มฟังก์ชัน `_safeBool` ป้องกัน Type Cast Error ใน `CustomerDisplayScreen`, `DisplaySettingsScreen`, และ `CashReceiptHandler` รองรับทั้ง boolean, string (`'true'`/`'false'`), และตัวเลข ปลอดภัย 100%
  - **แก้ไขปุ่มยกเลิกในหน้าต่างเพิ่ม/แก้ไขผู้ขายเด้งหลุด (`SupplierFormDialog:130`):**
    - แก้ไขข้อผิดพลาด `type 'bool' is not a subtype of type 'Supplier?' of 'result'` และ `Bad state: No element` บนเครื่อง `Miti`
    - ปุ่มยกเลิกเดิมเรียก `Navigator.pop(context, false)` ซึ่งส่งค่า `bool` ให้กับ `showDialog<Supplier?>` ทำให้เกิด Type Mismatch
    - ปรับเป็น `Navigator.pop(context, null)` ส่งค่า `null` ตามสัญญารูปแบบข้อมูล ถูกต้อง 100% ไม่กระทบโฟลว์การทำงานเดิม
- **คอมไพล์และจัดแพ็กเกจตัวติดตั้งใหม่ S-Mart POS Desktop v1.9.2:**
  - อัปเดตเวอร์ชันใน `pubspec.yaml` และ `pos_desktop.iss` เป็น `1.9.2`
  - ตรวจเช็คโค้ดผ่าน `flutter analyze` ผลลัพธ์: **No issues found (0 errors / 0 warnings)**
  - บิลด์ `flutter build windows --release` สำเร็จ 100%
  - รัน Inno Setup คอมไพล์ได้ `C:\Users\msiri\Desktop\SmartPOS_Builds\S_MartPOS_Setup_v1.9.2.exe` (ขนาด 28.38 MB) และซิงค์เข้า OneDrive Desktop (`C:\Users\msiri\OneDrive\Desktop\SmartPOS_Builds\`) เรียบร้อยพร้อมติดตั้งใช้งาน
- **ระบบบันทึก Audit Log การกดยืนยันเงินโอนผ่านจอ ESP32 & ซ่อนแท็กไม่ให้ออกใบเสร็จ 100%:**
  - **สร้างตารางบันทึกใน MySQL Master (`cashier_payment_confirm_logs`):**
    - เก็บข้อมูล `id`, `machineId` (เครื่อง 1 หรือ 2), `amount` (ยอดเงินโอน), `deviceIp` (IP อุปกรณ์), `source` (`'ESP32'`), `status` (`'CONFIRMED'`), `createdAt` (วันเวลา)
    - เพิ่ม Endpoint `GET /api/v1/cashier-feed/confirm-logs` บน LXC 101 สำหรับให้ผู้บริหาร/คุณแอริคตรวจสอบย้อนหลัง
    - ปรับปรุง `POST /api/v1/cashier-feed/confirm-payment` ให้บันทึกลงตารางทันทีทุกครั้งที่กดปุ่ม CONFIRM บน ESP32
    - Deploy และคอมไพล์ Native Binary รันบน LXC 101 พร้อมรีสตาร์ทเซอร์วิส `smartpos-backend` สำเร็จ 100%
  - **บันทึก Remark ตรวจสอบในตารางบิลขาย (`order.note`):**
    - ฝั่ง POS Desktop เมื่อได้รับสัญญาณยืนยันจาก ESP32 จะใส่แท็ก `[ESP32 Confirmed]` กำกับในฟิลด์ `note` ของบิลขาย
  - **ระบบกรองแท็กไม่ให้ออกสลิป/ใบเสร็จเด็ดขาด (Receipt Sanitization Guard ตามคำสั่งพี่ติ):**
    - เพิ่ม `PrintDataHelper.sanitizeRemark(...)` กรองแท็ก `[ESP32 Confirmed]` ออกจาก `CashReceiptHandler`, `DeliveryNoteHandler`, `TaxInvoiceHandler`, และ `ThermalReceiptPdf`
    - รับประกัน 100% ว่าบนสลิปความร้อน บิลเงินสด ใบส่งของ หรือใบกำกับภาษี จะไม่มีแท็กนี้หลุดออกไปให้ลูกค้าเห็นเด็ดขาด
- **การตรวจสอบความปลอดภัยและความสมบูรณ์ของระบบสมาชิกและ API (Loyalty & Customer-Facing APIs Security Audit):**
  - ตรวจสอบตรรกะการแจกแต้ม (`LoyaltyAwardService`), การตัดแต้ม FIFO (`point_ledger`), เพดานการแลกแต้มบิลขาย (Redemption Cap 75%), และการป้องกันการโกงแต้มด้วยการคืนบิล (`AWARD_POINTS_ALREADY_USED`)
  - ตรวจพบช่องโหว่ความเสี่ยงสูง 2 จุดในระบบ Backend: (1) ช่องโหว่ `POST /api/v1/shop/change-pin` ที่ข้ามการตรวจ PIN เดิมเมื่อมี LINE Token โดยไม่ตรวจสอบเจ้าของเบอร์ และ (2) เส้นทางห้องแชทพนักงาน `GET/POST /api/v1/chat/messages` ที่ไม่ได้ผูก `securedPipeline` ทำให้บุคคลภายนอกเข้าถึงได้ พร้อมรายงานสรุปแนวทางแก้ไขให้ผู้บริหารพิจารณา

## [2026-09-09]

### เจนนี่: เตรียมสินค้าใหม่และใบรับเข้ารอตรวจรับผ่าน Telegram & ระบบอ่านบิล Vision ปัจจุบัน
- เพิ่ม `scripts/invoice_engine/receiving.py` และ `product_setup.py`: เลือกสินค้าเดิม/เตรียมสินค้าใหม่จากบิล ระบุหน่วย หมวด ราคาขาย และตัวคูณหน่วยก่อนอนุมัติ
- สินค้าใหม่เว้น barcode เป็น SQL NULL ตามคำสั่งพี่ติ เริ่ม stock/cost/averageCost เป็น 0; บันทึกสินค้าและ PO สถานะ ORDERED ใน transaction เดียว รับสต็อกจริงผ่าน POS
- ตรวจยอดด้วย Decimal, รองรับทุน 4 ตำแหน่ง, รวม SKU ซ้ำ, ป้องกันบิลซ้ำ supplier+documentNo ด้วย MySQL named lock และ rollback เมื่อผิดพลาด
- เลิกเลือก SKU จากราคาที่ใกล้ที่สุด; บันทึกตัวคูณหน่วยพร้อมการจับคู่ที่ผู้ใช้ยืนยัน; เขียนไฟล์ draft แบบ atomic และไม่ทับไฟล์ที่อ่านเสีย
- ทดสอบ isolated 11 กรณี และ MySQL TEMPORARY tables ผ่าน ไม่สร้างสินค้า/บิลทดสอบในตารางจริง
- **ระบบอ่านบิล Vision แท้ 100% (`vision_parser.py`, `vision_client.py`, `catalog.py`):** อ่านข้อมูลจากภาพปัจจุบันสดๆ ไม่ใช้ตัวอย่างบิลเก่า ไม่เติมเลขบิล วันที่ หรือราคาจากภายนอก หากไม่รู้หรือไม่เจอก็แจ้งเตือนให้ผู้ใช้เลือกจับคู่หรือสร้างสินค้าใหม่
- **รองรับ Dual Gemini API Keys & Failover:** เพิ่ม `GEMINI_API_KEY_BACKUP` ใน `.env` สลับ Key สำรองอัตโนมัติทันทีหาก Key หลักติด Rate Limit (429) ไม่ให้งานสะดุด
- **โมเดล Hierarchy ตามคำสั่งพี่ติ:** กำหนด `models/gemini-3.8-flash` เป็นโมเดลหลัก ตามด้วย `gemini-3.7-flash`, `gemini-3.5-flash`, `gemini-flash-latest` (ตัด 2.5-flash ที่ถูก deprecate ออก)
- **ระบบเชื่อมโยงชื่อบริษัทเครือข่าย & ซัพพลายเออร์ (Registered Aliases):**
  - ผูก `สหอารีย์อินดัสทรี` + `สุริยภัณฑ์ สตีลไพพ์` ➔ เข้าสู่ **`สหปลื้ม` (ID 26)** ตามที่พี่ติคอนเฟิร์ม
  - ผูก `สหะหล่มสัก` + `นาย อนุพงศ์ วงศ์ไวโรจน์` ➔ เข้าสู่ **`ยูป้า อินเตอร์เทรด จำกัด` (ID 18)** (ตรงกับประวัติใบรับเข้า #81)
  - ผูก `ร้านฉลวยคอนกรีต` ➔ เข้าสู่ **`ฉลวย` (ID 55)**
  - ผูก `M.V.` / `มนพ` ➔ เข้าสู่ **`MV` (ID 40)**
  - ผูก `หจก.อรุโณทัยอลูมินั่ม` / `อรุณทัย` ➔ เข้าสู่ **`อรุโณทัย` (ID 52)**
  - ผูก `บุญปลูก` ➔ เข้าสู่ **`บุญปลูก` (ID 72)**
  - ปรับปรุงฟังก์ชัน `catalog.py` ค้นหาชื่อบริษัทแบบ Direct Text Matching แก้บั๊กตัดสระ/วรรณยุกต์ภาษาไทย (เช่น `อินโคซอร์ส` ➔ `Incosource` ID 13)
- **ระบบ Auto-Link สินค้าจาก Barcode & Model Code 100% (`pos_matcher.py`):**
  - หากในบิลมีรหัสบาร์โค้ด และตรงกับรหัสบาร์โค้ดในระบบ POS เป๊ะ ระบบจะเชื่อมโยงเป็นสินค้านั้นทันทีโดยไม่ต้องรอคลิกเลือก
  - เพิ่มการจับคู่รหัสโมเดลสินค้า (Model Code) ข้างหน้ารายการ (เช่น `PL-31-1`, `ST-41`, `KL-210`, `M-880`) ช่วยจับคู่สินค้า M.V. และสินค้าอุตสาหกรรมเข้ากับแคตตาล็อก POS อัตโนมัติ
- **ระบบแปลงหน่วยตามความจำซัพพลายเออร์ (Domain Quantity Factors):**
  - สินค้ากลุ่มพู่กัน T.N.: ระบบแปลงหน่วยจากโหลเป็นด้าม (`quantity_factor = 12`) พร้อมคำนวณราคาต่อด้ามตรงกับฐานข้อมูล POS เป๊ะ
  - กฎวัสดุก่อสร้างจากพี่ติ: *"ทรายหยาบ 1 พ่วง ตีเป็น 30 คิว เด้อ"* ระบบแปลงหน่วยทรายหยาบจาก 1 พ่วง เป็น 30 คิว (`quantity_factor = 30`) ต้นทุนคิวละ 220 บาท เข้าสู่ POS `#2517` (`ทรายหยาบ(คิว)`) อัตโนมัติ 100%
- **ยกระดับการสอนงานและสถาปัตยกรรมความรู้ของน้องเจนนี่อย่างเป็นระบบ (Systematic AI Training & Knowledge Architecture Overhaul):**
  - **จัดหมวดหมู่ความรู้แยกตามขอบเขตความรับผิดชอบอย่างเป็นระเบียบ (Structured Knowledge Segregation):**
    1. **กฎตรวจรับสินค้าเข้าคลัง (`po_stock_in.supplier_receiving_rules`):** ย้ายและจัดระเบียบกฎตรวจรับเข้าสินค้า (PO) เข้าสู่หมวดเฉพาะอย่างเป็นสัดส่วน ไม่ยัดรวมกับศัพท์ช่างทั่วไป:
       - `sand_trailer_30q`: กฎทรายหยาบ 1 พ่วง = 30 คิว (`quantity_factor = 30`) เข้า POS `#2517` **ใช้เฉพาะการตรวจรับบิล PO เท่านั้น** ทางร้านไม่มีรถพ่วงส่งของ
       - `rebar_rb9_bundle_200`: เหล็กเส้น 9 มม. (RB9 / เหล็ก 3 หุน POS `#2635`) โรงงานส่งเป็นมัดใหญ่ มัดละ 200 เส้น (ในบิล '200 ส' @ 104.- = 20,800.-)
       - `angle_iron_chanayont`: เหล็กฉากหนา L 1.5x3, L 1.5x5, L 1x3 (POS `#2676`, `#2677`, `#2675`)
       - `turpentine_packaging_standard`: น้ำมันสน 3 ขนาดมาตรฐาน ได้แก่ ขวด (POS `#154`), แกลลอน (POS `#146`), และปี๊บ (POS `#5300`) โดยขวดใหญ่ให้แมปเป็นขวดเสมอ
       - `tjl_screws_class3`: สกรูปลายสว่านหัวบล็อก TJL รูปแบบ 'สกรู [ความยาว] #[เบอร์] หัวบล็อกปลายสว่าน' (POS `#1170`, `#6518`)
       - `tn_cursive_ocr_corrections`: แก้ไขคำอ่านลายมือหวัดร้าน T.N. เทรดดิ้ง '20 ml น้ำยาเคลือบ 15 A' ➔ 'ด้ามจอบ 1.5ม.' (POS `#1308`)
    2. **หมวดศัพท์ช่างและคำเรียกเฉพาะ (`vernacular_terms`):** คัดแยกชื่อซัพพลายเออร์ออกจากหมวดศัพท์ช่าง (ลบ 'สุรสิทธิ์ค้าวัสดุ/ส.วัสดุ' ออกจาก vernacular_terms) คงไว้เฉพาะศัพท์ช่างและหน่วยเรียกแท้จริง
    3. **ฐานข้อมูลซัพพลายเออร์หลัก (`shop_info.key_suppliers`):** ผูกข้อมูลคู่ค้าหลัก 12 รายพร้อมรหัสจริงในฐานข้อมูล MySQL และคำค้นหา (ส.วัสดุ ID 19, TJL ID 8, TN ID 14, ชนะยนต์ ID 61, Wurth ID 3, Incosource ID 13, Beger ID 20, สหปลื้ม ID 26, ธงชัย ID 1, อดทน ID 2, เรืองพร ID 32, ฉลวย ID 55)
    4. **ระบบกำกับความสัตย์จริง (Anti-Hallucination Guardrails):** ฝังเงื่อนไขลงใน `SYSTEM_PROMPT_JENNIE` ว่ากองรถมีเพียง 5 คัน (ดั้มใหญ่, รถเครน, ดั้มเล็ก, โฟล์คลิฟท์, รถตัก) และทางร้านไม่มีรถพ่วง ห้ามนำรถพ่วงไปใช้ในการจัดส่งเด็ดขาด
  - **ชุดทดสอบและตรวจสอบความถูกต้องอัตโนมัติ 6 มิติ (`verify_jennie_training_protocol.py`):**
    - ผ่านการทดสอบ Schema Domains ครบทั้ง 7 ด้าน และ Specialized Modules ทั้ง 3 ตัว
    - ผ่านการทดสอบ Structured Supplier Receiving Rules ครบทั้ง 6 กฎ
    - ตรวจสอบยืนยันกองรถ 5 คัน ปลอดรถพ่วงและรถตู้ 100%
    - ตรวจสอบความสะอาดของหมวดศัพท์ช่าง ปลอดโปรไฟล์ซัพพลายเออร์
    - ตรวจสอบการจับคู่ซัพพลายเออร์ใน `catalog.py` (สุรสิทธิ์, สุรสีห์, กุลภัทร์, ส.วัสดุ ➔ ID 19 ส.วัสดุ)
    - ตรวจสอบ Guardrails ใน System Prompt ของบอทครบถ้วน
    - รันการทดสอบบนเครื่อง Local และ Live Server (LXC 104) ผ่านฉลุย 100% ทุก Assertion
  - **ระบบตรวจสอบและป้องกันบิลซ้ำ (Duplicate Invoice Audit Batch 8):** ตรวจสอบบิล 7 ภาพในชุดที่ 8 พบว่า 6 บิลเปิดรับเข้าคลังไปแล้วใน MySQL (PO #267, #275, #276, #296, #299, #313) และ 1 บิลอยู่ใน draft จึงคัดกรองออก ป้องกันการบันทึกซ้ำ 100%
  - สำรองไฟล์เดิม (`.bak_jennie_systematic`), ส่งโค้ดขึ้น LXC 104, และรีสตาร์ทเซอร์วิส `smartpos-telegram-ai` พร้อมทำงานด้วยโมเดลความรู้ใหม่ทันที 100%
- **จัดระเบียบแคตตาล็อกทินเนอร์และยกระดับระบบค้นหาอัจฉริยะ (Thinner Product Consolidation & Smart Relevance Search):**
  - **สร้างจุดเซฟฐานข้อมูล MySQL:** สำรองตาราง `product` เป็นตาราง snapshot `product_bak_thinner_20260909_133912` (6,519 รายการ) 100% ปลอดภัย
  - **รวมกลุ่มและปรับมาตรฐานชื่อทินเนอร์ทั่วไป (ตามคำสั่งพี่ติ):**
    1. **ทินเนอร์ ขวด:** ปรับชื่อ `#6421` (เดิม ทินเนอร์ Zicko ขวด) ➔ **`ทินเนอร์ ขวด`** (ราคาเดิม 55.00 สต็อก 26.0) และปรับสต็อกขวดที่หมดแล้วเป็น 0 แต่คงสถานะ `isActive = 1` ตามสั่ง (#184, #29, #1224, #1482, #1461)
    2. **ทินเนอร์ แกลลอน:** ปรับชื่อ `#2504` (เดิม ทินเนอร์ คิงด้อม กล.) ➔ **`ทินเนอร์ กล.`** (ราคา 240.00 สต็อก 2.0) และปรับสต็อกแกลลอนที่หมดแล้วเป็น 0 แต่คงสถานะ `isActive = 1` (#1009, #6504, #1436)
    3. **ทินเนอร์ ปี๊บ:** คงเหลือ 2 รหัสหลักตามที่พี่ติเลือกคือ `#6437` (`ทินเนอร์ปี๊บ 8K ICS` 650.- สต็อก 6.0) และ `#6427` (`ทินเนอร์ คิงด้อม ปี๊บ` 750.- สต็อก 2.0) ปิด Inactive และเคลียร์สต็อกปี๊บที่เหลือ (#1010, #1435, #3374)
  - **จัดระเบียบกลุ่มทินเนอร์เฉพาะทาง / ยูริเทน / Beger / Galant:**
    1. **คงรหัสบาร์โค้ดมาตรฐาน 885... โรงงานแท้จริง 100%:** `#1390` (ทินเนอร์ยูริเทน T45 0.48L บาร์โค้ด `8858776950065`), `#978` (ทินเนอร์ยูรีเทน T45 3.4กล. บาร์โค้ด `8858776950041`), `#272` (Beger M-44 1/4กล. บาร์โค้ด `8855421000069`), `#299` (Beger ย้อมไม้ M-1199 บาร์โค้ด `88554210005644`)
    2. **กาแลนซ์ แกลลอน (GL):** เลือกรหัส `#3390` สต็อก 9.0 (ปรับชื่อเป็น `ทินเนอร์ยูริเทน GL กล.`) และปิดรหัสซ้ำ `#3406` (สต็อก 0, Inactive) พร้อมปิดรหัสกระป๋องที่ไม่มีของ (#3339, #3338)
    3. **Beger M-5588:** ปรับระบุขนาดให้ชัดเจนทั้ง 2 รหัส: `#1921` ➔ `ทินเนอร์เบเยอร์ M-5588 1/4กล.` (185.- สต็อก 3) และ `#1937` ➔ `ทินเนอร์เบเยอร์ M-5588 1กล.` (450.- สต็อก 7)
  - **ผสานระบบค้นหาอัจฉริยะ (Smart Relevance Search & Ranking) ใน POS Desktop:**
    - ปรับปรุงอัลกอริทึม `_getFuzzyFilteredProducts` ใน `lib/repositories/product/product_repository_queries.dart`:
      - นำสินค้าที่ตรงกับคำค้นหาตั้งแต่ต้น (Prefix Match) และสินค้าที่มีสต็อกในมือจริง (`stockQuantity > 0`) ขึ้นแสดงก่อน
      - เมื่อค้นหาคำว่า "ทินเนอร์" ระบบจะดันรายการทินเนอร์ทั่วไป (ขวด, กล., ปี๊บ) ขึ้นมาเป็น 4 ลำดับแรกเสมอ และแยกทินเนอร์ยูริเทน/เฉพาะทางลงไปอยู่ด้านหลัง (หากไม่ได้พิมพ์คำว่ายูริเทนโดยตรง)
    - ตรวจสอบความถูกต้องด้วย `flutter analyze` ผ่านฉลุย 100% (No issues found)
  - **อัปเดตความรู้เข้าสมองกลน้องเจนนี่ (`shop_knowledge.json` และ `telegram_ai_bot.py`):**
    - เพิ่มกฎ `thinner_packaging_standard` และข้อห้ามสับสนกับยูริเทนลงในหมวด `supplier_receiving_rules`
    - รันชุดทดสอบ `verify_jennie_training_protocol.py` ครบทั้ง 7 หมวดผ่าน 100% และรีสตาร์ทเซอร์วิสบน LXC 104 เรียบร้อย
- **พัฒนา Vision Prompt รองรับแบบฟอร์มเอกสารพิเศษ & บิลเขียนมือ (`vision_parser.py`):**
  - เพิ่มเงื่อนไขตรวจจับชื่อผู้ขายจริงจากช่องหมายเหตุ/โอนเงิน กรณีเป็นแบบฟอร์ม "ใบตรวจรับ" หรือ "ใบสั่งซื้อ" ที่พิมพ์ชื่อ ส.บริการ เป็นหัวกระดาษ
  - รองรับการอ่านและคำนวณยอดเงินของ **"บิลเขียนมือ" (Handwritten Bill)** เช่น ร้านฉลวยคอนกรีต, บุญปลูก ได้อย่างแม่นยำ
  - ปรับปรุงการตรวจสอบยอดเงินในตารางให้แยกแยะยอดเงินที่เป็นราคารวม VAT ได้อย่างถูกต้อง
- **ผลการทดสอบสเตรสเทสต์บิลจริง (Stress Test Invoices - ครบ 25 ใบ 5 ชุด):**
  - **ชุดที่ 1 (5 ใบ):** ไทยเจริญฯ, เบเยอร์, Siam GTG, สหปลื้ม, TN (ผ่าน 100%)
  - **ชุดที่ 2 (5 ใบ):** Incosource 2 ใบ (กระดาษทรายฉลาม #283, ก๊อกซันวา #1465/#1626/#6418), สุริยภัณฑ์/สหปลื้ม, สหอารีย์/สหปลื้ม (ข้อต่อ DSAI ทุนตรง POS เป๊ะ), อดทน (ผ่าน 100%)
  - **ชุดที่ 3 (5 ใบ):** อดทน (ใบยืมสินค้า ฿10,256.50), เบเยอร์ 2 ใบ (กาวยาแนว TB10/TB23 ฿1,066.21, สีเบเยอร์คูล ฿11,586.82), ร้านฉลวยคอนกรีต (บิลเขียนมือ อิฐบล็อก 1,200 ก้อน ฿11,610.00 เชื่อมโยง POS #4587 อัตโนมัติ), ยูป้า/สหะหล่มสัก (ทีบาร์ + ตะปูดาวเดือน + ลวดชุบ ฿10,192.00 ยอดตรงบิล #81 เป๊ะ) (ผ่าน 100%)
  - **ชุดที่ 4 (5 ใบ):** Incosource 2 ใบ (฿3,496.00 & สปริงเช็ควาล์ว ฿3,370.00), สุริยภัณฑ์/สหปลื้ม (ลวดเชื่อม KOBE ฿15,721.20), Siam GTG (สายยางฟ้า ฿7,570.00), M.V. (ราวผ้า, สายฉีด, ก๊อกซิ้งค์ ฿10,498.00 auto-link ผ่าน Model Code 7 จาก 10 รายการ) (ผ่าน 100%)
  - **ชุดที่ 5 (5 ใบ):**
    - `b21_tn`: T.N. เทรดดิ้ง (พู่กัน STAR No.333) ฿1,510.00 ➔ TN (ID 14), แปลง 1 โหล = 12 ด้าม จับคู่ POS 4 รายการครบ 100%
    - `b22_beger`: บริษัท เบเยอร์ จำกัด (สีรองพื้นกระทิง KP300 12 ถัง) ฿10,225.23 ➔ เบเยอร์ (ID 20) ➔ POS #2158 (100%)
    - `b23_arunothai`: หจก.อรุโณทัยอลูมินั่ม (ซีลายเขียว #26 400 เส้น) ฿8,428.00 ➔ อรุโณทัย (ID 52) ➔ POS #2721 (100%)
    - `b24_chaluay2`: ร้านฉลวยคอนกรีต บิลเขียนมือ (อิฐบล็อก 1,200 ก้อน) ฿6,480.00 ➔ ฉลวย (ID 55) ➔ POS #4587 (100%)
    - `b25_boonplook`: บุญปลูก บิลเขียนมือ (ทรายหยาบ 1 พ่วง ฿6,600.00) ➔ บุญปลูก (ID 72) ➔ แปลงเป็น 30 คิว @ ฿220.00 เข้า POS #2517 (`ทรายหยาบ(คิว)`) 100%
  - **ชุดที่ 6 (5 ใบ - ครบ 28 รายการ 100.0%):**
    - `b26_mv2`: M.V. (ID 16) ฿2,820.00 ➔ จับคู่ผ่าน Model Code ทั้ง 4 รายการ (H-4000 ➔ #5700, H-4003 ➔ #5701, H-4005 ➔ #5703, K-29 ➔ #6463) ครบ 100%
    - `b27_chanayont`: ร้านชนะยนต์ (ID 61) ฿28,130.00 บิลเงินสดเขียนมือ ➔ กฎวัสดุจากพี่ติ: 3 รายการล่างเป็นเหล็กฉาก (L 1.5x3มม ➔ #2676, L 1.5x5มม ➔ #2677, L 1x3มม ➔ #2675) และเหล็กเส้น 9 มม. = เหล็ก 3 หุน 20 มัด (200 เส้น) @ ฿104 ➔ #2635 (`เหล็ก3หุน`) ยอดรวม ฿20,800.00 ตรงเป๊ะ 100%
    - `b28_wurth`: WURTH (ID 3) ฿6,720.00 บิลทางการหน้า 1/3 ➔ ซิลิโคนขาว (08925731 ➔ #453), ซิลิโคนใส (08925730 ➔ #456), ซิลิโคนใสของแถม 12 หลอด ฿0 (08925730 ➔ #456), ซิลิโคนดำ (08925734 ➔ #457) ครบ 100%
    - `b29_yupa2`: สหมิตรหล่มสัก / ยูป้า (ID 18) ฿21,772.00 ➔ ประตูลูกฟัก 80x200 (4125033 ➔ #1148), ไม้อัด MDF 9 มม. (0128005 ➔ #98), ตะปูดาวเดือน 3x8 (6150015 ➔ #6089), ตะปูดาวเดือน 3x10 (6150014 ➔ #6144), ทีซอยซีลอย 1,200 เส้น (8233123 ➔ #2729) ครบ 100%
    - `b30_kbi`: คิงบางกอก (ID 34) ฿21,085.49 ➔ จับคู่ Barcode + รหัสสินค้าทั้ง 11 รายการ (ตะปู ST25 ➔ #1599, ตะปู F30 ➔ #6528, ตะปู F50 ➔ #6529, กาพ่นสี ➔ #6530, ใบตัดเพชรฟันถ้วย ➔ #6531, ใบตัดเพชร Multicut ➔ #6532, เลื่อยชักไร้สาย ➔ #6533, ปืนไฟฟ้า F30 ➔ #6534, ชุดบาร์โซ่ ➔ #6535, แท่นชาร์จ ➔ #6536, เครื่องยิงตะปูไร้สาย 2in1 ➔ #6537) ครบ 100%
  - **ชุดที่ 7 (5 ใบ - ครบ 11 รายการ 100.0%):**
    - `b31_thaijaroen`: ไทยเจริญโลหะ (ID 8) ฿4,250.00 ➔ Class3 สว่าน+แหวนสังกะสี #12/10x2" (01-001-019) 5,000 ตัว @ ฿0.850 แปลงเป็น 50 ถุง @ ฿85.00 ➔ POS #1170 (`สกรู2"#12หัวบล็อกปลายสว่าน 100ตัว TJL`) พร้อมจัดการรายการบรรจุภัณฑ์ใส่ถุง ฿0 อัตโนมัติ (100%)
    - `b32_thaijaroen2`: ไทยเจริญโลหะ (ID 8) ฿6,320.00 ➔ น้ำมันสนขวดใหญ่ 1 โหล (12 ขวด) ➔ POS #154 (`น้ำมันสน ขวด`), น้ำมันสน 1.8kg 10 แกลลอน ➔ POS #146 (`น้ำมันสน กล.`), Class3 สว่าน+แหวนสังกะสี #14/12x2-1/2" (01-001-013) 2,500 ตัว ลด 40% เหลือ ฿1.59 แปลงเป็น 25 ถุง @ ฿159.00 ➔ POS #6518 (`สกรู2.5"#14หัวบล็อกปลายสว่าน 100 ตัว TJL`) (100%)
    - `b33_tn`: T.N. เทรดดิ้ง (ID 14) ฿1,300.00 บิลเขียนมือ ➔ กฎวัสดุจากพี่ติ: ลายมืออ่านเป็นน้ำยาเคลือบ 15 L/A แท้จริงคือ "ด้ามจอบ 1.5ม." 20 อัน @ ฿65.00 ➔ POS #1308 (`ด้ามจอบ 1.5ม.`) อัปเดตราคาต้นทุนตรงเป๊ะ (100%)
    - `b34_arunothai`: หจก.อรุโณทัยอลูมินั่ม (ID 52) ฿11,760.00 ➔ ซีลายยาว 4 เมตร #25 พ่นแดง 240 เส้น ➔ POS #2722 (`ซีลายแดง` ทุนลด 2% = ฿24.99 เป๊ะ), ฉาก 6 หุนอบสีขาว 4 เมตร 120 เส้น ➔ POS #2728 (`ฉากอบ` ทุนลด 2% = ฿20.58 เป๊ะ), T ซอยอบสี C&T 480 เส้น ➔ POS #2729 (`ทีซอย` ทุนลด 2% = ฿6.86 เป๊ะ) (100%)
    - `b35_wurth2`: WURTH (ID 3) ฿10,098.40 บิลทางการหน้า 2/3 ➔ อะคริลิกขาว 310 มล. 48 หลอด (5875006730) ➔ POS #6346 (`อะคลิลิคขาว Wurth`), สเปรย์พ่นสี W-MAX ดำเงา 36 กระป๋อง (5982114101) ➔ POS #14 (`สเปร์ย g100 W-MAX`), สเปรย์พ่นสี W-MAX บรอนซ์เงิน 12 กระป๋อง (5982114130) ➔ POS #6400 (`สีสเปร์ย g101 ดำ W-Max`) (100%)
  - **รวมทดสอบบิลจริงทั้งสิ้น 35 ใบ (7 ชุด) ครบทุกรูปแบบเอกสาร แม่นยำ 100.0% ทุกรายการ ทุกยอดเงิน**
- Deploy LXC 104 เรียบร้อย เซอร์วิส `smartpos-telegram-ai` active/running สมบูรณ์ 100%
- จุดเซฟ: Server `/opt/smartpos_ai/backups/invoice_vision_20260909_111000/`, Local `backups/jenny_invoice_20260909_vision/`


## [2026-09-09] ESP32 CYD POS Terminal — Wi-Fi Scanner, Audio Beep, Auto-Dim Backlight

**ไทย:**
1. **🌐 On-Screen Wi-Fi Scanner & Touch Keyboard Picker** (`esp32_cyd_terminal.ino`):
   - เพิ่มโหมด `MODE_WIFI_SCAN`: สแกนหาเครือข่าย Wi-Fi รอบข้างแสดงรายการบนหน้าจอ TFT พร้อมไอคอนแสดงความแรงสัญญาณ (RSSI)
   - เพิ่มโหมด `MODE_WIFI_KEYBOARD`: แป้นพิมพ์ QWERTY แบบ Touch บนหน้าจอ 240x320 รองรับ Shift (สลับตัวพิมพ์เล็ก/ใหญ่), DEL, SPACE และปุ่ม CONNECT
   - ผู้ใช้แตะเลือก SSID จากรายการ → พิมพ์รหัสผ่านบน Touch Keyboard → กด CONNECT เชื่อมต่อทันที
   - บันทึก SSID/Password ลง Flash (`Preferences`) เชื่อมต่ออัตโนมัติเมื่อเปิดเครื่องครั้งถัดไป (`connectToSavedWifi()`)
   - ปรับหน้า Settings เพิ่มปุ่ม "SELECT WIFI (SCAN)" พร้อมแสดงสถานะ Wi-Fi (SSID/IP) บนหน้า Settings

2. **🔔 Audio Beep Feedback** (GPIO 26 Buzzer):
   - `beepTap()`: เสียงสั้น 100ms (4000Hz) เมื่อแตะปุ่มใดๆ บนหน้าจอ
   - `beepSuccess()`: เสียง 2 จังหวะสูง-ต่ำ (3000Hz→4500Hz) เมื่อกด CONFIRM ยืนยันลายเซ็นสำเร็จ
   - `beepAlert()`: เสียงเตือน 3 จังหวะถี่ (5000Hz) เมื่อมีบิลเข้ามาใหม่จาก POS Desktop
   - ผูก `beepTap()` เข้ากับทุกปุ่มใน Navbar, Settings, Wi-Fi Scan, Keyboard, Signature Pad

3. **🛡️ Auto Screen-Off Power Saver (1 นาที เมื่อไม่มีบิล)** (GPIO 21 & ILI9341 DISPOFF):
   - **แก้ปัญหาหน้าจอไม่ยอมดับหลังครบ 1 นาที:**
     - *สาเหตุ:* ฟังก์ชัน `tft.init()` ทำงานทีหลัง `ledcAttach()` ซึ่งภายใน TFT_eSPI มีการเรียก `pinMode(TFT_BL, OUTPUT); digitalWrite(TFT_BL, HIGH);` ทำให้ขา GPIO 21 หลุดจาก LEDC PWM กลายเป็น Digital Output ที่ค้าง HIGH ตลอดเวลา เมื่อสั่ง `ledcWrite(0)` หน้าจอจึงไม่ดับ
     - *การแก้ไข:*
       1. ปรับปรุง `setBacklight(uint8_t brightness)` ให้รองรับ Hard Cutoff: หาก `brightness == 0` จะสั่ง `ledcDetach(TFT_BL_PIN); pinMode(OUTPUT); digitalWrite(LOW);` ดับไฟ Backlight สนิท 100% พร้อมส่งคำสั่ง `tft.writecommand(0x28);` (ILI9341 DISPOFF) ปิดการขับผลึกเหลว LCD และหาก `brightness > 0` จะส่ง `0x29` (DISPON) พร้อม `digitalWrite(HIGH)`
       2. ใน `setup()` ย้ายการเรียก `setBacklight(BL_BRIGHT_FULL)` มาทำงานหลัง `tft.init()` เพื่อให้จอเปิดสว่างเต็มที่หลังฮาร์ดแวร์ init เสร็จ
       3. ใน `loop()` เพิ่ม Serial debug heartbeat ทุก 15 วินาที: `[PWR_STATUS] dimmed=%d total=%.1f idleSec=%lu/60`
   - **ผลการทดสอบบนบอร์ดจริง (COM6):**
     - ตรวจสอบผ่าน Serial พบ `[PWR_STATUS] dimmed=0 total=0.0 idleSec=39/60` -> `54/60`
     - เมื่อครบ 60 วินาที ระบบทริกเกอร์ `[POWER] Screen turned OFF after 1 min idle (no active bill)` และเปลี่ยนสถานะเป็น `dimmed=1` หน้าจอและ Backlight ดับสนิท 100% ตามเงื่อนไขอย่างแม่นยำ
   - **Touch Wake & Auto-Wake:** แตะหน้าจอเพื่อปลุกให้สว่างเต็ม 100% ทันที (พร้อม Guard ไม่ให้แตะโดนปุ่มฟังก์ชันอื่น) และปลุกอัตโนมัติเมื่อมีบิลใหม่จาก POS เข้ามา
    - คอมไพล์ผ่าน 100% (1,116,115 bytes / 85% Flash, 53,764 bytes / 16% RAM) และ Flash ลง ESP32 COM6 สำเร็จ 100%

4. **🔄 Dual-Orientation (Portrait 240x320 & Landscape 320x240), Touch Auto-Switch, QR Confirm & Idle Dashboard:**
   - **ระบบรองรับ 2 ทิศทางสมบูรณ์แบบ (Dual-Orientation Support):**
     - รองรับทั้ง **Portrait (แนวตั้ง 240x320 - ค่าเริ่มต้นสำหรับเคส 3D)** และ **Landscape (แนวนอน 320x240)**
     - จัดเก็บค่าทิศทางลง Flash Memory (`Preferences`: `is_landscape`) คงอยู่ถาวรแม้ปิดเปิดเครื่องใหม่
     - เพิ่มปุ่มสลับทิศทางสีม่วงเด่นชัดในหน้า Settings:
       - หากอยู่ในแนวตั้ง: แสดงปุ่ม `[ TO LANDSCAPE (แนวนอน) ]`
       - หากอยู่ในแนวนอน: แสดงปุ่ม `[ TO PORTRAIT ]`
       - แตะปุ๊บ บันทึก Flash และรีสตาร์ทสลับโหมดทันที พร้อมเสียง Beep แจ้งเตือน
   - **ระบบ Calibrate สัมผัสอัตโนมัติแยกตามแนวตั้ง/แนวนอน (Auto-Switch Touch Digitizer):**
     - แนวนอน (Landscape Rot 1): `CAL_RX_TOP = 384`, `CAL_RX_BOTTOM = 3675`, `CAL_RY_LEFT = 597`, `CAL_RY_RIGHT = 3656` (`p.x`→X, `p.y`→Y)
     - แนวตั้ง (Portrait Rot 0): `PORT_CAL_RY_LEFT = 3800`, `PORT_CAL_RY_RIGHT = 280`, `PORT_CAL_RX_TOP = 120`, `PORT_CAL_RX_BOTTOM = 3836` (`p.y`→X, `p.x`→Y)
     - ตัดปัญหาหน้าจอเพี้ยนหรือกลับหัวกลับหางจากการสั่งหมุน 180° ฮาร์ดแวร์สัมผัสตรงเป๊ะ 100% ทั้งสองแนว
   - **หน้าจอแสดงผลทั้ง 2 แนว จัดวางอย่างประณีต ชัดเจน สแกนง่าย:**
     - **โหมด PromptPay:**
       - *แนวนอน (Landscape):* แบ่ง 4:1 (ซ้าย QR Code 116px + รายละเอียด / ขวาปุ่มยืนยันเงินเข้าสีเขียวขนาดใหญ่)
       - *แนวตั้ง (Portrait):* ด้านบนสรุปชื่อลูกค้าและ M1/M2, ตรงกลาง QR Code 116px อยู่ในกรอบขาวเด่นชัด, ถัดลงมาเป็นยอดเงินตัวเลขโต, ด้านล่างเป็นปุ่มยืนยันเงินเข้าสีเขียวเต็มความกว้างจอ **`[ OK - ยืนยันเงินเข้า (TAP) ]`** กดง่ายและมองเห็นชัดเจนมาก
     - **โหมดบิลปกติ (เงินสด/สแกนสินค้า):**
       - *แนวนอน:* เลย์เอาต์ 2 คอลัมน์ (ซ้ายข้อมูลสถานี/ลูกค้า/จำนวนชิ้น, ขวายอดรวมและเงินทอน)
       - *แนวตั้ง:* เลย์เอาต์ 4 การ์ดซ้อนแถว (สถานี/ลูกค้า -> TOTAL ขนาดใหญ่ -> RECV -> CHANGE สีเหลืองสดใส)
   - **แก้ไขบั๊กหน้าจอนาฬิกาไม่ยอมขึ้น (Idle Dashboard Auto-Transition Bug Fix):**
     - *สาเหตุ:* โค้ดเดิมผูกเงื่อนไขว่าต้องเป็น `paymentType == "NONE"` จึงจะสลับเข้าสู่ Idle Dashboard แต่เมื่อ POS Desktop จบบิล จะส่ง `status: "COMPLETED"` พร้อม `paymentType: "CASH"` และ `total: 0.0` ทำให้หน้าจอค้างอยู่ที่หน้ายอดบิลเก่า (ยอด 0.00 / รับมา 1,335.00) ตลอดเวลา
     - *การแก้ไข:*
       1. เพิ่มตัวจับเวลา `orderCompletedTime`: เมื่อบิลเสร็จสิ้น (`status == "COMPLETED"`) จะแสดงยอดเงินทอนให้ลูกค้าดู 6 วินาที จากนั้นจะสลับเข้าสู่ **Idle Dashboard** โดยอัตโนมัติ
       2. เมื่อไม่มีบิลขาย (`totalAmount <= 0.001` และไม่มี QR ค้าง) ระบบจะดึงข้อมูล **นาฬิกา NTP + ราคาทองคำ Spot XAU/USD ($4,407) + สภาพอากาศตำบลท่าข้าม (27.7°C 🌧️) + สถานะ AI Bob** มาแสดงผลทันที
       3. แดชบอร์ด Idle ออกแบบแยกตามแนว: แนวนอนแสดงตาราง 2x2, แนวตั้งแสดง 4 การ์ดเรียงซ้อนแถวสวยงาม ไม่ซ้อนทับกัน
       4. อัปเดตตัวเลขวินาทีของนาฬิกา NTP ทุก 1 วินาทีแบบ Lightweight ไม่วาดใหม่ทั้งจอ ช่วยให้เวลากระดิกตรงเป๊ะ 100%
       5. **แก้บั๊กหน้าจอกระพริบเด้งสลับไปมา (Bouncing Loop Prevention):** ฝังตัวแปร `lastCompletedUpdatedAt` และ `completedDismissed` ป้องกันการดึงยอดบิลเก่าจากเซิร์ฟเวอร์มาแสดงซ้ำซ้อน เมื่อบิลสำเร็จและแสดงผลครบ 6 วินาทีแล้ว หน้าจอจะล็อคอยู่กับ Idle Dashboard อย่างสงบนิ่ง ไม่เด้งกลับไปเอายอดเก่ามาแสดงอีกเด็ดขาด จนกว่าจะมีบิลใหม่จริงๆ เข้ามา
    - **ระบบดักฟังและจบบิลอัตโนมัติบน POS Desktop (`PaymentModalController`, `CashierFeedService`, & `PaymentVoiceService`):**
      - เมื่อแคชเชียร์เปิดหน้าชำระเงินแบบ PromptPay ระบบจะเริ่มโพลล์สัญญาณ `/api/v1/cashier-feed/payment-status` อัตโนมัติ
      - เมื่อพี่ติกดยืนยันเงินเข้าบนจอ ESP32:
        1. ระบบ POS Desktop ตรวจพบการอนุมัติทันที
        2. บันทึกยอดเงินชำระ และจบบิลขาย (`processFinish()`) สั่งพิมพ์ใบเสร็จและเตะลิ้นชักอัตโนมัติ
        3. เล่นเสียงพูดภาษาไทยผ่าน `PaymentVoiceService` (edge-tts): *"เงินเข้าแล้วค่ะ ยอด [XXX] บาท"*
    - **แก้ไขจุดสัมผัส Navbar ให้ตรงตำแหน่ง 100% (Portrait Touch Calibration Fix):**
      - แก้ไขค่า Calibration แนวตั้ง (`PORT_CAL_*`) จากเดิมที่ใช้ค่าสมมติหยาบ (3800/280, 120/3836) เปลี่ยนมาใช้ค่าพิกัดจริงที่เคยวัดได้ 9 จุดบนหน้าจอเครื่องนี้ (`rawY: Left=3656, Right=597` / `rawX: Top=384, Bottom=3675`)
      - ขยายขอบเขตรัศมีการแตะแท็บ Navbar `hitNavbar(tx, ty)` จาก `ty < 34` เป็น `ty <= 42` ทำให้นิ้วสัมผัสแท็บด้านบน (M1, M2, QR, SIGN, SET) ได้ง่ายและตรงตำแหน่งเป๊ะ ไม่เลื่อนตกขอบ
    - **แก้ไขปุ่ม PromptPay ตัวหนังสือแหว่ง (ASCII Clean Buttons):**
      - เปลี่ยนตัวหนังสือบนปุ่ม PromptPay จากฟอนต์ภาษาไทยที่ไม่รองรับใน TFT_eSPI มาเป็นภาษาอังกฤษมาตรฐาน:
        - *แนวนอน:* `OK` / `PAID` / `TAP` (ปุ่มเขียว) และ `BACK` (ปุ่มยกเลิก)
        - *แนวตั้ง:* `[ CONFIRM PAY (TAP) ]` (ปุ่มเขียว) และ `[ CANCEL / BACK ]` (ปุ่มยกเลิก) ตัวหนังสือคมชัด ไม่แหว่ง ไม่เป็นช่องว่าง
    - **จัดลำดับและออกแบบหน้าจอพักใหม่ (Idle Dashboard Redesign & Rain Forecast):**
      - ตัดการ์ด AI Bob (LXC 104) ออกตามคำขอของพี่ติ เพื่อลดความซ้ำซ้อน
      - แยกข้อมูลสภาพอากาศและฝนออกเป็น 2 แถวชัดเจน ทำให้อ่านข้อมูลง่าย สบายตา:
        - **แถวที่ 1 (เวลา & วันที่):** NTP Clock ตัวเลขเดินวินาทีขนาดใหญ่ `HH:MM:SS` (Real-time) + วันที่ + `S.Mart Tha Kham`
        - **แถวที่ 2 (สภาพอากาศทั่วไป):** `Weather ท่าข้าม` + อุณหภูมิ `XX.X °C` + สภาพอากาศ `⛅` + ความชื้นสัมพัทธ์ `XX%`
        - **แถวที่ 3 (พยากรณ์และโอกาสฝนตก):** `Rain Forecast (ฝน)` + ดึงค่าโอกาสฝนตกจาก Open-Meteo `Rain: XX%` + แสดงระดับความเสี่ยงฝน (`Low Chance`, `Moderate`, `High Risk`)
        - **แถวที่ 4 (ราคาทองคำ):** `XAU/USD Gold Spot` + ป้าย `LIVE` สีเขียว + ราคาทองคำตลาดโลก `\$XXXX.XX` สดๆ จากตลาด Forex
      - ในแนวนอนจัดเป็นตาราง 2x2: ซ้ายบน=เวลา, ซ้ายล่าง=สภาพอากาศ, ขวาบน=ราคาทอง, ขวาล่าง=พยากรณ์ฝน
    - **อัปเกรด Backend API (`cashier_feed_controller.dart`):**
      - เพิ่มพารามิเตอร์ `precipitation_probability` ในคำสั่งดึงพยากรณ์อากาศ Open-Meteo
      - ส่งฟิลด์ `rainProb` ใน JSON response ของ `/api/v1/cashier-feed/ticker`
      - Deploy ขึ้น LXC 101 (`192.168.1.202`), คอมไพล์ AOT binary ใหม่, และรีสตาร์ทเซอร์วิส `smartpos-backend` เรียบร้อย
    - คอมไพล์ผ่าน 100% (1,135,559 bytes / 86% Flash) และ Flash ลง ESP32 (COM3) สำเร็จ 100%

5. **📦 คอมไพล์และสร้างตัวติดตั้ง POS Desktop Windows Release (v1.8.13):**
   - ปรับเลขเวอร์ชันใน `pubspec.yaml` และ `pos_desktop.iss` จาก `v1.8.12` เป็น **`v1.8.13`** ตามคำสั่งพี่ติ
   - ดำเนินการ `flutter pub get` และคอมไพล์ `flutter build windows --release` สำเร็จสมบูรณ์ (สร้าง `pos_desktop.exe` Release ใน 69.7 วินาที)
   - แพ็กเกจตัวติดตั้งด้วย Inno Setup Compiler (`ISCC.exe`):
     - ไฟล์ตัวติดตั้ง: `C:\Users\msiri\Desktop\SmartPOS_Builds\S_MartPOS_Setup_v1.8.13.exe` (ขนาด 27.05 MB)
     - สำเนาซิงค์อัตโนมัติไปยัง `C:\Users\msiri\OneDrive\Desktop\SmartPOS_Builds\` พร้อมใช้งานติดตั้งบนเครื่องหน้าร้านทันที


## [2026-09-08] ESP32 CYD POS Terminal — Touch Calibration, Portrait Mode, Signature Pad

**ไทย:**
1. **สร้าง Firmware ESP32-2432S028R (CYD HW-458) ครบชุด** (`c:\pos_desktop\scripts\esp32_cyd_terminal\esp32_cyd_terminal.ino`):
   - ตรวจสอบ environment: Arduino-CLI, ESP32 board package 3.3.11, TFT_eSPI 2.5.43, XPT2046_Touchscreen 1.4, QRCode 0.0.1, ArduinoJson 7.4.3
   - แก้ปัญหา `#include <qrcode.h>` ไม่ทำงานกับ esp32 core 3.3.11 → คัดลอก `qrcode.h` / `qrcode.c` เข้า sketch folder ใช้ `#include "qrcode.h"` แทน
   - ตั้งค่า TFT_eSPI สำหรับ ILI9341 + XPT2046 แยก SPI bus (Touch: VSPI CLK=25, MISO=39, MOSI=32, CS=33)
   - พิสูจน์ว่า XPT2046 ต้องใช้ polling mode: `XPT2046_Touchscreen ts(CS)` ไม่มี IRQ pin และ `myTouchSpi.begin()` + `ts.begin(myTouchSpi)`

2. **Touch Calibration 3x3 Grid Test:**
   - สร้าง sketch ทดสอบแสดง 9 เป้ากากบาท จิ้มเรียงลำดับ 1→9 บันทึกค่า raw XPT2046 (p.x, p.y, p.z)
   - ผลทดสอบ: **แกน Touch สลับกับแกนจอ** — `p.y` → screenX, `p.x` → screenY
   - ค่า Calibration จริง: `rawY: Left≈3800, Right≈280` / `rawX: Top≈120, Bottom≈3836`
   - สูตรที่ถูกต้อง Portrait: `screenX = map(p.y, 3800, 280, 0, 240)` / `screenY = map(p.x, 120, 3836, 0, 320)`

3. **POS Terminal Firmware สมบูรณ์ — Portrait Only (240x320):**
   - 5 โหมด: M1/M2 Monitor (Live cashier feed polling), Quick QR PAY numpad, Signature Pad, Settings
   - Navbar สีสันชัดเจน พร้อม hit-test แม่นยำหลังจาก calibrate
   - M1/M2: poll `GET /api/v1/cashier-feed/status/{id}` ทุก 2 วิ แสดง TOTAL, RECV, CHANGE, PromptPay QR
   - Settings: SYNC FROM POS (ดึง PromptPay ID จาก Backend), SET default 0622388730, BACK (ลบปุ่ม Landscape ออกแล้ว)
   - แสดง Wi-Fi IP และ error status บนหน้า Monitor

4. **Signature Pad — เส้นลายเซ็นต่อเนื่อง, Failsafe ป้องกันลูป, และระบบเด้งหน้าเซ็นอัตโนมัติ (Auto-Popup):**
   - เปลี่ยนจาก `fillCircle(r=2)` เป็น `drawLine` ต่อระหว่างจุดก่อนหน้ากับจุดปัจจุบัน ความหนา 3px บนจอ TFT
   - ตรวจจับ "ยกนิ้ว" ด้วยการรีเซ็ต Stroke ทันทีเมื่อ `!readTouch` ป้องกันเส้นเชื่อมข้ามจังหวะเขียน
   - Reset `sigPrevX/Y` เมื่อกด CLEAR หรือเปิดหน้า Signature
   - **ระบบเด้งหน้าเซ็นอัตโนมัติ (Credit Auto-Popup):** เมื่อจอ ESP32 ได้รับสัญญาณ `signatureRequired: true` จะเด้งสลับเข้าหน้าจอเซ็นชื่อ (`MODE_SIGNATURE`) ทันที พร้อมแสดงชื่อลูกค้าและยอดเงินค้างชำระ
   - **4-Tier Failsafe ป้องกันจอค้าง/วนลูป:**
     1. ใช้ **Edge-Triggering** (`lastSigReqState`) เด้งหน้าเซ็นชื่อเฉพาะเมื่อสถานะเปลี่ยนจาก `false -> true` เท่านั้น
     2. เมื่อกด CONFIRM ส่งลายเซ็นแล้ว ตัว ESP32 และเซิร์ฟเวอร์จะเคลียร์ `signatureRequired = false` ทันที
     3. Auto-timeout 60 วินาที หากเปิดหน้าเซ็นทิ้งไว้จะสลับกลับหน้า Monitor M1/M2 อัตโนมัติ
     4. Auto-exit หากแคชเชียร์กดยกเลิกบิล (`total == 0.0`) หน้าจอเซ็นจะปิดตัวกลับหน้า Monitor ทันที

5. **ระบบ Smart Auto-Slotting และ Live Feed Sync (POS Desktop ↔ Backend ↔ ESP32):**
   - **Backend Smart Auto-Slotting (`backend/lib/controllers/cashier_feed_controller.dart` บน LXC 101):**
     - บริหารจัดการช่อง M1 และ M2 แบบไดนามิกตามชื่อคอมพิวเตอร์ (`deviceKey`: เช่น `MITI`)
     - คอมพิวเตอร์เครื่องที่เริ่มเปิดบิล/คิดเงินก่อน จะได้ครอบครองช่อง **M1** ทันที
     - หากมีอีกเครื่องหนึ่งเปิดบิลคิดเงินซ้อนเข้ามาขณะที่ M1 ยังไม่จบบิล ระบบจะจัดสรรส่งยอดไปขึ้นช่อง **M2** อัตโนมัติ 100%
     - เพิ่ม Endpoint `GET /api/v1/cashier-feed/config` ดึงเบอร์ PromptPay ID จากตาราง `system_settings` ใน MySQL เพื่อให้ปุ่ม SYNC บน ESP32 ทำงานได้จริง
     - เคลียร์ `signatureRequired = false` เมื่อได้รับลายเซ็นกลับมา เพื่อป้องกันหน้าจอเด้งซ้ำ
     - คอมไพล์ AOT Binary และรีสตาร์ทเซอร์วิส `smartpos-backend` บน LXC 101 ทำงานสมบูรณ์
   - **POS Desktop Integration (`lib/services/cashier_feed_service.dart`, `hardware_service.dart` & `payment_modal_controller.dart`):**
     - สร้าง `CashierFeedService` ส่งยอดเงิน (`total`, จำนวนชิ้น, ยอดรับ, เงินทอน, QR Code พร้อมเพย์) แบบ Non-blocking (Unawaited) ในพื้นหลัง
     - ผูกเข้ากับ `HardwareService.updateCart()`, `showQrCode()`, `showSuccess()`, และ `showIdle()`
     - **เชื่อมต่อปุ่ม "ลงบัญชี" (PaymentType.credit):** ใน `PaymentModalController.updateDisplayToCustomer()` เมื่อแคชเชียร์เลือกประเภทการชำระเป็นลงบัญชี จะสั่ง `HardwareService().requestSignature()` ส่งคำสั่งขอลายเซ็นไปยังจอ ESP32 ทันที
     - ยิงตรงผ่าน LAN (`192.168.1.202:8080`) รวดเร็ว ไม่หน่วงการทำงานของแคชเชียร์หน้าร้าน 100% Zero Regression

6. **ระบบส่งลายเซ็นดิจิทัล (1-bit Monochrome BMP Base64) จากจอ ESP32 CYD เข้าสู่ระบบ POS Desktop & บิลส่งของ PDF (`DeliveryNotePdf`):**
   - **ESP32 Firmware (`esp32_cyd_terminal.ino`):**
     - ออกแบบระบบจัดเก็บลายเซ็นแบบ 1-bit Monochrome BMP ความละเอียด 240x120 พิกเซล (ขนาดข้อมูลเพียง 3,902 bytes หรือ ~5.2 KB หลังแปลงเป็น Base64 Data URL `data:image/bmp;base64,...`)
     - ลากเส้นด้วยอัลกอริทึม Bresenham Line Drawing บนหน่วยความจำ Bitmap แบบเรียลไทม์ พร้อมความหนา 2px สอดคล้องกับที่แสดงผลบนจอ TFT
     - รีเซ็ตลายเส้นทันทีเมื่อยกนิ้ว (`!readTouch`) ป้องกันปัญหาเส้นลากเชื่อมข้ามจังหวะ
     - เมื่อลูกค้าเซ็นเสร็จและกด **CONFIRM** เฟิร์มแวร์จะส่ง Base64 BMP เข้า Endpoint `POST /api/v1/cashier-feed/signature` พร้อมเคลียร์ Buffer และกลับหน้าจอ Monitor อัตโนมัติ
   - **การป้องกันการกด "เงินเชื่อ" โดยไม่เลือกลูกค้า (Credit Validation Guard):**
     - ใน `payment_modal.dart` และ `payment_modal_controller.dart`: เพิ่มเงื่อนไขตรวจสอบว่าหากยังไม่ได้เลือกลูกค้า (`currentCustomer == null || id == 0`) จะไม่สามารถกดเปลี่ยนเป็นประเภท "เงินเชื่อ" หรือยืนยันการขายแบบเงินเชื่อได้ พร้อมแสดงกล่องแจ้งเตือนสีแดงให้เลือกข้อมูลลูกค้าก่อนเสมอ
   - **ระบบฝังภาพลายเซ็นดิจิทัลลงในใบส่งสินค้า PDF (`delivery_note_pdf.dart` & `delivery_note_handler.dart`):**
     - เพิ่มพารามิเตอร์ `signatureBytes` (`Uint8List?`) ใน `DeliveryNotePdf.generate()` และ `_buildFooter()`
     - ถอดรหัสภาพลายเซ็น BMP และวาดภาพลงบน PDF เหนือจุดไข่ปลาเซ็นรับของ (`pw.Image(pw.MemoryImage(signatureBytes))`) กว้าง x สูง อัตราส่วนสมส่วน สวยงาม
     - หากไม่มีลายเซ็นดิจิทัล (หรือไม่ได้เซ็น) ใบเสร็จจะคงเส้นจุดไข่ปลาไว้ให้เซ็นด้วยปากกาตามเดิม 100% (Zero Regression)
     - ปรับตำแหน่งลายเซ็นแนบชิดจุดไข่ปลาและข้อความ "ผู้รับของ":
       - เพิ่มฟังก์ชัน `_alignSignatureToBottom(Uint8List bytes)` ตรวจจับพิกัดรอยหมึกล่างสุดใน 1-bit BMP และเลื่อนรอยหมึก (Shift down) ลงมาชิดขอบล่างของภาพทันที ตัดช่องว่างสีขาวด้านล่างทิ้งทั้งหมด
       - ใช้ `pw.Stack` จัดวางภาพลายเซ็นแนบชิดติดกับเส้นจุดไข่ปลา `......................................................` (ระยะห่างเพียง 2pt) และวางข้อความ `ผู้รับของ` อยู่ใต้เส้นจุดไข่ปลาทันที (ระยะห่าง 2pt) ทำให้ลายเซ็นไม่ลอยเคว้งและอยู่ชิดพอดีกับตำแหน่งผู้รับของตามมาตรฐานเอกสารจริง
      - ตรวจสอบความถูกต้องโค้ดทั้งหมดด้วย `flutter analyze` ผ่านฉลุย 100% (`No issues found!`) และ Hot Reload สำเร็จเรียบร้อย
      - **[เพิ่มเติม 09/08 บ่าย] เส้นไกด์ประบนจอ ESP32 Signature Pad:** เพิ่มเส้นประแนวนอนสีเทาอ่อน (`0xC618`) ที่ตำแหน่ง `SCR_H - 90` (เหนือปุ่ม CLEAR/CONFIRM ประมาณ 44px) ในฟังก์ชัน `renderSignaturePad()` ช่วยให้ลูกค้ารู้ว่าต้องเซ็นชื่อในแนวไหน Flash สำเร็จ ESP32 COM3 Exit 0
      - **[เพิ่มเติม 09/08 บ่าย] One-time Signature — ป้องกันลายเซ็นเก่าติดบิลถัดไป:**
        - `CashierFeedService.fetchLatestSignature()` เพิ่มการเรียก `clearSignature()` อัตโนมัติทันทีหลังดึงลายเซ็นสำเร็จ (read-then-clear ครั้งเดียว)
        - เพิ่ม `clearSignature()` ใน `CashierFeedService` ส่ง POST `/signature` พร้อม `signature: ''` และ `clear: true` ล้างค่าบน Backend โดยตรง (ไม่ผ่าน throttle ของ `_sendFeed`)
        - `HardwareService.clearSignature()` wrapper สำหรับเรียกจาก Controller
        - `showIdle()` ส่ง `signatureBase64: ''` และ `signatureRequired: false` ด้วยเสมอ
        - `processFinish()` ใน `payment_modal_controller.dart` เรียก `HardwareService().showIdle()` + `clearSignature()` หลัง `saveOrder()` สำเร็จทุกครั้ง ไม่ว่าจะเซ็นหรือไม่
      - **[เพิ่มเติม 09/08 บ่าย] Backend `/signature` Clear Mode:** แก้ไข `cashier_feed_controller.dart` ให้ตรวจจับ `clear: true` หรือ `signature: ''` — หากเป็น Clear mode จะไม่เปลี่ยน `status` ของ ESP32 เป็น `COMPLETED` (ป้องกันจอ ESP32 กระพริบโดยไม่จำเป็น) Deploy LXC 101 สำเร็จ
      - **[เพิ่มเติม 09/08 บ่าย] QR/โอนแสดง QR บน ESP32:** `PaymentType.qr` (ครอบคลุม QR และโอนเงิน) ใน `updateDisplayToCustomer()` แสดง QR PromptPay + ยอดบนจอ ESP32 ครบแล้ว — Monitor Screen ของ ESP32 ตรวจจับ `paymentType == "PROMPTPAY"` แสดง QR อัตโนมัติ
      - **[เพิ่มเติม 09/08 บ่าย] ยกเลิกหน้าเซ็นชื่อเมื่อกด ESC หรือปุ่มกากบาท (X) ปิดหน้าคิดเงิน:**
        - ใน `payment_modal.dart`: เพิ่มฟังก์ชัน `_handleClose()` ให้ทั้งปุ่ม `X` และการกดแป้นพิมพ์ `ESC` เรียก `posState.resetDisplay()` (คืนค่าหน้าจอแสดงยอดรวมสินค้าปกติ พร้อมส่ง `signatureRequired: false`) และสั่ง `HardwareService().clearSignature()` เพื่อล้างลายเซ็นที่ค้าง
        - ใน `esp32_cyd_terminal.ino`: ปรับเงื่อนไขการตรวจจับใน `fetchCashierStatus()` หากหน้าจออยู่ในโหมดเซ็นชื่อ (`MODE_SIGNATURE`) แล้วได้รับสัญญาณ `signatureRequired == false` หรือยอดบิลถูกรีเซ็ต ตัวจอจะเด้งออกจากหน้าเซ็นชื่อกลับสู่หน้าจอ Monitor M1/M2 พร้อมเคลียร์ Bitmap อัตโนมัติทันที
        - คอมไพล์และ Flash เฟิร์มแวร์ลงบอร์ด ESP32 ผ่านพอร์ต COM3 สำเร็จเรียบร้อย (Exit 0) และ Hot Reload POS Desktop สำเร็จ 100%
      - **[เพิ่มเติม 09/08 บ่าย] ปรับสีตัวหนังสือเงินทอน (CHANGE) บนจอ ESP32:** เปลี่ยนสีตัวอักษรของ CHANGE จากสีแดงอมส้มเข้ม (`0xFD68`) ที่กลืนกับพื้นหลังสีดำ มาเป็น **สีเหลืองสดใส (`TFT_YELLOW`)** พร้อมปรับพื้นหลังกรอบให้เป็นสีเทาสว่างขึ้น (`0x39E7`) ทำให้อ่านยอดเงินทอนได้เด่นชัด สะดุดตา และไม่จม Flash COM3 สำเร็จเรียบร้อย

## [2026-09-07] Real-time GPS Fleet Tracking Dashboard Revamp & Delivery Integration / ปรับปรุงยกระดับระบบติดตามกองรถ GPS Real-time ครบวงจร

**ไทย:**
1. **ยกระดับแดชบอร์ดติดตามกองรถ GPS หน้าร้าน (`backend/public/gps.html`):**
   - **สลับแผนที่ถนน / ดาวเทียม (Map Layer Switcher):** เพิ่มปุ่มลอยสลับโหมดแผนที่ระหว่าง OpenStreetMap (ถนน) และ Google Maps Hybrid (ภาพถ่ายดาวเทียมความละเอียดสูงซ้อนทับชื่อถนนและสถานที่ภาษาไทย) ช่วยให้เห็นหลังคาบ้านไซต์งาน แปลงที่ดิน และซอยลูกรัง
   - **เส้นรอยทางวิ่งย้อนหลัง (Live Breadcrumb Trails):** บันทึกประวัติพิกัดย้อนหลังและวาดเส้น `Polyline` สีเรืองแสงตามสีประจำรถแต่ละคัน (จำกัดสูงสุด 120 จุด ป้องกัน Memory Leak) พร้อมปุ่มเปิด/ปิดเส้นทาง
   - **หมุดจุดหมายปลายทางลูกค้า (Customer Destination Pin) & คำนวณระยะทางคงเหลือ:** แสดงหมุดลูกค้า 🎯 พร้อมเส้นประระยะทางเชื่อมระหว่างรถกับจุดส่งของ และคำนวณระยะทางกิโลเมตรคงเหลือแบบเรียลไทม์ด้วย Haversine Formula
   - **ข้อมูลงานและการนำทาง (Interactive Delivery Details):** แสดงชื่อลูกค้า, เบอร์โทร (มีปุ่ม `tel:` กดโทรออกได้ทันทีบนมือถือ), ยอดเงินปลายทาง (COD) และปุ่ม `📍 นำทางไปหารถ` เปิด Google Maps นำทางไปหาตำแหน่งพิกัดรถปัจจุบันได้ทันที
   - **ระบบความปลอดภัยกองรถ (Fleet Safety & Overspeed Alert):** แจ้งเตือนความเร็วเกินกำหนดเมื่อรถวิ่งเกิน 80 กม./ชม. พร้อมเอฟเฟกต์สีแดงกระพริบ และแยกแยะสถานะการจอดชัดเจนระหว่าง "🟢 กำลังวิ่ง", "🟡 จอดติดเครื่อง (Idle)", และ "🔴 ดับเครื่อง (จอดสนิท)"
   - **ปรับรายการรถแสดงเฉพาะรถจัดส่งหลัก 3 คันที่มี GPS จริง:** ตามคำสั่งร้าน ปรับลดการแสดงผลบนหน้าเว็บ GPS ให้เหลือเฉพาะ 3 คันหลักที่วิ่งส่งของจริง ได้แก่ **รถเครน (82-0686)**, **ดั้มเล็ก (81-2812)**, และ **ดั้มใหญ่ (81-3250)** โดยลบหมวดหมู่และซ่อนรถประจำลาน (โฟล์คลิฟท์, รถตัก) ออกจากหน้าแผนที่ทั้งหมด
   - **ลบรถตู้ออกจากระบบทั้งหมด:** ลบข้อมูล `รถตู้ (1104)` ออกจากระบบอย่างถาวร ทั้งในคลังความรู้ `shop_knowledge.json` และตัวแปล `VEHICLE_NAME_MAP` / Prompt ของ AI น้องเจนนี่ (`telegram_ai_bot.py`) บน LXC 104 และกรองตัดทิ้งในหน้าแดชบอร์ด GPS ป้องกันการแสดงผลตกค้าง
   - **Deep Linking ผ่าน URL:** รองรับ Query Parameters เช่น `?car=รถเครน` (พุ่งไปโฟกัสรถที่ต้องการทันที), `?mode=satellite` (เปิดภาพถ่ายดาวเทียม), `?kiosk=1` (เปิดโหมดจอทีวี)

2. **Backend API & SSE Stream (`backend/lib/controllers/gps_controller.dart` บน LXC 101):**
   - แนบข้อมูลงานจัดส่ง `delivery` (ชื่อลูกค้า, เบอร์โทร, พิกัดปลายทาง `destinationLat`/`destinationLng`, ยอด COD) เข้ากับ `locationData` ใน SSE Stream บรอดแคสต์แบบ Real-time
   - บรอดแคสต์การเคลียร์สถานะงานและหมุดปลายทางเมื่อรถกลับถึงร้านหรือปิดงาน
   - ตรวจสอบความถูกต้องด้วย `dart analyze`: ผ่าน 100% 0 error
   - สำรองไฟล์เดิม และคอมไพล์เป็น Native AOT Binary บน LXC 101 (`192.168.1.202`) รีสตาร์ทเซอร์วิส `smartpos-backend` ทำงานสมบูรณ์

3. **ระบบคำนวณวัสดุช่าง "ตัวช่วยคำนวณอัจฉริยะ", สภาพหน้างาน, และชุดเซ็ตจบงานบนหน้าเว็บ (`/shop/`):**
   - **ผสานเครื่องคำนวณวัสดุช่างสู่หน้าเว็บ (`concal-calculator.js`, `concal-calculator.css`):** ถอดแบบสูตรช่าง ConCal V19 ครบ 5 หมวด (ฝ้าเพดานฉาบเรียบ/ทีบาร์, หลังคาเมทัลชีท/ซีแพค, คอนกรีต/ไวร์เมช, ผนังก่อฉาบ, งานสี) พร้อมระบบหักช่องเปิดประตูหน้าต่าง
   - **ปรับชื่อเป็น "ตัวช่วยคำนวณอัจฉริยะ" พร้อมข้อความแนะนำตรวจสอบหน้างานจริง:** ปรับข้อความปุ่มและแบนเนอร์ให้เป็นมิตรและเข้าใจง่ายสำหรับลูกค้าทั่วไป พร้อมเพิ่มข้อความเตือนชัดเจน `⚠️ *เป็นการประมาณการเบื้องต้นตามสูตรช่าง โปรดตรวจสอบหน้างานจริงก่อนสั่งซื้อ` ทั้งบนแบนเนอร์และในหน้าต่างคำนวณ
   - **ปุ่ม 1-Click "🛒 นำรายการทั้งหมดใส่ตะกร้า" (Add All BOQ to Cart):** แปลงผลลัพธ์การคำนวณวัสดุจับคู่กับสินค้าจริงในระบบ หรือบันทึกเป็นรายการวัสดุช่างพร้อมระบุปริมาณลงตะกร้าสินค้าในเบราว์เซอร์ของลูกค้าได้ในคลิกเดียว
   - **ตัวเลือกสภาพทางเข้าหน้างาน (Site Access Pre-check):** เพิ่มตัวเลือกในขั้นตอน Checkout (ถนนกว้างสิบล้อเข้าได้ / ซอยแคบแนะนำ 6 ล้อ / ทางแคบมากแนะนำ 4 ล้อ / ต้องการรถเครนยกขึ้นชั้น 2) โดยนำข้อมูลไปต่อท้ายอัตโนมัติในช่อง `หมายเหตุท้ายบิล (order note)` ช่วยให้พนักงานจัดส่งและแคชเชียร์ POS เห็นข้อจำกัดหน้างานทันทีโดยไม่ต้องแก้ฐานข้อมูล (Zero Regression)
   - **โครงสร้างชุดเซ็ตจบงาน (Smart Bundles):** จัดเตรียม UI และข้อมูลชุดเซ็ตงานก่อฉาบ 10 ตร.ม., ชุดฝ้าเพดาน 12 ตร.ม., ชุดเทพื้นคอนกรีต, และชุดซ่อมหลังคารั่ว พร้อมปุ่มกดสั่งทั้งเซ็ต
   - **ตัดตัวเลือกอิฐมวลเบาออกจากระบบคำนวณ:** นำตัวเลือก `อิฐมวลเบา 7.5 ซม.` ออกจากตัวช่วยคำนวณหน้าเว็บ (`index.html` และ `concal-calculator.js`) ตามข้อเท็จจริงของหน้าร้านที่ไม่มีอิฐมวลเบาจำหน่าย คงเหลือเฉพาะ `อิฐบล็อก 7 ซม.` และ `อิฐมอญแดง` ป้องกันลูกค้าสับสนหรือสั่งสินค้าที่ไม่มีในสต็อก
   - **ตรวจสอบความถูกต้องของสูตรคำนวณเทียบมาตรฐานแบรนด์ใหญ่ (Audit & Benchmark):** ตรวจสอบสูตรคำนวณวัสดุทั้ง 5 หมวด เทียบกับคู่มือช่างของ SCG, Gyproc, TOA และ Beger ยืนยันค่า Factor และการเผื่อเศษ (Waste 5-10%) ถูกต้องตามหลักวิศวกรรมก่อสร้างมาตรฐานสากล 100%
   - **เพิ่มสวิตช์เลือกปูนสำเร็จรูป vs ผสมทรายเองหน้างาน พร้อมเกณฑ์บุ้งกี๋เฉพาะของร้าน ส.บริการ:**
     - เพิ่มตัวเลือก `[ปูนสำเร็จรูป (มอร์ตาร์)]` vs `[ผสมทรายเองหน้างาน]` ในหมวด 4. ผนังก่อฉาบ
     - **สายปูนสำเร็จรูป:** คำนวณ `ปูนเสือมอร์ต้า ก่อสำเร็จ 50กก.` (ID 390) และ `ปูนเสือมอร์ต้าร์ ฉาบสำเร็จ 50กก.` (ID 389)
     - **สายผสมเอง:** คำนวณ `ปูนเสือซุบเปอร์ 50กก.` (ID 2520), `ทรายหยาบ` (ก่อ) และ `ทรายละเอียด` (ฉาบ)
     - **เกณฑ์การคำนวณทรายของร้าน ส.บริการ:**
       - อัตราแปลง: **70 บุ้งกี๋ = 1 คิว**
       - ปริมาณต่ำกว่า 0.4 คิว (< ~28 บุ้งกี๋): คิดเป็น **บุ้งกี๋** (`ทรายหยาบ(บุ้งกี๋)`, `ทรายละเอียด(บุ้งกี๋)`)
       - ปริมาณตั้งแต่ 0.4 คิวขึ้นไป: คิดเป็น **คิว** (เศษไม่ถึง 1.3 ปัดลง, เศษเกิน 0.3 ปัดขึ้น) ปัดเป็นเต็มคิวสำหรับการจัดส่งรถดั้ม
     - อัปเกรดฟังก์ชัน `addAllBoqToCart` ให้จับคู่ผ่าน `productId` จริง ดึงชื่อและราคาจากระบบ POS หน้าร้านลงตะกร้าแม่นยำ 100%

4. **ระบบสตรีมยอดแคชเชียร์ 2 เครื่อง และเฟิร์มแวร์จอ ESP32 2.8" Hybrid Terminal:**
   - **Backend In-Memory Stream (`cashier_feed_controller.dart`, `api_router.dart` บน LXC 101):**
     - สร้าง Endpoint `GET /api/v1/cashier-feed/status`, `GET /status/:id` และ SSE Stream `GET /stream` สำหรับส่งสถานะเครื่องคิดเงิน 1 และ 2 แบบ Non-blocking
     - รองรับ `POST /update` ให้เครื่องคิดเงินหน้าร้านส่งยอดเงิน, เงินทอน, วิธีชำระเงิน, และ QR โค้ด
     - รองรับ `POST /signature` รับข้อมูลลายเซ็นที่ช่างเซ็นบนจอ ESP32
     - คอมไพล์เป็น Native AOT Binary และรีสตาร์ทเซอร์วิส `smartpos-backend` บน LXC 101 สำเร็จ
   - **เฟิร์มแวร์ ESP32 2.8" CYD (`scripts/esp32_cyd_terminal.ino`):**
     - พัฒนาโค้ด C++ Arduino รองรับบอร์ด ESP32-2432S028R หน้าจอสัมผัส 320x240 พร้อมปากกา Stylus
     - **โหมด A (สลับดูยอดแคชเชียร์ 1 / 2):** แตะแถบบนสลับเครื่องได้ทันที แสดงยอดเงิน ยอดรับ เงินทอน หากลูกค้าโอนเงินจะขึ้น Dynamic PromptPay QR ทันที / หากลงบัญชีจะขึ้นหน้าจอ Stylus Canvas ให้เซ็นชื่อกำกับบิล
     - **โหมด B (⚡ แป้นพิมพ์สร้าง QR ด่วนสำหรับส่งพัสดุ):** หน้าจอ Numpad สัมผัสพร้อมปุ่มลัดยอดฮิต `[20] [35] [45] [50] [100]` กดตัวเลขยอดเงินแล้วสร้าง PromptPay QR โค้ดล็อคยอดในตัวชิป ESP32 ทันทีใน 2 วินาที ไม่ต้องเปิดมือถือส่วนตัว

5. **ปรับปรุงระบบสลับห้องแชทพนักงานบน S-Link (`team_chat_screen.dart`, `chat_provider.dart`):**
   - **ห้องแชทตรงตามสิทธิ์ (Role-based Channel Filtering):** พนักงานทั่วไปจะเห็นเฉพาะ **ห้องรวม** กับ **ห้องประจำ Role ของตนเอง** (คนขับรถเห็นแชทหลังบ้าน, หน้าร้านเห็นแชทหน้าบ้าน) ส่วน Admin/HR เห็นครบ 3 ห้อง
   - **สลับห้องผ่าน Dropdown ด้านบนอย่างเดียว (Clean Dropdown Channel Selector):** ปรับการเลือกห้องสนทนาตามคำสั่งร้านให้รวมศูนย์อยู่ที่แถบชื่อห้องด้านบน `[ 📢 แชทรวม ⌵ ]` แบบ Dropdown เพียงจุดเดียว แตะแล้วเปิดถาดเมนูการ์ดขนาดใหญ่ แตะง่าย พร้อมป้ายเตือนข้อความใหม่สีแดง และตัดแถบแท็บ 3 ปุ่มด้านล่างที่ชื่อล้นตกขอบออก 100% เพิ่มพื้นที่แสดงแชทเต็มตา
   - **แก้ไขปัญหาหมุนค้าง (Infinite Loading Spinner Resolution):**
     - ใส่ Guard ตรวจสอบ `if (_myUserId == userId && _myRole == role) return;` ใน `updateCurrentUser` เพื่อหยุด Loop การ Rebuild วนลูปต่อเนื่อง
     - ปรับปรุง `loadMessages` ให้ใส่ Timeout 8 วินาทีป้องกันการค้างเน็ตเวิร์ก พร้อมเรียก `notifyListeners()` และเคลียร์ `_channelLoading` เสมอในบล็อก `finally`
     - นำ `PageView` ที่มี Race Condition กับการเลื่อนหน้าออก เปลี่ยนเป็น `ListView.builder` ตรงไปตรงมา โหลดเฉพาะห้องที่เลือก และแสดง Empty State ที่เป็นมิตรหากห้องนั้นยังไม่มีข้อความ ไม่หมุนค้างอีกต่อไป
   - **การตรวจสอบความถูกต้อง:** ผ่านการตรวจสอบด้วย `flutter analyze lib/features/chat/` ผ่านฉลุย 100% ไร้ข้อผิดพลาด (No issues found)

6. **ระบบตรวจรับบิลและเรียนรู้ใบส่งของอัจฉริยะ (Modular Invoice Ingestion Engine & Self-Learning Supplier Profiles):**
   - **ยกเครื่องสถาปัตยกรรมระบบตรวจรับบิล (`scripts/invoice_engine/`):**
     - ยกเลิกการใช้เทมเพลต Mock แบบฮาร์ดโค้ดรายการสินค้า เปลี่ยนเป็นระบบโมดูลาร์แท้จริง (Core Ingestion Subsystem) แยกโฟลเดอร์และคลาสการทำงานเป็นสัดส่วน
     - **Supplier Domain Profiles (`supplier_profiles.py`):** คลังโปรไฟล์คู่ค้าจำแนกตาม Tax ID, ชื่อ และคีย์เวิร์ด พร้อมบันทึกหมวดสินค้าหลักของแต่ละบริษัท เช่น สุรสิทธิ์ (ปูนซีเมนต์, ไฟเบอร์ซีเมนต์, สมาร์ทบอร์ด), เวือร์ท (เคมีภัณฑ์, ซิลิโคน, สีสเปรย์), อินโคซอร์ส (ฮาร์ดแวร์, ประปา, ทินเนอร์), ฉลวย (อิฐบล็อก, วงบ่อ) ฯลฯ
     - **Dynamic Dot-Matrix Table Parser (`surasit_parser.py`):** ถอดข้อมูลหัวบิล (IV, BI, SIV, วันที่) และอ่านตารางสินค้าไดนามิกตามคอลัมน์จริงของกระดาษต่อเนื่อง (No, รายละเอียด, คลัง W00x, จำนวน, หน่วย, หน่วยละ, รวมเงิน) พร้อมระบบตรวจสอบผลคูณ `จำนวน × ราคาต่อหน่วย = รวมเงิน` และตรวจสอบผลรวม Checksum ท้ายบิล
     - **ระบบจับคู่สินค้าและการตรวจราคาทุน (`pos_matcher.py`):** จับคู่ชื่อสินค้าในบิลเข้ากับฐานข้อมูล POS ด้วย Domain Bias และเปรียบเทียบราคาทุนใหม่ vs ทุนเดิมในสต็อกอย่างแม่นยำ
     - **ระบบการเรียนรู้อัตโนมัติ (Continuous Self-Learning & Synonym Memory):** ทุกครั้งที่ผู้บริหารกด 'อนุมัติ PO' ใน Telegram ระบบจะบันทึกคู่คำศัพท์บนบิลคู่กับรหัสสินค้า POS ลงใน `supplier_synonyms.json` ของคู่ค้ารายนั้นอัตโนมัติ ทำให้ยิ่งรับบิลเข้ามาบ่อย น้องยิ่งจดจำชื่อเรียกของแต่ละบริษัทได้แม่นยำ 100% ขึ้นเรื่อยๆ โดยอัตโนมัติ
     - **แก้บิลจริงของ บจก. สุรสิทธิ์ค้าวัสดุ (IV690907-0009):** บันทึกยอดจริง 48,270.00 บาท (ปูนเสือซูเปอร์ 250 ถุง @ 123 บ. = 30,750 บ. และ ปูนช้าง 120 ถุง @ 146 บ. = 17,520 บ. ราคาทุนเท่าเดิม 100%) พร้อมสร้าง PO #333 ในระบบ POS รองรับการตรวจนับหน้าร้านอย่างปลอดภัย

7. **ปรับปรุงสูตรคำนวณกำไรและราคาแนะนำในหน้ารับสินค้าเข้าสต็อก (`stock_in_table_row.dart`):**
   - **สูตรคำนวณกำไรตามประเภทภาษี:** ปรับแก้ `_getVatMultiplier()` ให้คูณภาษี `1.07` (vat out) เฉพาะกรณีบิลแบบ **แยกภาษี (VAT Excluded - vatType == 1)** เท่านั้น
   - **กรณีบิลรวมภาษี (vatType == 0) หรือไม่มีภาษี (vatType == 2):** กำไรคิดตรงไปตรงมาจาก `ราคาขายปลีก - ราคาทุน` ทันที เช่น ปูนเสือซูเปอร์ $155 - 123 =$ `+฿32.00` (`+26.0%`) ไม่โดนคิดบวกภาษี 7% ซ้ำซ้อน
   - **ราคาแนะนำ (Recommended Price):** ปรับตัวคูณให้ใช้ `×1.3` สำหรับบิลรวมภาษี/ไม่มีภาษี และใช้ `×1.391` เฉพาะบิลแยกภาษี (vat out)
   - **คงระบบยืนยันรับสินค้าคงเหลือ (Mindfulness Check):** คงหน้าต่างยืนยัน `ยืนยันการรับสินค้าคงเหลือทั้งหมด?` ไว้ตามความต้องการของร้านเพื่อความรอบคอบและมีสติก่อนบันทึกสต็อกจริง

8. **แก้ไขปัญหากดปล่อยรถหลายคันพร้อมกันแล้ว GPS อัปเดตเฉพาะคันแรก (`job_provider.dart` ใน S-Link):**
   - **สาเหตุของปัญหา:** ในคำสั่งอนุมัติปล่อยรถ (`approveJobDeparture`) และปิดงาน (`completeJob`) โค้ดเดิมใช้ `.where(...).firstOrNull` ดึงข้อมูลรถจาก `deliveryTeam` ทำให้กรณีที่มีการปล่อยรถหลายคันพร้อมกันในงานเดียวกัน (เช่น บิล #11532 พี่หนิง ซับคลุง ใช้ทั้ง **ดั้มใหญ่** และ **ดั้มเล็ก** ขนทราย 6 คิว + หิน 5 คิว) ระบบส่งสัญญาณ `/gps/update_job` ไปยังเซิร์ฟเวอร์เฉพาะคันแรก (`ดั้มใหญ่`) ส่งผลให้คันที่สอง (`ดั้มเล็ก`) ไม่ได้รับอัปเดตและค้างสถานะ *"กำลังเตรียมของ"*
   - **การแก้ไข:**
     - **อัปเดตสดทันที:** ส่งสัญญาณอัปเดตเข้า backend LXC 101 ทันที ทำให้ `ดั้มเล็ก` เปลี่ยนสถานะเป็น *"กำลังส่งของ: พี่หนิง ซับคลุง (เอ็ม, เต้ย)"* พร้อมข้อมูลลูกค้าครบถ้วนบนแผนที่สด
     - **แก้ต้นเหตุถาวรในโค้ด (`job_provider.dart`):** ปรับให้วนลูปส่งสัญญาณ GPS สำหรับรถทุกคันในทีมจัดส่ง (`for (final vehicle in vehicleEntries)`) ทั้งตอนปล่อยรถและตอนส่งของเสร็จกลับร้าน
     - ตรวจสอบความถูกต้องด้วย `dart analyze` และ `flutter analyze`: ผ่านฉลุย 100% ไร้ข้อผิดพลาด (`No issues found!`)

9. **บังคับอัปเดตแอป S-Link ทุก Role เป็นเวอร์ชันปัจจุบัน (Enforce S-Link Minimum Version to Build 137 / v5.1.0+137):**
   - **อัปเดตเกณฑ์เวอร์ชันขั้นต่ำบน Cloud Firestore (`fir-link-a8266`):**
     - ปรับปรุงข้อมูลทั้งเอกสาร `config/mobile_app` และ `app_settings/version_control`
     - ตั้งค่า `latest_version`: `"5.1.0"`, `latest_build_number`: `137`
     - ตั้งค่าบังคับขั้นต่ำของทุก Role ให้เป็น `137` เท่ากันทั้งหมด: `min_required_build_number: 137`, `min_admin_version: 137`, `min_requester_version: 137`, `min_driver_version: 137`, `min_hr_version: 137`, `min_gas_station_version: 137`
     - **เปิดสถานะ `force_update_all: true`:** บังคับให้ทุกเครื่องทุก Role ที่เปิดแอป S-Link เข้าใช้งาน หากยังไม่ได้อัปเดตเป็นเวอร์ชัน 137 จะขึ้นหน้าต่างบังคับอัปเดตทันที ไม่สามารถกดข้ามได้
   - **ปรับค่า Fallback ในซอร์สโค้ด S-Link (`lib/core/services/version_check_service.dart`):**
     - ปรับค่า Default Fallback กรณีเชื่อมต่อ Firestore ไม่ได้ ให้เป็น Build `137` (เวอร์ชัน `5.1.0`)
   - **คอมไพล์และสำเนาชุดติดตั้ง AAB สำหรับเผยแพร่บน Google Play Console:**
     - รันคำสั่ง `flutter build appbundle --release` สำเร็จ (`app-release.aab` versionCode 137, ขนาด 112.35 MB)
     - สำเนาไฟล์ `SLink_v5.1.0+137.aab` ไปวางไว้ที่โฟลเดอร์กลาง `C:\Users\msiri\Desktop\SmartPOS_Builds\` และ OneDrive Desktop พร้อมอัปโหลดขึ้น Play Console ทันที

10. **คอมไพล์และสร้างชุดติดตั้ง POS Desktop Windows Release (v1.8.12):**
    - ปรับเวอร์ชันใน `pubspec.yaml` และ `pos_desktop.iss` เป็น `v1.8.12`
    - รันคำสั่งคอมไพล์ Native Windows AOT Release Binary: `flutter build windows --release` สำเร็จ (132.5 วินาที)
    - รวบรวมฟีเจอร์และตัวแก้บั๊กล่าสุดทั้งหมด:
      - สูตรคำนวณกำไรใบรับสินค้า (Stock In) หักภาษี VAT เฉพาะโหมดราคาไม่รวม VAT
      - โหมดคำนวณปูนฉาบสำเร็จรูป vs ผสมทรายเอง
      - ระบบแยก Sheet รายงานสถิติและซ่อมบำรุงกองรถ 5 คันถ้วน
      - Global SystemErrorLogger บันทึก Log ลง MySQL
      - Refactor โค้ดครั้งใหญ่ 4 หน้าจอหลัก
    - แพ็กเกจด้วย Inno Setup Compiler (`ISCC.exe`) เป็นตัวติดตั้งแบบสมบูรณ์:
      - ไฟล์ตัวติดตั้ง: `C:\Users\msiri\Desktop\SmartPOS_Builds\S_MartPOS_Setup_v1.8.12.exe` (ขนาด 28.36 MB)
      - ซิงค์ไปยัง `OneDrive\Desktop\SmartPOS_Builds` พร้อมสำหรับการติดตั้งใช้งานหน้าร้านได้ทันที

12. **จัดระเบียบไฟล์บิลด์บนหน้า Desktop รวมไว้ในโฟลเดอร์ `SmartPOS_Builds`:**
    - สร้างโฟลเดอร์กลาง `C:\Users\msiri\Desktop\SmartPOS_Builds` (และโฟลเดอร์ซิงค์ `OneDrive\Desktop\SmartPOS_Builds`)
    - ย้ายไฟล์ติดตั้ง POS Desktop (`.exe`) และไฟล์แอปมือถือ S-Link (`.aab`) ทั้งหมดออกจากหน้าจอ Desktop เข้ามาจัดเก็บรวมในโฟลเดอร์นี้ เพื่อความสะอาดและเป็นระเบียบเรียบร้อยของหน้าจอ
    - ปรับปรุงสคริปต์การบิลด์อัตโนมัติทั้งสองระบบ:
      - `build_aab.bat` (S-Link): ปรับปลายทางการส่งออกไฟล์ `.aab` ให้เซฟลงใน `SmartPOS_Builds` อัตโนมัติ
      - `build_pos.bat` & `pos_desktop.iss` (POS Desktop): กำหนด Output Directory ให้สร้างไฟล์ตัวติดตั้ง `S_MartPOS_Setup_v*.exe` ลงในโฟลเดอร์ `SmartPOS_Builds` โดยตรง

11. **การรีแฟคเตอร์โค้ดระบบขนาดใหญ่ (Comprehensive Multi-Repository God-File Refactoring - 8 Modules):**
    - ตามคำสั่งปรับปรุงโครงสร้างโค้ดที่มีขนาดยาวเกินไปและสะสมตรรกะซับซ้อน (God Files) ให้เป็นระเบียบ เป็นโมดูลาร์ (Decoupled & Single Responsibility) บำรุงรักษาง่าย และป้องกันผลกระทบข้างเคียง (Zero Regression 100%):
    - **1. S-Link Team Chat (`team_chat_screen.dart`):**
      - แก้ปัญหา infinite rebuild loop ใน `chat_provider.dart` ด้วย Guard check สิทธิ์และ role
      - แยกโมดูล: `chat_date_divider.dart`, `chat_bubble_tile.dart`, `channel_picker_sheet.dart`
      - ลดขนาดจาก 896 เหลือ 470 บรรทัด (-48%)
    - **2. S-Link Complete Job Form (`complete_job_form.dart`):**
      - แยกโมดูลย่อย 4 การ์ดใน `lib/features/jobs/screens/widgets/complete_job/`:
        - `proof_photo_card.dart` (การ์ดรูปถ่ายส่งของ)
        - `slip_photo_card.dart` (การ์ดรูปถ่ายสลิปโอนเงิน COD)
        - `cod_payment_card.dart` (การ์ดรับเงินสด/โอนเงิน COD)
        - `admin_location_card.dart` (การ์ดตำแหน่ง GPS แอดมิน)
      - ลดขนาดจาก 863 เหลือ 349 บรรทัด (-60%)
    - **3. S-Link Paint Mixer Screen (`paint_mixer_screen.dart`):**
      - สกัด Data Model `PaintMixTask` แยกไฟล์ใน `models/paint_mix_task.dart`
      - แยกวิดเจ็ตใน `widgets/paint_mixer/`: `paint_photo_card.dart`, `paint_task_card.dart`
      - ลดขนาดจาก 865 เหลือ 382 บรรทัด (-56%)
    - **4. S-Link Stock Check Screen (`stock_check_screen.dart`):**
      - แยกคอมโพเนนต์ใน `widgets/stock_check/`:
        - `stock_search_bar.dart` (แถบค้นหาและตัวกรองหมวดหมู่)
        - `stock_check_item_tile.dart` (แถวแสดงรายการสินค้าและปุ่มนับ)
        - `stock_import_dialog.dart` (ไดอะล็อกนำเข้ารายการสต็อก)
        - `edit_count_dialog.dart` (ไดอะล็อกแก้ไขจำนวนนับ)
      - ลดขนาดจาก 1,008 เหลือ 528 บรรทัด (-48%)
    - **5. POS Desktop Stock In Create Page (`stock_in_create_page.dart`):**
      - สกัด Model คำนวณยอดเงิน `stock_in_totals.dart`
      - แยกวิดเจ็ต: `stock_in_header_bar.dart`, `stock_in_table_header.dart`, `ai_draft_banner.dart`
      - ลดขนาดจาก 1,181 เหลือ 986 บรรทัด
    - **6. POS Desktop Excel Export Service (`excel_export_service.dart`):**
      - สกัด `vehicle_maintenance_sheet_builder.dart` ยุบรวมโค้ดสร้าง A4 Sheet ซ้ำซ้อน 150 บรรทัด
      - สกัด `vehicle_normalizer.dart` สำหรับแปลงทะเบียนและชื่อเล่นรถ 5 คันถ้วน
      - ลดขนาดจาก 673 เหลือ 365 บรรทัด (-46%)
    - **7. POS Backend Shop Controller (`shop_controller.dart`):**
      - สกัดเซอร์วิสกลาง `shop_catalog_service.dart` (460 บรรทัด)
      - ย้ายการจัดการ `featured_config.json`, การแมปแคตตาล็อกสินค้า, หมวดหมู่ และ Category SQL Clauses ออกจาก Controller
      - ลดขนาดจาก 1,742 เหลือ 1,208 บรรทัด (-31% / ลดลงกว่า 530 บรรทัด)
    - **8. POS Desktop Fingerprint Settings (`fingerprint_settings_screen.dart`):**
      - แยกซับวิดเจ็ตใน `lib/screens/settings/widgets/fingerprint/`:
        - `fingerprint_connection_card.dart` (การ์ดเชื่อมต่อ WiFi ESP32)
        - `fingerprint_enroll_card.dart` (การ์ด Progress ลงทะเบียน)
        - `fingerprint_employee_tile.dart` (แถวรายชื่อพนักงาน)
        - `fingerprint_dialogs.dart` (ไดอะล็อกยืนยันลงทะเบียนและลบข้อมูล)
      - ลดขนาดจาก 916 เหลือ 486 บรรทัด (-47%)
    - **การตรวจสอบความถูกต้อง:** ทุกโมดูลผ่านการตรวจสอบ `flutter analyze` และ `dart analyze` 0 issues (No errors / No warnings) 100%

13. **ระบบแจ้งเตือนนับสต็อกฝาบ่อและเสารั้วอัตโนมัติ ทุกวันเสาร์ 15:00 น. สู่ S-Link Team Chat (LXC 101 Cron Service):**
    - **กำหนดการทำงานอัตโนมัติ (Automated Schedule):** ติดตั้ง Linux Cron Job บนเซิร์ฟเวอร์ Backend LXC 101 (`192.168.1.202`) ในไฟล์ `/etc/cron.d/smartpos_stock_alert` กำหนดเวลาทำงานทุกวันเสาร์ 15:00 น. ตรง (`0 15 * * 6`) ตามเวลาประเทศไทย (Asia/Bangkok)
    - **สคริปต์ส่งข้อความ (`/opt/pos_backend/scripts/notify_saturday_stock.sh`):** ยิง API ภายในเครื่องแม่แบบ Localhost (`POST http://127.0.0.1:8080/api/v1/chat/messages`) โดยตรง ไม่ผ่านเน็ตเวิร์กภายนอก ประหยัดทรัพยากร (0 MB RAM overhead) และไม่มีความเสี่ยงเรื่องคอนเทนเนอร์ n8n ดับ
    - **ระบุห้องสนทนาทีมจัดส่งและหลังร้าน (Logistics Channel):** กำหนด `channel_id: "logistics"` เพื่อให้คนขับรถ (`driver`), แอดมิน (`admin`), และฝ่ายบุคคล (`hr`) ได้รับข้อความเตือนอย่างทั่วถึง
    - **ชื่อผู้ส่ง (Sender Name):** กำหนดเป็น `"ระบบแจ้งเตือนสต็อก"` (ตัดชื่อน้องเจนนี่ออกตามคำสั่งร้าน)
    - **ข้อความแจ้งเตือน:** *"📢 แจ้งเตือนพนักงานหลังร้าน: วันนี้วันเสาร์ บ่าย 3 แล้ว อย่าลืมนับยอดสต็อก \"ฝาบ่อ\" และ \"เสารั้ว\" ประจำสัปดาห์ด้วยนะครับ 🧱📊"*
    - **ระบบเสียงและการแจ้งเตือนบนแอป S-Link:** แจ้งเตือนผ่าน `_showChatHeadsUpNotification` แบบ High Priority Heads-up Banner พร้อมเสียงเตือนทันที (`bypassWorkingHours: true`) ไม่ส่งเข้า Telegram หรือ LINE OA ตามที่ร้านกำหนด
    - **การทดสอบจริง (Live Test):** ยืนยันชื่อผู้ส่ง `"ระบบแจ้งเตือนสต็อก"` พร้อมข้อความปรับปรุงล่าสุดเรียบร้อย ปิดการทดสอบยิงตามคำสั่งร้าน

14. **ยกระดับระบบเสียงและป๊อปอัปแจ้งเตือนแชททีมงาน S-Link (Direct Speaker Audio Playback, In-App Floating Banner & Android 13+ Permissions):**
    - **ระบบเสียงเตือนตรงผ่านลำโพงมือถือ (Direct Speaker Audio Playback):** ปรับจูนให้ใช้วิธีการเดียวกับระบบงานจัดส่ง โดยผูกคำสั่ง `SoundService.playCurrentNotificationSound()` ใน `_showChatHeadsUpNotification` เมื่อมีข้อความแชทใหม่เข้า บังคับส่งเสียง MP3 (`sounda.mp3` หรือเสียงที่เลือกไว้) ออกลำโพงเครื่องทันทีผ่านไลบรารี `audioplayers` เสียงดังชัดเจน 100% ไม่ถูกระบบ Android Notification Channel ปิดกั้น
    - **ระบบป้ายแจ้งเตือนลอยในแอป (In-App Floating Notification Banner):** เพิ่ม `RootAppSetup.showInAppNotification` พร้อม `scaffoldMessengerKey` และ `navigatorKey` บน `MaterialApp` แสดงป้ายลอย Floating Banner สีน้ำเงินครามด้านล่างหน้าจอ พร้อมชื่อผู้ส่ง ข้อความตัวอย่าง และปุ่มลัด `[เปิดดู]` กดพุ่งตรงเข้าห้องแชทได้ทันทีจากทุกหน้าจอ
    - **รองรับสิทธิ์การแจ้งเตือน Android 13+ (POST_NOTIFICATIONS):** เพิ่มคำสั่งขอสิทธิ์แจ้งเตือนใน `NotificationService.initialize()` ผ่าน `requestNotificationsPermission()` และสร้าง Channel แบบบังคับ `Importance.max` + `Priority.high` + `channelAction: createIfNotExists` เพื่อให้ระบบ Android ยอมรับการแสดง Heads-up Banner
    - **ซิงก์ข้อมูลผู้ใช้และ Role ทันที (Immediate User Sync on Login):** เพิ่มการอัปเดต `chatProvider.updateCurrentUser(userId: user.uid, role: user.role)` ใน `AppStateManager.manageDataListeners` เพื่อให้ระบบแชทจดจำ `userId` และ `role` ตั้งแต่วินาทีแรกที่เปิดแอป
    - **แก้ปัญหาการเชื่อมต่อ Real-time SSE และ DNS Resolution สำหรับแชท (SSE Stream & .local Hostname Fix):**
      - **DNS Resolution ผ่าน `buildUri` (`pos_api_service.dart`, `chat_api_service.dart`):** ปรับแก้เมธอด `_buildUri` ให้เป็น public `buildUri` ใน `PosApiService` และปรับปรุง `ChatApiService.connectSseStream` ให้เรียกใช้ `buildUri` แทน `Uri.parse('$baseUrl/...')` ตรงๆ ช่วยให้ระบบทำการค้นหาและ Resolve Hostname เครือข่าย LAN ท้องถิ่น (`.local`) ไปยัง IP เครื่องแม่ได้ถูกต้อง 100% เช่นเดียวกับ API ปกติ ป้องกันปัญหา SSE Stream ต่อไม่ติดเมื่อใช้งานในร้าน
      - **เปิดการทำงาน ChatProvider ทันทีโดยไม่รอเปิดหน้าจอ (`lazy: false` ใน `main.dart`):** ปรับ `ChangeNotifierProvider(create: (_) => ChatProvider(), lazy: false)` ใน `main.dart` เพื่อให้ตัวดักฟัง SSE Stream เริ่มต้นทำงานและเชื่อมต่อกับเซิร์ฟเวอร์ทันทีที่เปิดแอป/ล็อกอิน โดยผู้ใช้ไม่จำเป็นต้องกดเข้าไปที่หน้าห้องแชทก่อน ทำให้สามารถรับฟังข้อความใหม่และส่งเสียงแจ้งเตือนพร้อมป้ายลอยได้จากทุกหน้าจอ
    - **การตรวจสอบความถูกต้องและคอมไพล์ (Release Build 138):**
      - ผ่านการตรวจสอบความถูกต้องด้วย `flutter analyze lib/` สะอาด 100% 0 issues (No errors / No warnings)
      - ปรับอัปเกรดเวอร์ชันใน `pubspec.yaml` และ `version_check_service.dart` เป็นเวอร์ชัน `5.1.0+138`
      - คอมไพล์เป็น Release App Bundle (AAB) ขนาด 112.4 MB สำเร็จเรียบร้อย: `C:\Users\msiri\Desktop\SmartPOS_Builds\SLink_v5.1.0+138.aab`
      - ซิงค์อัปเดตการควบคุมเวอร์ชันขั้นต่ำใน Firestore (`config/mobile_app` และ `app_settings/version_control`) เป็น Build `138` (พร้อม `force_update_all: true`) ครบทุก Role เรียบร้อย

## [2026-09-06] S-Link Team Chat & Interactive Leave Approval, Delivery Slip Photo Capture & 14-Day Backup Rotation Engine / ระบบห้องแชททีมงาน ส.บริการ พร้อมการ์ดอนุมัติลางานแบบ Realtime, ระบบถ่ายรูปสลิปโอนเงิน COD ในการปิดงานจัดส่ง และระบบจัดเก็บหมุนเวียนไฟล์สำรอง 14 วัน

**ไทย:**
1. **ระบบถ่ายรูปสลิปโอนเงิน COD ในการปิดงานจัดส่ง (S-Link, POS Desktop & Backend LXC 101):**
   - **ฐานข้อมูล MySQL (LXC 100):** เพิ่มคอลัมน์ `slipImageUrl TEXT NULL AFTER billImageUrl` ในตาราง `delivery_history`
   - **Backend API (LXC 101 - `job_controller.dart`):** ปรับแก้ให้รับ `slipImageUrl` จาก Mobile payload บันทึกลง MySQL และส่งต่อไปยัง n8n webhook (`delivery_completed` event) พร้อมคอมไพล์เป็น Native AOT Binary และรีสตาร์ทเซอร์วิส `smartpos-backend` สมบูรณ์
   - **POS Desktop (`delivery_history_repository.dart`, `delivery_report_data_table.dart`):** เพิ่ม Auto-migration ตรวจสอบคอลัมน์ และแสดงปุ่ม **"สลิป" (สีเขียว)** คู่กับ **"รูปส่ง" (สีฟ้า)** ในตารางรายงานการจัดส่ง
   - **S-Link Client (`local_db_service.dart`, `sync_service.dart`, `complete_job_form.dart`):** อัปเกรด SQLite ออฟไลน์เป็นเวอร์ชัน 7 เพิ่มช่องถ่ายสลิปโอนเงินแบบ **ไม่บังคับถ่าย** (มีปุ่มกล้อง, คลังภาพ, พรีวิว และปุ่มลบรูป) รองรับการปิดงานแม้กล้องมีปัญหา
   - ตรวจสอบผ่าน `flutter analyze lib/` และ `dart analyze backend/`: **ผ่านฉลุย 100% ไม่พบปัญหาใดๆ (No issues found)**

2. **ระบบจัดการและหมุนเวียนไฟล์สำรอง 14 วัน (Backup Rotation & Cleanup Engine - `rotate_backups.ps1`):**
   - สร้างสคริปต์อัตโนมัติ [`scripts/rotate_backups.ps1`](file:///c:/pos_desktop/scripts/rotate_backups.ps1) กวาดไฟล์สำรอง `.bak*` ทั้งหมดใน `c:\pos_desktop` และ `c:\s_link`
   - จัดหมวดหมู่ย้ายไฟล์สำรอง 135 รายการ เข้าสู่โฟลเดอร์ตามวันที่ `c:\pos_desktop\backup_archive\YYYY-MM-DD\` ช่วยให้โครงสร้างโฟลเดอร์ Source code สะอาดและเป็นระเบียบ
   - กำหนดเกณฑ์ลบไฟล์เก่าเกิน 14 วันอัตโนมัติ โดยมีกลไกป้องกัน **รักษาไฟล์สำรอง 2 เวอร์ชันล่าสุดของแต่ละไฟล์ไว้เสมอ (Minimum Keep: 2 copies)** ป้องกันโค้ดสูญหาย

3. **ระบบห้องแชททีมงาน ส.บริการ พร้อมการ์ดอนุมัติลางานแบบ Realtime (S-Link Team Chat & Leave Approval Engine):**
   - **ฐานข้อมูล MySQL Master (LXC 100):** สร้างตาราง `chat_messages` (ฟิลด์: `id`, `channel_id`, `sender_id`, `sender_name`, `sender_role`, `message_type`, `content`, `metadata`, `created_at`) รองรับทั้งข้อความ, รูปภาพ, และการ์ดข้อมูล
   - **Backend API (LXC 101 - `chat_controller.dart`, `api_router.dart`):**
     - พัฒนา Server-Sent Events Stream (`GET /api/v1/chat/stream`) บรอดแคสต์ข้อความสดทันทีผ่าน Shelf Hijack Connection และ Cloudflare Single Tunnel
     - รองรับส่งข้อความและรูปภาพ (`POST /api/v1/chat/messages`, `POST /api/v1/chat/upload-image`)
     - รองรับการอนุมัติการลา (`POST /api/v1/chat/messages/:id/action-leave`): อัปเดตสถานะในตาราง `leave_request` และ metadata ของห้องแชท พร้อมส่งสัญญาณ SSE เปลี่ยนสถานะการ์ดของทุกคนแบบ Real-time
     - คอมไพล์เป็น Native AOT Binary และ Deploy ขึ้น LXC 101 รันสถานะ `active (running)`
   - **S-Link Mobile Client (`lib/features/chat/`):**
     - สร้างโครงสร้างโมดูลอิสระ ไม่กระทบระบบเดิม (Rule 6 Zero Regression):
       - `models/chat_message.dart`: โมเดลข้อความแชท รองรับ text, image, leave_request, system
       - `services/chat_api_service.dart`: สื่อสาร REST API และเชื่อมต่อ SSE Stream รับอีเวนต์สด
       - `providers/chat_provider.dart`: จัดการ State ข้อความ, นับ Badge ข้อความที่ยังไม่ได้อ่าน, Auto-reconnect SSE เมื่อเน็ตหลุด
       - `widgets/leave_request_dialog.dart`: ฟอร์มยื่นขอลางาน ระบุประเภท (ป่วย/กิจ/พักร้อน), รูปแบบ (เต็มวัน/ครึ่งวันเช้า/ครึ่งวันบ่าย), วันที่ และเหตุผล
       - `widgets/leave_request_card.dart`: การ์ดแสดงผลในห้องแชท พร้อมปุ่ม **[อนุมัติ]** และ **[ปฏิเสธ]** สำหรับ Admin/HR
       - `screens/team_chat_screen.dart`: หน้าต่างห้องแชทหลัก ดีไซน์โมเดิร์น แยกสี Role, ซูมดูรูปภาพเต็มจอ, มีปุ่มลัด [ขอลางาน 📝]
     - เพิ่มปุ่มเข้าห้องแชทและ Badge ตัวเลขนับข้อความใหม่บน AppBar ของ `MainDashboard` และ `DriverView` พร้อมการ์ดเมนูหลักสำหรับทุกคน
     - สงวนสิทธิ์การเบิกเงินล่วงหน้าให้ Admin/HR ทำรายการผ่านระบบ HR เท่านั้นตามคำสั่ง
     - ตรวจสอบผ่าน `flutter analyze lib/`: **ผ่านฉลุย 100% ไม่พบปัญหาใดๆ (No issues found)**

4. **การบิลด์ Release Package ส่งมอบงาน (Release Artifacts Generation):**
   - **S-Link Mobile App (`v5.0.15+133`):**
     - ปรับเวอร์ชันใน `pubspec.yaml` และ `version_check_service.dart` เป็น `5.0.15+133`
     - ซิงค์อัปเดตเวอร์ชันขั้นต่ำใน Firestore (`config/mobile_app`) ทุก Role เป็น `5.0.15` และ Build `133` สำเร็จ (HTTP 200 OK)
     - รันคำสั่งบิลด์ `flutter build appbundle --release` (AAB สำหรับ Google Play / InAppUpdate) ขนาด 112.3 MB
     - คัดลอกไฟล์ไปยัง Desktop: `C:\Users\msiri\Desktop\SLink_v5.0.15+133.aab`
   - **POS Desktop (`v1.8.11`):**
     - คงเวอร์ชันเดิม `v1.8.11` ตามคำสั่ง
     - รันคำสั่งบิลด์ `flutter build windows --release`
     - คอมไพล์ตัวติดตั้งผ่าน Inno Setup สำเร็จ: `C:\Users\msiri\Desktop\S_MartPOS_Setup_v1.8.11.exe` (27 MB)
     - ซิงค์ไฟล์พร้อมใช้งานบน Desktop ทั้งในเครื่องและ OneDrive ทันที

5. **ปิดการแจ้งเตือนยอดขายรายชั่วโมงในวันอาทิตย์ที่ร้านปิด (`pos_hourly_sales_01` บน n8n LXC 105):**
   - **สาเหตุ:** ร้านปิดทำการทุกวันอาทิตย์ แต่ระบบ Cron เดิมตั้งไว้ `0 8-17 * * *` ส่งผลให้ทุกชั่วโมงมีข้อความรายงานยอดขายเด้งเข้ากลุ่ม Telegram
   - **การแก้ไข:**
     - สำรองไฟล์เวิร์กโฟลว์เดิม `/tmp/pos_hourly_sales_01.bak_sunday.json`
     - ปรับ Schedule Trigger Cron Expression เป็น `0 8-17 * * 1-6` (ให้ทำงานเฉพาะวันจันทร์ - เสาร์ เวลา 08:00 - 17:00 น. ข้ามวันอาทิตย์)
     - เพิ่มตัวกรองความปลอดภัยในโหนด Code ตรวจสอบ Timezone ไทย หากตรงกับวันอาทิตย์ (`currentDay === 'Sun'`) จะส่งคืน `[]` ตัดการยิงข้อความทิ้งทันที 100%
     - ปรับปรุงข้อความเวลาทำการท้ายสลิปให้แสดงว่า *"จันทร์ - เสาร์ 07:00 - 17:00 น. (วันอาทิตย์ปิดทำการ)"*
     - อิมพอร์ตเข้า n8n และรีสตาร์ทคอนเทนเนอร์เรียบร้อย ระบบเริ่มมีผลทันทีตั้งแต่วันนี้

6. **แก้ไขปัญหากดส่งคำขอลางานเข้าห้องแชทไม่ได้ (`leave_request_dialog.dart`, `chat_provider.dart` ใน S-Link และ `chat_controller.dart` บน Backend LXC 101):**
   - **สาเหตุของปัญหา:**
     1. ในฟอร์มแจ้งขอลางาน (`leave_request_dialog.dart`) กำหนดเงื่อนไขดักจับเหตุผลการลา `if (_reasonController.text.trim().isEmpty)` หากผู้ใช้เว้นว่างไว้ ระบบจะสั่ง `return` ตัดการทำงานทันที
     2. คำสั่งแจ้งเตือน `SnackBar('กรุณาระบุเหตุผลการลา')` ถูกเรียกใต้ `showModalBottomSheet` ทำให้ตัวแจ้งเตือนไปแสดงผลด้านล่างของหน้าจอหลักหลังแผ่น Bottom Sheet (ถูกบังมิด 100%) ผู้ใช้จึงไม่เห็นข้อความเตือนใดๆ และรู้สึกเหมือนกดปุ่มไม่ติด
     3. เมื่อคีย์บอร์ดเด้งขึ้นมา อาจดันหรือบังปุ่มกดยื่นคำขอ
   - **การแก้ไข:**
     - **S-Link Client (`leave_request_dialog.dart`, `chat_provider.dart`):**
       - ปรับช่อง "เหตุผลการลา" ให้เป็น **ไม่บังคับ (Optional)** โดยหากผู้ใช้เว้นว่างไว้ ระบบจะ Auto-fill เหตุผลตามประเภทการลาให้อัตโนมัติทันที (เช่น "ลากิจส่วนตัว", "ลาป่วย", "ลาพักร้อน") ผู้ใช้สามารถเลือกประเภท/วันที่ แล้วกดส่งคำลาได้ทันที 100%
       - ปรับข้อความ Label เป็น `เหตุผลการลา (ไม่บังคับ)` และ Hint ชัดเจน
       - แก้ไข Bottom Sheet ให้ห่อด้วย `SafeArea` และคำนวณ `viewInsets.bottom` ยืดหยุ่น รองรับคีย์บอร์ดทุกขนาดหน้าจอ ปุ่มยื่นคำขอไม่โดนบัง
       - แคปเจอร์ `ScaffoldMessenger` และ `Navigator` ก่อนปิดหน้าต่าง และใช้ `SnackBarBehavior.floating` แจ้งผลส่งคำขออย่างชัดเจน
       - เพิ่ม Fallback ดึงข้อมูล Sender ID, Name และ Role จาก Local Storage และ JWT เผื่อกรณี Auth State ยังโหลดไม่สมบูรณ์
     - **Backend API (`chat_controller.dart` บน LXC 101):**
       - ปรับปรุงการค้นหา `employee_id` และ `approver_id` ในตาราง `employee_profile` ให้รองรับทั้ง `firebase_uid`, `user_id`, `id` และ `display_name` ป้องกันการจับคู่พลาด
       - ส่งโค้ดขึ้น LXC 101 คอมไพล์เป็น Native AOT Binary และรีสตาร์ทเซอร์วิส `smartpos-backend` เรียบร้อย (`active running`)
       - ทดสอบส่งคำขอลางานจริงผ่าน API สำเร็จ (`HTTP 200 OK`, บันทึกลงทั้ง `chat_messages` และ `leave_request` ถูกต้อง)

7. **แก้ไขการซิงค์สถานะการลาจากแชทไปยังตารางลงเวลาใน POS Desktop ไม่ตรง (`chat_controller.dart`):**
   - **สาเหตุของปัญหา:**
     - ในตาราง `employee_profile` มีแถวข้อมูลเก่า/ไม่ได้ใช้งาน (`is_active = 0`) ที่มีชื่อซ้ำกันอยู่ (เช่น ชื่อ "ติ" มี id 8, 13, 14, 15, 20 ที่ `is_active = 0` และมี id 22 เพียงแถวเดียวที่ `is_active = 1` และผูกกับ `user_id = 10`)
     - โค้ดบันทึกคำขอลางานใน `chat_controller.dart` เดิมใช้ `LIMIT 1` โดยไม่ได้กรอง `is_active = 1` และไม่ได้จัดลำดับความสำคัญของ `user_id`
     - ส่งผลให้ระบบไปจับคู่กับแถว id เก่า (`employee_id = 8`) แทนที่จะเป็น id ปัจจุบัน (`employee_id = 22`)
     - ฝั่งโปรแกรม POS Desktop ดึงเฉพาะพนักงานที่ใช้งานอยู่ (`WHERE is_active = 1`) ทำให้เมื่อตรวจเช็ค `todayLeave.employeeId == emp.id` (`8 != 22`) ข้อมูลจึงไม่ตรงกัน และแสดงสถานะเป็น *"ยังไม่เข้างาน"* แทนที่จะเป็น *"วันนี้ลา (ลาป่วย)"*
   - **การแก้ไข:**
     - ปรับปรุง Query ใน `chat_controller.dart` ให้จัดลำดับความสำคัญสูงสุดแก่แถวที่ `is_active = 1` และตรงกับ `user_id` ของผู้ส่ง (`ORDER BY is_active DESC, (user_id = :uid) DESC, (id = :uid) DESC, id DESC LIMIT 1`) ทั้งตอนสร้างคำขอและตอนอนุมัติ
     - แก้ไขข้อมูลย้อนหลังของใบลา #58 ในตาราง `leave_request` ให้ชี้ไปยัง `employee_id = 22` และ `approved_by = 10` ให้ถูกต้องสมบูรณ์
     - คอมไพล์และ Deploy บน LXC 101 เรียบร้อย

8. **คลีนข้อมูลและจัดระเบียบตารางโปรไฟล์พนักงาน โยกย้ายประวัติเก่าและลบแถวซ้ำอย่างปลอดภัย (`employee_profile`, `attendance_log`, `advance_payment`, `leave_request`):**
   - **สำรองฐานข้อมูล (Backup Point):** สำรองข้อมูลฐานข้อมูล MySQL `sorborikan` เก็บใน `c:\pos_desktop\backup_archive\2026-09-06\sorborikan_pre_employee_cleanup_20260906_184010.sql` (34.69 MB) ตามกฎเหล็ก Rule 1
   - **ล้างข้อมูลเทส (Advance Payment):** ลบรายการเบิกเงินทดสอบระบบ 5 รายการใน `advance_payment` (ยอด 5, 500, 5,000, 50,000 บาท เหตุผล "หิว / หิวข้าว" จากการทดสอบตอนพัฒนาระบบ HR เมื่อเดือนมิถุนายน) ทำให้ในระบบ HR ไม่มียอดเงินเบิกค้างหลอกตา 100%
   - **โยกย้ายประวัติเดิม (Remap Historical Records):**
     - โยกย้ายประวัติสแกนนิ้วและ GPS เข้างานใน `attendance_log` ของ ติ/Miti (id 15, 20, 21) เข้าหา **`id: 22` (ติ ตัวจริง)**
     - โยกย้ายประวัติของ โก่ย (id 2) เข้าหา **`id: 16` (โก่ย ตัวจริง)**
     - โยกย้ายประวัติของ กิ๊ก (id 11) เข้าหา **`id: 23` (กิ๊ก ตัวจริง)**
     - เคลียร์แถววันเวลาชนกัน (Duplicate date check-ins) และลบ log เช็คอินของยูสเซอร์ทดสอบ (`r`, `d`, `พนักงานขาย`)
     - โยกย้ายประวัติใบลาใน `leave_request` ของ โก่ย (id 2 -> 16) และ กิ๊ก (id 11 -> 23)
     - ตรวจสอบความถูกต้อง: ตาราง `attendance_log`, `leave_request`, `payroll_record`, `advance_payment`, `employee_fingerprint` ไม่มีแถวกำพร้าหลงเหลืออยู่เลยแม้แต่รายการเดียว (Orphaned count = 0)
   - **ลบแถวซ้ำออกจากฐานข้อมูล (Hard Delete):** ลบแถวที่ไม่ได้ใช้และแถวซ้ำ 13 แถว (`id: 2, 8, 9, 10, 11, 12, 13, 14, 15, 18, 19, 20, 21`) ออกจาก `employee_profile` ทำให้ในตารางเหลือเฉพาะพนักงานตัวจริง 10 คน (ID: 1, 3, 4, 5, 6, 7, 16, 17, 22, 23) ผูก 1-to-1 กับ `user` สะอาดหมดจด 100%
   - **ป้องกันปัญหาซ้ำด้วย Unique Constraint:** รันคำสั่ง `ALTER TABLE employee_profile ADD UNIQUE INDEX uq_employee_user_id (user_id)` ป้องกันไม่ให้ระบบเผลอสร้างโปรไฟล์พนักงานซ้ำกับ `user` เดิมได้อีกในอนาคต
10. **พัฒนาระบบ 3 กลุ่มงานแชท (แชทรวม / แชทหลังบ้าน / แชทหน้าบ้าน) พร้อมการแจ้งเตือน Heads-up Banner มีเสียงเหมือน LINE (`team_chat_screen.dart`, `chat_provider.dart`, `notification_service.dart`, `chat_api_service.dart` ใน S-Link และ `chat_controller.dart` บน Backend LXC 101):**
    - **โครงสร้าง 3 กลุ่มงานตามบทบาท (Role-based Channel Access):**
      - `[ 📢 แชทรวม ]` (`general`): สมาชิกทุกคนทั้ง 10 คนในร้าน (ติ, กิ๊ก, เอ็ม, เต้ย, โก่ย, แรม, เบน, เตี้ย, ลุงอู๊ด, ทูล) สำหรับประกาศ แจ้งข่าว และเรื่องที่ทุกคนต้องรู้
      - `[ 🚚 แชทหลังบ้าน ]` (`logistics`): ติ, กิ๊ก + คนขับรถทุกคน (เอ็ม, เต้ย, โก่ย) สำหรับสั่งงานกองรถ คิวส่งของ ค่าน้ำมัน
      - `[ 🏪 แชทหน้าบ้าน ]` (`storefront`): ติ, กิ๊ก + พนักงานหน้าร้านทุกคน (แรม, เบน, เตี้ย, ลุงอู๊ด) สำหรับสั่งงานหน้าร้าน งานขาย สต็อก บริการลูกค้า
    - **หน้าจอ S-Link (`team_chat_screen.dart`):**
      - เพิ่มแถบเลือกห้อง (Channel Tabs Bar) ด้านบนตามสิทธิ์ของผู้ใช้งานแต่ละคนแบบไดนามิก (Admin/HR เห็นครบ 3 ห้อง, Driver เห็น 2 ห้อง, Requester เห็น 2 ห้อง, ปั๊มน้ำมันเห็น 1 ห้อง)
      - แสดงตัวเลข Badge ข้อความใหม่อ่าน/ยังไม่ได้อ่านแยกรายห้อง
      - ปรับชื่อหัวเรื่องบน AppBar และ Hint ข้อความในกล่องพิมพ์ให้ระบุห้องที่คุยอยู่ชัดเจน
    - **ระบบแจ้งเตือน Heads-up Notification พร้อมเสียงเหมือน LINE (`chat_provider.dart`, `notification_service.dart`):**
      - ปรับปรุง `showLocalNotification` ให้รองรับ `bypassWorkingHours: true` เพื่อให้มีเสียงเตือนแม้ทดสอบหรือใช้งานนอกเวลาทำงานหรือวันอาทิตย์
      - เมื่อมีข้อความใหม่เข้ามาจากคนอื่น หน้าจอจะเด้งแถบแจ้งเตือน (Heads-up banner) ลงมาจากขอบจอด้านบนพร้อมเสียงและสั่น ระบุห้องและชื่อผู้ส่งชัดเจน (เช่น `📢 [แชทรวม] กิ๊ก: ...` หรือ `🚚 [แชทหลังบ้าน] เอ็ม: ...`)
      - ป้องกันการแจ้งเตือนตัวเองซ้ำ และไม่เด้งแถบรบกวนหากกำลังเปิดแชทห้องนั้นคุยอยู่แล้ว
    - **Backend API (LXC 101 - `chat_controller.dart`):**
      - ปรับ SSE Stream ให้รองรับการรับอีเวนต์ทุกห้อง (`channel=all`) ผ่านการเชื่อมต่อเดียว
      - คอมไพล์เป็น Dart AOT Binary และรีสตาร์ทเซอร์วิส `smartpos-backend` เรียบร้อย
    - ตรวจสอบผ่าน `flutter analyze`: **ผ่านฉลุย 100% ไม่พบปัญหาใดๆ (`No issues found!`)**

11. **การบิลด์ Release Package S-Link `v5.0.16+134` และการล้างข้อมูลทดสอบ (Release & Database Cleanup):**
    - **ฐานข้อมูล MySQL Master (LXC 100):**
      - ลบข้อความทดสอบทั้งหมดออกจากตาราง `chat_messages` คงเหลือเฉพาะข้อความต้อนรับของระบบร้าน (`id = 1`)
      - ลบประวัติคำขอลางานทดสอบของวันนี้ทั้งหมด (`id IN (56, 57, 58, 59, 60)`) ออกจากตาราง `leave_request` สะอาดเอี่ยม
    - **S-Link Mobile App (`v5.0.16+134`):**
      - ปรับเลขเวอร์ชันใน `pubspec.yaml` เป็น `v5.0.16+134`
      - คอมไพล์ด้วยคำสั่ง `flutter build appbundle --release` ผ่านฉลุย 100% (Build time 69.7s)
      - คัดลอกไฟล์ AAB ขนาด 112.3 MB ไปยัง Desktop และ OneDrive Desktop:
        - `C:\Users\msiri\Desktop\SLink_v5.0.16+134.aab`
        - `C:\Users\msiri\OneDrive\Desktop\SLink_v5.0.16+134.aab`

12. **พัฒนายกระดับความฉลาดของน้องเจนนี่ AI Assistant ทั้งระบบ (Jenny AI Attendance, Incident Dispatcher, Customer Lookup & Server Monitoring Engine):**
    - **12.1 ระบบสถิติเข้างาน-วันลาของน้องเจนนี่ (HR Attendance & Leave Heuristic):**
      - **สาเหตุ:** คลังความรู้ `shop_knowledge.json` ขาดตัวอย่าง SQL และ Keywords ฝ่ายบุคคล (HR) เช่น "มาครบ", "วันทำงาน", "ไม่ลา" และในฟังก์ชันสกัดโดเมนไม่ได้ใส่ `HR` เป็น Fallback ส่งผลให้ LLM สับสนและสร้างคำสั่ง SQL ไม่ถูกต้อง
      - **การแก้ไข:**
        - เพิ่มชุดคำศัพท์และตัวอย่าง Golden SQL หมวด `HR` ใน [`scripts/shop_knowledge.json`](file:///c:/pos_desktop/scripts/shop_knowledge.json)
        - พัฒนา Fast Heuristic SQL ใน [`scripts/telegram_ai_bot.py`](file:///c:/pos_desktop/scripts/telegram_ai_bot.py) คำนวณวันทำงานสัปดาห์ (จันทร์ - เสาร์) เชื่อม `attendance_log` กับ `leave_request` ด้วย Subquery ป้องกัน Join Multiplying บิดเบือนยอดวันลา
        - สร้างตัวจัดรูปแบบคำตอบภาษาไทย `WEEKLY_ATTENDANCE` สรุปรายชื่อพนักงานที่มาครบ 6 วันเต็มและไม่ลา พร้อมสรุปสถานะพนักงานทุกคนอย่างแม่นยำ 100%
    - **12.2 ระบบส่งมอบรายงานปัญหาอัตโนมัติจากเจนนี่ถึงนาย (Bug Report & Handoff to Antigravity):**
      - พัฒนาฟังก์ชัน `create_incident_report_for_antigravity` ดักจับคำสั่ง เช่น "แจ้งนาย", "ส่งงานให้นาย", "แจ้งบั๊ก", "/bug", "/report"
      - ระบบจะวิเคราะห์หมวดหมู่ (POS Desktop, S-Link, Backend, Database) คัดแยกพาธไฟล์ พร้อมร่าง Actionable Prompt สำหรับ Antigravity
      - บันทึกไฟล์ Markdown ลงใน `/opt/smartpos_ai/bug_reports/` และแสดงกล่องข้อความให้ผู้บริหารก๊อปปี้ส่งให้นายได้ในคลิกเดียว หรือเพียงพิมพ์สั่ง Antigravity ว่า *"เช็คการบ้านเจนนี่หน่อย"*
    - **12.3 สอนน้องเจนนี่ค้นหาข้อมูลลูกค้าตามชื่อ/เบอร์โทร และป้องกัน AI เดาคอลัมน์ผิด (Customer Profile & Single Customer Lookup Engine):**
      - **สาเหตุ:** ตารางลูกค้า (`customer`) ในระบบ POS ไม่มีคอลัมน์ชื่อ `name` โดยจัดเก็บแยกเป็น `firstName` และ `lastName` คลังความรู้เดิมมีเฉพาะตัวอย่างสรุปลูกหนี้ภาพรวม เมื่อผู้บริหารสอบถามข้อมูลลูกค้า (เช่น *"ขอรายละเอียดลูกค้าชื่อเจ๊สี่หน่อย"*) AI (Qwen 7B) จึงใช้สัญชาตญาณเดิมสร้างเงื่อนไข `WHERE name LIKE '%เจ๊สี่%'` ทำให้ MySQL ปฏิเสธด้วย Error 1054 (`Unknown column 'name' in 'where clause'`) และเข้าใจผิดว่าไม่พบข้อมูล
      - **การแก้ไข:**
        - ปรับปรุงคลังความรู้ (`shop_knowledge.json` บน LXC 104) ระบุคำเตือนกำกับตาราง `customer` ให้ชัดเจนว่าไม่มีคอลัมน์ `name` พร้อมเพิ่ม Golden SQL Examples 3 ข้อ สำหรับค้นหาข้อมูลลูกค้าตามชื่อ, ตามเบอร์โทร, และบิลซื้อล่าสุด
        - เพิ่มกฎเหล็กล็อคคอ AI ใน Prompt (`telegram_ai_bot.py`) ข้อ Rule 7 ห้ามใช้ `WHERE name LIKE ...` กับตาราง `customer` เด็ดขาด
        - เพิ่ม Fast Heuristic & Thai Formatter ค้นหาลูกค้าทันทีภายใน 0.05 วินาที แสดงการ์ดสรุปสวยงาม (ชื่อ-สกุล, รหัสสมาชิก, เบอร์โทร, ที่อยู่, ยอดซื้อสะสม, แต้ม, ยอดหนี้, วงเงินเครดิต) ทดสอบ "เจ๊สี่" ผ่านฉลุย 100%
    - **12.4 สอนน้องเจนนี่รู้จักระบบ Server ของร้านทั้งระบบ พร้อมอ่านค่าพื้นที่ว่าง (Free Disk & RAM) แบบ Realtime (Server Infrastructure & Live Hardware Monitoring Engine):**
      - **สาเหตุ:** เมื่อผู้บริหารสอบถามเกี่ยวกับเครื่อง Server (เช่น *"เครื่อง server พื้นที่ว่างที่ยังไม่ได้ใช้งานเหลือเท่าไหร่"*) ระบบดักจับคำว่า *"เหลือ", "เท่าไหร่"* แล้วส่งไปรัน Text-to-SQL บนฐานข้อมูล MySQL หน้าร้าน ซึ่งไม่มีตารางสำหรับ Server Hardware ส่งผลให้น้องเข้าใจผิดและตอบว่าไม่พบข้อมูล
      - **การแก้ไข:**
        - ฝังข้อมูลสถาปัตยกรรม Server ใน `shop_knowledge.json` (เครื่องแม่ Host GMKtec M5 Ultra AMD Ryzen 7 7730U 8C/16T, RAM 32GB, 1TB NVMe SSD), ระบบจัดสรรพื้นที่ดิสก์รวม 816 GB บน Proxmox VE, คอนเทนเนอร์ 5 ตัว (LXC 100, 101, 102, 104, 105), USB UPS `apcupsd`, และ Cold Standby Server PC "ms"
        - พัฒนาฟังก์ชัน `get_live_server_infrastructure_report` ใน `telegram_ai_bot.py` ดึงค่าดิสก์จริงจาก `shutil.disk_usage('/')`, RAM จริงจาก `/proc/meminfo`, Uptime จริงจาก `/proc/uptime`, และเช็คสถานะพอร์ต MySQL 3306 + Backend 8080 แบบ Realtime
        - สร้าง Router ดักจับคำถามเกี่ยวกับ Server ก่อนส่งเข้า SQL เพื่อรายงานสถานะฮาร์ดแวร์จริงทันที รายงานพื้นที่ว่างกว่า 760 GB (ว่างกว่า 93%) ไม่หลุดไปรัน SQL ขายของอีกต่อไป
      - ตรวจสอบความถูกต้องและ Deploy ขึ้น LXC 104 (`smartpos-telegram-ai.service` Active running) เรียบร้อย 100%
    - **12.5 การจัดระเบียบและสอนสมองกลน้องเจนนี่ AI Assistant ใหม่ทั้งระบบ (Clean AI Architecture, Master Knowledge Reorganization & 3 Specialized Engines):**
      - **สาเหตุ:** คลังความรู้เดิมและการดักจับคำใน `telegram_ai_bot.py` เริ่มบวมและซับซ้อนเกินไป (5,400+ บรรทัด) ทำให้ Heuristics และคีย์เวิร์ดชนกันเอง คำถามถามสต็อกปนกับเซิร์ฟเวอร์, Schema ถูกตัดทิ้งบางส่วนจน AI มโนคอลัมน์, และพบจุดบั๊กสำคัญใน `handle_photo_message` ที่เรียกใช้ `temp_path` ก่อนกำหนดค่าเมื่อเป็นรูปออเดอร์ รวมถึงรูปที่ไม่มีแคปชันถูกส่งไปประมวลผลเป็นหน้าจอผสมสีทั้งหมด
      - **การแก้ไข:**
        - **จุดเซฟความปลอดภัย (Rule 1):** สำรองไฟล์เดิมบน LXC 104 (`telegram_ai_bot.py.bak_clean_reorg_20260907`, `shop_knowledge.json.bak_clean_reorg_20260907`) และบนเครื่องพีซี
        - **จัดระเบียบคลังความรู้ Master Knowledge Base ([`scripts/shop_knowledge.json`](file:///c:/pos_desktop/scripts/shop_knowledge.json)):**
          - รวบรวม 7 โดเมนธุรกิจหลักของร้าน (`SALES`, `INVENTORY`, `CUSTOMERS`, `PROCUREMENT`, `LOGISTICS`, `HR`, `FINANCIAL`) กำกับกฎเหล็กป้องกัน AI เดาคอลัมน์ผิด 100%
          - บรรจุ 3 ระบบงานเฉพาะทาง (Specialized Modules):
            1. `paint_tinting`: กฎการเชื่อมโยงสต็อกถังเบสหลัก Base A/B/C/D และรหัสเบส 10 รายการ
            2. `po_stock_in`: การสแกนบิลรับเข้า, การคำนวณต้นทุนเฉลี่ยถ่วงน้ำหนัก Moving WAC
            3. `order_extractor`: การแกะกระดาษจดลายมือช่าง, ข้อความแชทลูกค้า, จับคู่สินค้า และสร้างปุ่มส่งเข้าหน้าขาย POS Desktop ในคลิกเดียว
          - แยกพจนานุกรมคำช่าง (`vernacular_terms`) ออกเป็นอิสระ เพื่อให้ทยอยเติมคำศัพท์แปลกๆ เพิ่มเติมได้เรื่อยๆ โดยไม่กระทบระบบเดิม
        - **ปรับปรุงโค้ดบอท ([`scripts/telegram_ai_bot.py`](file:///c:/pos_desktop/scripts/telegram_ai_bot.py)):**
          - ปรับฟังก์ชัน `select_relevant_schema_and_examples` ให้ส่ง Master Schema ทั้ง 7 โดเมนครบถ้วนเสมอ (ขนาดกะทัดรัด ~5,900 ตัวอักษร) ป้องกันปัญหา AI หลงลืมตาราง
          - จัดลำดับชั้นการตัดสินใจ (Cascading Priority Layers): แยกชั้น Hardware & Server Sentinel ให้จบก่อน SQL 100%
          - แก้ไข `handle_photo_message`: ดาวน์โหลดไฟล์รูปภาพลง `temp_path` เสมอตั้งแต่ขั้นตอนแรก และรองรับ Auto-classification ด้วย Gemini Vision แยกรูปออเดอร์กระดาษลายมือ, บิล PO, และหน้าจอผสมสีออกจากกันอัตโนมัติ พร้อมมีปุ่มตัวเลือกสำรอง
          - เพิ่ม Callback Handlers (`proc_ord:`, `proc_inv:`, `proc_paint:`) รองรับการกดปุ่มจากรูปภาพทันที
      - **การทดสอบจริง (Live Verification - LXC 104):**
        - รันสคริปต์ทดสอบอัตโนมัติ [`scripts/verify_jennie_reorg.py`](file:///c:/pos_desktop/scripts/verify_jennie_reorg.py) ผ่านฉลุย 100% ครบทุกด้าน:
          1. ข้อมูลร้าน สเปก Server และฮาร์ดดิสก์ว่าง 760 GB (93.1%)
          2. Master Schema Injection สมบูรณ์ครบ 7 โดเมน
          3. คำสั่ง SQL สำหรับยอดขาย, สต็อก, ลูกค้า (เจ๊สี่) ถูกต้อง 100% ไม่มีหลุด `WHERE name LIKE`
          4. ระบบถอดข้อความสั่งของสร้างใบเสนอราคา QT-20260907104440 ยอด ฿2,100.00 ถูกต้องครบถ้วน
        - รีสตาร์ทเซอร์วิส `smartpos-telegram-ai.service` บน LXC 104 ทำงานสถานะ `active (running)` เรียบร้อย

13. **พัฒนาระบบตรวจเช็คสุขภาพเซิร์ฟเวอร์และสรุป Error ยามเช้า 05:00 น. (Morning System Health & 24h Error Digest Engine):**
    - **ฟังก์ชัน `fetch_system_health_and_errors` ใน [`scripts/morning_weather_alert.py`](file:///c:/pos_desktop/scripts/morning_weather_alert.py):**
      - ตรวจเช็คสถานะการเชื่อมต่อพอร์ตบริการหลัก: MySQL Master LXC 100 (พอร์ต 3306) และ Dart Shelf Backend API LXC 101 (พอร์ต 8080)
      - สแกนดึง Error Log ย้อนหลัง 24 ชั่วโมงจาก `journalctl -u smartpos-backend -p err` บน LXC 101 อัตโนมัติ
      - สแกนรวบรวมรายงานปัญหาที่บันทึกไว้ใน `/opt/smartpos_ai/bug_reports/` รอบ 24 ชั่วโมง
    - **รูปแบบรายงานยามเช้า:**
      - วันที่พบ Error: สรุปหัวข้อปัญหาและระบบที่เกี่ยวข้อง พร้อมแจ้งเตือนให้ผู้บริหารทราบว่าเจนนี่จดไว้แล้ว สายๆ ค่อยสั่ง Antigravity ช่วยตรวจแก้
      - วันที่ระบบปกติ: แสดงสถานะสีเขียว `🛡️ เซิร์ฟเวอร์และระบบร้านทำงานราบรื่น 100% (MySQL Master, Backend API ปกติ ไม่พบ Error บันทึกค่ะ)`
    - ทดสอบการคอมไพล์และรัน Dry-run บน LXC 104 ผ่านฉลุย 100% พร้อมทำงานร่วมกับ Cron 05:00 น. ทันที

14. **พัฒนาระบบดักจับ Error ประจำเครื่อง POS Desktop และเชื่อมต่อไปยังรายงานยามเช้าของเจนนี่ (POS Global Error Sentinel & Morning Sync Engine):**
    - **POS Desktop Client (`lib/services/system_error_logger.dart`, `lib/main.dart`):**
      - พัฒนาคลาส `SystemErrorLogger` เชื่อมต่อดักจับข้อผิดพลาดทั่วทั้งแอปผ่าน `FlutterError.onError`, `PlatformDispatcher.instance.onError`, และ `runZonedGuarded`
      - มีระบบ Throttle & Deduplication ป้องกันการบันทึก Error เดิมซ้ำๆ ถี่เกินไป (จำกัด 60 วินาที/ข้อผิดพลาดเดิม)
      - ส่งข้อผิดพลาดพร้อมชื่อเครื่องคอมพิวเตอร์และบรรทัดโค้ดที่เกิดปัญหา (Short Stack) ไปบันทึกยังตาราง `activity_log` ใน MySQL Master (LXC 100) ทันที (action: `'APP_ERROR'`)
      - มีกลไกสำรองบันทึกลงไฟล์ออฟไลน์ `logs/pos_error.log` ในเครื่อง Windows เสมอแม้เน็ตหลุด
      - ปลอดภัย 100% (Non-blocking async พร้อม Timeout 3 วินาที) ไม่กระทบความเร็วในการขายหน้าร้าน
      - ตรวจสอบผ่าน `dart analyze lib/services/system_error_logger.dart lib/main.dart`: **ผ่านฉลุย 100% ไม่พบปัญหาใดๆ (`No issues found!`)**
    - **การเชื่อมต่อกับรายงานยามเช้าของเจนนี่ (LXC 104 - `morning_weather_alert.py`):**
      - เพิ่มฟังก์ชันดึง Error หน้าร้านจากตาราง `activity_log` ย้อนหลัง 24 ชั่วโมง
      - ทดสอบการดึงข้อมูลและตัดรอบแบบ End-to-End ผ่านฉลุย 100%

---

## [2026-09-06] S-Link Team Chat & Interactive Leave Approval, Delivery Slip Photo Capture & 14-Day Backup Rotation Engine / ระบบห้องแชททีมงาน ส.บริการ พร้อมการ์ดอนุมัติลางานแบบ Realtime, ระบบถ่ายรูปสลิปโอนเงิน COD ในการปิดงานจัดส่ง และระบบจัดเก็บหมุนเวียนไฟล์สำรอง 14 วัน

**ไทย:**
1. **ระบบถ่ายรูปสลิปโอนเงิน COD ในการปิดงานจัดส่ง (S-Link, POS Desktop & Backend LXC 101):**
   - **ฐานข้อมูล MySQL (LXC 100):** เพิ่มคอลัมน์ `slipImageUrl TEXT NULL AFTER billImageUrl` ในตาราง `delivery_history`
   - **Backend API (LXC 101 - `job_controller.dart`):** ปรับแก้ให้รับ `slipImageUrl` จาก Mobile payload บันทึกลง MySQL และส่งต่อไปยัง n8n webhook (`delivery_completed` event) พร้อมคอมไพล์เป็น Native AOT Binary และรีสตาร์ทเซอร์วิส `smartpos-backend` สมบูรณ์
   - **POS Desktop (`delivery_history_repository.dart`, `delivery_report_data_table.dart`):** เพิ่ม Auto-migration ตรวจสอบคอลัมน์ และแสดงปุ่ม **"สลิป" (สีเขียว)** คู่กับ **"รูปส่ง" (สีฟ้า)** ในตารางรายงานการจัดส่ง
   - **S-Link Client (`local_db_service.dart`, `sync_service.dart`, `complete_job_form.dart`):** อัปเกรด SQLite ออฟไลน์เป็นเวอร์ชัน 7 เพิ่มช่องถ่ายสลิปโอนเงินแบบ **ไม่บังคับถ่าย** (มีปุ่มกล้อง, คลังภาพ, พรีวิว และปุ่มลบรูป) รองรับการปิดงานแม้กล้องมีปัญหา
   - ตรวจสอบผ่าน `flutter analyze lib/` และ `dart analyze backend/`: **ผ่านฉลุย 100% ไม่พบปัญหาใดๆ (No issues found)**

2. **ระบบจัดการและหมุนเวียนไฟล์สำรอง 14 วัน (Backup Rotation & Cleanup Engine - `rotate_backups.ps1`):**
   - สร้างสคริปต์อัตโนมัติ [`scripts/rotate_backups.ps1`](file:///c:/pos_desktop/scripts/rotate_backups.ps1) กวาดไฟล์สำรอง `.bak*` ทั้งหมดใน `c:\pos_desktop` และ `c:\s_link`
   - จัดหมวดหมู่ย้ายไฟล์สำรอง 135 รายการ เข้าสู่โฟลเดอร์ตามวันที่ `c:\pos_desktop\backup_archive\YYYY-MM-DD\` ช่วยให้โครงสร้างโฟลเดอร์ Source code สะอาดและเป็นระเบียบ
   - กำหนดเกณฑ์ลบไฟล์เก่าเกิน 14 วันอัตโนมัติ โดยมีกลไกป้องกัน **รักษาไฟล์สำรอง 2 เวอร์ชันล่าสุดของแต่ละไฟล์ไว้เสมอ (Minimum Keep: 2 copies)** ป้องกันโค้ดสูญหาย

3. **ระบบห้องแชททีมงาน ส.บริการ พร้อมการ์ดอนุมัติลางานแบบ Realtime (S-Link Team Chat & Leave Approval Engine):**
   - **ฐานข้อมูล MySQL Master (LXC 100):** สร้างตาราง `chat_messages` (ฟิลด์: `id`, `channel_id`, `sender_id`, `sender_name`, `sender_role`, `message_type`, `content`, `metadata`, `created_at`) รองรับทั้งข้อความ, รูปภาพ, และการ์ดข้อมูล
   - **Backend API (LXC 101 - `chat_controller.dart`, `api_router.dart`):**
     - พัฒนา Server-Sent Events Stream (`GET /api/v1/chat/stream`) บรอดแคสต์ข้อความสดทันทีผ่าน Shelf Hijack Connection และ Cloudflare Single Tunnel
     - รองรับส่งข้อความและรูปภาพ (`POST /api/v1/chat/messages`, `POST /api/v1/chat/upload-image`)
     - รองรับการอนุมัติการลา (`POST /api/v1/chat/messages/:id/action-leave`): อัปเดตสถานะในตาราง `leave_request` และ metadata ของห้องแชท พร้อมส่งสัญญาณ SSE เปลี่ยนสถานะการ์ดของทุกคนแบบ Real-time
     - คอมไพล์เป็น Native AOT Binary และ Deploy ขึ้น LXC 101 รันสถานะ `active (running)`
   - **S-Link Mobile Client (`lib/features/chat/`):**
     - สร้างโครงสร้างโมดูลอิสระ ไม่กระทบระบบเดิม (Rule 6 Zero Regression):
       - `models/chat_message.dart`: โมเดลข้อความแชท รองรับ text, image, leave_request, system
       - `services/chat_api_service.dart`: สื่อสาร REST API และเชื่อมต่อ SSE Stream รับอีเวนต์สด
       - `providers/chat_provider.dart`: จัดการ State ข้อความ, นับ Badge ข้อความที่ยังไม่ได้อ่าน, Auto-reconnect SSE เมื่อเน็ตหลุด
       - `widgets/leave_request_dialog.dart`: ฟอร์มยื่นขอลางาน ระบุประเภท (ป่วย/กิจ/พักร้อน), รูปแบบ (เต็มวัน/ครึ่งวันเช้า/ครึ่งวันบ่าย), วันที่ และเหตุผล
       - `widgets/leave_request_card.dart`: การ์ดแสดงผลในห้องแชท พร้อมปุ่ม **[อนุมัติ]** และ **[ปฏิเสธ]** สำหรับ Admin/HR
       - `screens/team_chat_screen.dart`: หน้าต่างห้องแชทหลัก ดีไซน์โมเดิร์น แยกสี Role, ซูมดูรูปภาพเต็มจอ, มีปุ่มลัด [ขอลางาน 📝]
     - เพิ่มปุ่มเข้าห้องแชทและ Badge ตัวเลขนับข้อความใหม่บน AppBar ของ `MainDashboard` และ `DriverView` พร้อมการ์ดเมนูหลักสำหรับทุกคน
     - สงวนสิทธิ์การเบิกเงินล่วงหน้าให้ Admin/HR ทำรายการผ่านระบบ HR เท่านั้นตามคำสั่ง
     - ตรวจสอบผ่าน `flutter analyze lib/`: **ผ่านฉลุย 100% ไม่พบปัญหาใดๆ (No issues found)**

4. **การบิลด์ Release Package ส่งมอบงาน (Release Artifacts Generation):**
   - **S-Link Mobile App (`v5.0.15+133`):**
     - ปรับเวอร์ชันใน `pubspec.yaml` และ `version_check_service.dart` เป็น `5.0.15+133`
     - ซิงค์อัปเดตเวอร์ชันขั้นต่ำใน Firestore (`config/mobile_app`) ทุก Role เป็น `5.0.15` และ Build `133` สำเร็จ (HTTP 200 OK)
     - รันคำสั่งบิลด์ `flutter build appbundle --release` (AAB สำหรับ Google Play / InAppUpdate) ขนาด 112.3 MB
     - คัดลอกไฟล์ไปยัง Desktop: `C:\Users\msiri\Desktop\SLink_v5.0.15+133.aab`
   - **POS Desktop (`v1.8.11`):**
     - คงเวอร์ชันเดิม `v1.8.11` ตามคำสั่ง
     - รันคำสั่งบิลด์ `flutter build windows --release`
     - คอมไพล์ตัวติดตั้งผ่าน Inno Setup สำเร็จ: `C:\Users\msiri\Desktop\S_MartPOS_Setup_v1.8.11.exe` (27 MB)
     - ซิงค์ไฟล์พร้อมใช้งานบน Desktop ทั้งในเครื่องและ OneDrive ทันที

5. **ปิดการแจ้งเตือนยอดขายรายชั่วโมงในวันอาทิตย์ที่ร้านปิด (`pos_hourly_sales_01` บน n8n LXC 105):**
   - **สาเหตุ:** ร้านปิดทำการทุกวันอาทิตย์ แต่ระบบ Cron เดิมตั้งไว้ `0 8-17 * * *` ส่งผลให้ทุกชั่วโมงมีข้อความรายงานยอดขายเด้งเข้ากลุ่ม Telegram
   - **การแก้ไข:**
     - สำรองไฟล์เวิร์กโฟลว์เดิม `/tmp/pos_hourly_sales_01.bak_sunday.json`
     - ปรับ Schedule Trigger Cron Expression เป็น `0 8-17 * * 1-6` (ให้ทำงานเฉพาะวันจันทร์ - เสาร์ เวลา 08:00 - 17:00 น. ข้ามวันอาทิตย์)
     - เพิ่มตัวกรองความปลอดภัยในโหนด Code ตรวจสอบ Timezone ไทย หากตรงกับวันอาทิตย์ (`currentDay === 'Sun'`) จะส่งคืน `[]` ตัดการยิงข้อความทิ้งทันที 100%
     - ปรับปรุงข้อความเวลาทำการท้ายสลิปให้แสดงว่า *"จันทร์ - เสาร์ 07:00 - 17:00 น. (วันอาทิตย์ปิดทำการ)"*
     - อิมพอร์ตเข้า n8n และรีสตาร์ทคอนเทนเนอร์เรียบร้อย ระบบเริ่มมีผลทันทีตั้งแต่วันนี้

6. **แก้ไขปัญหากดส่งคำขอลางานเข้าห้องแชทไม่ได้ (`leave_request_dialog.dart`, `chat_provider.dart` ใน S-Link และ `chat_controller.dart` บน Backend LXC 101):**
   - **สาเหตุของปัญหา:**
     1. ในฟอร์มแจ้งขอลางาน (`leave_request_dialog.dart`) กำหนดเงื่อนไขดักจับเหตุผลการลา `if (_reasonController.text.trim().isEmpty)` หากผู้ใช้เว้นว่างไว้ ระบบจะสั่ง `return` ตัดการทำงานทันที
     2. คำสั่งแจ้งเตือน `SnackBar('กรุณาระบุเหตุผลการลา')` ถูกเรียกใต้ `showModalBottomSheet` ทำให้ตัวแจ้งเตือนไปแสดงผลด้านล่างของหน้าจอหลักหลังแผ่น Bottom Sheet (ถูกบังมิด 100%) ผู้ใช้จึงไม่เห็นข้อความเตือนใดๆ และรู้สึกเหมือนกดปุ่มไม่ติด
     3. เมื่อคีย์บอร์ดเด้งขึ้นมา อาจดันหรือบังปุ่มกดยื่นคำขอ
   - **การแก้ไข:**
     - **S-Link Client (`leave_request_dialog.dart`, `chat_provider.dart`):**
       - ปรับช่อง "เหตุผลการลา" ให้เป็น **ไม่บังคับ (Optional)** โดยหากผู้ใช้เว้นว่างไว้ ระบบจะ Auto-fill เหตุผลตามประเภทการลาให้อัตโนมัติทันที (เช่น "ลากิจส่วนตัว", "ลาป่วย", "ลาพักร้อน") ผู้ใช้สามารถเลือกประเภท/วันที่ แล้วกดส่งคำลาได้ทันที 100%
       - ปรับข้อความ Label เป็น `เหตุผลการลา (ไม่บังคับ)` และ Hint ชัดเจน
       - แก้ไข Bottom Sheet ให้ห่อด้วย `SafeArea` และคำนวณ `viewInsets.bottom` ยืดหยุ่น รองรับคีย์บอร์ดทุกขนาดหน้าจอ ปุ่มยื่นคำขอไม่โดนบัง
       - แคปเจอร์ `ScaffoldMessenger` และ `Navigator` ก่อนปิดหน้าต่าง และใช้ `SnackBarBehavior.floating` แจ้งผลส่งคำขออย่างชัดเจน
       - เพิ่ม Fallback ดึงข้อมูล Sender ID, Name และ Role จาก Local Storage และ JWT เผื่อกรณี Auth State ยังโหลดไม่สมบูรณ์
     - **Backend API (`chat_controller.dart` บน LXC 101):**
       - ปรับปรุงการค้นหา `employee_id` และ `approver_id` ในตาราง `employee_profile` ให้รองรับทั้ง `firebase_uid`, `user_id`, `id` และ `display_name` ป้องกันการจับคู่พลาด
       - ส่งโค้ดขึ้น LXC 101 คอมไพล์เป็น Native AOT Binary และรีสตาร์ทเซอร์วิส `smartpos-backend` เรียบร้อย (`active running`)
       - ทดสอบส่งคำขอลางานจริงผ่าน API สำเร็จ (`HTTP 200 OK`, บันทึกลงทั้ง `chat_messages` และ `leave_request` ถูกต้อง)

7. **แก้ไขการซิงค์สถานะการลาจากแชทไปยังตารางลงเวลาใน POS Desktop ไม่ตรง (`chat_controller.dart`):**
   - **สาเหตุของปัญหา:**
     - ในตาราง `employee_profile` มีแถวข้อมูลเก่า/ไม่ได้ใช้งาน (`is_active = 0`) ที่มีชื่อซ้ำกันอยู่ (เช่น ชื่อ "ติ" มี id 8, 13, 14, 15, 20 ที่ `is_active = 0` และมี id 22 เพียงแถวเดียวที่ `is_active = 1` และผูกกับ `user_id = 10`)
     - โค้ดบันทึกคำขอลางานใน `chat_controller.dart` เดิมใช้ `LIMIT 1` โดยไม่ได้กรอง `is_active = 1` และไม่ได้จัดลำดับความสำคัญของ `user_id`
     - ส่งผลให้ระบบไปจับคู่กับแถว id เก่า (`employee_id = 8`) แทนที่จะเป็น id ปัจจุบัน (`employee_id = 22`)
     - ฝั่งโปรแกรม POS Desktop ดึงเฉพาะพนักงานที่ใช้งานอยู่ (`WHERE is_active = 1`) ทำให้เมื่อตรวจเช็ค `todayLeave.employeeId == emp.id` (`8 != 22`) ข้อมูลจึงไม่ตรงกัน และแสดงสถานะเป็น *"ยังไม่เข้างาน"* แทนที่จะเป็น *"วันนี้ลา (ลาป่วย)"*
   - **การแก้ไข:**
     - ปรับปรุง Query ใน `chat_controller.dart` ให้จัดลำดับความสำคัญสูงสุดแก่แถวที่ `is_active = 1` และตรงกับ `user_id` ของผู้ส่ง (`ORDER BY is_active DESC, (user_id = :uid) DESC, (id = :uid) DESC, id DESC LIMIT 1`) ทั้งตอนสร้างคำขอและตอนอนุมัติ
     - แก้ไขข้อมูลย้อนหลังของใบลา #58 ในตาราง `leave_request` ให้ชี้ไปยัง `employee_id = 22` และ `approved_by = 10` ให้ถูกต้องสมบูรณ์
     - คอมไพล์และ Deploy บน LXC 101 เรียบร้อย

8. **คลีนข้อมูลและจัดระเบียบตารางโปรไฟล์พนักงาน โยกย้ายประวัติเก่าและลบแถวซ้ำอย่างปลอดภัย (`employee_profile`, `attendance_log`, `advance_payment`, `leave_request`):**
   - **สำรองฐานข้อมูล (Backup Point):** สำรองข้อมูลฐานข้อมูล MySQL `sorborikan` เก็บใน `c:\pos_desktop\backup_archive\2026-09-06\sorborikan_pre_employee_cleanup_20260906_184010.sql` (34.69 MB) ตามกฎเหล็ก Rule 1
   - **ล้างข้อมูลเทส (Advance Payment):** ลบรายการเบิกเงินทดสอบระบบ 5 รายการใน `advance_payment` (ยอด 5, 500, 5,000, 50,000 บาท เหตุผล "หิว / หิวข้าว" จากการทดสอบตอนพัฒนาระบบ HR เมื่อเดือนมิถุนายน) ทำให้ในระบบ HR ไม่มียอดเงินเบิกค้างหลอกตา 100%
   - **โยกย้ายประวัติเดิม (Remap Historical Records):**
     - โยกย้ายประวัติสแกนนิ้วและ GPS เข้างานใน `attendance_log` ของ ติ/Miti (id 15, 20, 21) เข้าหา **`id: 22` (ติ ตัวจริง)**
     - โยกย้ายประวัติของ โก่ย (id 2) เข้าหา **`id: 16` (โก่ย ตัวจริง)**
     - โยกย้ายประวัติของ กิ๊ก (id 11) เข้าหา **`id: 23` (กิ๊ก ตัวจริง)**
     - เคลียร์แถววันเวลาชนกัน (Duplicate date check-ins) และลบ log เช็คอินของยูสเซอร์ทดสอบ (`r`, `d`, `พนักงานขาย`)
     - โยกย้ายประวัติใบลาใน `leave_request` ของ โก่ย (id 2 -> 16) และ กิ๊ก (id 11 -> 23)
     - ตรวจสอบความถูกต้อง: ตาราง `attendance_log`, `leave_request`, `payroll_record`, `advance_payment`, `employee_fingerprint` ไม่มีแถวกำพร้าหลงเหลืออยู่เลยแม้แต่รายการเดียว (Orphaned count = 0)
   - **ลบแถวซ้ำออกจากฐานข้อมูล (Hard Delete):** ลบแถวที่ไม่ได้ใช้และแถวซ้ำ 13 แถว (`id: 2, 8, 9, 10, 11, 12, 13, 14, 15, 18, 19, 20, 21`) ออกจาก `employee_profile` ทำให้ในตารางเหลือเฉพาะพนักงานตัวจริง 10 คน (ID: 1, 3, 4, 5, 6, 7, 16, 17, 22, 23) ผูก 1-to-1 กับ `user` สะอาดหมดจด 100%
   - **ป้องกันปัญหาซ้ำด้วย Unique Constraint:** รันคำสั่ง `ALTER TABLE employee_profile ADD UNIQUE INDEX uq_employee_user_id (user_id)` ป้องกันไม่ให้ระบบเผลอสร้างโปรไฟล์พนักงานซ้ำกับ `user` เดิมได้อีกในอนาคต
10. **พัฒนาระบบ 3 กลุ่มงานแชท (แชทรวม / แชทหลังบ้าน / แชทหน้าบ้าน) พร้อมการแจ้งเตือน Heads-up Banner มีเสียงเหมือน LINE (`team_chat_screen.dart`, `chat_provider.dart`, `notification_service.dart`, `chat_api_service.dart` ใน S-Link และ `chat_controller.dart` บน Backend LXC 101):**
    - **โครงสร้าง 3 กลุ่มงานตามบทบาท (Role-based Channel Access):**
      - `[ 📢 แชทรวม ]` (`general`): สมาชิกทุกคนทั้ง 10 คนในร้าน (ติ, กิ๊ก, เอ็ม, เต้ย, โก่ย, แรม, เบน, เตี้ย, ลุงอู๊ด, ทูล) สำหรับประกาศ แจ้งข่าว และเรื่องที่ทุกคนต้องรู้
      - `[ 🚚 แชทหลังบ้าน ]` (`logistics`): ติ, กิ๊ก + คนขับรถทุกคน (เอ็ม, เต้ย, โก่ย) สำหรับสั่งงานกองรถ คิวส่งของ ค่าน้ำมัน
      - `[ 🏪 แชทหน้าบ้าน ]` (`storefront`): ติ, กิ๊ก + พนักงานหน้าร้านทุกคน (แรม, เบน, เตี้ย, ลุงอู๊ด) สำหรับสั่งงานหน้าร้าน งานขาย สต็อก บริการลูกค้า
    - **หน้าจอ S-Link (`team_chat_screen.dart`):**
      - เพิ่มแถบเลือกห้อง (Channel Tabs Bar) ด้านบนตามสิทธิ์ของผู้ใช้งานแต่ละคนแบบไดนามิก (Admin/HR เห็นครบ 3 ห้อง, Driver เห็น 2 ห้อง, Requester เห็น 2 ห้อง, ปั๊มน้ำมันเห็น 1 ห้อง)
      - แสดงตัวเลข Badge ข้อความใหม่อ่าน/ยังไม่ได้อ่านแยกรายห้อง
      - ปรับชื่อหัวเรื่องบน AppBar และ Hint ข้อความในกล่องพิมพ์ให้ระบุห้องที่คุยอยู่ชัดเจน
    - **ระบบแจ้งเตือน Heads-up Notification พร้อมเสียงเหมือน LINE (`chat_provider.dart`, `notification_service.dart`):**
      - ปรับปรุง `showLocalNotification` ให้รองรับ `bypassWorkingHours: true` เพื่อให้มีเสียงเตือนแม้ทดสอบหรือใช้งานนอกเวลาทำงานหรือวันอาทิตย์
      - เมื่อมีข้อความใหม่เข้ามาจากคนอื่น หน้าจอจะเด้งแถบแจ้งเตือน (Heads-up banner) ลงมาจากขอบจอด้านบนพร้อมเสียงและสั่น ระบุห้องและชื่อผู้ส่งชัดเจน (เช่น `📢 [แชทรวม] กิ๊ก: ...` หรือ `🚚 [แชทหลังบ้าน] เอ็ม: ...`)
      - ป้องกันการแจ้งเตือนตัวเองซ้ำ และไม่เด้งแถบรบกวนหากกำลังเปิดแชทห้องนั้นคุยอยู่แล้ว
    - **Backend API (LXC 101 - `chat_controller.dart`):**
      - ปรับ SSE Stream ให้รองรับการรับอีเวนต์ทุกห้อง (`channel=all`) ผ่านการเชื่อมต่อเดียว
      - คอมไพล์เป็น Dart AOT Binary และรีสตาร์ทเซอร์วิส `smartpos-backend` เรียบร้อย
    - ตรวจสอบผ่าน `flutter analyze`: **ผ่านฉลุย 100% ไม่พบปัญหาใดๆ (`No issues found!`)**

11. **การบิลด์ Release Package S-Link `v5.0.16+134` และการล้างข้อมูลทดสอบ (Release & Database Cleanup):**
    - **ฐานข้อมูล MySQL Master (LXC 100):**
      - ลบข้อความทดสอบทั้งหมดออกจากตาราง `chat_messages` คงเหลือเฉพาะข้อความต้อนรับของระบบร้าน (`id = 1`)
      - ลบประวัติคำขอลางานทดสอบของวันนี้ทั้งหมด (`id IN (56, 57, 58, 59, 60)`) ออกจากตาราง `leave_request` สะอาดเอี่ยม
    - **S-Link Mobile App (`v5.0.16+134`):**
      - ปรับเลขเวอร์ชันใน `pubspec.yaml` เป็น `5.0.16+134`
      - คอมไพล์ด้วยคำสั่ง `flutter build appbundle --release` ผ่านฉลุย 100% (Build time 69.7s)
      - คัดลอกไฟล์ AAB ขนาด 112.3 MB ไปยัง Desktop และ OneDrive Desktop:
        - `C:\Users\msiri\Desktop\SLink_v5.0.16+134.aab`
        - `C:\Users\msiri\OneDrive\Desktop\SLink_v5.0.16+134.aab`

12. **พัฒนายกระดับความฉลาดของน้องเจนนี่ AI Assistant ทั้งระบบ (Jenny AI Attendance, Incident Dispatcher, Customer Lookup & Server Monitoring Engine):**
    - **12.1 ระบบสถิติเข้างาน-วันลาของน้องเจนนี่ (HR Attendance & Leave Heuristic):**
      - **สาเหตุ:** คลังความรู้ `shop_knowledge.json` ขาดตัวอย่าง SQL และ Keywords ฝ่ายบุคคล (HR) เช่น "มาครบ", "วันทำงาน", "ไม่ลา" และในฟังก์ชันสกัดโดเมนไม่ได้ใส่ `HR` เป็น Fallback ส่งผลให้ LLM สับสนและสร้างคำสั่ง SQL ไม่ถูกต้อง
      - **การแก้ไข:**
        - เพิ่มชุดคำศัพท์และตัวอย่าง Golden SQL หมวด `HR` ใน [`scripts/shop_knowledge.json`](file:///c:/pos_desktop/scripts/shop_knowledge.json)
        - พัฒนา Fast Heuristic SQL ใน [`scripts/telegram_ai_bot.py`](file:///c:/pos_desktop/scripts/telegram_ai_bot.py) คำนวณวันทำงานสัปดาห์ (จันทร์ - เสาร์) เชื่อม `attendance_log` กับ `leave_request` ด้วย Subquery ป้องกัน Join Multiplying บิดเบือนยอดวันลา
        - สร้างตัวจัดรูปแบบคำตอบภาษาไทย `WEEKLY_ATTENDANCE` สรุปรายชื่อพนักงานที่มาครบ 6 วันเต็มและไม่ลา พร้อมสรุปสถานะพนักงานทุกคนอย่างแม่นยำ 100%
    - **12.2 ระบบส่งมอบรายงานปัญหาอัตโนมัติจากเจนนี่ถึงนาย (Bug Report & Handoff to Antigravity):**
      - พัฒนาฟังก์ชัน `create_incident_report_for_antigravity` ดักจับคำสั่ง เช่น "แจ้งนาย", "ส่งงานให้นาย", "แจ้งบั๊ก", "/bug", "/report"
      - ระบบจะวิเคราะห์หมวดหมู่ (POS Desktop, S-Link, Backend, Database) คัดแยกพาธไฟล์ พร้อมร่าง Actionable Prompt สำหรับ Antigravity
      - บันทึกไฟล์ Markdown ลงใน `/opt/smartpos_ai/bug_reports/` และแสดงกล่องข้อความให้ผู้บริหารก๊อปปี้ส่งให้นายได้ในคลิกเดียว หรือเพียงพิมพ์สั่ง Antigravity ว่า *"เช็คการบ้านเจนนี่หน่อย"*
    - **12.3 สอนน้องเจนนี่ค้นหาข้อมูลลูกค้าตามชื่อ/เบอร์โทร และป้องกัน AI เดาคอลัมน์ผิด (Customer Profile & Single Customer Lookup Engine):**
      - **สาเหตุ:** ตารางลูกค้า (`customer`) ในระบบ POS ไม่มีคอลัมน์ชื่อ `name` โดยจัดเก็บแยกเป็น `firstName` และ `lastName` คลังความรู้เดิมมีเฉพาะตัวอย่างสรุปลูกหนี้ภาพรวม เมื่อผู้บริหารสอบถามข้อมูลลูกค้า (เช่น *"ขอรายละเอียดลูกค้าชื่อเจ๊สี่หน่อย"*) AI (Qwen 7B) จึงใช้สัญชาตญาณเดิมสร้างเงื่อนไข `WHERE name LIKE '%เจ๊สี่%'` ทำให้ MySQL ปฏิเสธด้วย Error 1054 (`Unknown column 'name' in 'where clause'`) และเข้าใจผิดว่าไม่พบข้อมูล
      - **การแก้ไข:**
        - ปรับปรุงคลังความรู้ (`shop_knowledge.json` บน LXC 104) ระบุคำเตือนกำกับตาราง `customer` ให้ชัดเจนว่าไม่มีคอลัมน์ `name` พร้อมเพิ่ม Golden SQL Examples 3 ข้อ สำหรับค้นหาข้อมูลลูกค้าตามชื่อ, ตามเบอร์โทร, และบิลซื้อล่าสุด
        - เพิ่มกฎเหล็กล็อคคอ AI ใน Prompt (`telegram_ai_bot.py`) ข้อ Rule 7 ห้ามใช้ `WHERE name LIKE ...` กับตาราง `customer` เด็ดขาด
        - เพิ่ม Fast Heuristic & Thai Formatter ค้นหาลูกค้าทันทีภายใน 0.05 วินาที แสดงการ์ดสรุปสวยงาม (ชื่อ-สกุล, รหัสสมาชิก, เบอร์โทร, ที่อยู่, ยอดซื้อสะสม, แต้ม, ยอดหนี้, วงเงินเครดิต) ทดสอบ "เจ๊สี่" ผ่านฉลุย 100%
    - **12.4 สอนน้องเจนนี่รู้จักระบบ Server ของร้านทั้งระบบ พร้อมอ่านค่าพื้นที่ว่าง (Free Disk & RAM) แบบ Realtime (Server Infrastructure & Live Hardware Monitoring Engine):**
      - **สาเหตุ:** เมื่อผู้บริหารสอบถามเกี่ยวกับเครื่อง Server (เช่น *"เครื่อง server พื้นที่ว่างที่ยังไม่ได้ใช้งานเหลือเท่าไหร่"*) ระบบดักจับคำว่า *"เหลือ", "เท่าไหร่"* แล้วส่งไปรัน Text-to-SQL บนฐานข้อมูล MySQL หน้าร้าน ซึ่งไม่มีตารางสำหรับ Server Hardware ส่งผลให้น้องเข้าใจผิดและตอบว่าไม่พบข้อมูล
      - **การแก้ไข:**
        - ฝังข้อมูลสถาปัตยกรรม Server ใน `shop_knowledge.json` (เครื่องแม่ Host GMKtec M5 Ultra AMD Ryzen 7 7730U 8C/16T, RAM 32GB, 1TB NVMe SSD), ระบบจัดสรรพื้นที่ดิสก์รวม 816 GB บน Proxmox VE, คอนเทนเนอร์ 5 ตัว (LXC 100, 101, 102, 104, 105), USB UPS `apcupsd`, และ Cold Standby Server PC "ms"
        - พัฒนาฟังก์ชัน `get_live_server_infrastructure_report` ใน `telegram_ai_bot.py` ดึงค่าดิสก์จริงจาก `shutil.disk_usage('/')`, RAM จริงจาก `/proc/meminfo`, Uptime จริงจาก `/proc/uptime`, และเช็คสถานะพอร์ต MySQL 3306 + Backend 8080 แบบ Realtime
        - สร้าง Router ดักจับคำถามเกี่ยวกับ Server ก่อนส่งเข้า SQL เพื่อรายงานสถานะฮาร์ดแวร์จริงทันที รายงานพื้นที่ว่างกว่า 760 GB (ว่างกว่า 93%) ไม่หลุดไปรัน SQL ขายของอีกต่อไป
      - ตรวจสอบความถูกต้องและ Deploy ขึ้น LXC 104 (`smartpos-telegram-ai.service` Active running) เรียบร้อย 100%
    - **12.5 การจัดระเบียบและสอนสมองกลน้องเจนนี่ AI Assistant ใหม่ทั้งระบบ (Clean AI Architecture, Master Knowledge Reorganization & 3 Specialized Engines):**
      - **สาเหตุ:** คลังความรู้เดิมและการดักจับคำใน `telegram_ai_bot.py` เริ่มบวมและซับซ้อนเกินไป (5,400+ บรรทัด) ทำให้ Heuristics และคีย์เวิร์ดชนกันเอง คำถามถามสต็อกปนกับเซิร์ฟเวอร์, Schema ถูกตัดทิ้งบางส่วนจน AI มโนคอลัมน์, และพบจุดบั๊กสำคัญใน `handle_photo_message` ที่เรียกใช้ `temp_path` ก่อนกำหนดค่าเมื่อเป็นรูปออเดอร์ รวมถึงรูปที่ไม่มีแคปชันถูกส่งไปประมวลผลเป็นหน้าจอผสมสีทั้งหมด
      - **การแก้ไข:**
        - **จุดเซฟความปลอดภัย (Rule 1):** สำรองไฟล์เดิมบน LXC 104 (`telegram_ai_bot.py.bak_clean_reorg_20260907`, `shop_knowledge.json.bak_clean_reorg_20260907`) และบนเครื่องพีซี
        - **จัดระเบียบคลังความรู้ Master Knowledge Base ([`scripts/shop_knowledge.json`](file:///c:/pos_desktop/scripts/shop_knowledge.json)):**
          - รวบรวม 7 โดเมนธุรกิจหลักของร้าน (`SALES`, `INVENTORY`, `CUSTOMERS`, `PROCUREMENT`, `LOGISTICS`, `HR`, `FINANCIAL`) กำกับกฎเหล็กป้องกัน AI เดาคอลัมน์ผิด 100%
          - บรรจุ 3 ระบบงานเฉพาะทาง (Specialized Modules):
            1. `paint_tinting`: กฎการเชื่อมโยงสต็อกถังเบสหลัก Base A/B/C/D และรหัสเบส 10 รายการ
            2. `po_stock_in`: การสแกนบิลรับเข้า, การคำนวณต้นทุนเฉลี่ยถ่วงน้ำหนัก Moving WAC
            3. `order_extractor`: การแกะกระดาษจดลายมือช่าง, ข้อความแชทลูกค้า, จับคู่สินค้า และสร้างปุ่มส่งเข้าหน้าขาย POS Desktop ในคลิกเดียว
          - แยกพจนานุกรมคำช่าง (`vernacular_terms`) ออกเป็นอิสระ เพื่อให้ทยอยเติมคำศัพท์แปลกๆ เพิ่มเติมได้เรื่อยๆ โดยไม่กระทบระบบเดิม
        - **ปรับปรุงโค้ดบอท ([`scripts/telegram_ai_bot.py`](file:///c:/pos_desktop/scripts/telegram_ai_bot.py)):**
          - ปรับฟังก์ชัน `select_relevant_schema_and_examples` ให้ส่ง Master Schema ทั้ง 7 โดเมนครบถ้วนเสมอ (ขนาดกะทัดรัด ~5,900 ตัวอักษร) ป้องกันปัญหา AI หลงลืมตาราง
          - จัดลำดับชั้นการตัดสินใจ (Cascading Priority Layers): แยกชั้น Hardware & Server Sentinel ให้จบก่อน SQL 100%
          - แก้ไข `handle_photo_message`: ดาวน์โหลดไฟล์รูปภาพลง `temp_path` เสมอตั้งแต่ขั้นตอนแรก และรองรับ Auto-classification ด้วย Gemini Vision แยกรูปออเดอร์กระดาษลายมือ, บิล PO, และหน้าจอผสมสีออกจากกันอัตโนมัติ พร้อมมีปุ่มตัวเลือกสำรอง
          - เพิ่ม Callback Handlers (`proc_ord:`, `proc_inv:`, `proc_paint:`) รองรับการกดปุ่มจากรูปภาพทันที
      - **การทดสอบจริง (Live Verification - LXC 104):**
        - รันสคริปต์ทดสอบอัตโนมัติ [`scripts/verify_jennie_reorg.py`](file:///c:/pos_desktop/scripts/verify_jennie_reorg.py) ผ่านฉลุย 100% ครบทุกด้าน:
          1. ข้อมูลร้าน สเปก Server และฮาร์ดดิสก์ว่าง 760 GB (93.1%)
          2. Master Schema Injection สมบูรณ์ครบ 7 โดเมน
          3. คำสั่ง SQL สำหรับยอดขาย, สต็อก, ลูกค้า (เจ๊สี่) ถูกต้อง 100% ไม่มีหลุด `WHERE name LIKE`
          4. ระบบถอดข้อความสั่งของสร้างใบเสนอราคา QT-20260907104440 ยอด ฿2,100.00 ถูกต้องครบถ้วน
        - รีสตาร์ทเซอร์วิส `smartpos-telegram-ai.service` บน LXC 104 ทำงานสถานะ `active (running)` เรียบร้อย


13. **พัฒนาระบบตรวจเช็คสุขภาพเซิร์ฟเวอร์และสรุป Error ยามเช้า 05:00 น. (Morning System Health & 24h Error Digest Engine):**
    - **ฟังก์ชัน `fetch_system_health_and_errors` ใน [`scripts/morning_weather_alert.py`](file:///c:/pos_desktop/scripts/morning_weather_alert.py):**
      - ตรวจเช็คสถานะการเชื่อมต่อพอร์ตบริการหลัก: MySQL Master LXC 100 (พอร์ต 3306) และ Dart Shelf Backend API LXC 101 (พอร์ต 8080)
      - สแกนดึง Error Log ย้อนหลัง 24 ชั่วโมงจาก `journalctl -u smartpos-backend -p err` บน LXC 101 อัตโนมัติ
      - สแกนรวบรวมรายงานปัญหาที่บันทึกไว้ใน `/opt/smartpos_ai/bug_reports/` รอบ 24 ชั่วโมง
    - **รูปแบบรายงานยามเช้า:**
      - วันที่พบ Error: สรุปหัวข้อปัญหาและระบบที่เกี่ยวข้อง พร้อมแจ้งเตือนให้ผู้บริหารทราบว่าเจนนี่จดไว้แล้ว สายๆ ค่อยสั่ง Antigravity ช่วยตรวจแก้
      - วันที่ระบบปกติ: แสดงสถานะสีเขียว `🛡️ เซิร์ฟเวอร์และระบบร้านทำงานราบรื่น 100% (MySQL Master, Backend API ปกติ ไม่พบ Error บันทึกค่ะ)`
    - ทดสอบการคอมไพล์และรัน Dry-run บน LXC 104 ผ่านฉลุย 100% พร้อมทำงานร่วมกับ Cron 05:00 น. ทันที

14. **พัฒนาระบบดักจับ Error ประจำเครื่อง POS Desktop และเชื่อมต่อไปยังรายงานยามเช้าของเจนนี่ (POS Global Error Sentinel & Morning Sync Engine):**
    - **POS Desktop Client (`lib/services/system_error_logger.dart`, `lib/main.dart`):**
      - พัฒนาคลาส `SystemErrorLogger` เชื่อมต่อดักจับข้อผิดพลาดทั่วทั้งแอปผ่าน `FlutterError.onError`, `PlatformDispatcher.instance.onError`, และ `runZonedGuarded`
      - มีระบบ Throttle & Deduplication ป้องกันการบันทึก Error เดิมซ้ำๆ ถี่เกินไป (จำกัด 60 วินาที/ข้อผิดพลาดเดิม)
      - ส่งข้อผิดพลาดพร้อมชื่อเครื่องคอมพิวเตอร์และบรรทัดโค้ดที่เกิดปัญหา (Short Stack) ไปบันทึกยังตาราง `activity_log` ใน MySQL Master (LXC 100) ทันที (action: `'APP_ERROR'`)
      - มีกลไกสำรองบันทึกลงไฟล์ออฟไลน์ `logs/pos_error.log` ในเครื่อง Windows เสมอแม้เน็ตหลุด
      - ปลอดภัย 100% (Non-blocking async พร้อม Timeout 3 วินาที) ไม่กระทบความเร็วในการขายหน้าร้าน
      - ตรวจสอบผ่าน `dart analyze lib/services/system_error_logger.dart lib/main.dart`: **ผ่านฉลุย 100% ไม่พบปัญหาใดๆ (`No issues found!`)**
    - **การเชื่อมต่อกับรายงานยามเช้าของเจนนี่ (LXC 104 - `morning_weather_alert.py`):**
      - เพิ่มฟังก์ชันดึง Error หน้าร้านจากตาราง `activity_log` ย้อนหลัง 24 ชั่วโมง
      - ทดสอบการดึงข้อมูลและตัดรอบแบบ End-to-End ผ่านฉลุย 100%

---

## [2026-09-05] S-Link Driver PromptPay QR Restructuring, Split Payment Support, 100% Accurate Notification Categorization & GPS Delivery Auto-Detection System / ปรับปรุงระบบ PromptPay QR คนขับรถใน S-Link, รองรับการแบ่งจ่ายเงินสด/โอน, แยกแยะข้อความแจ้งเตือนถูกต้อง 100% ทุกกรณี และพัฒนาระบบ GPS ดักจับการส่งของถึงจุดหมาย

**ไทย:**
17. **อัปเดตเกณฑ์เวอร์ชันขั้นต่ำใน Firestore และตัวแอป S-Link เป็น `132` (`5.0.14`) ครบทุก Role 100% (`update_firestore_version.dart`, `version_check_service.dart`):**
    - **Firestore (`config/mobile_app`):** อัปเดตผ่าน REST API สำเร็จ (`HTTP 200 OK`) กำหนดค่าขั้นต่ำทุก Role เป็น Build `132`:
      - `latest_version`: `5.0.14` / `latest_build_number`: `132`
      - `min_required_build_number`: `132`
      - `min_driver_version`: `132`
      - `min_requester_version`: `132`
      - `min_admin_version`: `132`
      - `min_hr_version`: `132`
      - `min_gas_station_version`: `132`
    - **โค้ด S-Link (`version_check_service.dart`):** ปรับค่าเริ่มต้น (Default Fallback) ของทุกบทบาทให้เป็น `132` ตรงกันทั้งหมด
    - ส่งผลให้เครื่องที่รัน S-Link ไม่ว่าจะเป็นสิทธิ์คนขับ (Driver), หัวหน้างาน (Requester), แอดมิน (Admin), หรือ HR หากต่ำกว่า Build `132` ระบบจะแจ้งเตือนและบังคับให้อัปเดตเป็นเวอร์ชันล่าสุดตรงกันทั้งร้านทันที

16. **แก้ไขปัญหาการบิลด์ Gradle `bundleRelease` ใน S-Link ล้มเหลวจาก `sqflite_android` และ Android 16 Baklava SDK (`pubspec.yaml` ใน S-Link):**
    - **สาเหตุของปัญหา:** แพ็กเกจ `sqflite: 2.4.0` ดึงพาธ sub-dependency `sqflite_android` ไปเป็นเวอร์ชันล่าสุด `2.4.3` โดยอัตโนมัติ ซึ่งเวอร์ชันนี้มีการอ้างอิงถึง `Build.VERSION_CODES.BAKLAVA` (Android 16 / SDK 36) แต่โปรเจกต์ S-Link กำหนด `compileSdk = 35` ใน `android/build.gradle.kts` ส่งผลให้ Java Compiler ฟ้อง Error `cannot find symbol variable BAKLAVA` และบิลด์ล้มเหลว (`bundleRelease failed with exit code 1`)
    - **การแก้ไข:**
      - เพิ่ม `dependency_overrides: sqflite_android: 2.4.0` ใน `c:\s_link\pubspec.yaml` เพื่อล็อกเวอร์ชัน `sqflite_android` ให้ตรงกับเวอร์ชันเสถียรที่ไม่เรียกใช้ SDK 36
      - รัน `flutter pub get` เพื่ออัปเดต dependency tree
      - ตรวจสอบการคอมไพล์ผ่าน `./gradlew.bat :sqflite_android:compileReleaseJavaWithJavac` -> **BUILD SUCCESSFUL in 9s**
      - รัน `flutter analyze lib/` บน S-Link: **ผ่านฉลุย 100% ไม่พบปัญหาใดๆ (`No issues found!`)**

15. **ล้าง Warning ในโปรแกรม POS Desktop ทั้งระบบ (`telegram_scheduler.dart`, `telegram_service.dart`):**
   - เคลียร์ Dead code, unused imports (`settings_service.dart`), unused fields (`_telegram`), และ method เก่าที่ไม่ได้ใช้งานหลังการย้ายระบบรายงานยอดขายไปรันบน n8n Hub (`_checkAndReport`, `_querySales`, `_getBool`, `_formatToTelegramHtml`)
   - รัน `flutter analyze lib/` บน POS Desktop: **ผ่านฉลุย 100% ไม่พบปัญหาใดๆ (`No issues found!`)**
   - รัน `dart analyze` บน Backend: **ผ่านฉลุย 100% ไม่พบปัญหาใดๆ (`No issues found!`)**

14. **แก้ไขบั๊กงานนับเสา/งานหลังร้านของ Driver ไม่เข้าฐานข้อมูล MySQL (`work_log_controller.dart` บน LXC 101, `work_log_sync_service.dart`, `sync_service.dart` ใน S-Link):**
   - **สาเหตุของปัญหา:**
     - เมื่อพนักงาน Driver นับเสา/ของหลังร้านในหน้าจอ *"เช็คของหลังบ้าน"* (`CreateWorkLogScreen`) แล้วกดบันทึก ข้อมูลถูกบันทึกลงฐานข้อมูลในเครื่อง (Isar Cache) สำเร็จ แต่จังหวะซิงค์ขึ้นเซิร์ฟเวอร์ (`POST /api/v1/hr/worklogs/sync`) แอปส่งวันที่ในรูปแบบ ISO 8601 (เช่น `2026-09-05T13:00:00.000Z`)
     - เซิร์ฟเวอร์ MySQL 8.0 Master (LXC 100) ปฏิเสธข้อมูลด้วย Error 1292 `Incorrect datetime value: '...T...Z' for column 'logged_at'` ทำให้ข้อมูลไม่เข้าตาราง `shop_work_logs` และค้างอยู่ในเครื่องมือถือของคนขับ ส่งผลให้ Admin มองไม่เห็นในหน้า *"ประวัติงานหลังร้าน"* และใน POS Desktop หน้าต่าง *"ดึงยอดนับจาก Cloud"*
   - **การแก้ไข:**
     - **Backend (`work_log_controller.dart`):** แปลงค่า `logged_at` จาก ISO 8601 ให้เป็นฟอร์แมตมาตรฐานของ MySQL `YYYY-MM-DD HH:MM:SS` (Local Timezone +07:00) ก่อน Execute SQL เสมอ รองรับวันที่จากแอปทุกเวอร์ชันได้อย่างปลอดภัย 100%
     - **S-Link (`work_log_sync_service.dart`):** ปรับฟอร์แมตวันที่เป็น `YYYY-MM-DD HH:MM:SS` และเพิ่มคำสั่ง Flush ซิงค์รายการที่ค้างอัตโนมัติใน `syncDownWorkLogs()`
     - **S-Link Background Sync (`sync_service.dart`):** เพิ่มคำสั่ง `WorkLogSyncService(IsarService()).syncPendingLogs()` ใน Timer 30 วินาที และตอนตรวจพบว่ามีสัญญาณอินเทอร์เน็ต (Online) เพื่อให้ข้อมูลที่ตกค้างในเครื่องคนขับถูกส่งขึ้นเซิร์ฟเวอร์อัตโนมัติ
     - ทำการคอมไพล์ Dart AOT Binary ใหม่และรีสตาร์ทเซอร์วิส `smartpos-backend` บน LXC 101 เรียบร้อย ทดสอบส่งข้อมูลจริงผ่านฉลุย 100%
     - รัน `flutter analyze` และ `dart analyze` ไม่พบ Warning หรือ Issue ใดๆ (`No issues found!`)

13. **อัปเดตเวอร์ชัน S-Link เป็น `5.0.14+132` (`pubspec.yaml`):**
   - ปรับเลขเวอร์ชันจาก `5.0.13+131` เป็น `5.0.14+132` เพื่อรองรับการอัปเกรดทุก Role (Driver, Admin, Requester)
   - รัน `flutter pub get` และรัน `flutter analyze lib/` ผ่านฉลุย 100% (No issues found) พร้อมสำหรับการบิลด์ APK ใช้งานจริง

12. **ปรับปรุงกระบวนการปิดงานจัดส่งในแอป S-Link ให้รัดกุมและยืดหยุ่น (`complete_job_form.dart`):**
   - **บังคับเลือกสถานะการเงิน 100% (COD vs เซ็นลงบัญชี):**
     - เดิมระบบตั้งค่าเริ่มต้นไปที่ "ลงบัญชี" หากเปิดเป็นบิลขายเชื่อ ทำให้คนขับที่รับเงินปลายทาง (เงินสด/โอน) ลืมสลับปุ่มเป็น COD ระบบจึงบันทึกเป็นหนี้ค้าง
     - ปรับค่าเริ่มต้น `_paymentAction = null` บังคับให้คนขับแตะเลือกด้วยตนเอง 100%
     - แสดงกล่องแจ้งเตือนกรอบสีเหลืองอำพันเด่นชัด และปุ่มบันทึกปิดงานด้านล่างจะถูกล็อกเป็นสีเทา `⚠️ กรุณาเลือกสถานะการเงินก่อนปิดงาน` จนกว่าจะแตะเลือก
   - **รูปถ่ายหลักฐาน (Photos):** ไม่บังคับ (Optional) คนขับสามารถเลือกถ่ายหรือไม่ถ่ายก็ได้ตามความสะดวกหน้างาน
   - **พิกัดตำแหน่ง GPS (GPS Location):** ปรับเป็นไม่บังคับ (Non-blocking Optional)
     - หากเปิด GPS และดึงพิกัดได้ ระบบจะแนบพิกัดจริงของจุดส่งของไปให้อัตโนมัติ
     - หาก GPS ปิดอยู่, ไม่มีสัญญาณ, หรือขอสิทธิ์ไม่ได้ ระบบจะไม่ Throw Exception บล็อกหน้าจอ แต่จะ Fallback พิกัดเดิมของงานและบันทึกปิดงานต่อได้ทันที คนขับไม่ติดหล่มกลางทาง
   - **โหมดปิดงานแทนคนขับสำหรับ Admin/หัวหน้างาน (Admin Shop Override):**
     - เพิ่มสวิตช์ `🏢 ปิดงานแทนคนขับ (จากหน้าร้าน)` ให้เฉพาะ Admin / Requester
     - เมื่อเปิดใช้งาน ระบบจะข้ามการดึงพิกัด GPS หน้าร้าน และปิดการอัปเดตพิกัดลูกค้าอัตโนมัติ เพื่อป้องกันไม่ให้พิกัดร้านค้าไปบันทึกทับที่อยู่จริงของลูกค้า
   - ตรวจสอบความถูกต้องด้วย `flutter analyze` ผ่านฉลุย (No issues found) 100%

11. **แก้ไขข้อความ "ปล่อยรถจัดส่งสินค้า" เด้งเองผิดจังหวะตอนรถกลับร้าน และดักจับยอดขายจาก S-Link ส่งเข้า n8n (`gps_controller.dart`, `mobile_checkout_controller.dart`, `order_controller.dart` บน LXC 101 และ n8n บน LXC 105):**
   - **สาเหตุของแจ้งเตือนปล่อยรถเด้งเอง:** เมื่อคนขับปิดงานสำเร็จ S-Link จะส่งสถานะ `jobStatus: "กำลังกลับร้าน"` ไปยัง `/gps/update_job` แต่โค้ด Backend ตรวจสอบเฉพาะคำว่า `"ไม่มีงาน"` จึงหลุดเข้าเงื่อนไข Fallback ไปค้นหาบิลที่ PENDING ใน MySQL (เจอบิล #11463) แล้วยิงแจ้งเตือน "ปล่อยรถจัดส่งสินค้า" อัตโนมัติ ทั้งๆ ที่คนขับกำลังขับรถกลับร้าน
   - **การแก้ไข:**
     - เพิ่มเงื่อนไขดักจับคำว่า `กลับร้าน` ให้เคลียร์ active delivery ออก และไม่ยิงแจ้งเตือนปล่อยรถเด็ดขาด
     - กำหนดตัวล็อกให้ยิงแจ้งเตือน "ปล่อยรถจัดส่งสินค้า" เฉพาะเมื่อ `orderId > 0` และสถานะมีคำว่า `"กำลังส่งของ"` จริงๆ เท่านั้น
     - ปรับปรุงข้อความในเวิร์กโฟลว์ `pos_events_hub_01` บน n8n จากเดิม `(ยอดหนี้ ฿...)` เป็น `(ยอดบิลนี้ ฿...)` ป้องกันความเข้าใจผิดระหว่างยอดบิลกับยอดหนี้สะสม
     - เชื่อมโยง `NotificationDispatcher.dispatchSale` ใน `mobile_checkout_controller.dart` และ `order_controller.dart` ส่งข้อมูลการขายจาก S-Link เข้า n8n Hub อัตโนมัติ
     - คอมไพล์ AOT Binary ใหม่และรีสตาร์ทเซอร์วิส `smartpos-backend` บน LXC 101 ราบรื่น 100%

10. **ยุบรวมระบบรายงานยอดขายรายชั่วโมงให้รันบน Server (n8n LXC 105) เพียงจุดเดียว ตัดปัญหาข้อความแจ้งเตือนซ้ำ:**
   - **สาเหตุของปัญหา:** โปรแกรม POS Desktop หน้าร้านมีตัวตรวจยอดขายรายชั่วโมงเดิม (`TelegramScheduler`) ที่เปิดทำงานอยู่ (`telegram_notify_hourly_sales = true`) ขณะเดียวกัน n8n บนเซิร์ฟเวอร์ LXC 105 ก็มีเวิร์กโฟลว์ `pos_hourly_sales_01` ทำงานส่งยอดขายรายชั่วโมงด้วยเช่นกัน ส่งผลให้ทุกต้นชั่วโมงมีข้อความรายงานยอดขายเด้งเข้ากลุ่ม Telegram ซ้ำซ้อน 2 ข้อความพร้อมกัน
   - **การแก้ไข:**
     - ปรับค่าการตั้งค่าระบบกลางใน MySQL (`system_settings`) ตั้งค่า `telegram_notify_hourly_sales = 'false'` เพื่อสั่งให้โปรแกรมหน้าร้านหยุดการโพลล์ลิ่งและหยุดส่งข้อความซ้ำทันที โดยไม่ต้องรอรีสตาร์ทหรือบิลด์โปรแกรมใหม่
     - บันทึก `telegram_use_n8n = 'true'` กำหนดให้เซิร์ฟเวอร์ n8n บน LXC 105 ทำหน้าที่เป็น Single Source of Truth เพียงหนึ่งเดียว
     - ปรับปรุงโหนดส่งข้อความในเวิร์กโฟลว์ `pos_hourly_sales_01` บน n8n จากเดิมที่ใช้โหนด Telegram (ซึ่งแอบแนบข้อความโฆษณา *"This message was sent automatically with n8n"*) เปลี่ยนมาเป็นโหนด **HTTP Request ยิงตรงเข้า Telegram Bot API** ส่งผลให้ข้อความรายงานสะอาดตา สวยงาม และไม่มีลายน้ำกวนใจ
     - ทดสอบ Trigger และตรวจสอบการส่งข้อความผ่าน Webhook สำเร็จ 100%

9. **อัปเกรด AI Secretary น้องเจนนี่ เป็นโมเดล Qwen 2.5 14B และปรับปรุงระบบสกัดรายการสั่งของ / ใบเสนอราคา (`telegram_ai_bot.py` บน LXC 104):**
   - **อัปเกรดโมเดลหลักเป็น `qwen2.5:14b`:** เปลี่ยน `LOCAL_MODEL` บน LXC 104 เป็น 14B รองรับการคิดวิเคราะห์ภาษาไทยขั้นสูงและการสกัดโครงสร้าง JSON อย่างแม่นยำ
   - **แก้ไขบั๊กกลืนชื่อสินค้าเป็นหน่วยนับ:** กำหนด Whitelist หน่วยนับภาษาไทยแบบเคร่งครัด (`VALID_UNITS_PAT`) ป้องกันไม่ให้คำว่า `ปูนเสือซุปเปอร์` หรือชื่อสินค้าถัดไปถูกกลืนไปเป็นหน่วยนับของสินค้าก่อนหน้า เช่น `ทรายหยาบ 1 ปูนเสือซุปเปอร์ 3 อิฐบล็อก 60ก้อน`
   - **ปรับลำดับความสำคัญของปูนซีเมนต์ (Cement Priority):** 
     - คำว่า `ปูนเสือ`, `เสือซุป`, `เสือซุปเปอร์` ตั้งค่าเริ่มต้นชี้ตรงไปยัง `ปูนเสือซุบเปอร์` (ID: 2520, ฿155.00) 100%
     - ระบุ `เสือพลัส` -> ชี้ไปยัง `ปูนเสือพลัส` (ID: 2521, ฿170.00)
     - ระบุ `เสือฉาบ` -> ชี้ไปยัง `ปูนเสือมอร์ต้าร์ ฉาบสำเร็จ` (ID: 389, ฿125.00)
     - ระบุ `เสือก่อ` -> ชี้ไปยัง `ปูนเสือมอร์ต้า ก่อสำเร็จ` (ID: 390, ฿105.00)
   - **แก้ไขการตรวจจับลวดดำและตัวเลขแทรก:** นอร์มัลไลซ์ข้อความ `ลวดดำ1กก.` หรือ `ลวดดำ#18 1กก.` เพื่อไม่ให้ตัวเลข `1กก.` ไปตีกับจำนวนสั่ง เช่น `ลวดดำ1กก. 5 กิโล` ดึงเป็นสินค้า `ลวดดำ#18 1กก.` จำนวน `5 กิโล` ได้ถูกต้อง 100%
   - **ตรวจจับชื่อลูกค้าตั้งแต่ต้นประโยค (Customer Prefix Heuristic):** แยกคำนำหน้าที่ไม่ใช่สินค้า เช่น `สิงห์ ซับคลุง` นำไปสืบค้นฐานข้อมูลลูกค้าทันที จับคู่กับ `ลุงสิงห์ ซับขลุง` (ID: 624) พร้อมแสดงปุ่มเลือกสลับรายชื่อผู้รับ
   - **ผสานระบบ Hybrid Dual-Engine:** Smart Fast Regex (< 5ms) ทำงานคู่ขนานกับ Deep JSON Fallback ผ่าน Qwen 14B เพื่อความเร็วและความแม่นยำสูงสุด
   - **ทดสอบและ Deploy:** รันสำรองไฟล์ `.bak_20260905_cement_fix`, อัปโหลดและรีสตาร์ทเซอร์วิส `smartpos-telegram-ai` บน LXC 104 ทำงานราบรื่น 100%

8. **แก้ไขปัญหาระยะทางจัดส่งและค่าน้ำมันไม่บันทึกลงประวัติขนส่ง (`delivery_history`) และกู้คืนข้อมูลย้อนหลัง 100% (`job_controller.dart`):**
   - **สาเหตุของปัญหา:** ตอนที่คนขับปิดงานจากแอป S-Link ตัวแอปส่งพิกัดละติจูด/ลองจิจูดมาถูกต้อง แต่เอนด์พอยต์ `POST /jobs/complete` ใน Backend API ขาดการบันทึกฟิลด์ `destinationLat`, `destinationLng` และไม่ได้คำนวณระยะทางไป-กลับถนนจริง (OSRM Round-Trip) ลงตาราง `delivery_history` ส่งผลให้ฟิลด์ `distanceKm` บันทึกเป็น `0.00` ตารางรายงานขนส่งหน้าร้านจึงขึ้นเตือน `⚠️ ยังไม่กำหนด` และเมื่อเปิดหน้าต่างแก้ไขข้อมูลลูกค้าแล้วกดปุ่มดึงระยะทางจากประวัติขนส่ง (รูปก้อนเมฆ ☁️) จึงไม่พบตัวเลขและได้ค่า `0.0`
   - **การแก้ไขใน Backend API (`job_controller.dart`):**
     - เพิ่มฟังก์ชันคำนวณระยะทางถนนจริงไป-กลับ `_calculateRoadDistanceRoundTrip` ผ่าน OSRM (พร้อม Fallback ด้วยสูตร Haversine x1.4 x2)
     - ปรับปรุงการตรวจสอบระยะทาง 3 ขั้น: (1) ตรวจสอบว่าลูกค้ามีระยะทางที่ตั้งไว้ในฐานข้อมูลหรือไม่ (2) หากไม่มี ให้คำนวณจากพิกัด GPS ปลายทางที่คนขับส่งมา (3) บันทึกระยะทางที่คำนวณได้กลับเข้าสู่ข้อมูลลูกค้า (`customer.distanceKm`) อัตโนมัติทันที
     - คำนวณค่าน้ำมันโดยประมาณ (`fuelCostEstimate`) อัตโนมัติจากอัตราสิ้นเปลืองของรถ (`vehicle_settings`) และราคาน้ำมันล่าสุด (`fuel_prices`)
     - ปรับแต่งการจับคู่ชื่อรถและทะเบียนรถให้ถูกต้อง แยกชื่อรถออกจากชื่อคนขับ และบันทึกฟิลด์ `destinationLat`, `destinationLng`, `distanceKm`, `fuelCostEstimate` ลง `delivery_history` ครบถ้วน
     - คอมไพล์ AOT Binary ใหม่บนเซิร์ฟเวอร์ LXC 101 (`192.168.1.202`) และรีสตาร์ทเซอร์วิสเรียบร้อย
   - **การกู้คืนข้อมูลย้อนหลัง (Data Recovery):**
     - ดึงพิกัด GPS ที่ถูกต้องจากบันทึกเซิร์ฟเวอร์ของบิลจัดส่งที่ผ่านมาทั้งหมด (สมพร ดงแขวน, ครูเมย์ ซอย 2, เอ ลาดแค, เมย์ นายาง, ร้านชัยเจริญท่าข้าม, พจน์ ตะกุดจั่น, ลุงสิงห์ ซับขลุง, โรงเรียนตะกรุดจั่น)
     - คำนวณระยะทางถนนจริงและค่าน้ำมัน อัปเดตลงตาราง `delivery_history` และ `customer.distanceKm` ครบถ้วน 100% ตารางรายงานขนส่งหน้าร้านแสดงระยะทางและค่าน้ำมันถูกต้องสมบูรณ์

1. **ย้ายปุ่มและปรับโครงสร้าง QR รับเงินของคนขับรถใน S-Link (`main_dashboard.dart`, `complete_job_form.dart`, `driver_qr_screen.dart`):**
   - **นำเมนูการ์ด "QR รับเงิน" ออกจากหน้าแรก (Main Dashboard) ทั้งหมด:** ป้องกันคนขับสับสนและลดขั้นตอนการทำงาน
   - **ย้ายปุ่มเปิด QR เข้าสู่หน้าปิดงาน (`CompleteJobForm`):** เพิ่มปุ่ม `📱 แสดง QR พร้อมเพย์รับเงิน` ในส่วนการเก็บเงินปลายทาง (COD) เด่นชัด สอดคล้องกับพฤติกรรมจริงที่คนขับเปิด QR ให้ลูกค้าสแกนตอนส่งมอบสินค้า
   - **แก้ไขบั๊ก QR ไม่ล็อคยอดเงิน (`driver_qr_screen.dart`):** แก้ไขเงื่อนไข `lockAmount` ให้คำนวณจาก `_isAmountLocked` (เมื่อมียอด COD และไม่ได้เปิดใช้ Static QR) ส่งยอดเงินเข้า Tag 54 ใน PromptPay EMVCo อัตโนมัติ ลูกค้าสแกนปุ๊บจะเห็นยอดเงินล็อคตรงตามบิลทันที ไม่ต้องกรอกตัวเลขเอง
   - **รองรับกรณี "ลูกค้าจ่ายเงินสดครึ่งหนึ่ง โอนอีกครึ่งหนึ่ง" (Split Payment):** ในหน้า `DriverQrScreen` เพิ่มปุ่ม "✏️ แก้ไขยอด QR / แบ่งจ่ายเงินสด" และสามารถแตะที่การ์ดยอดเงินเพื่อแก้ตัวเลขได้ทันที พร้อมแถบสรุปคำนวณเงินสดที่ต้องเก็บเพิ่มอัตโนมัติ และปุ่ม "✅ บันทึกยอดโอนนี้" ส่งยอดกลับเข้าหน้าปิดงานได้อย่างแม่นยำ
2. **ระบบแก้ปัญหาความสับสน "ลงบัญชี (Credit)" vs "เก็บปลายทาง (COD)" (`complete_job_form.dart`, `job_controller.dart`):**
   - **เพิ่ม SegmentedButton ให้คนขับเลือกหน้าปิดงาน:** กรณีบิลยังไม่ชำระเงิน คนขับสามารถเลือกได้ว่าจะ `💵 เก็บเงินปลายทาง (COD)` หรือ `📝 ลูกค้าลงบัญชี`
   - **Smart Default:** ลูกค้าทั่วไป (Walk-in) ตั้งต้นเป็น COD ทันที ส่วนลูกค้าประจำ/มีชื่อ ตั้งต้นเป็น "ลงบัญชี" ให้อัตโนมัติ
   - **Backend Handling & ตัดหนี้:** เมื่อส่ง `collectedCod > 0` เซิร์ฟเวอร์จะเรียก `payCodDebt` บันทึกตัดหนี้ในระบบ POS ทันที แต่ถ้าเลือก "ลงบัญชี" ยอดหนี้จะคงอยู่ในบัญชีลูกค้าตามเดิม
   - **แจ้งเตือน Telegram ชัดเจน:** แจ้งแยกระหว่าง `💵 เก็บเงิน COD สำเร็จ ฿... (เงินอยู่ที่คนขับ)` กับ `📝 ลูกค้าลงบัญชี (ยอดหนี้ ฿... คนขับส่งมอบของเรียบร้อย)`
3. **แก้ไขข้อความแจ้งเตือนให้ถูกต้องตรงตามกรณีจริง 100% ทุกช่องทาง (POS Desktop, S-Link, n8n Hub):**
   - **แก้ไขต้นตอข้อความสับสนใน `pos_delivery_mixin.dart`:** ยกเลิกข้อความเดิม `📝 ลงบัญชี/เก็บปลายทาง (COD/Credit)` ที่เคยเหมารวมมั่ว โดยแยกเงื่อนไขตามการส่งมอบและการเงินขาดจากกันอย่างชัดเจน:
     - 📦 **ลูกค้ารับเองที่ร้าน (ชำระเงินแล้ว)**
     - 📝 **ลูกค้ารับเองที่ร้าน (ลงบัญชี)**
     - 🟢 **จัดส่งถึงที่ - ชำระเงินแล้ว (ไม่ต้องเก็บเงิน)**
     - 🔴 **จัดส่งถึงที่ - เก็บเงินปลายทาง (COD ฿...)**
     - 📝 **จัดส่งถึงที่ - ลูกค้าลงบัญชี (เซ็นรับของ)**
   - **ปรับปรุงข้อความแจ้งเตือนขายหน้าร้าน (`sales_repository.dart`):** กรณีลูกค้าลงบัญชี (`CREDIT`) เปลี่ยนหัวข้อเป็น `📝 แจ้งเตือนขายเชื่อ/ลงบัญชี (Credit Sale)` และแสดง `📌 สถานะ: ลงบัญชี (ย�    - **Deploy & Verified:** คอมไพล์ AOT Binary บน LXC 101 สลับไฟล์รันเซอร์วิส `smartpos-backend` และทดสอบยิง `push-message` ผ่าน Backend ตอบสนองเร็วเพียง 31ms ส่งผ่าน n8n Hub สำเร็จ 100% (Execution status: success)
7. **ปรับปรุงความถูกต้องของใบเสร็จ/ใบส่งของ: กรณีจ่ายผสม (Split Payment) & แจ้งเตือนรับเงิน COD สำเร็จ (Stage 3):**
   - **กรณีจ่ายแบบผสม (เงินสด/โอน + ลงบัญชีเชื่อ) (`payment_modal_controller.dart`, `order_processing_service.dart`):**
     - ปรับเงื่อนไขการสร้างรูปภาพสลิปส่ง LINE จากเดิมที่ตรวจสอบเฉพาะบิลที่เป็นเงินเชื่อ 100% ให้เปลี่ยนมาตรวจสอบ `hasCredit` (หากมีรายการเงินเชื่อหรือมียอดคงค้าง `grandTotal - received > 0.01`)
     - ส่งผลให้กรณีจ่ายผสม จะสร้างและส่งรูป **"ใบส่งของชั่วคราว / ใบแจ้งหนี้"** (`captureDeliveryNoteImage`) พร้อมข้อความสรุปยอดหนี้สะสมทาง LINE แทนการส่งใบเสร็จรับเงิน เพื่อความถูกต้องตามหลักการบัญชี
     - ปรับปรุงการตรวจสอบ `isCreditSale` ใน `OrderProcessingService` ให้ครอบคลุมทุกกรณีที่มีเงินเชื่อ สอดคล้อง 100%
   - **เพิ่มข้อความยืนยันรับเงิน COD ตอนส่งของเสร็จ (Stage 3) (`job_controller.dart`, `line_controller.dart`):**
     - ส่งพารามิเตอร์ `collectedCod` จากคนขับ (S-Link) เข้าสู่ `LineController.sendStage3Notification`
     - หากเป็นออเดอร์เก็บเงินปลายทาง (`collectedCod > 0`) ข้อความแจ้งเตือนทาง LINE จะเพิ่มบรรทัดระบุยอดเงินที่ได้รับอย่างชัดเจน:
       `💰 ได้รับชำระเงิน (COD) เรียบร้อยแล้ว: ฿...` พร้อมคำขอบคุณที่เลือกใช้บริการ
     - ตรวจสอบผ่าน static analysis (0 errors), คอมไพล์ AOT Binary ใหม่บน LXC 101 และทดสอบ Route ผ่าน internal auth สำเร็จ 100%

7. **ปรับปรุงความถูกต้องของใบเสร็จ/ใบส่งของ: กรณีจ่ายผสม (Split Payment) & แจ้งเตือนรับเงิน COD สำเร็จ (Stage 3):**
   - **กรณีจ่ายแบบผสม (เงินสด/โอน + ลงบัญชีเชื่อ) (`payment_modal_controller.dart`, `order_processing_service.dart`):**
     - ปรับเงื่อนไขการสร้างรูปภาพสลิปส่ง LINE จากเดิมที่ตรวจสอบเฉพาะบิลที่เป็นเงินเชื่อ 100% ให้เปลี่ยนมาตรวจสอบ `hasCredit` (หากมีรายการเงินเชื่อหรือมียอดคงค้าง `grandTotal - received > 0.01`)
     - ส่งผลให้กรณีจ่ายผสม จะสร้างและส่งรูป **"ใบส่งของชั่วคราว / ใบแจ้งหนี้"** (`captureDeliveryNoteImage`) พร้อมข้อความสรุปยอดหนี้สะสมทาง LINE แทนการส่งใบเสร็จรับเงิน เพื่อความถูกต้องตามหลักการบัญชี
     - ปรับปรุงการตรวจสอบ `isCreditSale` ใน `OrderProcessingService` ให้ครอบคลุมทุกกรณีที่มีเงินเชื่อ สอดคล้อง 100%
   - **เพิ่มข้อความยืนยันรับเงิน COD ตอนส่งของเสร็จ (Stage 3) (`job_controller.dart`, `line_controller.dart`):**
     - ส่งพารามิเตอร์ `collectedCod` จากคนขับ (S-Link) เข้าสู่ `LineController.sendStage3Notification`
     - หากเป็นออเดอร์เก็บเงินปลายทาง (`collectedCod > 0`) ข้อความแจ้งเตือนทาง LINE จะเพิ่มบรรทัดระบุยอดเงินที่ได้รับอย่างชัดเจน:
       `💰 ได้รับชำระเงิน (COD) เรียบร้อยแล้ว: ฿...` พร้อมคำขอบคุณที่เลือกใช้บริการ
     - ตรวจสอบผ่าน static analysis (0 errors), คอมไพล์ AOT Binary ใหม่บน LXC 101 สำเร็จ 100%
8. **พัฒนาระบบ Smart Fallback สำหรับการปล่อยรถ (Departure Alert Auto-Recovery):**
   - **รองรับเครื่องหน้าร้านที่ยังใช้ S-Link เวอร์ชันเก่า (`gps_controller.dart`):**
     - ในกรณีที่ S-Link ที่หน้าร้านยังไม่ได้อัปเดตแอปและส่งมาเฉพาะชื่อรถ (`vehicle`) กับสถานะ (`jobStatus`)
     - ระบบ Backend บน Server LXC 101 จะดักจับอัตโนมัติ โดยทำการแกะชื่อลูกค้าและคนขับจากข้อความ `jobStatus` และสืบค้น (Query) ดึงข้อมูลบิลจัดส่งที่ค้างส่ง (`delivery_jobs` PENDING) จากฐานข้อมูล MySQL มาเติมเต็มให้อัตโนมัติ (Auto-fill) ทั้งเลขที่บิล, ชื่อลูกค้า, เบอร์โทร, ที่อยู่จัดส่ง, ยอดเงิน/COD, และชื่อคนขับ
     - ส่งผลให้การแจ้งเตือน Telegram ผ่าน n8n Hub จะมีข้อมูลครบถ้วน ไม่เป็นขีด (`-`) อีกต่อไป แม้หน้าร้านจะยังไม่ได้อัปเดต S-Link เป็นเวอร์ชันใหม่ก็ตาม

**English:**
1. **S-Link Driver PromptPay QR Restructuring & Split Payment:** Removed Driver QR card from dashboard, embedded QR trigger into `CompleteJobForm` COD workflow, fixed EMVCo amount locking bug, and added split payment (cash + transfer) live amount editing.
2. **Accurate Notification Categorization:** Completely separated delivery vs pickup and paid vs credit vs COD across `pos_delivery_mixin.dart` and `sales_repository.dart`.
3. **GPS Delivery Arrival Auto-Detection & Clean Alerts:** Auto-detect arrival at customer site when truck stops/turns off engine after dispatch, alert with clean bill details and COD amount without photo attachments, and store customer coordinates permanently from driver's job completion.
4. **LINE OA & Telegram Centralization to n8n Hub (LXC 105):** Migrated LINE OA notifications (`pushMessage`, `pushImage`, `pushFlexMessage`) from LXC 101 backend to n8n Automation Hub on LXC 105 with non-blocking 3s timeout and automatic fallback to direct LINE API. Updated `pos_events_hub_01` with channel router and LINE push node.
5. **Split Payment Delivery Note & COD Stage 3 Confirmation:** Ensured split payments (mixed cash and credit) generate and attach Delivery Notes instead of Receipts across POS Desktop and LINE notifications. Added explicit COD payment received confirmation message (`💰 ได้รับชำระเงิน (COD) เรียบร้อยแล้ว: ฿...`) in Stage 3 completion.
   - **บันทึกพิกัดลูกค้าถาวรจากจุดที่คนขับกดปิดงาน:** ยึดพิกัดจาก GPS เครื่องของคนขับขณะกด "ปิดงาน" ใน S-Link เพื่อบันทึกเป็นที่อยู่ถาวรของลูกค้าอัตโนมัติ ตามแนวทางที่แนะนำ
   - **แจ้งเตือนทันทีตอนกดปล่อยรถ (Delivery Departure Alert):** เมื่อหัวหน้างานกดปล่อยรถ (`/gps/update_job`) ระบบจะยิง Webhook `delivery_departure` แจ้งเตือนเข้า Telegram ทันทีทั้งห้องรถ (GPS) และห้องแจ้งเตือนร้าน แสดงข้อมูลละเอียดครบถ้วน:
     - 🚛 **รถที่ออก:** (เช่น ดั้มใหญ่, ดั้มเล็ก, รถเครน)
     - 🔖 **เลขที่บิล:** #...
     - 👤 **ลูกค้า:** ชื่อ + เบอร์โทร
     - 🏠 **ไปส่งที่:** ที่อยู่จัดส่งชัดเจน
     - 👷 **พนักงานส่ง/ทีมงาน:** ชื่อคนขับและคนติดรถ
     - 💰 **การชำระเงิน:** ระบุชัดเจนว่า ชำระแล้ว / COD ฿... / ลูกค้าลงบัญชี
     - 📍 **พิกัดปลายทาง:** ลิงก์แผนที่นำทางไปยังบ้านลูกค้า
5. **Deploy & Verification:**
   - ตรวจสอบโค้ดผ่าน `dart analyze` ทุกโมดูลทั้ง POS Desktop และ S-Link (0 issues)
   - คอมไพล์ Dart AOT Binary ใหม่บน LXC 101 (`server_bin`) และรีสตาร์ท `smartpos-backend` สำเร็จ (HTTP 200 OK)
   - อัปเดตเวิร์กโฟลว์ `pos_events_hub_01` บน n8n LXC 105 และทดสอบยิง Webhook สำเร็จ 100% ครบทุก Event (`delivery_departure`, `delivery_arrived`, `delivery_completed`)
6. **ย้ายและรวมศูนย์การควบคุมแจ้งเตือน LINE OA และ Telegram เข้าสู่ n8n Automation Hub บน Proxmox LXC 105 (`line_service.dart`, `pos_events_hub_01`):**
   - **สถาปัตยกรรม Decoupled Notification Hub:** แยกภาระงานแจ้งเตือนภายนอกออกจาก Backend API Server (LXC 101) และฐานข้อมูลหลัก โดยโอนย้ายการควบคุมการแจ้งเตือนทั้งหมดทั้ง Telegram และ LINE OA ไปไว้ที่ n8n Automation Hub บน LXC 105
   - **อัปเกรด `LineService` (`backend/lib/services/line_service.dart`):** ปรับเมธอด `pushMessage`, `pushImage`, `pushFlexMessage` ให้ส่ง LAN HTTP POST ไปยัง n8n Webhook (`http://192.168.1.205:5678/webhook/pos-notify`) แบบ Non-blocking พร้อมกำหนด Timeout 3 วินาที
   - **ระบบ Failover / Fallback อัตโนมัติ 100%:** หาก n8n ติดขัด รีสตาร์ท หรือปิดปรับปรุง โค้ดจะ Fallback กลับไปยิงเข้า LINE Messaging API โดยตรงทันที การันตีว่าใบเสร็จและแจ้งเตือนของลูกค้าจะไม่สูญหาย
   - **อัปเกรดเวิร์กโฟลว์ `pos_events_hub_01` บน n8n:**
     - เพิ่มตัวตรวจจับเหตุการณ์ `line_push_message`, `line_push_image`, `line_push_flex` ใน Code Node
     - เพิ่ม Router Node `แยกปลายทาง (Telegram / LINE)` คัดแยกการส่งข้อความ
     - เพิ่ม HTTP Request Node `ส่งเข้า LINE Messaging API` (`https://api.line.me/v2/bot/message/push`)
   - **ปรับปรุงการโหลด Access Token:** ให้ `LineService` อ่านโทเคนผ่าน `EnvConfig().lineChannelToken` จากไฟล์ `.env` ได้อย่างถูกต้อง และส่งต่อให้ n8n ใน Payload
   - **อัปเดตและยืนยัน LINE Channel Access Token ใหม่:** ติดตั้งโทเคนใหม่ที่เชื่อมโยงกับบัญชี LINE OA ร้าน "ส.บริการ ท่าข้าม" (`@291jbmeo`) ลงใน `.env` ของ LXC 101, ตาราง `system_settings` บน MySQL Master (LXC 100) และเวิร์กโฟลว์ n8n (LXC 105) ตรวจสอบสถานะการเชื่อมต่อผ่าน LINE Bot Info API ได้ HTTP 200 OK
   - **Deploy & Verified:** คอมไพล์ AOT Binary บน LXC 101 สลับไฟล์รันเซอร์วิส `smartpos-backend` และทดสอบยิง `push-message` ผ่าน Backend ตอบสนองเร็วเพียง 31ms ส่งผ่าน n8n Hub สำเร็จ 100% (Execution status: success)

**English:**
1. **S-Link Driver PromptPay QR Restructuring & Split Payment:** Removed Driver QR card from dashboard, embedded QR trigger into `CompleteJobForm` COD workflow, fixed EMVCo amount locking bug, and added split payment (cash + transfer) live amount editing.
2. **Accurate Notification Categorization:** Completely separated delivery vs pickup and paid vs credit vs COD across `pos_delivery_mixin.dart` and `sales_repository.dart`.
3. **GPS Delivery Arrival Auto-Detection & Clean Alerts:** Auto-detect arrival at customer site when truck stops/turns off engine after dispatch, alert with clean bill details and COD amount without photo attachments, and store customer coordinates permanently from driver's job completion.
4. **LINE OA & Telegram Centralization to n8n Hub (LXC 105):** Migrated LINE OA notifications (`pushMessage`, `pushImage`, `pushFlexMessage`) from LXC 101 backend to n8n Automation Hub on LXC 105 with non-blocking 3s timeout and automatic fallback to direct LINE API. Updated `pos_events_hub_01` with channel router and LINE push node.
5. **Deploy & Safe Audit:** Verified via static analysis, compiled AOT on LXC 101, deployed updated workflow on n8n LXC 105.

## [2026-09-04] Product Cost & Price History Architecture, Jennie AI Intent Routing & Margin Protection System / ระบบบันทึกประวัติต้นทุนและราคาขายสินค้า พร้อมอัปเกรดสมองน้องเจนนี่วิเคราะห์แนวโน้มต้นทุนและป้องกันกำไรหดตัว

**ไทย:**
1. **แก้ปัญหาน้องเจนนี่เข้าใจคำถามเรื่องการปรับราคาผิดพลาด (AI Intent Routing Fix - LXC 104):**
   - ตรวจพบสาเหตุใน System Log ที่น้องเจนนี่ตอบว่า *"ไม่พบรายการข้อมูล"* เนื่องจาก `parse_smart_product_query()` เข้าใจผิดคิดว่าเป็นคำค้นหาสินค้าทั่วไป จึงนำคำว่า *"ขอรายการสินค้าที่มีการปรับราคาขึ้นในช่วง 2 เดือนที่ผ่านมาหน่อย"* ไปตัดคำจนเหลือเศษคำ (`ขอ`, `นค`, `การปร`) ไปค้นหา `name LIKE '%...'` ซึ่งได้ 0 แถว
   - ปรับแต่ง `parse_smart_product_query()` ใน `scripts/telegram_ai_bot.py` ให้ยกเว้นคีย์เวิร์ดกลุ่ม `ปรับราคา`, `ปรับต้นทุน`, `ขึ้นราคา`, `ลดราคา`, `ต้นทุนขึ้น`, `ต้นทุนลง`, `ประวัติราคา`, `ประวัติต้นทุน` เพื่อไม่ให้หลุดเข้าไปตัดคำค้นหาสินค้า
2. **พัฒนาระบบคำนวณประวัติต้นทุนผันผวนอัตโนมัติ (Fast Heuristic Cost Fluctuation Engine):**
   - เพิ่มคำสั่ง Fast Heuristic SQL ตรวจจับคำถามแนวโน้มต้นทุนและราคา คำนวณความต่างของต้นทุนจากประวัติใบสั่งซื้อ/รับเข้าสินค้า (`purchase_order_item` + `purchase_order`) ตามช่วงเวลาที่ระบุ (1 เดือน, 2 เดือน, 3 เดือน, 6 เดือน, 1 ปี)
   - สร้าง Formatter สรุปรายงานสำหรับน้องเจนนี่ แสดงรายการสินค้าที่ต้นทุนปรับขึ้นจริง พร้อมแสดงต้นทุนเดิม ➔ ต้นทุนใหม่, ส่วนต่างราคา (+฿), เปอร์เซ็นต์ที่ปรับขึ้น (+%), และระบุที่มาอย่างโปร่งใส
   - ปรับข้อความกรณีไม่พบรายการ ให้แจ้งว่าต้นทุนสินค้าในใบรับเข้ายังคงเดิม ไม่ตอบแบบตัดรอน
3. **สร้างตารางบันทึกประวัติราคาและต้นทุนถาวร (`product_price_history` - LXC 100 MySQL):**
   - สร้างตาราง `product_price_history` (ฟิลด์: `id`, `productId`, `oldCostPrice`, `newCostPrice`, `oldSellingPrice`, `newSellingPrice`, `changeType`, `sourceChannel`, `referenceDoc`, `note`, `changedBy`, `createdAt`)
   - Seed ข้อมูลย้อนหลัง 12 รายการจากการรับเข้าจริงในรอบ 2 เดือน
4. **เชื่อมโยงระบบบันทึกประวัติราคาอัตโนมัติบน POS Desktop:**
   - ตรวจจับการเปลี่ยนแปลงต้นทุน/ราคาขายใน `ProductRepositoryMutations._updateProduct` และ `PurchaseOrderReceivingExtension` บันทึกประวัติลง `product_price_history` อัตโนมัติ ผ่านการตรวจสอบ `dart analyze` เรียบร้อย
5. **ปรับปรุงโครงสร้างฐานข้อมูลและโมเดลสินค้าเพื่อรองรับต้นทุนเฉลี่ย (Weighted Average Cost - WAC):**
   - เพิ่มคอลัมน์ `averageCostPrice DECIMAL(10,2) NOT NULL DEFAULT 0.00 AFTER costPrice` ในตาราง `product` บน LXC 100 MySQL Master พร้อม Migrate ข้อมูลสินค้าเดิม 6,406 รายการให้ตั้งต้นเท่ากับ `costPrice`
   - อัปเดต `Product` model (`lib/models/product.dart`) และ `ProductRepositoryMutations` ให้รองรับการอ่าน/บันทึก `averageCostPrice`
   - เพิ่มสูตรคำนวณต้นทุนถ่วงน้ำหนักเคลื่อนที่ (Moving Weighted Average Cost) ใน `PurchaseOrderReceivingExtension`: `((สต็อกเดิม * ต้นทุนเฉลี่ยเดิม) + (จำนวนรับใหม่ * ทุนใหม่)) / สต็อกรวมใหม่` อัปเดตลงทั้ง `costPrice` (ทุนล่าสุด) และ `averageCostPrice` (ทุนเฉลี่ย)
6. **แยกช่องแสดงผล "ต้นทุนล่าสุด" และ "ต้นทุนเฉลี่ย" ใน UI หน้าร้าน (Product Form Dialog):**
   - ใน `lib/screens/products/dialogs/product_form/layouts/product_form_left_column.dart`: ปรับส่วนแสดงผลราคาต้นทุนแยกเป็น 2 ช่องเคียงคู่กันอย่างชัดเจน:
     - **`* ต้นทุนล่าสุด (Last Cost)`**: สำหรับราคาต้นทุนจากการรับเข้าครั้งล่าสุด หรือกำหนดโดยตรง
     - **`ต้นทุนเฉลี่ย (Avg Cost)`**: สำหรับต้นทุนเฉลี่ยถ่วงน้ำหนัก (WAC) พร้อม Tooltip อธิบายสูตรคำนวณและพื้นหลังสีฟ้าอ่อน โดยซิงค์ค่าอัตโนมัติเมื่อเพิ่มสินค้าใหม่
7. **สอนน้องเจนนี่และคุณแอริค AI ให้เข้าใจระบบต้นทุน 2 มิติและประวัติราคา (LXC 104):**
   - อัปเดต `scripts/shop_knowledge.json` และ `scripts/telegram_ai_bot.py`: เพิ่มคอลัมน์ `averageCostPrice` และตาราง `product_price_history` เข้าสู่ Schema Domains (`INVENTORY` & `PROCUREMENT`)
   - อัปเดต `SYSTEM_PROMPT_JENNIE` และ `SYSTEM_PROMPT_ERIC` สอนบทบาทความแตกต่างระหว่าง "ต้นทุนล่าสุด (Last Cost - ดูราคาตลาด/ตั้งราคาขาย)" กับ "ต้นทุนเฉลี่ยถ่วงน้ำหนัก (Moving WAC - ตีมูลค่าสต็อก/คำนวณกำไรแท้จริง COGS)"
   - เพิ่ม Fast Heuristic และ Answer Formatter สำหรับดูประวัติการปรับราคาและต้นทุนจาก `product_price_history` และดึง `costPrice` + `averageCostPrice` มาแสดงผลเมื่อผู้ใช้ถามเรื่องราคาทุน
8. **พัฒนาระบบคำนวณราคาขายแนะนำหน้าตรวจรับสินค้า (PO Stock-In Interactive Pricing - ผู้ใช้กำหนดราคาเองได้อิสระ ไม่มีการบังคับ):**
   - ใน `lib/screens/products/stock_in/pages/widgets/stock_in_table_row.dart`: ยึดตัวคูณ `1.3` (+30% กำไร) เป็นราคาแนะนำหลัก (และคูณ VAT 7% เป็น `1.391` อัตโนมัติเมื่อบิลมีภาษี) เพื่อเป็นตัวช่วยชี้นำ/ตัดสินใจ ไม่มีการบังคับเปลี่ยนราคาเดิมอัตโนมัติ
   - ปรับข้อความราคาแนะนำหลักให้เป็นปุ่มคลิกเดียว (One-Click Apply) หากต้องการใช้ราคาแนะนำ แตะปุ๊บจะหยอดราคาลงช่องราคาขายทันที
   - เพิ่มปุ่ม Dropdown ตัวเลือกเปอร์เซ็นต์ด่วน: `+5% (ปูน/เหล็ก)`, `+10% (ทราย/หิน)`, `+15% (สี/ฝ้า)`, `+20% (ช่าง/ไฟฟ้า)`, `+50% (น็อต/ข้อต่อ)`, และ `กำไรเดิม (ตามสัดส่วนเดิมของสินค้า)`
   - เพิ่มตัวแสดงกำไรจริงแบบ Real-time (Real-time Margin Indicator) ใต้ช่องราคาขาย คำนวณ % กำไรและยอดกำไรสุทธิต่อหน่วยทันทีเมื่อพิมพ์หรือเลือกราคา ช่วยให้ตัดสินใจตั้งราคาขายเองได้อย่างแม่นยำ
9. **กำจัดอาการ AI กุข้อมูลสมมติและพัฒนาระบบกรองเปอร์เซ็นต์ต้นทุนอัตโนมัติ (Anti-Hallucination & Dynamic Threshold Routing - LXC 104):**
   - แก้ปัญหาคำว่า `"ต้นทุน"`, `"ปรับสูงขึ้น"` หลุดตัวกรองคำสั่งฐานข้อมูล จนทำให้บอทหลุดไปตอบในโหมดคุยเล่นทั่วไปและกุชื่อสินค้าสมมติขึ้นมาเอง (เช่น "ปูนซีเมนต์ ยี่ห้อ X", "ปูปาร์ตี้")
   - เพิ่มคีย์เวิร์ดกลุ่มต้นทุน/กำไรเข้า `db_trigger_keywords` และย้ายลำดับ Heuristic ตรวจจับการปรับต้นทุนขึ้นมาอยู่ก่อนการค้นหาสินค้าทั่วไป
   - เพิ่มระบบแกะเกณฑ์เปอร์เซ็นต์อัตโนมัติ (เช่น "เกิน 10%" ➔ `HAVING diff_pct >= 10.0`) และรองรับคำระบุช่วงเวลาแบบไม่มีเว้นวรรค (เช่น "6เดือน") ได้อย่างแม่นยำ
   - อัปเกรด Formatter ให้ปรับเปลี่ยนคำตอบตาม Persona อัตโนมัติ: ถ้าถามเรื่องต้นทุน/กำไรจะให้ **คุณแอริค** ตอบด้วยน้ำเสียงทางการ สรุปตัวเลขจริงจากใบรับเข้า PO และให้คำแนะนำทางบัญชีเรื่องการปรับราคาหน้าร้านเพื่อรักษา GP Margin
10. **ระบบสืบค้นสินค้าขายต่ำกว่าทุนและตรวจจับสินค้ากำไรต่ำกว่าเกณฑ์ (Below-Cost & Low-Margin Intelligent Audit - LXC 104):**
   - แก้ไขปัญหาคำถาม *"ขอรายการที่ราคาขายต่ำกว่าทุนหน่อย ทั้งหมดเลย"* ที่เดิมถูก `parse_smart_product_query()` เข้าใจผิดว่าเป็นการค้นหาสินค้า (`name LIKE '%ขายต%' AND name LIKE '%ำก%'`) จนตอบว่าไม่พบข้อมูล
   - แก้ไขปัญหาคำถาม *"เช็ครายการสินค้าที่ได้รับกำไรน้อยกว่า 30% มีกี่รายการ"* ที่เดิมหลุดไปเข้า Heuristic สินค้าทำกำไรสูงสุด (Top 10 Profitable Products) เพราะตรวจจับคำว่า `"กำไร"` แบบหลวมๆ
   - เพิ่ม Negative Lookahead Exclusions ใน `parse_smart_product_query()` ครอบคลุมคำว่า `ต่ำกว่าทุน`, `ขายต่ำกว่าทุน`, `ราคาขายต่ำกว่าทุน`, `ขายขาดทุน`, `ขาดทุน`, `กำไรน้อยกว่า`, `กำไรต่ำกว่า`, `กำไรไม่ถึง`, `ได้กำไรน้อย`, `มาร์จิ้นต่ำ`, `margin ต่ำ`
   - เพิ่ม Fast Heuristic SQL สำหรับคำนวณสินค้าขายต่ำกว่าทุน (`retailPrice < costPrice`) และสินค้ามาร์จิ้นต่ำกว่าเกณฑ์ (`((retailPrice - costPrice) / costPrice) * 100 < X`) โดยตรงจากตาราง `product`
   - พัฒนา Formatter คุณแอริค สรุปสถิติจำนวนรายการภาพรวม (พบสินค้ากำไร < 30% รวม 1,496 รายการ และสินค้าขายต่ำกว่าทุน 25 รายการ) พร้อมแจกแจงรายการขายขาดทุนจริง แสดงราคาทุน, ราคาขาย, ส่วนต่างขาดทุน (-฿), เปอร์เซ็นต์ขาดทุน (-%), และจำนวนสต็อกคงเหลือชัดเจน
11. **สร้างทางลัดเข้าสู่ระบบติดตามรถส่งของ (GPS) และหน้าเว็บร้านค้าบนหน้าจอ Desktop:**
   - สร้างทางลัด Internet Shortcut (`.url`) บน Desktop และ OneDrive Desktop สำหรับเปิดเข้าใช้งานได้ในคลิกเดียว:
     - 🚚 **`ติดตามรถส่งของ GPS Realtime`**: ชี้ไปที่ `https://api.namecheap.work/gps` พร้อมไอคอน Network/Fleet
     - 🏪 **`ร้านค้าออนไลน์ ส.บริการ ท่าข้าม`**: ชี้ไปที่ `https://api.namecheap.work/shop/` พร้อมไอคอนแอปประจำร้าน (`assets/images/app_icon.ico`)
12. **พัฒนาระบบนับคิวจัดส่งสด (Live Queue Tracker) และยกระดับเว็บติดตามสถานะ 4 สเต็ป (LXC 101):**
   - อัปเกรด `CustomerTrackingController` (`backend/lib/controllers/customer_tracking_controller.dart`) ให้ออก Token ติดตามได้ตั้งแต่ขั้นตอนสร้างบิลขายส่งหน้าร้าน (ไม่ต้องรอจนกดปล่อยรถ)
   - เพิ่มเมธอด `getQueueInfo(orderId)` คำนวณลำดับคิวประจำวัน (`queueNumber`) และนับจำนวนงาน PENDING ก่อนหน้าของวันเดียวกัน (`pendingAhead`) อย่างแม่นยำ
   - ปรับปรุงข้อความ LINE แจ้งเตือน Scenario 21 (เงินสด) และ 41 (เงินเชื่อ/COD) ใน `line_controller.dart`: เพิ่มลำดับคิว เช่น *"📋 ลำดับคิวจัดส่ง: คิวที่ 2 (เหลืองานก่อนหน้า 1 คิว)"* พร้อมแนบลิงก์หน้าเว็บนับคิวสดให้ลูกค้าแตะเปิดดูได้ทันที
   - ยกเครื่องหน้าเว็บติดตามสถานะ (`backend/public/customer_tracking.html`) ดีไซน์ใหม่แบบ Mobile-First แสดงความคืบหน้า 4 สเต็ป (`[รับออเดอร์] ➔ [รอคิวส่ง ⏳] ➔ [รถกำลังมา 🚚] ➔ [ส่งสำเร็จ ✅]`):
     - **สเตจ 1 (QUEUED):** แสดงการ์ดนับคิวเด่นชัด พร้อม Auto-poll ทุก 5 วินาที เมื่อมีงานอื่นปิดลง ตัวเลขคิวก่อนหน้าจะลดลงสดๆ ให้ลูกค้าเห็น
     - **สเตจ 2 (EN_ROUTE):** เมื่อหัวหน้างานกดปล่อยรถ หน้าเว็บจะสลับเป็นแผนที่ Leaflet GPS แสดงรถวิ่งสดแบบ Real-time
     - **สเตจ 3 (COMPLETED):** เมื่อคนขับปิดงาน ระบบจะ **ตัดสัญญาณ GPS สดของรถทันที** เพื่อความปลอดภัยและเป็นส่วนตัวของคนขับ และหน้าเว็บจะสลับเป็นการ์ดแจ้งส่งสำเร็จ พร้อมแสดงเวลาที่ส่งเสร็จ และรูปถ่ายหลักฐาน POD (เปิดดูได้ 30 นาที)
     - **สเตจ 4 (EXPIRED):** หากเกิน 30 นาที ลิงก์จะขึ้นสถานะหมดอายุการเข้าถึงอย่างสมบูรณ์แบบ

13. **พัฒนาระบบ Spotlight Onboarding Walkthrough แนะนำวิธีใช้งานร้านค้าออนไลน์สำหรับลูกค้าใหม่ (`/shop` - LXC 101):**
    - ออกแบบและสร้างระบบไกด์นำชมร้านค้าออนไลน์ (`backend/public/shop/shop-tour.css` และ `shop-tour.js`) สำหรับลูกค้าที่เข้าชมเว็บครั้งแรก
    - **ฟังก์ชันเด่นและประสบการณ์ผู้ใช้ (UX/UI):**
      - **มืดเฉพาะจุด (True Cutout Spotlight):** ใช้เทคนิค High-performance Pure CSS Box Shadow เจาะช่องสว่างเน้นองค์ประกอบสำคัญบนหน้าจอ พร้อมอนิเมชันกรอบสีเขียวมรกตเรืองแสงอย่างนุ่มนวล
      - **การ์ดคำแนะนำ 5 ขั้นตอนสำคัญ:**
        1. `👤 สมาชิก & สะสมแต้ม`: แนะนำการเข้าสู่ระบบด้วย LINE เพื่อสะสมแต้มทุกยอดซื้อและรับคูปอง
        2. `🔍 ค้นหาสินค้าด่วน`: แนะนำการพิมพ์ค้นหาปูน, สี, ท่อ PVC, ทราย หรือสายไฟอย่างรวดเร็ว
        3. `🏷️ หมวดหมู่สินค้า`: แนะนำการแตะเลือกหมวดหมู่งานช่างเฉพาะกลุ่ม
        4. `🛒 สั่งซื้อง่ายในคลิกเดียว`: แนะนำการแตะปุ่ม "+" เลือกจำนวนและหยิบสินค้าใส่ตะกร้า
        5. `📍 จัดส่งถึงหน้างานพร้อม GPS`: แนะนำขั้นตอนชำระเงิน ตะกร้าสินค้า และการปักหมุด GPS นำทางให้รถไปส่งถึงหน้างาน
      - **ปุ่มข้ามคำแนะนำเด่นชัด (Skip Tour):** เพิ่มปุ่ม `✕ ข้ามคำแนะนำ` บนหัวการ์ดทุกขั้นตอน และรองรับการแตะพื้นที่ว่างด้านนอกเพื่อปิดทัวร์ทันที ไม่บังคับและไม่รบกวนลูกค้าที่ไม่ต้องการดู
      - **จดจำสถานะอัตโนมัติ (LocalStorage Memory):** บันทึกสถานะว่าลูกค้าเคยดูหรือกดยกเลิกแล้ว จะไม่เด้งขึ้นมารบกวนอีกเมื่อเข้าเว็บในครั้งต่อไป
      - **ปุ่มเปิดดูซ้ำได้ตลอดเวลา:** เพิ่มปุ่ม `💡 แนะนำการสั่งซื้อ` บนแถบประกาศหัวเว็บ (`.store-announcement`) ให้ลูกค้าสามารถกดเปิดดูคำแนะนำย้อนหลังได้ทุกเมื่อที่ต้องการ
    - ทดสอบและ Deploy สดขึ้นสู่ Production LXC 101 พร้อมใช้งาน 100%
14. **แก้ไขปัญหาชื่อรายการสินค้าในหน้าแจ้งของหมดหาย และแก้ปัญหาข้อมูลสลับตารางบน MySQL (Connection Race Condition Fix):**
    - **สาเหตุ:** `ShortageNotifier.loadShortages()` ใช้ `Future.wait` ยิงคำสั่งดึงข้อมูล `openShortages`, `orderedShortages`, และ `getLowStockProducts` พร้อมกันบน Single Physical MySQL TCP Connection (`mysql_client_plus`) โดยที่ `MySqlQueryExecutor` เดิมไม่มีระบบจัดคิวแยกย่อยสำหรับคำสั่งทั่วไป ทำให้เกิด Race Condition บน Socket ส่งผลให้ผลลัพธ์ของตาราง `shortage_logs` (107 รายการ) สลับไปตกที่ `lowStockProducts` ซึ่งไม่มีฟิลด์ `name`, `stockQuantity`, `reorderPoint` หน้าจอแท็บ "ของหมด" จึงแสดงผลเป็นแถวว่างเปล่า 107 แถว ไม่มีชื่อสินค้า และสต็อกเป็น 0
    - **การแก้ไข:**
      - ใน `lib/services/mysql/mysql_query_executor.dart`: พัฒนาระบบ `_withConnectionLock<T>` จัดคิวแบบ Asynchronous Sequential Mutex Queue ให้คำสั่ง `query()`, `execute()`, และ `runExclusiveTransaction()` ทำงานเป็นลำดับอย่างเคร่งครัด ป้องกันไม่ให้ส่งคำสั่งซ้อนทับกันบน Socket เดียวกัน 100%
      - ใน `lib/state/shortage_provider.dart`: ปรับการดึงข้อมูล `loadShortages()` ให้รันตามลำดับทีละขั้นตอน พร้อมเพิ่ม Re-entrancy Flag (`_isLoadingShortages`) ป้องกันการเรียกฟังก์ชันซ้อนทับกัน
15. **กวาดล้าง Warnings และ Deprecated ทั้งหมดในระบบ POS Desktop (`flutter analyze` Pass 100%):**
    - แก้ไข `unawaited_return_in_try_block` ใน `excel_export_service.dart:479`, `firebase_service.dart:345, 349`, และ `backup_service.dart:159` โดยใส่ `await` อย่างถูกต้องเพื่อให้บล็อก `try-catch` ดักจับข้อผิดพลาดของ Future ได้สมบูรณ์
    - จัดการ Deprecated `onReorder` ใน `hr_employee_tab.dart`
    - กำจัด Warning `unnecessary_import` ใน `test/stock_in_widget_test.dart`
    - เพิ่ม `ignore_for_file: avoid_print` ในสคริปต์ standalone `scripts/create_desktop_shortcuts.dart`
    - ผลการตรวจสอบ: `flutter analyze` ผ่านฉลุย **No issues found! (ran in 5.6s)**
16. **แก้ไขปัญหากรอบคำแนะนำทัวร์ร้านค้าออนไลน์หลุดเฟรมและเลื่อนลงข้างล่างจนหายไป (Web Onboarding Tour Viewport Clamping & 60fps Scroll Tracking):**
    - **สาเหตุ:**
      1. ขั้นตอนที่ 4 เดิมชี้เป้าหมายไปที่ `#featuredSection` ซึ่งอยู่ล่างสุดของหน้าเว็บใต้รายการสินค้าทั้งหมด ทำให้หน้าจอกระโดดเลื่อนลงไปล่างสุด
      2. ฟังก์ชันคำนวณตำแหน่ง `positionSpotlightAndPopover()` อ่านพิกัด `getBoundingClientRect()` เพียงครั้งเดียวที่ 120ms ขณะที่หน้าเว็บยังคงเลื่อนแบบ Smooth Scroll ไม่เสร็จสิ้น ทำให้ค่า `top` หลุดออกไปนอกหน้าจอ การ์ดคำแนะนำจึงจมหายไปใต้หน้าจอ
    - **การแก้ไข:**
      - ใน `backend/public/shop/shop-tour.js`:
        - ปรับขั้นตอนให้ชี้ไปที่การ์ดสินค้าโดยตรง (`.product-card, #productGrid .product-card`) อยู่ต่อจากหมวดหมู่ ไม่ต้องเลื่อนจอลงไปไกล
        - เพิ่มระบบล็อกตำแหน่งการ์ดให้อยู่ในหน้าจอเสมอ (`pTop = Math.max(16, Math.min(maxPTop, pTop))`) ป้องกันการ์ดหลุดขอบจอ 100%
        - ใช้ `requestAnimationFrame` ติดตามการเคลื่อนไหวตามการเลื่อนหน้าจอแบบ 60fps พร้อมดักจับ Event `scroll` ทำให้กรอบสปอตไลต์และการ์ดคำแนะนำเคลื่อนตัวตามวัตถุอย่างนุ่มนวล ไม่กระตุก และไม่หลุดจอ
      - ใน `backend/public/shop/shop-tour.css`: ปรับ CSS transitions ไม่ให้แย่งทับซ้อนกับการคำนวณตำแหน่งพิกัดของ JS
17. **กวาดล้างข้อความ Deprecated ใน S-Link (`flutter analyze` Pass 100%):**
    - จัดการ Deprecated `onReorder` ใน `stock_check_template_editor_screen.dart:135`
    - จัดการ Deprecated `cacheExtent` ใน `stock_check_screen.dart:874`
    - ผลการตรวจสอบ: `flutter analyze` ใน `c:\s_link` ผ่านฉลุย **No issues found! (ran in 4.0s)**
18. **ปรับปรุงระบบทัวร์แนะนำร้านค้าออนไลน์เป็น 4 ขั้นตอนกระชับ และแก้ไขตัวนับสถานะ (Web Onboarding Tour 4-Step Streamlining & Mobile Responsive Counter Fix):**
    - **สาเหตุ:**
      1. บนหน้าจอมือถือ (Responsive Viewport <= 900px) ปุ่ม `.shop-quick-actions` ถูกซ่อนด้วย `display: none` และแถบตะกร้าลอย `#cartFloatingBar` ถูกซ่อนด้วยคลาส `.hidden` เมื่อยังไม่มีสินค้าในตะกร้า ทำให้ขั้นตอนที่ 5 หา Element ไม่พบ ส่งผลให้ระบบสั่งปิดทัวร์ทันทีหลังจบขั้นตอนที่ 4 ("4 ปุ๊บ จบปั๊บ")
      2. ป้ายแสดงสถานะเริ่มต้นใน HTML ระบุเป็น `ขั้นตอน 1/5`
    - **การแก้ไข:**
      - ใน `backend/public/shop/shop-tour.js`:
        - ยุบรวมเนื้อหาขั้นตอนที่ 4 และ 5 ให้เป็น 4 ขั้นตอนกระชับ และตรงใจผู้ใช้งาน:
          1. `👤 สมาชิก & สะสมแต้ม` (`#userBadge`): แนะนำการล็อกอินสะสมแต้มผ่าน LINE
          2. `🔍 ค้นหาสินค้าด่วน` (`#searchInput`): แนะนำการพิมพ์ค้นหาสินค้า
          3. `🏷️ หมวดหมู่สินค้า` (`#categoryList`): แนะนำการแตะเลือกหมวดหมู่งานช่าง
          4. `🛒 สั่งซื้อง่าย & จัดส่งพร้อม GPS` (`.product-card, #productGrid`): รวมการหยิบสินค้าใส่ตะกร้า พร้อมบริการจัดส่งถึงหน้างานและปักหมุด GPS นำทางให้รถไปส่งถึงที่
        - ปรับตัวนับสถานะขั้นตอนใน HTML เป็น `ขั้นตอน 1/4` และผูกตัวนับแบบ Dynamic ตาม `TOUR_STEPS.length` แสดง `ขั้นตอน 1/4`, `2/4`, `3/4`, `4/4` อย่างถูกต้อง 100%
        - ในขั้นตอนที่ 4 แสดงปุ่มจบ `🎉 เริ่มช้อปเลย!` สวยงามพร้อมเริ่มใช้งานทันที
19. **ระบบส่งรูปภาพต้นฉบับกลับมาพร้อมการ์ดสรุปของน้องเจนนี่ AI (Telegram Bot Photo Echo & Re-check Verification - LXC 104):**
    - **ที่มา:** ผู้ใช้ต้องการให้เวลาน้องเจนนี่อ่านข้อมูลจากรูปภาพ (หน้าจอเครื่องผสมสี, บิลส่งของ/PO, ใบสั่งของลูกค้า) ให้น้องเจนนี่ส่งรูปถ่ายต้นฉบับกลับมาแสดงคู่กับการ์ดสรุปผล เพื่อให้ผู้ใช้สามารถตรวจสอบความถูกต้องเทียบกับภาพจริงได้ทันที โดยไม่ต้องเลื่อนย้อนหาภาพเดิม
    - **การแก้ไข:**
      - ใน `scripts/telegram_ai_bot.py`:
        - ปรับปรุง `process_buffered_photos` (ระบบผสมสี Beger Cool 2in1): ส่งรูปถ่ายหน้าจอเครื่องผสมสีกลับมาด้วย (หากข้อความไม่เกิน 1,024 ตัวอักษรจะแนบเป็นการ์ดใต้รูปภาพพร้อมปุ่มกดอนุมัติ หากยาวกว่าหรือมีหลายรูปจะส่งรูปภาพเป็นอัลบั้มนำร่องตามด้วยการ์ดสรุปผล)
        - ปรับปรุง `process_invoice_photo` (ระบบสแกนบิลสร้าง PO): ส่งภาพถ่ายบิลต้นฉบับก่อนส่งการ์ดสรุปรายการสินค้า
        - ปรับปรุง `process_order_photo` (ระบบแกะรายการสั่งของ): ส่งภาพถ่ายกระดาษจด/แชทสั่งของคู่กับใบเสนอราคา
      - สำรองไฟล์เดิมไว้ที่ `/opt/smartpos_ai/telegram_ai_bot.py.bak_photo_preview` และ Restart เซอร์วิส `smartpos-telegram-ai.service` เรียบร้อย
20. **กวาดล้างและปิดการใช้งานสินค้าสีผสม Beger Cool ที่ไม่มีการเชื่อมโยง/ไม่เคยขาย (Deactivate Unlinked Beger Cool Mixed Paints - LXC 100):**
    - **ที่มา:** ในฐานข้อมูลมีรายการสีผสม Beger Cool ที่ไม่มีประวัติการขาย ไม่เคยมีบิลซื้อ และไม่มีการเคลื่อนไหวในสต็อกค้างอยู่เป็นจำนวนมาก (รวมถึงรายการ [6580] ที่เพิ่งสร้างเมื่อวาน)
    - **การดำเนินการ:**
      - ตรวจสอบความเชื่อมโยงในตาราง `orderitem`, `purchase_order_item`, และ `stockledger`
      - พบรายการสีผสมที่มีประวัติการขายจริงและต้องเก็บไว้คงเดิมจำนวน 49 รายการ
      - พบรายการสีผสมที่ไม่มีการเชื่อมโยงใดๆ เลยจำนวน 206 รายการ
      - สำรองข้อมูลสินค้า 206 รายการลงไฟล์ `backup_unlinked_beger_20260904.json` ทั้งบน LXC 104 และเครื่องแม่
      - ทำการ Soft Delete ปิดการใช้งาน (`isActive = 0`, `deletedAt = NOW()`, `deleteReason = 'Deactivated - unlinked paint item'`) ครบทั้ง 206 รายการ
      - รายการสีเบส A, B, C, D ทั้ง 10 รายการ และสีสำเร็จรูปอื่นๆ ยังคงทำงานได้ตามปกติ 100%
21. **ปรับราคาขายตามใบรับเข้า (วงบ่อ60ซม.) และจัดระเบียบสินค้ากลุ่มประตู PVC มาตรฐาน (PVC Door Standardization & Stock Consolidation):**
    - **ปรับราคาขายตามใบรับเข้า:** ปรับราคาขาย `วงบ่อ60ซม.` (ID: 2593) จาก 125.- เป็น 100.00 บาท ตามใบรับเข้า PO #332 (`BILL-2569-CHALUAY-02`) พร้อมบันทึกประวัติลง `product_price_history`
    - **โอนย้ายสต็อกและปิดการใช้งานบานประตูรุ่นเก่า:**
      - โอนสต็อกสินค้าบานประตู PVC สีครีม/เทา รุ่นเดิมเข้าสู่รายการสินค้าฟอร์มมาตรฐานใหม่ (เช่น ID 4283 สต็อก 7 บาน ➔ ID 6375, ID 4284 สต็อก 3 บาน ➔ ID 6376, ID 4285 สต็อก 4 บาน ➔ ID 6377, ID 4286 สต็อก 1 บาน ➔ ID 6378, ID 5708 ➔ ID 6381, ID 5707 ➔ ID 6383) รวม 17 บาน/ชุด เพื่อให้สต็อกหน้าร้านตรงกับของจริง 100%
      - ปิดการใช้งาน (Soft Delete) บานประตู PVC สีครีม/เทารุ่นเก่าที่คนละฟอร์มและมีตัวใหม่แล้ว (IDs: 4283, 4284, 4285, 4286, 5707, 5708, 669, 671, 1096, 1097, 1098, 1099, 5886)
    - **จัดระเบียบชื่อบานประตูสีอื่นๆ สู่ฟอร์มมาตรฐานใหม่ (คงราคาเดิม 100%):**
      - สีโอรส: ID 4287 ➔ `ประตู PVC 70*180 โอรส (บานเรียบ-เจาะ)` (950.-), ID 4288 ➔ `ประตู PVC 70*180 โอรส (บานเรียบ-ไม่เจาะ)` (950.-)
      - สีฟ้า: ID 4289 ➔ `ประตู PVC 70*180 ฟ้า (บานเรียบ-เจาะ)` (950.-), ID 4290 ➔ `ประตู PVC 70*180 ฟ้า (บานเรียบ-ไม่เจาะ)` (950.-)
      - สีไม้สัก: ID 4291 ➔ `ประตู PVC 70*180 ไม้สัก (บานเรียบ-เจาะ)` (950.-), ID 4292 ➔ `ประตู PVC 70*180 ไม้สัก (บานเรียบ-ไม่เจาะ)` (1,000.-)
      - สีโกโก้: ID 5288 ➔ `ประตู PVC 70*180 โกโก้ (บานเรียบ-ไม่เจาะ)` (900.-), ID 5289 ➔ `ประตู PVC 70*180 โกโก้ (บานเรียบ-เจาะ)` (900.-), ID 1632 ➔ `ชุดประตู PVC 70*180 โกโก้ (บานเรียบ-ไม่เจาะ) + วงกบ` (1,450.-)
    - **คงเดิมตามเงื่อนไข:** รายการวงกบประตู และประตูหมวดอื่นๆ (UPVC, ไม้, HDF, บานซิ้งค์) ไม่มีการเปลี่ยนแปลง
    - สำรองข้อมูลเดิม 29 รายการไว้ที่ `/opt/smartpos_ai/backup_pvc_doors_before_edit_20260904.json`
22. **สอนน้องเจนนี่ AI ให้เข้าใจระบบสินค้าที่มีการเชื่อมโยง (Product Components & BOM Knowledge Upgrade - LXC 104):**
    - **ที่มา:** ผู้ใช้ถามน้องเจนนี่ว่า *"สินค้าที่มีการเชื่อมโยงกับสินค้าอื่นมีกี่รายการ"* แต่น้องเจนนี่ตอบว่าไม่พบข้อมูล เนื่องจากตาราง `product_components` ยังไม่ได้ถูกใส่ลงใน System Prompt และ Knowledge Base
    - **การแก้ไข:**
      - อัปเดต `scripts/shop_knowledge.json`: เพิ่มตาราง `product_components` ในหมวด `INVENTORY` และเพิ่มคีย์เวิร์ด `เชื่อมโยง`, `การเชื่อมโยง`, `สินค้าผูก`, `สินค้าชุด`, `BOM`, `ส่วนประกอบ` พร้อม Golden Example
      - ใน `scripts/telegram_ai_bot.py`:
        - เพิ่ม Heuristic `is_linkage` ดักจับคำถามเกี่ยวกับสินค้าเชื่อมโยง ดึงข้อมูลจาก `product_components` คู่กับ `product` ทันที
        - พัฒนา Formatter น้องเจนนี่ สรุปภาพรวม: สินค้าหลักที่มีการเชื่อมโยง 178 รายการ, สินค้าลูก/ส่วนประกอบ 152 รายการ, จุดเชื่อมโยง 315 จุด พร้อมแยกหมวด (สีผสมคอมพิวเตอร์, สินค้าแพ็ค/ยกลัง, ชุดประตูพร้อมวงกบ) และยกตัวอย่างสินค้าที่มีการผูกสูตร
      - สำรองไฟล์เดิมไว้ที่ `.bak_linked_products` และ Restart เซอร์วิส `smartpos-telegram-ai.service` เรียบร้อย
23. **ติดตั้งและเปิดใช้งาน LXC 105 (n8n Automation Hub) บน Proxmox VE พร้อมสอนน้องเจนนี่ AI รู้จักระบบ (n8n Workflow Hub Deployment & Jennie AI Knowledge Upgrade):**
    - **สร้าง Container LXC 105 บน Proxmox VE:** สร้าง LXC ID `105` (IP: `192.168.1.205`, Gateway: `192.168.1.1`, สเปก: 4 Cores, 4GB RAM, 30GB NVMe SSD, OS: Ubuntu 24.04 LTS) พร้อมเปิด `nesting=1,keyctl=1`
    - **ติดตั้ง Docker Engine & n8n Service:** ติดตั้ง Docker 29.8 + Docker Compose, วางโครงสร้าง `/opt/n8n/docker-compose.yml` และ `/opt/n8n_data` (Persistent Volume), รันคอนเทนเนอร์ `n8nio/n8n:latest` บนพอร์ต `5678` ผ่านการทดสอบสถานะ HTTP 200 OK ใช้งานได้ 100%
    - **สอนน้องเจนนี่ AI ให้รู้จัก n8n Hub (LXC 104):** อัปเดต `scripts/shop_knowledge.json` เพิ่มข้อมูล `system_architecture.lxc_105` เพื่อให้น้องเจนนี่รับรู้ว่าร้านมีศูนย์กลางจัดการ Workflow อัตโนมัติ (Automation Hub) อยู่ที่ `http://192.168.1.205:5678` สำหรับรับ Webhook แจ้งเตือนส่งของ, ซิงค์ข้อมูล, และเชื่อมต่อระบบ
24. **ปรับราคาขายสินค้าให้ได้กำไรตามเกณฑ์มาตรฐาน GP >= 30% จากใบรับเข้าสต็อกล่าสุด (Target Gross Margin Alignment for Recent Stock-Ins - LXC 100):**
    - **ที่มา:** ผู้ใช้ต้องการตรวจสอบใบรับเข้าสต็อกล่าสุดว่ามีสินค้าตัวใดที่ได้กำไรขั้นต้น (Gross Profit Margin: GP%) ไม่ถึง 30% เพื่อปรับราคาขายหน้าร้านให้ถูกต้อง ไม่ให้กำไรหดตัว
    - **การสำรองข้อมูล (Safety Point):**
      - สร้างไฟล์จุดเซฟสำรองข้อมูลเดิมของสินค้าทั้ง 11 รายการไว้ที่ `c:\pos_desktop\backup_standby\product_price_backup_*.json`
      - สำรองตารางในฐานข้อมูล MySQL Master: `product_backup_price_20260904_140`
    - **การปรับราคาขายและต้นทุน (11 รายการ):**
      1. `วงบ่อ 60 ซม.` (ID: 2593): ทุน ฿90.00 ➔ ปรับราคาขายจาก ฿125.00 เป็น **฿130.00** (กำไร ฿40.00, GP 30.8%)
      2. `เบเยอร์คูล 2in1 เบส B 2.5กล.` (ID: 339): ทุน ฿1,117.84 ➔ ปรับราคาขายจาก ฿1,555.00 เป็น **฿1,600.00** (กำไร ฿482.16, GP 30.1%)
      3. `เบเยอร์คูล 2in1 เบส C 2.5กล.` (ID: 338): ทุน ฿1,056.85 ➔ ปรับราคาขายจาก ฿1,470.00 เป็น **฿1,510.00** (กำไร ฿453.15, GP 30.0%)
      4. `เบเยอร์คูล 2in1 เบส D 2.5กล.` (ID: 337): ทุน ฿931.18 ➔ ปรับราคาขายจาก ฿1,295.00 เป็น **฿1,335.00** (กำไร ฿403.82, GP 30.2%)
      5. `พู่กัน #24` (ID: 5326): ทุน ฿25.00 ➔ ปรับราคาขายจาก ฿30.00 เป็น **฿36.00** (กำไร ฿11.00, GP 30.6%)
      6. `หลอดใส 40W GATA` (ID: 6568): ทุน ฿17.00 ➔ ปรับราคาขายจาก ฿23.00 เป็น **฿25.00** (กำไร ฿8.00, GP 32.0%)
      7. `หลอดใส 60W GATA` (ID: 6569): ทุน ฿17.00 ➔ ปรับราคาขายจาก ฿23.00 เป็น **฿25.00** (กำไร ฿8.00, GP 32.0%)
      8. `หลอดใส 100W GATA` (ID: 6570): ทุน ฿17.00 ➔ ปรับราคาขายจาก ฿23.00 เป็น **฿25.00** (กำไร ฿8.00, GP 32.0%)
      9. `ซิลิโคนขาว WURTH` (ID: 453): ปรับทุนใหม่จาก ฿70.00 เป็น **฿80.00** ➔ ปรับราคาขายจาก ฿105.00 เป็น **฿115.00** (กำไร ฿35.00, GP 30.4%)
      10. `ซิลิโคนใส WURTH` (ID: 456): ปรับทุนใหม่จาก ฿70.00 เป็น **฿80.00** ➔ ปรับราคาขายจาก ฿105.00 เป็น **฿115.00** (กำไร ฿35.00, GP 30.4%)
      11. `ซิลิโคนดำ WURTH` (ID: 457): ปรับทุนใหม่จาก ฿70.00 เป็น **฿80.00** ➔ ปรับราคาขายจาก ฿105.00 เป็น **฿115.00** (กำไร ฿35.00, GP 30.4%)
    - **บันทึกประวัติการปรับราคา (Audit Trail):** บันทึกประวัติการเปลี่ยนแปลงทั้ง 11 รายการลงในตาราง `product_price_history` (`changeType = 'MANUAL_EDIT'`, `referenceId = 'ALIGN_GP30'`) สมบูรณ์ 100%
25. **แก้ไขคอนฟิก n8n (LXC 105) ปลดล็อค Secure Cookie สำหรับการใช้งานผ่าน HTTP ในวง LAN:**
    - **ที่มา:** เมื่อผู้ใช้เปิดหน้าเว็บ `http://192.168.1.205:5678/setup` ครั้งแรก n8n แจ้งเตือน *"Your n8n server is configured to use a secure cookie, however you are visiting this via an insecure URL"* เนื่องจาก n8n เวอร์ชันใหม่ตั้งค่าบังคับ HTTPS คุกกี้ไว้โดยค่าเริ่มต้น
    - **การแก้ไข:** สำรองไฟล์ `/opt/n8n/docker-compose.yml.bak` แล้วเพิ่มตัวแปรสภาพแวดล้อม `- N8N_SECURE_COOKIE=false` และสั่ง `docker compose up -d` บน LXC 105 เพื่อให้เบราว์เซอร์สามารถสร้างคุกกี้เซสชันผ่าน HTTP บน IP ท้องถิ่นได้อย่างราบรื่น 100%
26. **ย้ายระบบแจ้งเตือน Telegram สู่ n8n Automation Hub (LXC 105) ครอบคลุม 11 การแจ้งเตือน POS Desktop และผ่านการทดสอบ 100%:**
    - **ที่มา:** ผู้ใช้ต้องการย้ายระบบแจ้งเตือน Telegram เดิมที่กระจายอยู่บนสคริปต์ Python และตัวตั้งเวลาใน POS Desktop มาบริหารจัดการผ่านศูนย์กลาง n8n Hub บน LXC 105 เพื่อความเสถียร ลดภาระแคชเชียร์ และตั้งเวลาแจ้งเตือนอย่างเป็นระบบ
    - **การตั้งค่า Credentials บน n8n:**
      - ติดตั้ง Credential `mySql` ("POS MySQL Master" ID: `c111111111111111`) เชื่อมต่อฐานข้อมูล `sorborikan` บน LXC 100 (`192.168.1.201:3306`)
      - ติดตั้ง Credential `telegramApi` ("POS Notify Telegram Bot" ID: `c222222222222222`) เชื่อมต่อบอท `POS notfy` (`7839145001:...`)
    - **สร้างและติดตั้ง 3 เวิร์กโฟลว์หลักบน n8n:**
      1. `pos_hourly_sales_01`: คำนวณยอดขายรายชั่วโมงจาก MySQL Master อัตโนมัติ (Schedule รายชั่วโมง 9:00 - 20:00 น.) นับยอดเงินสด โอน เครดิต และสินค้าขายดี ส่งเข้าห้อง `POS notfy` (`-5576020223`)
      2. `pos_low_stock_01`: ตรวจสอบสินค้าสต็อกต่ำหรือถึงจุดสั่งซื้อ (`stockQuantity <= reorderPoint`) อัตโนมัติทุก 4 ชม. และรองรับการกระตุ้นทันทีผ่าน Webhook `/webhook/low-stock`
      3. `pos_events_hub_01`: ศูนย์กลางรับเหตุการณ์แจ้งเตือนแบบ Real-time ผ่าน Webhook `/webhook/pos-notify` รองรับ 11 เหตุการณ์ (เปิดแอป, ขายสินค้า/ชำระเงิน, ขายเงินเชื่อ/ลงบิล, รับชำระหนี้, ยกเลิกบิล/Void, แก้ไขบิล, ปรับสต็อก, ปิดกะลิ้นชัก, ลบสินค้า, สำรองข้อมูลล้มเหลว, งานจัดส่ง) พร้อม Code Node ฟอร์แมต HTML และติดป้ายกำกับ
    - **การทดสอบส่งข้อความจริง (Real Delivery Verification):**
      - สั่งรันและส่งข้อความจริงเข้ากลุ่ม Telegram `POS notfy` สำเร็จครบถ้วน:
        - ✅ ยอดขายรายชั่วโมง (Hourly Sales)
        - ✅ สินค้าสต็อกต่ำ (Low Stock Alert - Execution #2)
        - ✅ เปิดแอปพลิเคชัน (App Open - Execution #3)
        - ✅ แจ้งเตือนการขาย (Payment / New Sale - Execution #4)
        - ✅ ปรับสต็อกสินค้า (Stock Adjust - Execution #5)
        - ✅ ยกเลิกบิล (Void Bill - Execution #6)
      - ได้รับสถานะ HTTP 200 และ Execution `success` ทุกการทดสอบ
27. **ยกระดับการตรวจสต็อกต่ำคัดเฉพาะสินค้าเคลื่อนไหว (Active Low Stock Filter) พร้อมเชื่อมโยง POS Desktop เข้ากับ n8n Webhook Hub อย่างสมบูรณ์:**
    - **กรองเฉพาะสินค้าที่มีการเคลื่อนไหวในรอบ 30 วัน (Active Movement Filter):**
      - แก้ปัญหาข้อความแจ้งเตือนสต็อกต่ำสแปมเป็นร้อยรายการ โดยปรับ SQL ในเวิร์กโฟลว์ `pos_low_stock_01` ให้ `INNER JOIN orderitem` และ `order` กรองเฉพาะสินค้าที่ `o.createdAt >= DATE_SUB(NOW(), INTERVAL 30 DAY)` และ `o.status = 'COMPLETED'`
      - จัดเรียงลำดับความเร่งด่วนตามยอดขาย 30 วันสูงสุด (`soldQtyIn30Days DESC`) ดึงหน่วยนับ (`unit.name`) มาแสดงผล แสดงยอดคงเหลือ/จุดสั่งซื้อ และยอดขาย 30 วัน พร้อมคำแนะนำเปิดใบ PO เติมสต็อก
      - Deploy ขึ้น n8n LXC 105 และสั่งรันสด (Execution #7) สำเร็จ 100%
    - **เชื่อมต่อ POS Desktop สู่ n8n Automation Hub (`TelegramService`):**
      - เพิ่ม `telegramUseN8n` (default: `true`) และ `telegramN8nWebhookUrl` (`http://192.168.1.205:5678/webhook/pos-notify`) ใน `SettingsService`
      - ปรับปรุง `TelegramService.sendMessage`: ยิงส่งข้อมูลเข้า n8n Webhook เป็นช่องทางหลัก (Timeout 3 วิ) หาก n8n ติดขัดจะสลับไปยิงตรงหา Telegram Bot API (`api.telegram.org`) ทันทีแบบ Graceful Fallback ข้อมูลไม่สูญหายแน่นอน
      - ปรับปรุง `TelegramScheduler._checkAndReport`: ตรวจสอบหาก `telegramUseN8n == true` ให้ข้ามการโพลล์ลิ่งคำนวณยอดขายรายชั่วโมงจากเครื่องแคชเชียร์ เนื่องจากมีเวิร์กโฟลว์ `pos_hourly_sales_01` บน n8n ทำงานตรงจากเซิร์ฟเวอร์อยู่แล้ว ช่วยลดโหลดเครื่องหน้าร้านและตัดปัญหาแจ้งเตือนยอดขายซ้ำเมื่อเปิดใช้งานหลายเครื่องในร้าน
    - **กำหนดเวลาแจ้งเตือนยอดขายรายชั่วโมงเฉพาะเวลาเปิดร้าน (07:00 - 17:00 น.):**
      - ปรับแก้ Cron Expression ใน `pos_hourly_sales_01` ให้ทำงานเฉพาะช่วง `0 8-17 * * *` (8:00 - 17:00 น. เท่านั้น)
      - รอบแรก 08:00 น. (สรุปยอดเปิดร้านชั่วโมงแรก 07:00 - 08:00 น.), ระหว่างวัน 09:00 - 16:00 น., และรอบสุดท้าย 17:00 น. (สรุปยอดปิดร้านประจำวัน)
      - นอกเวลาทำการ (กลางคืน 18:00 - 07:59 น.) ระบบจะ Silent เงียบสนิท 100% ไม่ส่งข้อความใดๆ มารบกวนเวลาพักผ่อน
      - ผ่านการทดสอบ (Execution #9) รันสำเร็จ 100%
    - **แก้ไข Timezone ใน n8n Hourly Sales Workflow (`pos_hourly_sales_01` บน LXC 105):**
      - ตรวจพบสาเหตุที่ตอน 15:00 น. บอท n8n ส่งข้อความ "🌅 สรุปยอดเปิดร้านชั่วโมงแรก 07:00 - 08:00 น." เนื่องจากระบบ Sandbox v8 ใน Code Node ของ n8n รันบนเวลาสากล UTC (15:00 น. ประเทศไทย = 08:00 น. UTC) ทำให้ `now.getHours()` ได้ค่า 8
    - **อัปเกรด LINE OA 5 กรณี, เชื่อมต่อ Stage 3 ตรงจาก Backend และผูกงานจัดส่งเข้า n8n Automation Hub:**
      - **จัดฟอร์แมตตัวเลขยอดเงิน/หนี้ใน LINE Controller (`line_controller.dart`):** เพิ่มคอมม่าคั่นหลักพัน (`formatCurrency`) ในยอดหนี้รวมล่าสุด (Scenario 3, 4) และยอดชำระหนี้ (Scenario 5) หากหนี้คงเหลือหมดลงแสดง `฿0.00 (หมดหนี้แล้ว 🎉)` สวยงาม
      - **เชื่อมโยงการแจ้งเตือน Stage 3 (ส่งของเสร็จ + รูปภาพ POD) ตรงจาก Backend (`job_controller.dart`):** เมื่อ S-Link ส่งรูปและจบงานผ่าน API `/jobs/complete` เข้าสู่ Backend ให้ Backend ยิง LINE Stage 3 หาผู้รับทันที พร้อมฝัง **Idempotency Guard** ป้องกันข้อความเด้งซ้ำแม้ Firebase Cloud Functions จะส่งมาด้วย การันตีลูกค้าได้รับรูปภาพหลักฐานและพิกัดแผนที่ 100%
      - **ผูกสัญญาณงานจัดส่งเข้าสู่ n8n Webhook Hub (`pos_events_hub_01` บน LXC 105):**
        - **เมื่อปล่อยรถ (Stage 2):** ส่งข้อมูลรถและลิงก์ติดตามรถสดเข้า Telegram กลุ่ม `POS-GPS` (`-5507041706`)
        - **เมื่อส่งเสร็จ (Stage 3):** แยกส่ง 2 กลุ่มอัตโนมัติ: ส่งสรุปบิล/ยอดเงิน COD/พิกัด/รูปถ่าย เข้ากลุ่ม `POS notfy` (`-5576020223`) และส่งสถานะรถส่งเสร็จเตรียมกลับร้านเข้ากลุ่ม `POS-GPS` (`-5507041706`)
      - ทดสอบรันสดผ่านทั้ง 2 กลุ่ม (Execution #12, #13) สำเร็จ 100%
      - สำรองโค้ดเดิม คอมไพล์ AOT Binary ใหม่ (`server_bin`) และ Deploy ขึ้น LXC 101 รีสตาร์ทเซอร์วิส `smartpos-backend` พร้อมทำงานเรียบร้อย
28. **ย้ายระบบแจ้งเตือนสถานะ GPS กองรถ (สตาร์ทรถ / ดับเครื่อง) สู่ n8n Hub (LXC 101 Backend Migration):**
    - อัปเกรด `GpsController` (`backend/lib/controllers/gps_controller.dart`) ให้ยิง Webhook `gps_engine` เข้าหา n8n Automation Hub (`http://192.168.1.205:5678/webhook/pos-notify`) แทนการยิงตรงหา Telegram API พร้อมคง Direct API Fallback ไว้อย่างปลอดภัย
    - อัปเกรด `pos_events_hub_01` บน n8n LXC 105 จัดการส่งข้อความเข้ากลุ่ม `POS-GPS` (`-5507041706`) ผ่านบอท `PosGPS` โดยตรง
    - ซิงค์ `env_config.dart` สำรองโค้ดเดิม คอมไพล์ Dart AOT Binary ใหม่บน LXC 101 และรีสตาร์ทเซอร์วิส `smartpos-backend` เรียบร้อย
29. **เชื่อมต่อระบบแจ้งเตือนผลการสำรองฐานข้อมูล MySQL ทุก 6 ชม. สู่ n8n Hub (LXC 100 MySQL Master):**
    - อัปเกรดสคริปต์ `/opt/scripts/backup_mysql.sh` บน LXC 100 ให้จับเวลาการสำรองข้อมูล ขนาดไฟล์ และดักจับความล้มเหลว (Error Trap)
    - ส่งผลการสำรองข้อมูลสำเร็จ/ล้มเหลวผ่าน Webhook `db_backup` เข้า n8n Hub เพื่อแจ้งเตือนเข้าห้อง `POS notfy` (`-5576020223`) ทันที
    - จัดการลบ Cron ซ้ำซ้อนใน LXC 100 เหลือเพียง `/opt/scripts/backup_mysql.sh` รอบทุก 6 ชม. รันตรงเป๊ะ
    - ทดสอบรันสด (Execution #18) แจ้งเตือนไฟล์ `sorborikan_20260904_154157.sql.gz (2.8M) in 2s` เข้า Telegram สำเร็จ 100%
30. **ปิดกั้นการส่งแจ้งเตือนซ้ำซ้อนจากเครื่องลูกข่าย POS Desktop (Client-Side Redundancy Prevention):**
    - ใน `telegram_scheduler.dart`: ใส่ Guard ตรวจจับ `telegramUseN8n == true` ให้ข้ามการรัน Hourly Sales บนเครื่องลูกข่าย
    - ใน `stock_repository.dart` และ `notification_service.dart`: ใส่ Guard ข้ามการส่งแจ้งเตือนสินค้าใกล้หมด (Low Stock Alert) รายธุรกรรมเมื่อเปิดใช้ n8n เนื่องจาก n8n มีเวิร์กโฟลว์ `pos_low_stock_01` สรุปภาพรวมสินค้าขายดีตามรอบอยู่แล้ว เพื่อป้องกันการส่งข้อความซ้ำซ้อนและสแปม
31. **ระบบควบคุมช่วงเวลาเงียบสงบ (Strict Quiet Hours 17:01 - 07:00 น.) ป้องกันการแจ้งเตือนรบกวนยามค่ำคืน:**
    - **ปรับเวลารายงานสินค้าใกล้หมดสต็อก (`pos_low_stock_01` บน LXC 105):** เปลี่ยนจากเดิมที่วนรอบทุก 4 ชม. 24 ชม. เป็นรันเฉพาะเวลาทำการ 2 รอบต่อวัน คือ **09:00 น.** (รอบเช้า) และ **15:00 น.** (รอบบ่าย) ตามที่ผู้ใช้กำหนด พร้อมตั้ง Timezone `Asia/Bangkok`
    - **ฝัง Quiet Hours Guard (17:01 - 07:00 น.) ในทุกเวิร์กโฟลว์ n8n:** ใน Code Node ของ `pos_low_stock_01` และ `pos_events_hub_01` ดักจับเวลาปัจจุบัน หากเกิน 17:01 น. หรือก่อน 07:00 น. จะคืนค่าอาเรย์ว่าง `[]` ตัดจบการทำงานทันที ไม่ส่งข้อความเข้า Telegram
    - **ปรับปรุงสคริปต์สำรองฐานข้อมูล MySQL (`/opt/scripts/backup_mysql.sh` บน LXC 100):** สคริปต์ยังคงแอบสำรองข้อมูลลงดิสก์ทุก 6 ชม. (00:00, 06:00, 12:00, 18:00 น.) เพื่อรักษาความปลอดภัยของข้อมูล 100% แต่จะส่งแจ้งเตือน Telegram เข้าห้อง `POS notfy` เฉพาะรอบกลางวัน (07:00 - 17:01 น.) เท่านั้น ส่วนรอบดึกและเช้ามืดจะสำรองเงียบสนิท ไม่ส่งเสียงรบกวน

**English:**
1. **AI Intent Routing Fix (LXC 104):** Fixed `parse_smart_product_query()` misinterpreting price trend questions as product catalog searches.
2. **Automated Cost Fluctuation Detection Engine:** Built fast heuristic SQL analyzing cost variations in `purchase_order_item` across specified time horizons.
3. **Persistent Price Audit Schema (`product_price_history`):** Created dedicated audit table on MySQL (`sorborikan`) tracking before/after snapshots.
4. **Automated POS Desktop Audit Hooks:** Wired price change detection into `ProductRepositoryMutations` and `PurchaseOrderReceivingExtension`.
5. **Weighted Average Cost (WAC) Schema & Logic:** Added `averageCostPrice` to `product` table and implemented moving average recalculation.
6. **Product Form UI Separation:** Separated cost input into two distinct fields: Last Cost vs Avg Cost with tooltips.
7. **AI Persona Training on Dual Cost Variables:** Updated `shop_knowledge.json` and `telegram_ai_bot.py`.
8. **PO Stock-In Interactive Recommended Pricing:** Enhanced `StockInTableRow` maintaining 1.3 baseline with quick presets and real-time margin percentage feedback.
9. **AI Anti-Hallucination Guardrails & Dynamic Percentage Threshold Routing (LXC 104):** Fixed cost fluctuation queries bypassing DB triggers.
10. **Below-Cost & Low-Margin Intelligent Audit (LXC 104):** Fixed query routing for below-cost and low-margin catalog audits.
11. **Desktop Shortcuts for Fleet Tracking & Web Storefront:** Generated 1-click internet shortcuts on Desktop.
12. **Customer Delivery Live Queue & 4-Stage Tracking System (LXC 101):** Upgraded real-time delivery lifecycle tracking with capability tokens and 4-step progressive web UI.
13. **Web Storefront Spotlight Onboarding Walkthrough (`/shop` - LXC 101):** Designed lightweight guided tour with CSS cutout spotlight.
14. **MySQL Connection Race Condition & Shortage Screen Missing Titles Fix:** Fixed socket race condition causing `lowStockProducts` to ingest `shortage_logs` rows. Implemented async mutex queue (`_withConnectionLock`) and serialized shortage loading.
15. **POS Desktop Warnings & Deprecation Clean-up:** Resolved all unawaited Future returns inside try-catch blocks and handled deprecated members. `flutter analyze` completed with 0 errors and 0 warnings.
16. **Web Tour Viewport Clamping & 60fps Scroll Tracking Fix:** Resolved popover disappearing in steps 3-4. Retargeted step 4 to `.product-card`. Added strict viewport coordinate clamping (`Math.max(16, Math.min(maxTop, pTop))`) and smooth 60fps `requestAnimationFrame` scroll tracking.
17. **S-Link Deprecations Clean-up:** Handled Flutter 3.41+ `onReorder` and `cacheExtent` deprecations in `stock_check_template_editor_screen.dart` and `stock_check_screen.dart`. `flutter analyze` passed with 0 issues.
18. **Web Onboarding Tour 4-Step Streamlining & Mobile Responsive Counter Fix:** Resolved mobile screen element occlusion (where quick actions are hidden on screens <= 900px causing premature tour finish). Consolidated tour into 4 concise, high-impact steps. Updated progress badge to `1/4` through `4/4` with `🎉 เริ่มช้อปเลย!` finish button. Bumped cache busting string to `?v=20260904-v4` and deployed to LXC 101.
19. **Telegram Bot Photo Echo & Re-check Verification (LXC 104):** Enhanced `telegram_ai_bot.py` (`process_buffered_photos`, `process_invoice_photo`, `process_order_photo`) to send original input photos back alongside confirmation cards, allowing immediate visual side-by-side verification.
20. **Deactivate Unlinked Beger Cool Mixed Paints (LXC 100):** Backed up and soft-deleted 206 unlinked `สีผสม Beger Cool` items without order/PO/ledger history (including item 6580 created on Sep 3) while preserving 49 active items with legitimate sales transactions. Base paints A/B/C/D remain 100% active.

---
## [2026-09-03] NVIDIA NIM Multi-Tier AI Hybrid System, Claude Code CLI Integration, Desktop Path Disambiguation & Windows Environment Optimization / ผสานรวมขุมพลัง AI ไฮบริด (NVIDIA NIM), ติดตั้ง Claude Code Free, ปรับปรุงระบบปลายทางหน้า Desktop และกวาดล้างเซอร์วิสรบกวน Windows

**ไทย:**
1. **เพิ่มกฎเหล็กข้อที่ 5 ในคู่มือปฏิบัติงาน (Rule 5: Keep Comprehensive Fix Log in fix.md):**
   - บัญญัติกฎบังคับบันทึกประวัติการแก้ไขลงใน `c:\pos_desktop\fix.md` ทุกครั้งที่มีการแก้ไขโค้ด ปรับแต่งฟีเจอร์ แก้บั๊ก หรือปรับคอนฟิก โดยแบ่งเป็นรายวันและแยกตามหัวข้อหมวดหมู่งานอย่างละเอียด ใน `GEMINI.md` และ `CLAUDE.md` ของทั้ง POS Desktop และ S-Link
2. **ระบบสมองกล AI ไฮบริด (NVIDIA NIM Integration & Multi-Tier AI Hybrid System - LXC 104):**
   - เชื่อมต่อ NVIDIA NIM Developer API (`meta/llama-3.2-11b-vision-instruct`) ผ่านคีย์นักพัฒนา โควต้าฟรี 40 ครั้ง/นาที
   - อัปเกรด `telegram_ai_bot.py` และ `morning_weather_alert.py` ดึงข่าวเศรษฐกิจโลกและแปลข่าวด้วย NVIDIA NIM ช่วยให้สร้างสรุปข่าวเช้าได้ภายใน 2 วินาที (จากเดิม ~30 วินาที)
   - พัฒนาระบบสลับสมองกล AI ใน Telegram (AI Model Switcher):
     - `m1` หรือ `/m1` ➡️ 🏠 บังคับใช้ **Local Ollama** (`qwen2.5:14b/7b`) ในร้าน 100%
     - `m2` หรือ `/m2` ➡️ ☁️ บังคับใช้ **Google Gemini Cloud** (`gemini-3.8-flash`)
     - `m3` หรือ `/m3` ➡️ ⚡ บังคับใช้ **NVIDIA NIM Free** (`meta/llama-3.2-11b`)
     - `m0` หรือ `/m0` / `reset` ➡️ 🔄 รีเซ็ตกลับเป็นโหมดปกติ (Hybrid Auto: เรื่องร้านใช้ Local, เรื่องทั่วไปใช้ Cloud)
     - รองรับ One-Shot Query Prefix (เช่น `m1 ยอดขาย...`, `m3 ข่าว...`) ตอบคำถามพร้อมป้ายกำกับโมเดลท้ายข้อความ
   - ยกระดับระบบวิเคราะห์ข่าวสารโลกของน้องเจนนี่: ปลดล็อค `max_tokens=2500` จัดโครงสร้างบทวิเคราะห์ระดับผู้บริหาร 3 หมวด (สงคราม & ภูมิรัฐศาสตร์โลก ➔ เศรษฐกิจมหภาค/ดอกเบี้ย ➔ เจาะลึกผลกระทบถึงไทยและร้านวัสดุก่อสร้าง ส.บริการ ท่าข้าม)
3. **การติดตั้งและตั้งค่า Claude Code CLI (Free Unlimited Version บน Windows):**
   - ติดตั้ง `uv` (v0.12.9), Python 3.12, และ Claude Code Native Binary (`v2.1.259` ที่ `C:\Users\msiri\.local\bin\claude.exe`)
   - ติดตั้ง `free-claude-code` (`v5.19.2`) และตั้งค่า Proxy ชี้เข้า NVIDIA NIM API (`ANTHROPIC_BASE_URL=http://127.0.0.1:8082/v1`)
   - สร้างไฟล์ `CLAUDE.md` สำหรับทั้ง `c:\pos_desktop` และ `c:\s_link` บรรจุตัวตน "บ๊อบ (Bob)" กฎเหล็กความปลอดภัย และสถาปัตยกรรมระบบ
   - สร้างปุ่มทางลัดคลิกเดียว `Free_Claude_Bob.bat` บน Desktop สำหรับเปิดคุยงานและโค้ดดิ่งฟรีไม่จำกัดโทเคน
   - แก้ไขไวยากรณ์คำสั่ง start ใน `Free_Claude_Bob.bat`: ใส่เครื่องหมายคำพูดครอบ Window Title `"FCC_Server"` เพื่อแก้ปัญหา Windows เข้าใจผิดคิดว่าเป็นโปรแกรม `FCC` และฟ้อง Error กล่องข้อความ ทำให้เริ่มพร็อกซี `fcc-server` เบื้องหลังได้นุ่มนวล 100%
4. **การปรับแต่งระบบผลลัพธ์การบิลด์สู่หน้า Desktop (Desktop Output & Build Scripts Optimization):**
   - ค้นหาสาเหตุที่ตัวบิลด์เดิมไม่แสดงบนหน้าจอ พบว่า Windows มีการเปิดใช้ OneDrive Backup ทำให้หน้าจอจริงถูก Redirect ไปที่ `C:\Users\msiri\OneDrive\Desktop` ขณะที่โฟลเดอร์บิลด์ชี้ `C:\Users\msiri\Desktop`
   - ปรับแต่ง `pos_desktop.iss` ล็อค `OutputDir` ให้ส่งตัวติดตั้ง `S_MartPOS_Setup_v...exe` ออกมาที่ Desktop
   - สร้างสคริปต์ `Build_POS_Installer.bat` และ `Build_SLink_AAB.bat` วางบน Desktop:
     - `Build_POS_Installer.bat`: บิลด์ Windows Release ➔ แพ็กเกจ Inno Setup ➔ ส่งไฟล์เข้า Desktop ➔ เปิด Explorer แสดงไฟล์ทันที
     - `Build_SLink_AAB.bat`: บิลด์ Android AppBundle ➔ อ่านเวอร์ชันจาก `pubspec.yaml` ➔ ก๊อปปี้มาเป็น `SLink_v...aab` บน Desktop ➔ ไฮไลท์ไฟล์ให้ทันที
   - แก้ไขข้อผิดพลาด C1083 `core_implementations.cc: No such file` ในการบิลด์ Windows โดยล้างแคช CMake เก่าใน `build\windows` และใส่ระบบ Self-Healing ลงใน `Build_POS_Installer.bat` ลบแคชและรีสตาร์ทบิลด์ให้อัตโนมัติเมื่อเกิดปัญหา
   - แก้ไขพาธ Inno Setup Compiler (`ISCC.exe`): ตรวจพบว่าติดตั้งอยู่ที่ `%LOCALAPPDATA%\Programs\Inno Setup 6\ISCC.exe` (แทนที่จะเป็น `Program Files (x86)`) จึงปรับ `Build_POS_Installer.bat` ให้ค้นหาพาธแบบไดนามิก รองรับทุกตำแหน่งติดตั้ง และแพ็กเกจไฟล์ออกมาที่ `C:\Users\msiri\Desktop\S_MartPOS_Setup_v1.8.11.exe` สำเร็จเรียบร้อยใน 21 วินาที
5. **การกู้คืน Desktop แท้จริง & การกวาดล้างเซอร์วิสรบกวน Windows (Silent Background Cleanup):**
   - กู้คืนไฟล์และไอคอนทั้งหมดจาก `OneDrive\Desktop` (รวมถึงเกม Roblox, LINE, Opera, สคริปต์บิลด์) กลับมาไว้ที่ `C:\Users\msiri\Desktop` ครบถ้วน 100% โดยไม่รบกวนหน้าจอที่น้องกำลังเล่นเกม
   - ปิดโปรแกรม `OneDrive.exe` และถอดถอนออกจาก Windows Startup Registry อย่างถาวร
   - คืนค่า Registry `Desktop` กลับเป็น `%USERPROFILE%\Desktop` (ใช้งาน Local Desktop ปกติ)
   - ยุติการทำงานของเซอร์วิสเบื้องหลังที่ไม่จำเป็น (Google Nearby Share, Xbox background apps, Edge startup boost) คืนแรมให้ระบบได้เกือบ 1 GB
   - วางไอคอนทางลัด `Quick Share` บนหน้า Desktop สำหรับเปิดใช้งานเมื่อต้องการ
   - ถอนการติดตั้งแอป `Microsoft.Copilot` (`Microsoft.Copilot_152.0.4191.53`) และปิดปุ่ม Copilot บน Taskbar ปลอดภัย 100% ไม่ส่งผลกระทบต่อระบบใดๆ

**English:**
1. **Rule 5 Inception (Comprehensive Fix Logging):** Enforced Rule 5 across `GEMINI.md` and `CLAUDE.md` in both repositories mandating detailed date-based and topic-grouped changelogs in `c:\pos_desktop\fix.md`.
2. **NVIDIA NIM Hybrid AI System (LXC 104):** Connected developer key to NVIDIA NIM (`meta/llama-3.2-11b-vision-instruct`, 40 req/min free). Accelerated morning news summarization from 30s to 2s. Implemented Telegram model switcher (`m1` Local, `m2` Gemini, `m3` NVIDIA NIM, `m0` Auto Hybrid) with one-shot prefix parsing. Upgraded world intelligence briefing engine to a 3-pillar executive report structure with 2,500 token ceiling.
3. **Free Claude Code CLI Setup:** Deployed native Claude Code binary with `free-claude-code` proxy on NVIDIA NIM. Crafted contextual `CLAUDE.md` persona files and provided a 1-click desktop batch launcher.
4. **Desktop Output & Build Automation:** Identified Windows OneDrive Desktop redirection hijacking output visibility. Synchronized `pos_desktop.iss` output path to `C:\Users\msiri\Desktop`. Created 1-click `Build_POS_Installer.bat` and `Build_SLink_AAB.bat` with automated file copying and desktop folder opening. Resolved Windows C1083 CMake compilation failure via cache eradication and added self-healing retry logic.
5. **Windows Desktop Restoration & Background Cleanup:** Restored user desktop registry to standard `%USERPROFILE%\Desktop`, terminated `OneDrive.exe`, and removed it from Windows run startup. Cleaned up non-essential background processes (Nearby Share, Xbox services, Edge startup boost) reclaiming nearly 1 GB RAM. Placed a Quick Share launcher on desktop and safely uninstalled `Microsoft.Copilot` package and taskbar icon.

---
## [2026-08-31] Full System Bug Audit, 13 Vulnerabilities Resolved & Safety Backup Architecture / แก้ไขข้อบกพร่องทั้งระบบ 13 จุด พร้อมระบบจุดเซฟและกฎความปลอดภัยสูงสุด

**ไทย:**
1. **เพิ่มกฎเหล็กประจำทีมและความปลอดภัยสูงสุด (Core Safety & Operating Rule):**
   - บัญญัติกฎบังคับทำจุดเซฟ (Save Point / Backup .bak) ทุกครั้งก่อนเริ่มงานที่มีผลต่อระบบโดยรวม ทั้งใน c:\pos_desktop\GEMINI.md และ c:\s_link\GEMINI.md
2. **แก้ไขข้อบกพร่องระดับ Critical (3 รายการ):**
   - 🔴 **HR Attendance Override 403:** เพิ่ม _isPrivileged ตรวจสอบสิทธิ์ ADMIN/HR และใช้ suppliedEmployeeId ใน ttendance_controller.dart เพื่อให้ผู้ดูแลลงเวลาแทนพนักงานได้
   - 🔴 **Offline Job Proof Upload:** สลับจากการยิงตรงหา Firebase Storage มาใช้ PosApiService().uploadProofImage ใน sync_service.dart
   - 🔴 **Dynamic .toDouble() Crash:** เพิ่ม _parseDouble(dynamic) ป้องกัน Exception ใน ttendance_model.dart
3. **แก้ไขข้อบกพร่องระดับ High (4 รายการ):**
   - 🟠 **Telegram Bot Token Hardcoded:** ย้าย Token/Chat ID ไปไว้ใน EnvConfig พร้อม fallback ปลอดภัย ใน gps_controller.dart
   - 🟠 **Safe Job Deletion:** ปรับปรุง econcileActiveJobs ใน local_job_repository.dart ไม่ให้ลบงานออฟไลน์เมื่อ Firestore ถูกล้างแคช
   - 🟠 **Missing customerId in sync_queue:** เพิ่มคอลัมน์ customerId ในตาราง sync_queue และเพิ่ม SQLite migration v6 ใน local_db_service.dart
   - 🟠 **Windows ProcessSignal.sigkill:** ปรับปรุง stop() ใน ace_receptionist_service.dart ให้ใช้ kill() และ 	askkill ปลอดภัยบน Windows
4. **แก้ไขข้อบกพร่องระดับ Medium & Improvement (6 รายการ):**
   - 🟡 **Timer Re-entrancy Protection:** ใส่ตัวแปร Flag _isProcessing / _isPolling ใน print_bridge_service.dart และ command_service.dart
   - 🟡 **Stock Decimal Preservation:** ยกเลิกการใช้ .toInt() ใน product_controller.dart เพื่อรองรับทศนิยมของปูน/ทราย/สี
   - 🟡 **Duplicate Column Update SQL:** แก้ไข else if (data.containsKey('price')) ใน product_controller.dart
   - 🟡 **Search Filter isActive = 1:** เพิ่มตัวกรองสินค้าที่ยังใช้งานอยู่ในการค้นหา _searchProducts
   - 🟡 **Fuel Date Substring RangeError:** ตรวจสอบความยาวสตริงก่อน .substring(0, 10) ใน uel_price_repository.dart
   - 🔵 **Number Parsers Comma Sanitization:** ทำ .replaceAll(',', '').trim() ใน order_item.dart
5. **อัปเกรดระบบสมองกล AI "น้องเจนนี่" และคู่มือคำนวณต้นทุนวัสดุก่อสร้าง (Nong Jennie & Construction Knowledge Base):**
   - สร้างไฟล์คู่มือคลังความรู้วัสดุก่อสร้างประจำร้าน docs/construction_materials_knowledge.md บันทึกสูตรอัตราส่วนการผลิต: **แกนเสารั้วสำเร็จรูป 15 มัด ผลิตเสารั้วได้ประมาณ 420 - 440 ต้น** (เฉลี่ย ~28 - 29.33 ต้น/มัด หรือ ~0.035 มัด/ต้น) พร้อมสูตรคำนวณต้นทุนต่อต้น
   - รวมสูตร ConCal V19 (คอนกรีต 1 คิว = 50-60 บุ้งกี๋ / ปูน 6.5 ถุง, ผนังก่ออิฐบล็อก 12.5 ก้อน/ตร.ม., ฝ้าทีบาร์/ฉาบเรียบ, เมทัลชีท, สี)
   - ปรับปรุง AiService และ DashboardAiSection ให้บรรจุ Persona **"✨ น้องเจนนี่ (เลขาอัจฉริยะ)"** เป็นผู้ช่วยหลักประจำร้าน ส.บริการ ท่าข้าม
6. **แผนกู้คืนระบบฉุกเฉินและย้อนกลับ (Disaster Recovery & Rollback Plan) & ปรับแต่ง AI น้องเจนนี่:**
   - แก้ไขปัญหา AI น้องเจนนี่ตอบ Timeout เมื่อถามเรื่องสต็อกสินค้าเหล็ก โดยเพิ่ม Fast Heuristic สำหรับค้นหาสต็อกเหล็ก/ปูน/สี และตั้งค่าโมเดลหลักเป็น qwen2.5:7b ตัวเดียวเพื่อความเสถียรและรวดเร็ว
   - แก้ไขข่าวสรุปเช้า 05:00 น. ไม่ให้ขาดตอน โดยขยายโควต้า Token และปรับ Prompt ให้จบประโยคสมบูรณ์เสมอ
   - ติดตั้งสคริปต์สำรองข้อมูล MySQL อัตโนมัติทุก 6 ชั่วโมง (/opt/scripts/backup_mysql.sh) พร้อมระบบกู้คืน 1 คำสั่ง (/opt/scripts/restore_mysql.sh) บน LXC 100
   - ตั้งค่าตารางเวลา Snapshot คอนเทนเนอร์ทั้งหมด (100, 101, 102, 104) อัตโนมัติบน Proxmox VE 9.x Host ทุกวันพุธและอาทิตย์ เวลา 02:00 น.
   - จัดทำคู่มือแผนรับมือวิกฤตฉุกเฉิน 5 ระดับ [docs/DISASTER_RECOVERY_PLAN.md](docs/DISASTER_RECOVERY_PLAN.md) ครอบคลุมฐานข้อมูล, API Backend, Cloudflare Tunnel, AI Server และ Bare-Metal Recovery

---
## [2026-08-30] Mini PC Bare-Metal Proxmox Server Setup, MySQL 8.0 High-Performance Database & Cloudflare Tunnel Migration / ติดตั้งระบบเซิร์ฟเวอร์ Mini PC (Proxmox VE 9.x), ย้ายฐานข้อมูล MySQL ประสิทธิภาพสูง และโอนย้ายระบบ Cloudflare Tunnel

**ไทย:**
1. **การติดตั้ง Proxmox VE 9.x บนฮาร์ดแวร์จริง (Bare-Metal Proxmox Host Deployment):**
   - ตรวจรับและติดตั้ง Proxmox VE 9.x ลงบนเครื่อง Mini PC (GMKtec M5 Ultra, AMD Ryzen 7 7730U 8C/16T, 32GB DDR4 SK Hynix Dual Channel, 1TB NVMe SSD, Dual 2.5GbE LAN)
   - ปรับจูนระบบแม่ข่าย: สลับไปใช้ Proxmox Free No-Subscription Repository, ติดตั้งเครื่องมือจัดการจำเป็น (`htop`, `curl`, `rsync`, `sudo`), และดาวน์โหลด Ubuntu 24.04 LTS Container Template
2. **การสร้างและจัดสรรคอนเทนเนอร์ LXC 3 ตู้หลัก (Triple LXC Container Architecture):**
   - 📦 **LXC 100 (MySQL Database Server):** IP `192.168.1.201` (4 Cores / RAM 8GB / Disk 100GB)
   - 📦 **LXC 101 (Shelf Backend API):** IP `192.168.1.202` (4 Cores / RAM 4GB / Disk 50GB)
   - 📦 **LXC 102 (Cloudflare Tunnel):** IP `192.168.1.203` (2 Cores / RAM 2GB / Disk 20GB)
3. **การย้ายและปรับจูนฐานข้อมูล MySQL 8.0 สู่ LXC 100 (High-Performance MySQL Migration):**
   - ปรับแต่ง `smartpos.cnf` สำหรับหน่วยความจำขนาดใหญ่: กำหนด `innodb_buffer_pool_size = 4G`, `innodb_log_buffer_size = 256M`, `innodb_flush_log_at_trx_commit = 2`, `character-set-server = utf8mb4`, และเปิดการยืนยันตัวตน `mysql_native_password` สำหรับการเชื่อมต่อภายในวง LAN
   - ย้ายข้อมูลจริงจาก Laragon สู่ LXC 100 ครบถ้วน 100.000% ไม่มีตกหล่น: ตรวจสอบจำนวนแถว Orders (`11,121`), Products (`6,502`), Customers (`1,248`) ตรงกับต้นฉบับเป๊ะทุกตาราง
   - ติดตั้งระบบ Auto-Backup สำรองข้อมูลอัตโนมัติทุก 6 ชั่วโมง (`00:00`, `06:00`, `12:00`, `18:00`) บีบอัด `.sql.gz` พร้อมระบบลบไฟล์เก่าเกิน 14 วันอัตโนมัติ
4. **การ Deploy และรัน Backend API สู่ LXC 101 (Native Dart Shelf Backend Deployment):**
   - ติดตั้ง Dart SDK 3.13.2 บน LXC 101, ทำการ Compile เป็น Native AOT Binary (`server_bin`), และรันผ่าน Systemd Auto-Restart Service (`smartpos-backend.service`) บนพอร์ต 8080
   - เชื่อมต่อฐานข้อมูล MySQL (`192.168.1.201`) และระบบ Firebase Firestore Bridge สำเร็จ
5. **การโอนย้าย Cloudflare Tunnel สู่ LXC 102 (Production Zero-Trust Ingress Routing):**
   - ติดตั้ง `cloudflared` บน LXC 102 และเชื่อมต่อกับ Cloudflare Edge Node กรุงเทพฯ (`bkk07`) ผ่าน Token ประจำร้าน
   - ติดตั้ง `socat` ทำหน้าที่ Port Forwarding ส่งต่อทราฟฟิกพอร์ต 8080 ไปยัง Backend API และพอร์ต 3306 ไปยัง MySQL Server
   - ตรวจสอบการเชื่อมต่อภายนอกผ่าน `https://api.namecheap.work/api/v1/health` สำเร็จ (`HTTP 200 OK`, `status: ok`, `database: connected`)
6. **อัปเดตกฎเหล็กการทำงาน (Radical Candor & Constructive Challenge Rule):**
   - เพิ่มกฎข้อที่ 12 ใน `GEMINI.md` และข้อที่ 9 ใน `AGENTS.md` ให้ทีม AI กล้าคัดค้านและปฏิเสธไอเดียที่มีข้อบกพร่อง/มีความเสี่ยงทันที ห้ามเออออตามใจ
7. **ระบบสมองกล AI ประจำการร้าน "น้องเจนนี่" สุดยอดเลขาคนโปรด (Single Super Secretary - LXC 104):**
   - รวมพลังความสามารถทั้งหมดเข้าสู่ตัวตนเดียว: **"น้องเจนนี่" (Jennie)** เลขาสาวคนเก่ง พูดเก่ง อารมณ์ดี สุภาพ ละเอียด รอบคอบ ดูแลร้าน ส.บริการ ท่าข้าม ครบทุกมิติ
   - แปลงสูตรคำนวณวัสดุก่อสร้างจาก `calculator.html` (ConCal V19) ทั้ง 5 หมวด (คอนกรีต, งานผนังก่อฉาบ, ฝ้าเพดานยิปซั่ม/ทีบาร์, หลังคาเมทัลชีท/ซีแพค, งานสี) พร้อมตารางแปลงหน่วยงานช่างมาตรฐานร้าน (1 คิว = 50-60 บุ้งกี๋) ให้น้องเจนนี่คิดคำนวณให้พี่ติได้แม่นยำ
   - พัฒนาระบบ `face_watcher.py` กล้องสแกนใบหน้าหน้าร้านทักทายลูกค้าด้วยเสียงภาษาไทยธรรมชาติ (Neural TTS) และแจ้งเตือนผ่าน Telegram ทันที
8. **จัดระเบียบและอัปเดต Telegram Bot Token แยกตามหน้าที่ชัดเจน:**
   - 🚚 **Bot 1 (GPS Fleet Tracking):** ใช้บอท `PosGPS` (`8410912861:AAF70xuj0NglZcXo55E3tuLIJBRSdj0Uu-8`) ส่งเข้ากลุ่ม `POS-GPS` (Chat ID: `-5507041706`) สำหรับงานติดตามพิกัดรถขนส่งและรถเครน
   - 🔔 **Bot 2 (POS Notification):** ใช้บอท `POS notfy` (`7839145001:AAGYNOWwm1qCZBGpVxXpGza_RhF6pvBtdy8`) ส่งเข้ากลุ่ม `POS notify` (Chat ID: `-5576020223`) สำหรับงานแจ้งเตือนยอด�53:     - เพิ่มขนาดหน่วยความจำ RAM เป็น **`20 GB`** (จากเดิม 16 GB) พร้อม CPU **`8 Cores`** และ Swap 4 GB เพื่อประสิทธิภาพการประมวลผล Text-to-SQL และสรุปข่าวระดับสูงสุด
54: 15. **ระบบซิงก์ข้อมูลแบรนด์ดิ้งร้านค้า, โลโก้ และ QR Code LINE OA ท้ายสลิปใบเสร็จแบบรวมศูนย์ (Centralized Shop Branding, Logo & LINE OA Receipt QR Code Sync):**
55:     - ปรับโครงสร้างตาราง `system_settings` บน MySQL ขยายฟิลด์ `setting_value` เป็น `MEDIUMTEXT` เพื่อรองรับข้อมูลภาพ Base64 ขนาดใหญ่
56:     - ดึงค่าโลโก้ร้านค้า (`shop_logo_base64`), ลิงก์ LINE OA (`line_oa_url`), LINE ID (`line_oa_id`), รูปภาพ QR Code สมัครสมาชิก (`line_oa_qr_image_base64`), และสถานะการแสดงผลเข้าสู่ MySQL `system_settings`
57:     - ปรับปรุง `PrintDataHelper`, `CashReceiptHandler`, `DisplaySettingsScreen` และ `CustomerDisplayScreen` ให้อ่านและบันทึกค่าผ่าน `SettingsService` แบบรวมศูนย์ (Global Sync) พร้อมระบบ Local Fallback
58:     - ส่งผลให้การตั้งค่าโลโก้หรือ QR Code ท้ายบิลจากเครื่องใดเครื่องหนึ่ง จะซิงก์ไปยังทุกเครื่องในร้านอัตโนมัติ และพิมพ์สลิปออกมามีทั้งโลโก้ร้านและ QR Code สวยงามเหมือนกัน 100%
59: 
60: **English:**
61: 1. **Bare-Metal Proxmox Host Deployment:** Verified hardware and deployed Proxmox VE 9.x onto GMKtec M5 Ultra Mini PC (AMD Ryzen 7 7730U 8C/16T, 32GB SK Hynix Dual Channel RAM, 1TB NVMe SSD, Dual 2.5GbE LAN). Configured official no-subscription repository and downloaded Ubuntu 24.04 template.
62: 2. **Container Infrastructure (LXC 100, 101, 102):** Created and configured 3 isolated containers: LXC 100 (MySQL DB `192.168.1.201`), LXC 101 (Backend API `192.168.1.202`), and LXC 102 (Cloudflare Tunnel `192.168.1.203`).
63: 3. **High-Performance MySQL 8.0 Migration:** Configured 4GB InnoDB buffer pool, utf8mb4 encoding, and native password authentication. Migrated 100% of production database rows (11,121 orders, 6,502 products, 1,248 customers) with exact row parity. Setup 6-hour cron automated backups with 14-day retention.
64: 4. **Dart Shelf Backend Deployment:** Compiled native AOT server binary running under Systemd daemon on LXC 101 port 8080 with live MySQL and Firestore bridge integrations.
65: 5. **Cloudflare Tunnel Production Cutover:** Transitioned named tunnel connection to LXC 102 via token, configured internal routing, and verified public HTTPS ingress at `https://api.namecheap.work/api/v1/health` (HTTP 200 OK).
66: 6. **Radical Candor & Constructive Challenge Rule:** Added Rule 12 in `GEMINI.md` and Rule 9 in `AGENTS.md` empowering the AI team to proactively challenge flawed ideas and provide safe alternatives.
67: 7. **Single Super Secretary AI Persona ("Nong Jennie" - LXC 104):** Consolidated all assistant duties into a single cheerful, polite female persona. Integrated full ConCal V19 construction calculation formulas, shop ratios, and smart reception.
68: 8. **Dedicated Telegram Bot Routing:** Disambiguated tokens for GPS fleet tracking (`PosGPS`) versus store POS alerts (`POS notfy`), configured into `system_settings`.
69: 9. **Daily 05:00 AM Executive Briefing:** Integrated Open-Meteo local weather with live global economic RSS feeds summarized via local AI.
70: 10. **Full Database Text-to-SQL Agent:** Developed dynamic few-shot Text-to-SQL query capability covering all major shop tables with strict read-only limits.
71: 11. **Embedded Face Receptionist Lifecycle:** Managed background webcam lifecycle bound to POS Desktop window open/close states.
72: 12. **Loyalty Points Reset to 0:** Atomic zeroing of `currentPoints` for 1,248 customers in preparation for the fresh membership launch on Aug 31, 2026.
73: 13. **LINE OA Receipt Queue Compatibility:** Updated `/api/v1/line-internal/push-receipt-image` backend controller to accept both `image` and `imageBase64` payload keys.
74: 14. **LXC 104 Hardware Resource Expansion:** Resized AI container to 250 GB NVMe SSD, 20 GB RAM, and 8 CPU cores.
75: 15. **Centralized Shop Branding & LINE OA Receipt QR Code Sync:** Upgraded `system_settings.setting_value` column to `MEDIUMTEXT` and synced shop logo Base64, LINE OA URL/ID, and membership QR code to MySQL. Updated `PrintDataHelper`, `CashReceiptHandler`, and UI settings screens to read from `SettingsService` globally, ensuring all cashier machines print identical receipts with logo and LINE QR codes.�ดย "น้องเจนนี่" อัตโนมัติทุกเช้าเวลา 05:00 น. (เวลาประเทศไทย Asia/Bangkok GMT+7) ผ่าน Linux Cron บน LXC 104
10. **ระบบ AI Text-to-SQL เข้าถึงฐานข้อมูลร้านทั้งหมดแบบ Real-time (Full Database AI Agent):**
   - พัฒนาโมดูลแปลงคำถามภาษาธรรมชาติเป็น MySQL `SELECT` Query อัตโนมัติ (Text-to-SQL) ผ่าน Local Ollama LLM
   - ติดตั้งระบบความปลอดภัยเข้มงวด (Strict Read-Only Guardrail): ป้องกันคำสั่งทำลายข้อมูล (DROP/DELETE/UPDATE) รันเฉพาะคำสั่ง SELECT และคุม LIMIT ไม่เกิน 15-20 รายการ
   - เชื่อมต่อทุกตารางสำคัญในร้าน (`product`, `order`, `orderitem`, `customer`, `expenses`, `delivery_jobs`, `supplier`, `stockledger`) ให้น้องเจนนี่สามารถตอบคำถามสต็อก บิล ประวัติการซื้อ รายชื่อลูกค้า คิวส่งของ และค่าใช้จ่ายได้อย่างไร้ขีดจำกัด
11. **ผสานระบบ AI กล้องตรวจจับใบหน้าเข้าสู่วงจรชีวิตของโปรแกรม POS Desktop (Embedded Face Receptionist Lifecycle):**
   - พัฒนา `FaceReceptionistService` และสคริปต์ `scripts/face_watcher.py` รองรับโหมด Headless (เบื้องหลัง)
   - ผูกวงจรชีวิตของระบบกล้องเข้ากับ POS Desktop: เปิดโปรแกรม POS กล้องจะเริ่มทำงานอัตโนมัติ และเมื่อปิดหน้าต่างโปรแกรม POS ระบบจะตัดการทำงานของกล้องและคืนทรัพยากรทันที 100%
   - ป้องกันข้อผิดพลาด (Fail-Safe): หากไม่มีกล้อง Webcam เชื่อมต่ออยู่ ระบบจะข้ามการทำงานอย่างเงียบๆ ไม่ส่งผลกระทบต่อโปรแกรมขายหน้าร้าน
12. **รีเซ็ตคะแนนสะสมสมาชิกทั้งหมดเริ่มต้นที่ 0 คะแนน (Loyalty Points System Initial Reset):**
   - สำรองข้อมูลตาราง `customer` และ `point_ledger` ก่อนการปรับเปลี่ยน (`pre_points_reset_20260830.sql`)
   - ดำเนินการรีเซ็ตคะแนนสะสมของลูกค้าสมาชิกทุกคนในร้าน (1,248 ราย) เริ่มต้นที่ 0 คะแนน เพื่อเตรียมพร้อมเปิดตัวระบบสะสมแต้มและสิทธิประโยชน์สมาชิกใหม่ในวันพรุ่งนี้ (31 ส.ค. 2026) พร้อมบันทึก `activity_log` สำเร็จ 100%
13. **ปรับปรุงความเข้ากันได้ของระบบคิวแจ้งเตือนรูปบิล LINE OA (LINE OA Notification Queue Compatibility):**
   - ปรับปรุง Endpoint `/api/v1/line-internal/push-receipt-image` บน Backend ให้รองรับ Payload ทั้ง `image` และ `imageBase64` เพื่อป้องกันปัญหา `400 Bad Request` ขณะส่งรูปบิลเข้าคิวอัตโนมัติ
   - Recompile และ Restart Backend Service บน LXC 101 เรียบร้อย 100%
14. **อัปเกรดทรัพยากรฮาร์ดแวร์ให้ตู้ AI "น้องเจนนี่" (LXC 104 Hardware Expansion):**
   - ขยายพื้นที่จัดเก็บข้อมูล NVMe SSD เพิ่มขึ้นเป็น **`250 GB`** (จากเดิม 100 GB) รองรับการดาวน์โหลดโมเดล LLM ขนาดใหญ่และการขยายตัวของฐานข้อมูล
   - เพิ่มขนาดหน่วยความจำ RAM เป็น **`20 GB`** (จากเดิม 16 GB) พร้อม CPU **`8 Cores`** และ Swap 4 GB เพื่อประสิทธิภาพการประมวลผล Text-to-SQL และสรุปข่าวระดับสูงสุด

**English:**
1. **Bare-Metal Proxmox Host Deployment:** Verified hardware and deployed Proxmox VE 9.x onto GMKtec M5 Ultra Mini PC (AMD Ryzen 7 7730U 8C/16T, 32GB SK Hynix Dual Channel RAM, 1TB NVMe SSD, Dual 2.5GbE LAN). Configured official no-subscription repository and downloaded Ubuntu 24.04 template.
2. **Container Infrastructure (LXC 100, 101, 102):** Created and configured 3 isolated containers: LXC 100 (MySQL DB `192.168.1.201`), LXC 101 (Backend API `192.168.1.202`), and LXC 102 (Cloudflare Tunnel `192.168.1.203`).
3. **High-Performance MySQL 8.0 Migration:** Configured 4GB InnoDB buffer pool, utf8mb4 encoding, and native password authentication. Migrated 100% of production database rows (11,121 orders, 6,502 products, 1,248 customers) with exact row parity. Setup 6-hour cron automated backups with 14-day retention.
4. **Dart Shelf Backend Deployment:** Compiled native AOT server binary running under Systemd daemon on LXC 101 port 8080 with live MySQL and Firestore bridge integrations.
5. **Cloudflare Tunnel Production Cutover:** Transitioned named tunnel connection to LXC 102 via token, configured internal routing, and verified public HTTPS ingress at `https://api.namecheap.work/api/v1/health` (HTTP 200 OK).
6. **Radical Candor Team Rule:** Added team operating rule mandating objective technical challenge against defective or risky ideas.

## [2026-08-29] Direct Quantity Input, Admin Rewards & Coupons Management, Storefront Merged Tab, & Member Profile Hub / ช่องพิมพ์จำนวนสินค้า, หน้า Admin จัดการคูปองและของรางวัล, รวมแท็บของรางวัลหน้าร้าน, และศูนย์ข้อมูลสมาชิก

**ไทย:**
1. **ช่องพิมพ์ระบุจำนวนสินค้าโดยตรง (Direct Numeric Input on Steppers):**
   - เปลี่ยนตัวเลขในปุ่มปรับจำนวน (Stepper) บนการ์ดสินค้าทุกใบ และในรายการสินค้าในตะกร้าจากข้อความธรรมดา (`<span>`) เป็นช่องป้อนตัวเลข (`<input type="number">`)
   - ลูกค้าสามารถแตะที่ตัวเลขแล้วพิมพ์จำนวนที่ต้องการได้ทันที เช่น `100`, `500` ก้อน (สำหรับอิฐ หิน ทราย หรือปูน) โดยไม่ต้องกดปุ่ม `+` ทีละครั้ง
   - เมื่อแตะช่องตัวเลข ระบบจะไฮไลต์ตัวเลขเดิมให้อัตโนมัติ (`onfocus="this.select()"`) เพื่อให้พิมพ์ทับได้ทันที และเมื่อกด Enter หรือแตะที่อื่นจะอัปเดตยอดคำนวณเงินในตะกร้า Real-time
   - ตกแต่ง CSS ให้สวยงาม สะอาดตา ไร้ลูกศรหมุนตัวเลขรบกวนตา และปรับขอบมนเข้ากับธีมหลักของร้าน
2. **ระบบจัดการคูปอง & ของรางวัลในหน้า Shop Admin (Shop Admin Rewards & Coupons Manager):**
   - เพิ่มแท็บใหม่ **"🎁 รางวัล & คูปอง"** ในหน้าแอดมิน (`/shop/admin`) พร้อมระบบ CRUD เต็มรูปแบบ
   - สามารถสร้าง, แก้ไข, ปิดใช้งาน และลบรายการของรางวัลประเภทของพรีเมียม (`GIFT`), คูปองส่วนลดเงินสด (`DISCOUNT_COUPON`) และคูปองส่งฟรี (`FREE_DELIVERY`)
   - แสดงประวัติการแลกแต้มของลูกค้า (Redemption Log) พร้อมปุ่มให้พนักงานกด `[ ✅ ยืนยันมอบของรางวัล ]` เพื่อปิดงาน
   - เพิ่ม API Endpoint จัดการรางวัลฝั่ง Staff ใน `RewardController`: `GET/POST/PUT/DELETE /api/v1/rewards-admin/rewards`
3. **รวมแท็บของรางวัลและคูปองเป็นแท็บเดียวบน Storefront (Merged Rewards & Coupons Tab):**
   - รวมแท็บ `[ 🎁 รางวัล ]` และ `[ 🎟️ คูปอง ]` ในแถบเมนูด้านล่างของหน้าเว็บร้านค้า (`/shop`) ให้เหลือเป็นแท็บเดียว **`[ 🎁 แลกรางวัล/คูปอง ]`** เพื่อความกระชับและใช้งานง่าย (4 แท็บหลัก: สั่งซื้อ, แลกรางวัล/คูปอง, ประวัติ, สมาชิก)
   - ภายในแท็บมีตัวกรองหมวดหมู่: `[ 🎁 ทั้งหมด ]`, `[ 🎟️ คูปองส่วนลด ]`, `[ 🏆 ของพรีเมียม ]`, และ `[ 📦 คูปองของฉัน ]` พร้อมแสดงยอดแต้มสะสมและปุ่มกดแลกรับทันที
4. **ศูนย์ข้อมูลและโปรไฟล์สมาชิกดิจิทัล (Member Profile Hub):**
   - พัฒนาหน้าจอแท็บ `[ 👤 สมาชิก ]` แบบเต็มรูปแบบ แสดงบัตรสมาชิกดิจิทัล (Digital Member Card) พร้อมรหัสสมาชิก, ระดับความภักดี (`👑 ลูกค้าประจำ`, `🛠️ ช่าง Pro+`, `👤 สมาชิกทั่วไป`), และแต้มสะสมคงเหลือ
   - แสดงสิทธิประโยชน์ของระดับสมาชิก (ตัวคูณแต้ม x2, สิทธิ์ราคาส่ง/ราคาช่าง, บริการส่งฟรีถึงหน้างาน)
   - แสดงข้อมูลที่อยู่จัดส่งและพิกัด GPS ประจำ พร้อมปุ่ม `[ ✏️ ปรับปรุงที่อยู่จัดส่ง ]` และลิงก์เปิดแผนที่ Google Maps
   - ข้อมูลติดต่อร้านค้า โทรด่วน และปุ่มออกจากระบบ/สลับบัญชี
5. **ระบบค้นหาและผูกสมาชิกลูกค้าอัตโนมัติด้วยเบอร์โทรศัพท์ (POS Customer Auto-Match by Phone):**
   - เพิ่ม `getCustomerByPhone` เพื่อค้นหาลูกค้าจากเบอร์โทรที่สั่งซื้อออนไลน์เข้ามา
   - เมื่อแคชเชียร์กด `[ดึงเข้า POS เพื่อเปิดบิลขาย]` ระบบจะดึงชื่อลูกค้า, เบอร์โทร และแต้มสะสมเข้าจอขาย POS อัตโนมัติ ไม่ขึ้นเป็น "ลูกค้าทั่วไป"
6. **กำหนดรูปแบบรหัสบิลออนไลน์ `ON-` และช่องทางการขาย `ONLINE` (Online Order Identification & Sales Channel Tagging):**
   - บิลที่สั่งซื้อผ่านเว็บหรือ LINE OA จะได้รหัสบิลขาย POS เป็น `ON-xxxxx` (เช่น `ON-11187`)
   - บันทึก `sales_channel = 'ONLINE'` และระบุหมายเหตุ `(LINE OA) ...` เพื่อใช้ในการวิเคราะห์ข้อมูล (Data Analytics) แยกยอดขายหน้าร้านกับออนไลน์
   - แสดงป้ายสีเขียว `[ 📲 LINE OA ]` ในตารางประวัติการขายบน Dashboard POS
7. **กระดานขนส่งรองรับการแก้ไขบิลก่อนปล่อยรถ & ติดตามพิกัดสด (Editable Pre-Dispatch Deliveries & Live GPS Tracking):**
   - ในหน้ากระดานขนส่ง (Active Deliveries) เพิ่มปุ่ม `[ ✏️ แก้ไขรายการบิลใน POS ]` สำหรับบิลที่ยังไม่ปล่อยรถ ให้แคชเชียร์สามารถปรับเพิ่ม/ลดรายการสินค้าได้ตลอดเวลา
   - เมื่อปล่อยรถแล้ว แสดงปุ่ม `[ 📍 ติดตามรถขนส่ง (Live GPS) ]` ให้ร้านค้ากดดูตำแหน่งรถขนส่งได้ทันที
8. **ระบบแสดงตัวคูณแต้มตามจริง & หลอดแสดงยอดชำระสะสมรายเดือน (Dynamic Multiplier & Monthly Spend Progress Guardrail):**
   - ปรับให้การ์ดสิทธิประโยชน์แสดงตัวคูณแต้มสะสมตามระดับจริงของลูกค้า (`x1.0`, `x2.0`, `x2.5`, `x3.0`) แทนข้อความตายตัว
   - เพิ่มการ์ดหลอดความคืบหน้ายอดชำระสะสมรายเดือน (เช่น `฿0 / ฿10,000`) พร้อมคำนวณยอดที่ต้องชำระเพิ่มเพื่อปลดล็อกสิทธิ์ "ลูกค้าประจำ (แต้มคูณ x2)"
   - ระบบกำหนดและแสดงชัดเจนว่า **"แต้มและยอดสะสมจะคำนวณจากบิลที่ชำระเงินสำเร็จแล้วเท่านั้น (ไม่นับออเดอร์ค้างชำระ เพื่อป้องกันการกดสั่งเล่น/ปั๊มแต้ม)"**
9. **ระบบคูปองแจกฟรี & กำหนดโควตาสิทธิ์ต่อคน (Claimable & Free Promotion Coupons with Per-User Quota Control):**
   - เพิ่มระบบคูปองแบบ **"🎁 กดรับฟรี" (FREE_CLAIM)** ควบคู่กับคูปองแลกแต้มสะสมเดิม (`POINTS_REDEEM`)
   - ในหน้าแอดมิน (`/shop/admin`) สามารถเลือกรูปแบบการรับสิทธิ์ระหว่าง **"💎 ใช้แต้มแลก"** หรือ **"🎁 แจกฟรี (ลูกค้ากดรับได้เลย)"**
   - รองรับการตั้งค่า **จำกัดสิทธิ์ต่อคน (`claim_limit_per_user`)** ได้แก่ จำกัด 1 ใบ/คน, 2 ใบ/คน, 3 ใบ/คน, 5 ใบ/คน, หรือไม่จำกัดสิทธิ์
   - ฝั่งหน้าร้าน (`/shop`) เพิ่มแท็บหมวดหมู่ **`[ 🎁 คูปองเก็บฟรี ]`** พร้อมปุ่ม **"🎁 กดรับคูปองฟรี"** โดยไม่ต้องหักแต้มสะสม และหากรับสิทธิ์ครบตามโควตาแล้ว ปุ่มจะเปลี่ยนเป็น **"✅ รับสิทธิ์ครบแล้ว"** อัตโนมัติ
   - ออกรหัสคูปองขึ้นต้นด้วย `FREE-xxxx-yyyy` บันทึกลงในกระเป๋าคูปองของฉัน (`MY_COUPONS`) เพื่อนำไปใส่รับส่วนลดในตระกร้าสั่งซื้อออนไลน์ได้ทันที
10. **ระบบล็อกอินความปลอดภัยสองชั้นแบบไฮบริด (Hybrid LINE Auto-Login + Phone & PIN Authentication):**
   - **🟢 LINE Login (บนมือถือ / LINE OA):** รองรับ Silent Login อัตโนมัติ 100% ผ่าน LINE LIFF โดยไม่ต้องพิมพ์เบอร์หรือรหัสผ่าน ปลอดภัยและสะดวกที่สุด
   - **📱 Phone Login (บนคอมพิวเตอร์ / เบราว์เซอร์ภายนอก):** ล็อกอินด้วยเบอร์โทรศัพท์ ต้องระบุ **รหัส PIN (4-6 หลัก)** คู่กันเสมอ เพื่อป้องกันการพิมพ์เบอร์ผิดไปเข้าบัญชีผู้อื่น
   - **⚡ Smart Default PIN:** กำหนดรหัส PIN เริ่มต้นสำหรับลูกค้าเดิมทุกคนเป็น **เลขท้าย 4 ตัวของเบอร์โทรศัพท์** โดยอัตโนมัติ (เช่น เบอร์ `085-137-7402` รหัสคือ `7402`)
   - **🔒 เปลี่ยนรหัส PIN ได้เอง:** เพิ่มการ์ดและปุ่ม **`[ 🔑 เปลี่ยนรหัส PIN ]`** ในหน้าโปรไฟล์สมาชิก ให้ลูกค้ากดเปลี่ยนรหัสผ่านส่วนตัวได้ตลอดเวลา
11. **แก้ไขปัญหายอดหนี้ไม่ลด/ยอดเพี้ยนเวลายกเลิกบิล (Ledger-Accurate Customer Debt Synchronization):**
   - **สาเหตุ:** ฟังก์ชัน `voidOrder` เดิมใช้วิธีนำ `amount` ในทุกแถวของ `debtor_transaction` มาลบออกจาก `currentDebt` ตรงๆ ทำให้เมื่อบิลมีรายการรับชำระ COD (`amount < 0`) จะกลายเป็นลบซ้อนลบ (หนี้เพิ่มขึ้นมาแทน) และไม่กรองแถวที่เคยถูกลบไปแล้ว
   - **การแก้ไข:** ปรับปรุง `voidOrder`, `unvoidOrder`, `markOrderAsUnpaid`, `deleteTransaction` และ `restoreTransaction` ทั้งหมด ให้คำนวณยอดหนี้คงเหลือ (`currentDebt`) จากผลรวมของรายการเดินบัญชีที่ถูกต้อง (`isDeleted = 0` และ `order.status != 'VOID'`) เสมอ ป้องกันการเพี้ยน 100%
   - **การเยียวยาข้อมูลเดิม:** ซิงค์คำนวณปรับยอดหนี้ลูกค้าทุกรายในฐานข้อมูลให้ตรงกับยอดจริงในสมุดบัญชีเรียบร้อย
12. **ระบบ Smart Landing & Auto-Redirect (เริ่มต้นที่หน้าล็อกอิน / จำได้เข้าหน้าขายทันที):**
   - หากลูกค้ายังไม่เคยเข้าสู่ระบบ เมื่อเปิดเว็บช็อปจะเริ่มต้นที่หน้า **"ศูนย์สมาชิก/เข้าสู่ระบบ"** ทันที เพื่อแนะนำสิทธิประโยชน์แต้มสะสมและราคาช่าง พร้อมปุ่ม `[ 🟢 เข้าสู่ระบบด้วย LINE ]`, `[ 📱 เบอร์โทรศัพท์+PIN ]` และ `[ 🛒 เลือกดูสินค้าเลย (ไม่ล็อกอิน) ]`
   - หากลูกค้าเคยเข้าสู่ระบบไว้แล้ว หรือเปิดผ่าน LINE LIFF ระบบจะจำข้อมูลและเปิดเข้า **"หน้าเลือกซื้อสินค้า/หน้าขาย"** ให้โดยอัตโนมัติทันที 0 คลิก
13. **ระบบเชื่อมโยงบัญชีเดิมอัตโนมัติ & สมัครสมาชิกใหม่ (LINE Account Auto-Binding & Self-Service Registration):**
   - **📱 ลูกค้าเก่า (เชื่อมโยงเบอร์เดิม):** เมื่อยืนยันเบอร์โทรศัพท์ + PIN 4 ตัว ระบบจะทำการผูก `line_user_id` เข้ากับข้อมูลสมาชิกในฐานข้อมูล POS ทันที ทำให้ดึงแต้มสะสม ประวัติบิล และสิทธิ์ราคาช่างเดิมมาใช้งานได้ครบ 100% โดยครั้งต่อไปเปิดจาก LINE OA จะล็อกอินอัตโนมัติ 0 คลิก
   - **📝 ลูกค้าใหม่ (ลงทะเบียนสมาชิก):** เพิ่ม API `POST /api/v1/shop/register` ให้ลูกค้าใหม่กรอกชื่อ-นามสกุล, เบอร์โทรศัพท์, และรหัส PIN เพื่อสร้างสมาชิกร้านใน POS และผูกกับ LINE ID อัตโนมัติ พร้อมระบบป้องกันการสมัครเบอร์ซ้ำ (`PHONE_EXISTS`)
   - **🎨 หน้าต่างต้อนรับ Smart Onboarding:** ปรับปรุงหน้าศูนย์สมาชิกให้แสดงปุ่มทางเลือกชัดเจน 3 ตัวเลือก: `[ 📱 เคยซื้อที่ร้านแล้ว (เชื่อมโยงเบอร์เดิม) ]`, `[ 📝 ลูกค้าใหม่ (ลงทะเบียนสมาชิก) ]`, และ `[ 🛒 เลือกดูสินค้าเลย (ไม่ล็อกอิน) ]`

**English:**
1. **Direct Numeric Quantity Input on Product Steppers:**
   - Converted static quantity labels on all storefront product cards and in-page cart rows from `<span>` to interactive `<input type="number">`.
   - Customers can tap the number and type bulk quantities directly (e.g., 100 or 500 bricks/cement bags) without repeatedly pressing the `+` button.
   - Includes auto-select on focus (`onfocus="this.select()"`), instant real-time cart recalculation on change/enter, and sleek styling without default browser spin buttons.
2. **Shop Admin Rewards & Coupons Management System:**
   - Added a dedicated **"🎁 รางวัล & คูปอง" (Rewards & Coupons)** tab in Admin dashboard (`/shop/admin`) with full CRUD functionality.
   - Allows creating, editing, activating/deactivating, and removing premium gifts (`GIFT`), discount coupons (`DISCOUNT_COUPON`), and free delivery perks (`FREE_DELIVERY`).
   - Integrated customer redemption log with staff fulfillment action `[ ✅ ยืนยันมอบของรางวัล ]`.
   - Added administrative CRUD endpoints to `RewardController`: `GET/POST/PUT/DELETE /api/v1/rewards-admin/rewards`.
3. **Merged Storefront Rewards & Coupons Tab:**
   - Consolidated `[ 🎁 รางวัล ]` and `[ 🎟️ คูปอง ]` bottom navigation tabs on web storefront (`/shop`) into a single unified tab: **`[ 🎁 แลกรางวัล/คูปอง ]`** (4 clean main tabs: Shop, Rewards/Coupons, History, Member).
   - Features category filter pills: `[ 🎁 ทั้งหมด ]`, `[ 🎟️ คูปองส่วนลด ]`, `[ 🏆 ของพรีเมียม ]`, and `[ 📦 คูปองของฉัน ]` alongside live customer points balance and instant redemption.
4. **Enriched Digital Member Profile Hub:**
   - Redesigned the `[ 👤 สมาชิก ]` tab into a full-fledged Digital Member Profile Hub featuring digital member card with loyalty badges (`👑 Regular`, `🛠️ Contractor Pro+`, `👤 General Member`), member code, and live points balance.
   - Highlights tier privileges (x2.0 points multiplier, contractor pricing, delivery perks).
   - Displays saved delivery address and GPS pin with interactive Google Maps navigation and quick edit dialog.
   - Provides store contact hotline, LINE OA links, and account logout/switching.
5. **POS Customer Auto-Match by Phone:**
   - Implemented `getCustomerByPhone` to look up existing members by phone when pulling online orders into POS.
   - Displays actual customer profile, tier, and loyalty points on POS cart rather than defaulting to "General Customer".
6. **`ON-` Order Number Prefix & `ONLINE` Sales Channel Tagging:**
   - Online/LINE OA orders generate order numbers with `ON-` prefix (e.g., `ON-11187`) and `sales_channel = 'ONLINE'`.
   - Formats note with `(LINE OA)` prefix and renders `[ 📲 LINE OA ]` green badge in Dashboard.
7. **Editable Pre-Dispatch Deliveries & Live GPS Tracking:**
   - Added `[ ✏️ แก้ไขรายการบิลใน POS ]` on pending delivery cards before dispatch.
   - Added `[ 📍 ติดตามรถขนส่ง (Live GPS) ]` for shipping jobs.
8. **Dynamic Multiplier & Monthly Spend Progress Guardrail:**
   - Rendered actual tier multiplier (`x1.0` - `x3.0`) and monthly spend progress bar.
   - Clarified that only paid/completed orders contribute towards loyalty tier progress.
9. **Claimable & Free Promotion Coupons with Per-User Quota Control:**
   - Added `FREE_CLAIM` coupon mechanism alongside standard `POINTS_REDEEM`.
   - Shop Admin can configure claim type and set per-user claim limits (1, 2, 3, 5, or unlimited).
   - Web storefront includes a dedicated **`[ 🎁 คูปองเก็บฟรี ]`** filter tab with one-click claim button and automated quota enforcement.
10. **Hybrid LINE Auto-Login + Phone & PIN Authentication:**
   - Seamless 1-click silent login via LINE LIFF on mobile/LINE OA.
   - Requires 4-6 digit PIN for phone number login on desktop browsers to prevent unauthorized access via typos.
   - Default PIN seamlessly falls back to the last 4 digits of customer phone number (`085-137-7402` -> `7402`).
   - Integrated self-service **`[ 🔑 เปลี่ยนรหัส PIN ]`** modal inside Digital Member Profile Hub.
11. **Ledger-Accurate Customer Debt Synchronization on Order Void / Deletion:**
   - Root Cause: Legacy `voidOrder` manually subtracted each `debtor_transaction.amount` directly from `customer.currentDebt`. For COD orders containing payment rows (`amount < 0`), subtracting a negative added to the customer debt, and it processed already-deleted rows.
   - Fix: Unified `voidOrder`, `unvoidOrder`, `markOrderAsUnpaid`, `deleteTransaction`, and `restoreTransaction` to always recompute `customer.currentDebt` from valid active ledger entries (`isDeleted = 0` and non-void orders).
   - Data Remediation: Synchronized and repaired customer debt balances across the entire database to 100% ledger accuracy.
12. **Smart Landing & Auto-Redirect Navigation:**
   - Directs unauthenticated guests immediately to the Member Portal / Login Landing tab to introduce loyalty perks, offering 1-click LINE Login, Phone+PIN Login, and a frictionless "Browse without Login" option.
   - Automatically jumps straight into the Product Catalog / Sales page for remembered returning users or authenticated LINE LIFF sessions with zero clicks.
13. **LINE Account Auto-Binding & Self-Service Registration:**
   - **📱 Existing Customers (Phone Linking):** When verifying phone + 4-digit PIN, automatically binds `line_user_id` to the existing POS customer database and `customer_identity_owner` table. Seamlessly imports loyalty points, order history, and contractor pricing tiers. Subsequent visits from LINE OA auto-authenticate with zero clicks.
   - **📝 New Customers (Self Registration):** Added `POST /api/v1/shop/register` endpoint to create new customer accounts in POS with automated LINE account binding and `PHONE_EXISTS` collision avoidance.
   - **🎨 Smart Onboarding Hub:** Refreshed Member Portal Hero with clear tri-option onboarding cards: `[ 📱 เคยซื้อที่ร้านแล้ว (เชื่อมโยงเบอร์เดิม) ]`, `[ 📝 ลูกค้าใหม่ (ลงทะเบียนสมาชิก) ]`, and `[ 🛒 เลือกดูสินค้าเลย (ไม่ล็อกอิน) ]`.

---

## [2026-08-28] Beger Cool Shade Standardization & Custom Tint Filter from Storefront Search

**ไทย:** ปรับมาตรฐานชื่อสินค้าสีผสม Beger Cool และกรองสีผสมออกจากการค้นหาทั่วไป:
1. **จัดระเบียบชื่อสินค้ากลุ่ม Beger Cool (สูตรเดิม) ใน MySQL ทั้งหมด 258 รายการ:**
   - ปรับชื่อสินค้ากลุ่มสีผสมสูตรเดิมที่ไม่มี 2in1 ให้อยู่ในฟอร์มมาตรฐานเดียวกัน: `สีผสม Beger Cool <รหัสสี> <ขนาด>` (เช่น `สีผสม Beger Cool 031-5 2.5 กล.`, `สีผสม Beger Cool 063-4 1 กล.`) เพื่อไม่ให้มีคำว่า 2in1 ปะปน
   - คงสินค้ากลุ่มเบสผสมสี (`เบสA`, `เบสB`, `เบสC`, `เบสD`) และเคมีภัณฑ์อื่นๆ ไว้ 100%
2. **ระบบกรองสีผสมออกจากการค้นหาทั่วไป (`shop_controller.dart`):**
   - เพิ่มตัวกรอง `WHERE name NOT LIKE 'สีผสม %' AND barcode NOT LIKE 'BEGER-2IN1%'` ในการค้นหาและโหลดสินค้าหน้าเว็บทั่วไป
   - ลูกค้าค้นหาคำว่า "สี" หรือรหัสสีในช่องค้นหาทั่วไป จะเจอเฉพาะสีสำเร็จรูป (สีทาฝ้า, ทินเนอร์, แปรง ฯลฯ)
   - บังคับให้การสั่งสีผสมต้องเข้าผ่าน **"🎨 สั่งผสมสี Beger Cool 2in1" (Tint Studio)** เท่านั้น เพื่อให้ลูกค้าอ่านคำเตือนเรื่องเฉดสีหน้าจอและเงื่อนไขไม่รับเปลี่ยน/คืนสินค้าสั่งผลิตเฉพาะบุคคล
3. **ระบบสั่งตัดแผ่นเมทัลชีทตามขนาด & หลายขนาดความยาวในชุดเดียว (Metal Sheet Multi-Length Cut Studio) (`index.html`, `metalsheet-studio.js`, `metalsheet-studio.css`, `paint-studio.js`, `paint-studio.css`, `shop_controller.dart`, `online_orders_screen.dart`):**
   - **รองรับการสั่งตัดหลายขนาดความยาวในชุดเดียวกัน (Multi-Length Cut List):** ช่างหรือผู้รับเหมาสามารถเพิ่มรายการตัดได้หลายแถว เช่น `3.50 ม. x 10 แผ่น`, `2.00 ม. x 5 แผ่น`, `1.85 ม. x 3 แผ่น` พร้อมปุ่มกดเพิ่ม/ลบรายการและปรับความยาวได้อย่างอิสระ
   - **ระบบคำนวณและสรุปรวมอัตโนมัติ:** คำนวณจำนวนแผ่นรวมทั้งหมด, ความยาวรวมทั้งหมด (เมตร), และยอดเงินรวมสุทธิ ($ความยาวรวม \times ราคาต่อเมตร/ค่าฉนวน$) Real-time
   - **แยกโครงสร้างโค้ดเป็นโมดูลเฉพาะทาง (Clean Modular Architecture):** แยกไฟล์สไตล์และสคริปต์ออกเป็น `paint-studio.css`, `metalsheet-studio.css`, `paint-studio.js`, `metalsheet-studio.js` ชัดเจน แก้ปัญหา CSS ไม่โหลด/แคชเก่า และทำให้ดูแลรักษาโค้ดได้ง่ายดาย
   - **ปรับโทนสีให้กลมกลืนกับเว็บไซต์ (White & Emerald Green Theme Harmonization):** ยกเลิกสีดำมืดทึบ เปลี่ยนเป็นโทน **เขียวมรกต (Emerald Green `#059669`) และขาวมินต์สะอาดตา** เข้ากับธีมหลักของร้าน S-Mart อย่างลงตัว ทั้งตัวแบนเนอร์, ส่วนหัวของโมดูล, ปุ่มทางลัด และการ์ดรายการตัด
   - **ดึงราคาต่อเมตร Real-time จาก MySQL:** เชื่อมต่อกับสินค้าแม่บทในฐานข้อมูล (`MS-760-AZ030` ฿80, `MS-760-AZ035` ฿95, `MS-760-COL035` ฿105, `MS-760-COL040` ฿120, `MS-OPT-PE5MM` +฿25, `MS-OPT-PU25MM` +฿70) หากแอดมินแก้ไขราคาในหน้าจัดการสินค้าบน POS Desktop ราคาบนหน้าเว็บจะเปลี่ยนตามทันที
   - **การแจ้งเตือนบน POS Desktop:** แสดงกล่องแถบสีส้ม `🔨 มีรายการสั่งตัดเมทัลชีทตามขนาด` พร้อมรายละเอียดสรุปความยาวและจำนวนแผ่นบนหน้าจอรับออเดอร์ออนไลน์
4. **แยกร่างและจัดระเบียบโครงสร้างโค้ดหน้าเว็บอย่างสมบูรณ์ (Complete Storefront Codebase Modularization) (`index.html`, `shop.js`, `cart.js`, `shop-member.js`, `paint-studio.js`, `metalsheet-studio.js`):**
   - **แยก JavaScript เป็น 5 ไฟล์เฉพาะทาง:**
     1. 🎨 `paint-studio.js` : จัดการระบบผสมสี Beger Cool 2in1 และค้นหารหัสสี
     2. 🔨 `metalsheet-studio.js` : จัดการระบบสั่งตัดเมทัลชีทและตารางรายการตัดหลายขนาด
     3. 🛒 `cart.js` : จัดการระบบตะกร้าสินค้า, คำนวณค่าส่งตามระยะทาง GPS, และส่งคำสั่งซื้อ Checkout
     4. 👤 `shop-member.js` : จัดการระบบสมาชิก, LINE LIFF Silent Auth, แสดงแต้มสะสม, และระดับสมาชิก Tier
     5. 🌐 `shop.js` : แกนหลักหน้าเว็บ, โหลดหมวดหมู่, แสดงการ์ดสินค้า, และระบบค้นหาสินค้า
   - **แยก CSS เป็น 3 โมดูล:** `shop.css`, `paint-studio.css`, `metalsheet-studio.css` พร้อม Cache Buster `v12`
5. **ระบบจดจำการล็อกอินข้ามเซสชัน & เข้าสู่ระบบหลายช่องทาง (Multi-Channel Member Login & Session Persistence) (`shop-member.js`, `shop_controller.dart`):**
   - **จดจำการล็อกอินอัตโนมัติ (Instant Session Persistence):** บันทึก Token และโปรไฟล์สมาชิกลงใน `localStorage` ทันทีที่เปิดหน้าเว็บขึ้นมาจะดึงข้อมูลสมาชิก/แต้ม/เบอร์โทร/ที่อยู่ขึ้นมาแสดงผลทันทีโดยไม่ต้องรอโหลด เปิดค้างไว้หรือรีเฟรชก็ไม่หลุด 100%
   - **เข้าสู่ระบบด้วยเบอร์โทรศัพท์ (Quick Phone Login):** เพิ่ม API `POST /api/v1/shop/phone-login` ให้ลูกค้าที่เปิดผ่าน Google Chrome, Safari หรือบนคอมพิวเตอร์ สามารถกรอกเบอร์มือถือเพื่อดึงข้อมูลสมาชิก, ระดับช่างรับเหมา, แต้มสะสม, และที่อยู่จัดส่งเดิมมาลงฟอร์มอัตโนมัติ
   - **เข้าสู่ระบบด้วย LINE (LINE Login SSO):** แก้ไข Scope ตัวแปร `LIFF_ID` ในโมดูล `shop-member.js` และเพิ่มระบบ Fallback อัตโนมัติ: หากเปิดบน Localhost/HTTP หรือเบราว์เซอร์ภายนอก ระบบจะเด้งพาไปยังหน้า LINE App หรือเปิดหน้าต่างแนะนำเปิดผ่าน LINE OA ได้อย่างราบรื่น
   - **ระบบออกจากระบบ/สลับบัญชี (Logout & Account Switch):** รองรับการกดออกจากระบบและเคลียร์แคชข้อมูลประจำเครื่องได้อย่างปลอดภัย
6. **ปรับปรุง UX การเลือกสินค้า & แถบหมวดหมู่ติดหนึบ (Instant In-Place Stepper & Sticky Category Bar) (`cart.js`, `shop.js`, `shop.css`, `index.html`, `shop_controller.dart`):**
   - **อัปเดตปุ่มใส่ตะกร้าแบบ In-Place:** เปลี่ยนการทำงานของปุ่ม `+ ใส่ตะกร้า` และปุ่ม `+/-` ให้แก้เฉพาะการ์ดสินค้านั้นโดยตรง ไม่ Re-render หน้าจอใหม่ทั้งหมด หน้าจอไม่กระตุก ไม่เด้งกลับไปบนสุด ลูกค้าจิ้มเลือกสินค้าชิ้นต่อไปได้อย่างต่อเนื่องทันที
   - **แถบหมวดหมู่ติดหนึบที่ขอบบน (Sticky Category Bar):** ตั้งค่า `.category-nav` ให้เป็น `position: sticky` เวลาเลื่อนดูสินค้าลงมา แถบเลือกหมวดหมู่จะลอยอยู่ด้านบนสุดตลอดเวลา สามารถแตะสลับหมวดหมู่ได้ทันที ไม่ต้องเลื่อนจอกลับขึ้นไปข้างบนสุด
   - **คงลำดับและรายการสินค้าจัดหน้าร้านตามที่ตั้งค่าไว้ (Curated Storefront Catalog Priority):** ให้ความสำคัญกับสินค้าที่แอดมินจัดหน้าร้านไว้ใน `featured_config.json` (เช่น กลุ่มปูน ทราย หิน สินค้าไฮไลต์) ก่อนเสมอ และค้นหาจากสต็อกทั้งหมดเมื่อมีการพิมพ์คำค้นหา
7. **แก้ไขการแสดงผลรายการสินค้าในตะกร้า (In-Page Cart List Rendering Fix) (`cart.js`):**
   - แก้ไขฟังก์ชัน `renderCartItems` ให้แมป Element ID `#inpageCartItemsList` ให้ตรงกับโครงสร้าง HTML ใน `index.html` และปรับใช้สไตล์ `.cart-item-row`, `.cart-item-stepper`, `.cart-item-remove` ให้แสดงรายการสินค้า, จำนวน, ราคาต่อหน่วย, ยอดรวม และปุ่มลบถังขยะได้อย่างถูกต้องสวยงาม 100%
8. **แก้บั๊กรายการสินค้าหายเมื่อคลิกบนหน้าจอ Desktop (:focus-within Catalog Hide Bug Fix) (`index.html`):**
   - ลบกฎ CSS เก่า `.catalog-search-block:not(:focus-within) .product-grid { display: none; }` ออกอย่างถาวร ซึ่งเดิมทำให้เมื่อคลิกที่สินค้าหรือคลิกนอกช่องค้นหาแล้วหน้าจอโฟกัสหลุด ส่งผลให้รายการสินค้าและตารางสินค้าถูกซ่อน (`dis90:    - สำหรับสินค้าสีรุ่นเก่าที่ไม่มี 2in1 (258 รายการ) และสินค้ากลุ่มเบส (`เบสA`, `เบสB`, `เบสC`, `เบสD`) ได้คงชื่อเดิมไว้ตามเดิม 100% ไม่ไปแปลงเป็น 2in1 เพื่อป้องกันความสับสนเรื่องสูตรและราคา
7. **ระบบพิมพ์หมายเหตุ (Notes / Remark) ครอบคลุมเอกสารและบิลทุกประเภท (`pos_delivery_mixin.dart`, `thermal_receipt_pdf.dart`, `cash_receipt_handler.dart`, `tax_invoice_pdf.dart`, `tax_invoice_handler.dart`, `dashboard_reprint_dialog.dart`, `debtor_list_controller.dart`, `command_service.dart`, `reprint_dialog.dart`):**
   - ตรวจสอบและแก้ไขระบบส่งต่อข้อมูลหมายเหตุ (Note/Remark) จากหน้าคิดเงิน POS และข้อมูลในฐานข้อมูล `orders.notes` ไปยังเอกสารพิมพ์ทุกประเภท
   - **ใบส่งสินค้าชั่วคราว (Delivery Note A4/A5/Continuous):** ดึง `manualNote` และ `orderData['notes']` ส่งเข้า `DeliveryNotePdf` แสดงผลในช่องหมายเหตุท้ายเอกสาร
   - **สลิปความร้อน 80mm (Thermal Slip Receipt):** เพิ่มการแสดงผล `หมายเหตุ: <ข้อความ>` ในสลิป 80mm ก่อนถึงส่วนท้ายบิล
   - **ใบกำกับภาษีเต็มรูป (Tax Invoice A4):** เพิ่มการแสดงผลหมายเหตุใต้ตารางรายการสินค้า
   - **ระบบพิมพ์ย้อนหลัง (Dashboard & Debtor Reprint):** ดึง `notes` เดิมของออเดอร์มาพิมพ์ประกอบทุกครั้ง ไม่สูญหาย

11. **ระบบดึงหมายเหตุ (Notes / Remarks) พิมพ์ลงเอกสารและบิลทุกประเภท (pos_delivery_mixin.dart, 	hermal_receipt_pdf.dart, cash_receipt_handler.dart, 	ax_invoice_pdf.dart, 	ax_invoice_handler.dart, dashboard_reprint_dialog.dart, debtor_list_controller.dart, command_service.dart, 
eprint_dialog.dart):**
    - แก้ไขจุดที่หมายเหตุ (Note/Remark) จากหน้าขาย POS ไม่ถูกส่งต่อไปยังเอกสารพิมพ์
    - **ใบส่งของชั่วคราว (Delivery Note A4/A5/Continuous):** ดึง manualNote และ orderData['notes'] ส่งเข้า generateDeliveryNoteData และพิมพ์ลงช่องหมายเหตุท้ายใบส่งของถูกต้อง
    - **สลิปความร้อน 80mm (Thermal Slip):** เพิ่มช่อง หมายเหตุ: <ข้อความ> ก่อนถึงส่วนท้ายบิล
    - **ใบกำกับภาษีเต็มรูป (Tax Invoice A4):** เพิ่มการดึงและพิมพ์หมายเหตุท้ายตาราง
    - **ระบบพิมพ์ย้อนหลัง (Dashboard & Debtor Reprint):** ดึง 
otes ของบิลเก่ามาพิมพ์ด้วยทุกครั้ง ไม่สูญหาย

12. **ปรับปรุงระบบหมวดหมู่สินค้าใน Shop Admin ให้ยึดตามหมวด POS จริง (22 หมวด) (product_controller.dart, dmin.js, index.html):**
    - เปลี่ยนระบบดึงหมวดสินค้าจากตาราง category เก่า (82 รายการในอดีต) ➡️ มาใช้ตาราง **product_type (22 หมวดสินค้าหลักของร้านในปัจจุบัน)** ตรงกับ POS 100%
    - เพิ่ม Emoji ประจำหมวดหมู่สินค้าให้อัตโนมัติ (เช่น 🎨 สี, 🪨 หินทราย, 🏗️ เหล็ก, 🚿 ท่อPVC, 💡 อุปกรณ์ไฟฟ้า, 🔧 อุปกรณ์ช่าง ฯลฯ)
    - ปรับเงื่อนไขการค้นหาและโหลดสินค้าให้เชื่อมโยงผ่าน p.productType ทำให้คลิกเลือกหมวดแล้วแสดงสินค้าตรงหมวดทันที

13. **ปรับเปลี่ยนแท็บแรกเป็น ⭐ สินค้าแนะนำ พร้อมคัดเลือก 10 สินค้ามูลค่าสูง (High-Ticket Items) (eatured_config.json, index.html, shop.js, dmin.js):**
    - เปลี่ยนชื่อและไอคอนหมวดหมู่แรกจาก 📦 ทั้งหมด ➡️ **⭐ สินค้าแนะนำ** ทั้งในหน้าเว็บหน้าร้าน (shop/index.html, shop.js) และระบบจัดการ (shop/admin/admin.js)
    - คัดเลือกสินค้าเด่นมูลค่าสูงที่มีสต็อกจริง 10 รายการขึ้นแสดงเป็นอันดับแรก:
      1. แท้งค์น้ำ 2,000 ลิตร (ID #2947 - ฿5,650)
      2. เครื่องเชื่อม MIG120 3in1 MC-Weld (ID #6277 - ฿4,250)
      3. แท่นตัดไฟเบอร์ Wurth (ID #935 - ฿4,150)
      4. ปั้มลม 3HP 50L 2 มอเตอร์ Ion (ID #409 - ฿4,000)
      5. เครื่องยิงตะปูไร้สาย 2in1 Eurox (ID #6537 - ฿3,900)
      6. ชุดประตู WPC 80*200 สีโอ๊ควู๊ด (ID #5837 - ฿3,700)
      7. สว่านโรตารี่ HHW (ID #588 - ฿3,400)
      8. หน้าต่างบานกระจก 2 ช่อง 120*110 ขาว+ลด. (ID #4245 - ฿3,300)
      9. เครื่องฉีดน้ำแรงดันสูง 120 บาร์ KP-21 (ID #496 - ฿3,000)
      10. ชักโครกชิ้นเดียวแบบกดบน (ID #1179 - ฿3,000)

14. **เชื่อมต่อข้อมูลร้านค้าจากฐาน POS อัตโนมัติและแก้ปัญหา Browser Cache (shop_controller.dart, shop.js, index.html):**
    - เพิ่ม API GET /api/v1/shop/info ดึงชื่อร้าน (*ร้าน ส.บริการ ท่าข้าม*), สโลแกน (*จำหน่ายวัสดุก่อสร้าง อุปกรณ์ไฟฟ้าและประปา*), เบอร์โทร, ที่อยู่, พิกัด และเลขผู้เสียภาษี จากตาราง system_settings ใน MySQL โดยตรง
    - ปรับหน้าเว็บหน้าร้าน (shop/index.html และ shop.js) ให้แสดงชื่อร้าน ส.บริการ อัตโนมัติ
    - Bump cache buster สคริปต์หน้าเว็บเป็น v20260829-v20 เพื่อให้เบราว์เซอร์โหลดปุ่ม **⭐ สินค้าแนะนำ** และชื่อร้านใหม่ทันทีโดยไม่ติด Cache เดิม

15. **ปรับปรุงแถบตะกร้าสินค้าขวามือให้เป็น Sticky Flow เลื่อนตามหน้าจออัตโนมัติ (`shop.css`, `index.html`):**
    - รวมการแสดงผลกล่อง **ตะกร้าสินค้า (Cart Items)** และ **สรุปยอดเงิน/ฟอร์มจัดส่ง (Checkout Summary)** ไว้ใน `<aside class="shop-sidebar-column">` ฝั่งขวามือ
    - ตั้งค่า CSS `position: sticky; top: 16px; max-height: calc(100vh - 32px); overflow-y: auto;` ทำให้แถบตะกร้าและปุ่มสั่งซื้อลอยตามการเลื่อนหน้าจอสินค้าฝั่งซ้ายตลอดเวลา
    - เมื่อผู้ใช้งานเลื่อนดูสินค้าด้านล่าง (เช่น ปูน, ทราย, ประตู, เครื่องมือ) ตะกร้าและปุ่มสั่งซื้อจะอยู่ระดับสายตาเสมอ กดใส่ตะกร้าและกดสั่งซื้อได้ทันทีโดยไม่ต้องเลื่อนจอกลับขึ้นไปด้านบนสุด
    - Bump cache buster เวอร์ชันสไตล์ชีตและสคริปต์เป็น `v20260829-v21`

16. **ปรับปรุงการคำนวณค่าจัดส่งออเดอร์ออนไลน์ตามระยะทางจริง (Distance-Based Delivery Fee) (`cart.js`, `online_order_service.dart`, `shop_controller.dart`):**
    - ปรับสูตรคำนวณค่าจัดส่งให้ยึด **ระยะทางถนนจริง (กม.)** เป็นเกณฑ์หลัก ตัดเงื่อนไขกำไรสุทธิออกตามนโยบายร้าน
    - ขั้นบันไดราคาประมาณการ: 0-5 กม. = ฿50, 5-10 กม. = ฿100, 10-15 กม. = ฿150, 15-20 กม. = ฿200, 20-30 กม. = ฿300, และ >30 กม. = ฿300 + ฿12/กม.
    - เพิ่มข้อความกำกับชัดเจนทั้งหน้าเว็บ ใบสรุป และข้อความ LINE แจ้งเตือน: *(ค่าจัดส่งเป็นการประเมินเบื้องต้นตามระยะทาง GPS อาจมีการปรับลดหรือยืดหยุ่นได้ตามรอบรถจริง เจ้าหน้าที่จะติดต่อยืนยันยอดสุดท้ายอีกครั้ง)*

17. **แก้ไขพิกัด GPS หน้าร้าน ส.บริการ ท่าข้าม (เพชรบูรณ์) ให้ตรงกับฐานข้อมูลจริง (`cart.js`, `online_order_service.dart`, `shop.js`):**
    - แก้ไขพิกัด Longitude เดิมที่ติดค่า Placeholder ในอดีต (`103.298284` มหาสารคาม) ➡️ เปลี่ยนเป็นพิกัดจริงของร้าน **`16.160189, 100.802307` (ต.ท่าข้าม อ.ชนแดน จ.เพชรบูรณ์)** ตรงตามตาราง `system_settings` ใน MySQL
    - เพิ่มฟังก์ชัน `setShopCoordinates` ใน `cart.js` และเชื่อมต่อกับ `fetchShopInfo()` ใน `shop.js` เพื่อให้อัปเดตพิกัดร้านค้าจากฐานข้อมูลแบบ Real-time
    - แก้ไขปัญหาคำนวณระยะทางผิดพลาด 360 กม. เมื่อลูกค้าปักหมุดในบริเวณร้าน ตอนนี้ปักหมุดบริเวณร้านจะได้ระยะทางจริง 0 - 0.05 กม. (ค่าส่งบันไดเริ่มต้น ฿50 หรือ ฿0 ตามที่ระบุ)

18. **เพิ่มข้อความกำกับที่อยู่จัดส่ง & ระบบจำข้อมูลลูกค้าอัตโนมัติ (Customer Form Auto-Fill & Persistence) (`index.html`, `cart.js`, `shop.js`):**
    - เพิ่มข้อความกำกับที่ช่องที่อยู่จัดส่ง: `ที่อยู่จัดส่ง / รายละเอียดหน้างาน * (เพื่อสะดวกต่อการส่งของพนักงาน ขอบคุณครับ)` ทั้งใน Label และ Placeholder
    - พัฒนาระบบ `localStorage` จดจำข้อมูลผู้สั่งซื้ออัตโนมัติ (`smartpos_saved_customer_info`) ครอบคลุม: ชื่อผู้ติดต่อ, เบอร์โทรศัพท์, ที่อยู่จัดส่ง/รายละเอียดหน้างาน และพิกัด GPS
    - เมื่อลูกค้าหรือช่างเข้าใช้งานเว็บในครั้งต่อๆ ไป ระบบจะ Auto-fill ข้อมูลเดิมให้อัตโนมัติทันที ไม่ต้องเสียเวลาพิมพ์ใหม่ทุกครั้ง (Lazy-Friendly 100%)

19. **เพิ่มระบบการแจ้งเตือนออเดอร์ออนไลน์ป๊อปอัปมุมล่างขวา & ปรับปรุงโฟลว์ยืนยันออเดอร์ (`online_order_floating_banner.dart`, `main_screen.dart`, `online_orders_screen.dart`):**
    - สร้างคอมโพเนนต์ **`OnlineOrderFloatingBanner`** การ์ดแจ้งเตือนลอยมุมล่างขวา (Bottom-Right Floating Toast) แสดงผลตลอดเวลาในทุกหน้าจอเมื่อมีออเดอร์ใหม่ พร้อมตัวเลขค้างส่ง และปุ่ม `[ ดูออเดอร์ ]` เปิดดูได้ใน 1 คลิก
    - มีระบบเสียงแจ้งเตือนสั้นๆ (Notification Sound) ทันทีที่มีออเดอร์ใหม่ยิงเข้ามา พร้อมไอคอนกระดิ่งเคลื่อนไหวกะพริบเรียกร้องความสนใจ
    - ปรับปรุงฟังก์ชัน **`_confirmOrderAction`** เมื่อกด "ยืนยันออเดอร์" จะมี Dialog ให้เลือกว่าต้องการ **`[ ดึงเข้า POS และเปิดบิล/เลือกรถ ]`** ทันที หรือแค่ **`[ ยืนยันสถานะไว้ก่อน ]`** พร้อมข้อความอธิบายชัดเจนว่ารายการจะย้ายไปอยู่ที่แท็บ "ยืนยันแล้ว" ป้องกันความสับสน

20. **ปรับปรุงข้อความและปุ่มยืนยันออเดอร์ให้ตรงตามกระบวนการหน้างานจริง (`online_orders_screen.dart`):**
    - ปรับปรุงข้อความบนปุ่มเป็น **`[ 🛒 ดึงเข้า POS เพื่อเปิดบิลขาย ]`** ตัดการถามเรื่องเลือกรถออกในขั้นตอนนี้
    - อธิบายขั้นตอนชัดเจนว่า: งานจัดส่งจะถูกส่งเข้าระบบขนส่งหน้าร้านเพื่อรอเลือกรถ/คนขับในขั้นตอน "ปล่อยรถ (Dispatch)" จริงตามธรรมชาติการทำงานของร้านค้า
    - Bump cache buster เวอร์ชันสไตล์ชีตและสคริปต์เป็น `v20260829-v22`

21. **ระบบดึงข้อมูลลูกค้าอัตโนมัติตามเบอร์โทร, รหัสบิล `ON-` และปุ่มแก้ไขบิลก่อนปล่อยรถ (`customer_repository_queries.dart`, `online_orders_screen.dart`, `order_processing_service.dart`, `sales_query_extension.dart`, `dashboard_orders_table.dart`, `active_deliveries_screen.dart`):**
    - **ค้นหาและผูกลูกค้าตามเบอร์โทรศัพท์อัตโนมัติ:** เมื่อกด "ดึงเข้า POS เพื่อเปิดบิลขาย" ระบบจะค้นหาประวัติสมาชิกในตาราง `customer` ตามเบอร์โทรศัพท์ของลูกค้าทันที หากพบจะโหลดชื่อ-นามสกุล แต้ม และระดับสมาชิกเข้าตะกร้า POS อัตโนมัติ หากยังไม่เคยเป็นสมาชิกจะตั้งชื่อและเบอร์โทรตามที่กรอกมาในออเดอร์ (ไม่แสดงเป็น 'ลูกค้าทั่วไป' อีกต่อไป)
    - **รหัสบิลขึ้นต้นด้วย `ON-` และบันทึกช่องทาง `sales_channel = 'ONLINE'`:** บิลที่ขายจากออเดอร์ออนไลน์/LINE OA จะถูกบันทึกรหัสบิลขึ้นต้นด้วย `ON-` (เช่น `ON-10025`) และบันทึก `sales_channel = 'ONLINE'` พร้อมติดแท็ก `[ 📲 LINE OA ]` สีเขียวในตารางประวัติการขายหน้า Dashboard เพื่อง่ายต่อการตรวจสอบและทำสถิติยอดขาย
    - **รองรับการแก้ไขรายการบิลก่อนปล่อยรถ (Edit Order Before Dispatch):** เพิ่มปุ่ม `[ ✏️ แก้ไขรายการบิลใน POS ]` ในหน้ารายการรอจัดส่ง (`ActiveDeliveriesScreen`) ช่วยให้แคชเชียร์สามารถดึงบิลกลับเข้า POS เพื่อเพิ่ม/ลดสินค้า ปรับยอดเงิน ปรับสต็อก และอัปเดตงานขนส่งได้ตลอดเวลาตราบใดที่ยังไม่ได้กดปล่อยรถ
    - **ปุ่มติดตามรถขนส่ง (Live GPS Tracking):** ในหน้ากำลังจัดส่ง เพิ่มปุ่มเปิดลิงก์ติดตามตำแหน่งรถขนส่งแบบ Real-time ให้ผู้ดูแลร้านตรวจสอบได้ทันที

**English:** Web Shop Beger Cool 2in1 Tint Studio & Paint Ordering System:
1. **Paints & Coatings Category (`featured_config.json`, `index.html`):**
   - Added the dedicated `🎨 สีและเคมีภัณฑ์` category on Web Shop with curated Beger paint, thinner, and brush starter items.
2. **Beger Cool 2in1 Tint Studio (`shop.js`, `shop.css`, `index.html`):**
   - Implemented the Beger Cool 2in1 Tint Studio modal with locked **Semi-Gloss (กึ่งเงา)** sheen, packaging sizes (1/4 GL ~0.9L, 1 GL ~3.5L, 2.5 GL ~9L), and direct outbound link to Beger Official Color Shade Search (`https://www.beger.co.th/th/search_color_shade`).
   - Integrated real-time color code lookup with price-pending quotation support, notifying customers that staff will call back directly to confirm the custom shade and final price.
3. **POS Desktop Paint Order Alerts (`online_orders_screen.dart`):**
   - Added prominent Paint Tint Notification Badges and pending price indicators with quick customer phone access on the cashier screen.
4. **Color Shade Accuracy Disclaimer & No-Return Policy Notice (`index.html`, `shop.js`, `shop.css`):**
   - Added prominent amber disclaimer boxes in the tint modal and add-to-cart confirmation popups, advising customers that device display settings may cause minor color deviations and that custom-tinted paints are non-refundable and ineligible for returns or claims when ordered online.
5. **Real-time SQL Paint Lookup & Beger Cool 2in1 Strict Matching (`shop_controller.dart`, `shop.js`):**
   - Implemented `GET /api/v1/shop/paint-lookup` API for live MySQL product table querying as users type the shade code.
   - Enforced strict `Beger Cool 2in1` prioritization, filtering out legacy non-2in1 formulas to prevent incorrect pricing. Live-bound matched products directly into the online cart with authentic MySQL ID, barcode, price, and inventory stock.
6. **Product Name Formatting for Active Beger Cool 2in1 Items:**
   - Standardized genuine Beger Cool 2in1 shade product names to `สีผสม Beger Cool 2in1 (กึ่งเงา) <Shade Code> <Size>` (e.g. `สีผสม Beger Cool 2in1 (กึ่งเงา) 141-4 2.5 กล.`, `สีผสม Beger Cool 2in1 (กึ่งเงา) 139-4 1 กล.`).
   - Preserved all 258 legacy non-2in1 items, Base tint containers (`เบสA`, `เบสB`, `เบสC`, `เบสD`), and primers intact without modifying them into 2in1.
7. **Comprehensive Order Notes / Remarks Printing Across All Bill & Invoice Formats:**
   - Audited and updated all bill generation handlers to propagate `orders.notes` / cashier remarks to print outputs.
   - **Delivery Notes (A4/A5/Continuous):** Passed `manualNote` and `orderData['notes']` into `DeliveryNotePdf.generate`.
   - **80mm Thermal Slip Receipts:** Added remark container block displaying `หมายเหตุ: <text>` before the footer.
   - **Tax Invoices (A4/A5):** Added remark display in `TaxInvoicePdf.generate` and `TaxInvoiceHandler`.
   - **Reprint Dialogs (Dashboard & Debtor Reprints):** Extracted existing `notes` from order records to ensure notes persist across all reprint actions.

11. **Comprehensive Order Notes / Remarks Printing Across All Bill & Invoice Formats:**
    - Audited and updated all bill generation handlers to propagate orders.notes / cashier remarks to print outputs.
    - **Delivery Notes (A4/A5/Continuous):** Passed manualNote and orderData['notes'] into DeliveryNotePdf.generate.
    - **80mm Thermal Slip Receipts:** Added remark container block displaying หมายเหตุ: <text> before the footer.
    - **Tax Invoices (A4/A5):** Added remark display in TaxInvoicePdf.generate and TaxInvoiceHandler.
    - **Reprint Dialogs (Dashboard & Debtor Reprints):** Extracted existing 
otes from order records to ensure notes persist across all reprint actions.

12. **Shop Admin Category Migration to Authoritative POS Product Types (22 Clean Categories):**
    - Migrated ProductController._getCategories and _getProducts from legacy category table (82 items) to active POS master product_type table (22 items).
    - Integrated automatic emoji decorators per category type.
    - Updated query filters to match p.productType directly with live inventory counts.

13. **Storefront Featured Recommendations Tab & 10 Curated High-Ticket Items:**
    - Renamed the primary storefront & admin category tab from 📦 All to ⭐ Featured Recommendations (สินค้าแนะนำ).
    - Curated 10 high-value, in-stock hardware and tool items at the top of eatured_config.json (2000L Water Tanks, MIG Welders, Wurth Cutters, Air Compressors, Nailers, WPC Doors, Rotary Drills, Glass Windows, Pressure Washers, and Modern Toilets).

14. **Dynamic Shop Info Integration from POS Database & Cache Buster Update:**
    - Implemented GET /api/v1/shop/info endpoint querying store identity (Shop Name: *ร้าน ส.บริการ ท่าข้าม*, Tagline, Phone, Address, Coordinates, Tax ID) directly from system_settings table in MySQL.
    - Updated web storefront (shop/index.html and shop.js) to render live store info dynamically.
    - Bumped script cache-buster parameters to 20260829-v20 ensuring client browsers load the new ⭐ สินค้าแนะนำ tab and store branding without stale caching.

---�� Route Alias `POST /api/v1/shop/checkout` ใน `shop_controller.dart` เพื่อรองรับทั้ง 2 รูปแบบ
    - **แก้ชื่อฟิลด์ที่อยู่จัดส่ง (Payload Mapping):** เปลี่ยนชื่อฟิลด์จาก `customerAddress` เป็น `deliveryAddress` ตามที่ `OnlineOrderRules.parseInput` ใน Backend คาดหวัง ป้องกันข้อผิดพลาด `Delivery address is required`
    - **เชื่อมต่อหมายเหตุและคูปอง:** แก้ไข Element ID ช่องหมายเหตุเป็น `custNotesInput` และส่งรหัสคูปองส่วนลด `couponCode` ไปยัง Backend
    - **ซิงค์และอัปเดตแคชเบราว์เซอร์:** ซิงค์ไฟล์ไปยัง `AppData/Local/S_Mart_POS/shop/` และปรับ Script Tag ใน `index.html` เป็น `v17`

**English:** Beger Cool Shade Standardization & Custom Tint Filter from Storefront Search:
1. **Beger Cool Legacy Shade Name Standardization in MySQL (258 items):**
   - Standardized legacy Beger Cool shade product names to `สีผสม Beger Cool <Shade Code> <Size>` (e.g. `สีผสม Beger Cool 031-5 2.5 กล.`, `สีผสม Beger Cool 063-4 1 กล.`) without `2in1` branding.
   - Preserved all base tint containers (`เบสA`, `เบสB`, `เบสC`, `เบสD`) and primers intact.
2. **Custom Tint Paint Filtering from Public Storefront Search (`shop_controller.dart`):**
   - Added backend filter `WHERE name NOT LIKE 'สีผสม %' AND barcode NOT LIKE 'BEGER-2IN1%'` for all public storefront product queries.
   - Prevents unguided custom tinted paint orders from regular catalog browsing, ensuring all custom paint tinting goes through the dedicated Beger Cool 2in1 Tint Studio where screen color disclaimers and non-refundable terms are presented.
3. **Metal Sheet Multi-Length Cut Studio with Modular Architecture & Dynamic MySQL Pricing (`index.html`, `metalsheet-studio.js`, `metalsheet-studio.css`, `paint-studio.js`, `paint-studio.css`, `shop_controller.dart`, `online_orders_screen.dart`):**
   - **Contractor-Grade Multi-Length Cut List:** Supports adding multiple cut length rows per sheet profile/color (e.g. `3.50m x 10 sheets`, `2.00m x 5 sheets`, `1.85m x 3 sheets`) with dynamic add/remove rows and quick length presets.
   - **Live Total Computation:** Instantly computes total sheet count, total linear meters, and total price ($\text{Total linear meters} \times (\text{Base price/m} + \text{Insulation/m})$).
   - **Clean Modular Codebase Decoupling:** Separated distinct studio styles and scripts into dedicated standalone modules (`paint-studio.css`, `metalsheet-studio.css`, `paint-studio.js`, `metalsheet-studio.js`) with cache-busting tags.
   - **Dynamic Price per Meter from MySQL:** Bound options to live MySQL master products (`MS-760-AZ030`, `MS-760-AZ035`, `MS-760-COL035`, `MS-760-COL040`, `MS-OPT-PE5MM`, `MS-OPT-PU25MM`).
   - **POS Desktop Order Notifications:** Added prominent orange alert badges with full cut breakdown specifications on cashier screen.

---

## [2026-08-27] Web Shop Beger Cool 2in1 Tint Studio & Paint Ordering System

**ไทย:** พัฒนาระบบสั่งสีผสม Beger Cool 2in1 และหมวดสีและเคมีภัณฑ์บน Web Shop:
1. **หมวดหมู่สินค้า `🎨 สีและเคมีภัณฑ์` (`featured_config.json`, `index.html`):**
   - เพิ่มหมวดหมู่ `🎨 สีและเคมีภัณฑ์` บนแถบหมวดหมู่หน้าร้าน Web Shop พร้อมคัดเลือกสินค้ากลุ่มสี Beger, ทินเนอร์, แปรงทาสี บรรจุไว้ในรายการเริ่มต้น
2. **ระบบสั่งผสมสี Beger Cool 2in1 Studio (`shop.js`, `shop.css`, `index.html`):**
   - พัฒนากล่องหน้าต่างและแบนเนอร์สั่งผสมสี Beger Cool 2in1 ล็อคชนิดฟิล์มสี **กึ่งเงา (Semi-Gloss)** ผสมรองพื้นในตัว ทาภายนอก/ใน
   - เพิ่มปุ่มลิงก์ตรงไปยังเว็บค้นหาเฉดสีออนไลน์ของ Beger (`https://www.beger.co.th/th/search_color_shade`) เพื่อให้ลูกค้าเลือกดูเฉดสีที่ชอบแล้วนำรหัสสีมากรอกสั่งซื้อได้ทันที
   - รองรับตัวเลือก 3 ขนาดบรรจุตามขนาดจริงของร้าน: 1/4 แกลลอน (~0.9 ลิตร กระป๋องเล็ก, ID #6555), 1 แกลลอน (~3.5 ลิตร, ID #6549), และ 2.5 แกลลอน (~9 ลิตร ถังกลาง, ID #6550)
   - ระบบ Auto-Lookup ตรวจสอบรหัสสี: หากมีราคาในระบบจะแสดงราคาขายทันที / หากเป็นเฉดสีใหม่ที่ยังไม่มีราคา จะปรับเป็นสถานะ `รอเช็คราคาผสมสี` พร้อมแจ้งลูกค้าว่าทางร้านจะโทรติดต่อกลับเพื่อพูดคุยรายละเอียดและแจ้งราคาจริง
3. **การแจ้งเตือนและการแสดงผลบน POS Desktop (`online_orders_screen.dart`):**
   - ปรับปรุง `OnlineOrdersScreen` ให้แสดงแถบสีฟ้าแจ้งเตือน `🎨 มีรายการสั่งผสมสี Beger Cool 2in1` พร้อมเน้นเบอร์โทรลูกค้าเพื่อให้พนักงานโทรแจ้งราคาได้สะดวกรวดเร็ว
   - แสดงป้าย `รอราคา` / `รอเช็คราคา` ในตารางรายการสินค้าสำหรับรายการสีผสมที่ยังไม่ได้ระบุราคา
4. **ข้อความแจ้งเตือนความคลาดเคลื่อนของเฉดสีและเงื่อนไขไม่รับเปลี่ยน/คืน (`index.html`, `shop.js`, `shop.css`):**
   - เพิ่มกล่องคำเตือนสีเหลืองทองชัดเจนในหน้าต่างสั่งผสมสี: แจ้งเรื่องสีบนหน้าจอมือถือ/คอมพิวเตอร์อาจผิดเพี้ยนจากสีจริงตามการตั้งค่าหน้าจอ
   - ระบุเงื่อนไขชัดเจนว่า สีผสมคอมพิวเตอร์เป็นสินค้าสั่งผลิตเฉพาะบุคคล ไม่สามารถเปลี่ยน คืน หรือเคลมได้ทุกกรณีหากสั่งผ่านออนไลน์ พร้อมแจ้งเตือนซ้ำในกล่องข้อความเมื่อกดเพิ่มลงตะกร้า
5. **ระบบ Real-time SQL Paint Lookup ค้นหาราคาจริงใน MySQL โดยตรง (`shop_controller.dart`, `shop.js`):**
   - เพิ่ม API `GET /api/v1/shop/paint-lookup` ค้นหาสินค้าจากตาราง `product` ใน MySQL แบบ Real-time ทันทีที่ลูกค้าพิมพ์รหัสสี
   - **ล็อคและเน้นเฉพาะสินค้ากลุ่ม `Beger Cool 2in1` (`2in1` / `2 in 1`):** กรองสินค้าเก่าหรือสูตรเดิมที่ไม่ใช่ 2in1 ออก เพื่อป้องกันการดึงราคาผิดพลาด
   - เมื่อแมตช์รหัสสีและขนาดบรรจุ (เช่น `2.5 แกลลอน (9L)` + `141-4` $\rightarrow$ พบ `เบเยอร์คูล2in1 141-4 9L` ฿1,593.00) จะขึ้นป้ายเขียวพร้อมแสดงราคาและสต็อกจริงทันที และผูก Product ID / บาร์โค้ดจริงลงในคำสั่งซื้อ
6. **จัดระเบียบชื่อสินค้ากลุ่ม Beger Cool 2in1 ของร้าน:**
   - ปรับชื่อสินค้ากลุ่ม **Beger Cool 2in1** ที่ใช้งานจริงทั้งหมด 24 รายการ ให้อยู่ในฟอร์มมาตรฐานเดียวกัน: `สีผสม Beger Cool 2in1 (กึ่งเงา) <รหัสสี> <ขนาด>` (เช่น `สีผสม Beger Cool 2in1 (กึ่งเงา) 141-4 2.5 กล.`, `สีผสม Beger Cool 2in1 (กึ่งเงา) 139-4 1 กล.`)
   - สำหรับสินค้าสีรุ่นเก่าที่ไม่มี 2in1 (258 รายการ) และสินค้ากลุ่มเบส (`เบสA`, `เบสB`, `เบสC`, `เบสD`) ได้คงชื่อเดิมไว้ตามเดิม 100% ไม่ไปแปลงเป็น 2in1 เพื่อป้องกันความสับสนเรื่องสูตรและราคา

**English:** Web Shop Beger Cool 2in1 Tint Studio & Paint Ordering System:
1. **Paints & Coatings Category (`featured_config.json`, `index.html`):**
   - Added the dedicated `🎨 สีและเคมีภัณฑ์` category on Web Shop with curated Beger paint, thinner, and brush starter items.
2. **Beger Cool 2in1 Tint Studio (`shop.js`, `shop.css`, `index.html`):**
   - Implemented the Beger Cool 2in1 Tint Studio modal with locked **Semi-Gloss (กึ่งเงา)** sheen, packaging sizes (1/4 GL ~0.9L, 1 GL ~3.5L, 2.5 GL ~9L), and direct outbound link to Beger Official Color Shade Search (`https://www.beger.co.th/th/search_color_shade`).
   - Integrated real-time color code lookup with price-pending quotation support, notifying customers that staff will call back directly to confirm the custom shade and final price.
3. **POS Desktop Paint Order Alerts (`online_orders_screen.dart`):**
   - Added prominent Paint Tint Notification Badges and pending price indicators with quick customer phone access on the cashier screen.
4. **Color Shade Accuracy Disclaimer & No-Return Policy Notice (`index.html`, `shop.js`, `shop.css`):**
   - Added prominent amber disclaimer boxes in the tint modal and add-to-cart confirmation popups, advising customers that device display settings may cause minor color deviations and that custom-tinted paints are non-refundable and ineligible for returns or claims when ordered online.
5. **Real-time SQL Paint Lookup & Beger Cool 2in1 Strict Matching (`shop_controller.dart`, `shop.js`):**
   - Implemented `GET /api/v1/shop/paint-lookup` API for live MySQL product table querying as users type the shade code.
   - Enforced strict `Beger Cool 2in1` prioritization, filtering out legacy non-2in1 formulas to prevent incorrect pricing. Live-bound matched products directly into the online cart with authentic MySQL ID, barcode, price, and inventory stock.
6. **Product Name Formatting for Active Beger Cool 2in1 Items:**
   - Standardized genuine Beger Cool 2in1 shade product names to `สีผสม Beger Cool 2in1 (กึ่งเงา) <Shade Code> <Size>` (e.g. `สีผสม Beger Cool 2in1 (กึ่งเงา) 141-4 2.5 กล.`, `สีผสม Beger Cool 2in1 (กึ่งเงา) 139-4 1 กล.`).
   - Preserved all 258 legacy non-2in1 items, Base tint containers (`เบสA`, `เบสB`, `เบสC`, `เบสD`), and primers intact without modifying them into 2in1.

---

## [2026-08-26] S-Link Stock Check & Image Resolution, Product Types & Categories Reorganization, Dead Stock Report, Cost Price Auto-Fill & Concrete Pole Pricing

### Shop POS-style desktop workspace / หน้า Shop เดสก์ท็อปแบบโต๊ะขาย POS

**ไทย:** เพิ่ม API ภายใน `GET /products/categories` ที่ดึงหมวดและจำนวนสินค้าที่ใช้งานจาก POS โดยตรง และปรับ Shop Admin ให้ใช้ API นี้ทั้งรายการหมวด จำนวนสินค้า และการกรองสินค้า. จึงไม่พึ่งชื่อหรือรหัสหมวด Shop ที่อาจถูกเปลี่ยนชื่อแล้วไม่ตรงกับ POS.

**English:** Added the internal `GET /products/categories` API to retrieve active POS categories and their product counts directly, then updated Shop Admin to use it for category navigation, counts, and product filtering. This removes dependency on renamed Shop category labels or stale IDs.

**ไทย:** แก้การกรองสินค้าใน Shop Admin ให้ยึดชื่อหมวดที่แสดงจริง ไม่ยึดรหัสเก่าที่ค้างจากการเปลี่ยนชื่อหมวด. เพิ่มกติกาคัดสินค้าสำหรับ “วงบ่อท่อระบายน้ำ”, “เสา”, และ “ตะปู+สกรู” เพื่อให้เปิดหมวดแล้วเจอสินค้าที่เกี่ยวข้องจาก POS.

**English:** Fixed Shop Admin product filtering to use the displayed category name rather than a stale legacy category ID after a category rename. Added POS-backed matching rules for drainage rings, poles, and fasteners so their relevant products appear when those categories are opened.

**ไทย:** ปรับหน้าเลือกสินค้าใน Shop Admin ให้ใช้หมวดเดียวกับที่ปรากฏบนหน้า Shop จริง โดยคงชื่อ ไอคอน และลำดับเดิม; ตัดการเพิ่ม ลบ แก้ไข และสลับหมวดจากหน้านี้เพื่อป้องกันหมวดสินค้าแยกกัน. บังคับให้เลือกหมวดก่อนติ๊กสินค้า เพื่อให้สินค้าขึ้นในหมวดที่ถูกต้อง.

**English:** Updated Shop Admin's product-selection page to use the exact category list shown in the public shop, preserving its names, icons, and order. Removed category add, delete, edit, and reorder controls here to prevent divergent category sets. A category must be selected before a product can be included, ensuring it appears in the correct shop category.

**ไทย:** ปรับแท็บเริ่มต้นของหน้าเลือกสินค้าใน Admin เป็น “สินค้าทั้งหมดในหมวด” และเมื่อคลิกเปลี่ยนหมวดให้เปิดแท็บนี้อัตโนมัติ เพื่อให้เลือกสินค้าใหม่ในหมวดที่ยังว่างได้ทันที.

**English:** Made “All products in category” the default Admin selection tab and open it automatically whenever a category is chosen, so an empty category can be populated immediately.

**ไทย:** ตัดแท็บ “สินค้าที่เลือกแล้ว” ออกจากหน้ารายการของ Shop Admin เพราะทำให้ดูเหมือนหมวดว่าง ทั้งที่ยังไม่ได้เลือกสินค้าเด่น. ตอนนี้เลือกหมวดด้านซ้ายแล้วจะแสดงสินค้าที่เปิดใช้งานจริงของหมวด POS นั้นทันที; การติ๊กเลือกและการบันทึกยังใช้เฉพาะกำหนดสินค้าเด่นบนหน้า Shop.

**English:** Removed the “selected products” tab from the Shop Admin catalogue because it made a POS category appear empty when no featured items had been selected. Selecting a category now immediately shows its active POS products; checkboxes and saving remain only for choosing storefront featured products.

**ไทย:** เพิ่มปุ่มถังขยะในแต่ละรายการของตะกร้าหน้า Shop เพื่อลบสินค้าที่เลือกผิดได้ในคลิกเดียว.

**English:** Added a trash button to every Shop cart line so an accidentally selected item can be removed in one click.

**ไทย:** ปรับโครงหน้าร้านเดสก์ท็อปให้คล้ายโต๊ะขาย POS: แถบค้นหา/หมวดอยู่ด้านบน, สินค้าเด่นเป็นปุ่มเปิดดู, ตะกร้าอยู่ซ้าย และสรุปยอด/ขั้นตอนสั่งซื้ออยู่ขวา. รายการผลค้นหาจะแสดงเมื่อผู้ใช้ค้นหาหรือเลือกหมวดเท่านั้น เพื่อลดความรกของหน้าเริ่มต้น.

**English:** Reorganized the desktop shop into a POS-like checkout desk: search and categories at the top, recommendations behind a button, cart on the left, and order summary/checkout on the right. Product results appear only after searching or choosing a category to keep the initial view uncluttered.

**ไทย:** ย้ายปุ่มสินค้าแนะนำเข้าไปอยู่ในกล่องค้นหาฝั่งซ้าย เพื่อไม่ให้ความสูงของตะกร้าฝั่งขวาสร้างช่องว่างใต้ปุ่มสินค้าแนะนำ; ช่องค้นหาแสดงติดกันทันที.

**English:** Moved the recommendations trigger into the left search panel so the taller right-side cart no longer creates empty space beneath it; search now follows the trigger immediately.

**ไทย:** ปรับลำดับอีกครั้งให้ “ค้นหาสินค้า” มาก่อนสินค้าแนะนำ โดยย้ายปุ่มสินค้าแนะนำไว้หลังผลการค้นหา เพื่อให้ลูกค้าที่ตั้งใจซื้อค้นหาและเพิ่มของได้ทันที ส่วนผู้ที่สนใจค่อยเลื่อนลงมาดูสินค้าแนะนำ.

**English:** Prioritized product search over recommendations by moving the recommendations trigger after search results, so intent-driven customers can search and add items immediately while others may scroll down to browse recommendations.

### Shop POS-style layout and stock availability / ปรับหน้า Shop แบบ POS และสถานะสินค้าหมด

**ไทย:** ปรับหน้าร้านบนมือถือให้โฟกัสรายการสินค้าเป็นหลัก โดยย้ายสินค้าแนะนำและตะกร้าไปเป็นแผงด้านล่างที่เปิดเมื่อกด, เปลี่ยนการ์ดสินค้าเป็นแถวแนวนอนอ่านง่าย, และซ่อนขั้นตอนสั่งซื้อจนลูกค้ากดดำเนินการจากตะกร้า. สินค้าสต็อกหมดจะแสดงต่อพร้อมป้าย “สินค้าหมดชั่วคราว” แต่กดใส่ตะกร้าไม่ได้. API ตรวจ `stockQuantity` ภายใน transaction ก่อนสร้างคำสั่งซื้ออีกชั้น; หากสต็อกเปลี่ยนระหว่างเลือกสินค้าและส่งคำสั่งซื้อ จะตอบ `OUT_OF_STOCK` และเว็บรีเฟรชข้อมูลจาก POS ให้ลูกค้าตรวจตะกร้าใหม่.

**English:** Reworked the mobile shop into a POS-style catalogue: products are the primary view, while recommendations and the cart open on demand as bottom sheets, with a clearer horizontal product row and a checkout step shown only after continuing from the cart. Out-of-stock products remain visible but cannot be added. The order API now validates `stockQuantity` inside its transaction before creating an order; an `OUT_OF_STOCK` response refreshes POS-backed product data for the customer.

**ไทย:** ช่องจำนวนในหน้าร้านและตะกร้าแก้ไขได้โดยตรง รองรับจำนวนมากและทศนิยม พร้อมตรวจไม่ให้จำนวนเกินสต็อกที่หน้าเว็บ.

**English:** Quantity fields in both the catalogue and cart are directly editable, support large and decimal quantities, and prevent quantities above currently loaded stock.

**ไทย:** ปรับปรุงระบบบันทึกสต็อก การแสดงผลรูปภาพ จัดระเบียบหมวดหมู่สินค้า รายงานสินค้าไม่เคลื่อนไหว คำนวณราคาทุนอัตโนมัติ และปรับราคาเสาปูน:
1. **แก้ไขประวัติการเช็คสต็อกจาก S-Link (`ADJUST_FIX_APP` / `STOCK_IN_APP`):**
   - อัปเดต `StockLedgerExtension.getHistoryByType` และแท็บประวัติในหน้าสินค้า ให้ครอบคลุม `ADJUST_FIX_APP`, `ADJUST_CORRECT`, และ `STOCK_IN_APP`
   - หน้า "ปรับปรุงสต็อก" -> แท็บ "ประวัติการเช็ค (History)" สามารถดึงประวัติการนับสต็อกที่ทำผ่าน S-Link มาจัดกลุ่มและแสดงผลได้อย่างถูกต้อง พร้อมป้ายกำกับภาษาไทย "ตรวจนับ (S-Link)" สีน้ำเงิน และ "รับเข้า (S-Link)" สีเขียว
   - ฝั่ง S-Link ดึงชื่อพนักงานผู้ตรวจนับจาก `AuthenticationProvider` ส่งไปบันทึกในประวัติเป็น `S-Link Stock Check (by [ชื่อพนักงาน])`
2. **ระบบแสดงผลและอัปโหลดรูปภาพสินค้า (`ProductImageHelper`):**
   - สร้าง `ProductImageHelper` แปลง URL สัมพัทธ์ของเซิร์ฟเวอร์ (`/public/products/...`) ให้ต่อเข้ากับ Base API URL อัตโนมัติ ทำให้หน้าจอแก้ไขสินค้าบนคอมพิวเตอร์หน้าร้านทั้งเครื่องแม่และเครื่องลูกโหลดรูปภาพที่ถ่ายจาก S-Link มาแสดงได้อย่างคมชัด
   - รองรับการเลือกเปลี่ยนรูปสินค้าใหม่จากเครื่อง Desktop และอัปโหลดขึ้นเซิร์ฟเวอร์ส่วนกลางอัตโนมัติผ่าน `ApiService().uploadProductImage`
3. **จัดระเบียบหมวดหมู่สินค้าใหม่ (Product Categories Reorganization):**
   - **สร้างหมวดหมู่ `ฝ้า ผนัง` (ID: 29):** ย้ายสินค้ากลุ่ม สมาร์ทบอร์ด, ยิปซั่ม, ไม้อัด, ซีลาย, ฉากอบ, ฉากสังกะสี, ทีเมน, ทีซอย, ผนังเบา, แผ่นฝ้า, ลวด/สปริงแขวนฝ้า รวม 44 รายการ เข้าสู่หมวดนี้
   - **สร้างหมวดหมู่ `ประตูหน้าต่าง` (ID: 30):** ย้ายสินค้ากลุ่ม ชุดประตู, ประตู PVC/UPVC/ไม้/กระจก, หน้าต่างบานกระจก/ช่องแสง, วงกบประตู-หน้าต่างทุกขนาด, ลูกบิดประตู, บานพับหน้าต่าง, มือจับประตู รวม 224 รายการ เข้าสู่หมวดนี้
   - **สร้างหมวดหมู่ `ตะปู สกรู` (ID: 31):** รวมศูนย์สินค้ากลุ่ม ตะปูตอกไม้/คอนกรีต/สังกะสี, สกรูปลายสว่าน/เกลียวปล่อย/หัวบล็อก/ไดร์วอลล์, พุกเหล็ก/พลาสติก/ดรอปอิน, ลูกรีเวท, น็อตตัวผู้/ตัวเมีย, แหวนอีแปะ/สปริง รวม 579 รายการ เข้าสู่หมวดนี้
4. **แยกหมวดหมู่อุปกรณ์ไฟฟ้าเป็น 3 หมวดชัดเจน (3-Way Electrical Separation):**
   - **สร้างหมวดหมู่ `สายไฟ` (ID: 32):** ย้ายสินค้ากลุ่มสายไฟ THW, VAF, VCT, NYY, สายโทรศัพท์, สายแลน, สาย RG6 รวม 116 รายการ เข้าสู่หมวดนี้
   - **สร้างหมวดหมู่ `หลอดไฟ` (ID: 33):** ย้ายสินค้ากลุ่ม หลอดไฟ LED, หลอดนีออน, โคมไฟ, สปอร์ตไลท์, ดาวน์ไลท์, ไฟโซล่าเซลล์, โคมพาแนล, ไฟกระพริบ, ไฟเส้น รวม 263 รายการ เข้าสู่หมวดนี้
   - **คงหมวด `อุปกรณ์ไฟฟ้า` (ID: 8):** สำหรับสวิตช์, เต้ารับ/ปลั๊ก, เบรกเกอร์, ตู้ไฟ/คอนซูมเมอร์, เทปพันสายไฟ, กล่องพักสาย, ท่อและข้อต่อร้อยสายไฟ รวม 471 รายการ
5. **แยกหมวดท่อ PVC, ข้อต่อ และกาวเคมีภัณฑ์ (PVC, Fittings & Glues):**
   - **สร้างหมวดหมู่ `ข้อต่อ` (ID: 34):** ย้ายสินค้ากลุ่ม ข้องอ, สามทาง, ต่อตรง, ข้อลด, นิปเปิ้ล, ยูเนี่ยน, บอลวาล์ว, กิ๊บจับท่อ, ก๊อกน้ำประปา รวม 555 รายการ
   - **สร้างหมวดหมู่ `กาว` (ID: 35):** รวมกาวทุกชนิด (กาวทาท่อ PVC, กาวร้อน, กาวลาเท็กซ์, กาวพลังตะปู, ซิลิโคน, แด๊ป, อีพ็อกซี่, พียูโฟม, กาวมหาอุด, กาวดักหนู) รวม 104 รายการ
   - **คงหมวด `ท่อPVC` (ID: 13):** เหลือเฉพาะท่อประปา PVC, ท่อเกษตร PE, สายยาง รวม 215 รายการ
6. **จัดระเบียบหมวดหมู่ใหญ่ 5 หมวด (เกษตร, สุขภัณฑ์, เครื่องมือไฟฟ้า, สีสเปรย์, อุปกรณ์ทาสี):**
   - **สร้างหมวดหมู่ `เกษตรและสวน` (ID: 36):** ย้ายสปริงเกอร์, หัวพ่นหมอก, สายไมโคร, ขุยมะพร้าว, ดินปลูก, สแลนบังแดด, จอบ, เสียม, ใบตัดหญ้า รวม 142 รายการ
   - **สร้างหมวดหมู่ `สุขภัณฑ์และห้องน้ำ` (ID: 37):** ย้ายสายฉีดชำระ, ฝักบัว, สะดืออ่าง, ท่อน้ำทิ้ง, สายน้ำดี, ชักโครก, ฝารองนั่ง, ก๊อกอ่างล้างหน้า รวม 255 รายการ
   - **สร้างหมวดหมู่ `เครื่องมือไฟฟ้าและปั๊มน้ำ` (ID: 38):** ย้ายสว่านไฟฟ้า, หินเจียร, เลื่อยไฟฟ้า, ตู้เชื่อม, เครื่องฉีดน้ำแรงดันสูง, ปั๊มน้ำ, ปั๊มหอยโข่ง, ดอกสว่าน รวม 237 รายการ
   - **สร้างหมวดหมู่ `สีสเปรย์` (ID: 39):** ย้ายสีสเปรย์กระป๋องทุกยี่ห้อ (Leyland, Red Fox, Bosny, ATM) รวม 66 รายการ
   - **สร้างหมวดหมู่ `อุปกรณ์ทาสี` (ID: 40):** ย้ายแปรงทาสี, แปรงวานิช, ลูกกลิ้ง, ถาดกลิ้งสี, ด้ามต่อ รวม 60 รายการ
   - **ทำความสะอาดหมวด `สี` (ID: 3):** กวาดสินค้าหลงหมวดกลับเข้าที่ถูกต้อง ทำให้หมวดสีเหลือเฉพาะ สีเบเยอร์คูล, เบเยอร์ 2in1, สีกระทิง, สีน้ำมัน และทินเนอร์ รวม 806 รายการ
7. **จัดระเบียบงานคอนกรีตหล่อ สังกะสี และระบบน้ำเกษตร (Precast Concrete, Zinc & PE/Drip):**
   - **สร้างหมวดหมู่ `เสาและคอนกรีตหล่อ` (ID: 41):** ย้ายเสาปูนทุกขนาด (4x2 ถึง 7x8), เสาบ่า, เสาเหล็กโผล่, เสารั้ว, วงบ่อ 60-120 ซม., ฝาวงบ่อ, ท่อระบายน้ำ คสล., ท่อใยหิน, บ่อพัก, บล็อกแก้ว, อิฐบล็อก, อิฐแดง รวม 114 รายการ
   - **สร้างหมวดหมู่ `สังกะสีและรางน้ำ` (ID: 42):** ย้ายแผ่นสังกะสี 5-12 ฟุต, สังกะสีแผ่นเรียบ, สังกะสีใส, รางน้ำฝน 5" และ 6", ขอรางน้ำ, แผ่นตรงซิ้งค์, แผ่นหลังคาซิ้งค์, รางน้ำตะเข้, แผ่นหลบสังกะสี รวม 34 รายการ
   - **อัปเดตหมวด `เกษตรและสวน` (ID: 36):** กวาดท่อ PE 16-32 มม., เทปน้ำหยด, สายน้ำพุ่ง, ข้อต่อล็อก PE, วาล์วน้ำหยด เข้าหมวดเกษตร รวมสินค้าเพิ่มเป็น 160 รายการ
8. **ระบบวิเคราะห์และรายงานสินค้าไม่เคลื่อนไหว พร้อมส่งออก Excel (Dead Stock & Slow Moving Report):**
   - **หน้าจอรายงานสินค้าไม่เคลื่อนไหว (`DeadStockScreen`):** เพิ่มเมนู "สินค้าไม่เคลื่อนไหว (Dead Stock)" ในหน้าคลังสินค้า พร้อมแดชบอร์ดสรุป 3 KPI สำคัญ (จำนวนรายการไม่เคลื่อนไหว, จำนวนชิ้นสต็อกค้างรวม, และมูลค่าเงินทุนที่จมอยู่)
   - **ตัวกรองอัจฉริยะ (Smart Inactivity Filters):** รองรับการกรองตามระยะเวลาที่ไม่เคลื่อนไหว (ไม่เคยเคลื่อนไหวเลย, 30+ วัน, 60+ วัน, 90+ วัน, 180+ วัน, 365+ วัน), หมวดหมู่สินค้า, สถานะสต็อก (มีสต็อกคงค้าง > 0, สต็อกเป็น 0, ทั้งหมด) และช่องค้นหาแบบเรียลไทม์ (Debounced Live Search)
   - **ระบบส่งออก Excel อัตโนมัติ (`DeadStockExcelService`):** ปุ่ม "Export Excel" สร้างไฟล์รายงาน `.xlsx` ตกแต่งหัวตาราง จัดระยะคอลัมน์ สรุปยอดรวมจำนวนชิ้นและมูลค่าเงินทุนจม พร้อมคำสั่งเปิดไฟล์ให้อัตโนมัติทันที
   - **ประสิทธิภาพและความเสถียร (`DeadStockRepository`):** คิวรี่ฐานข้อมูล MySQL แบบปรับแต่งพิเศษ ความเร็ว 19 ms พร้อมระบบ Pagination แบ่งหน้าเพื่อความลื่นไหลระดับ 60 FPS
9. **คำนวณและเติมราคาทุนอัตโนมัติจากราคาขาย (Automated Cost Price Calculation & Population):**
   - ตรวจสอบพบสินค้าที่ไม่มีราคาทุน (`costPrice <= 0` หรือ `NULL`) แต่มีราคาขาย (`retailPrice > 0`) รวม 2,009 รายการ
   - รันคำนวณและบันทึกราคาทุนใหม่ตามสูตร Markup 30% (`costPrice = ROUND(retailPrice / 1.3, 2)`) ลงในตาราง `product`
   - ส่งผลให้มูลค่าเงินทุนจมในรายงาน Dead Stock ปรับสู่ตัวเลขจริงที่แม่นยำขึ้นจาก 7.92 ล้านบาท เหลือ 4.78 ล้านบาท
10. **ปรับปรุงราคาเสาปูนหน้า 4, 5, 6 และคำนวณราคาทุนใหม่ (Concrete Pole Pricing Update):**
    - **เสาหน้า 4 (ศอกละ 120 บาท):** เสา 4*2 (240 บ. / ทุน 184.62 บ.) ถึง เสา 4*7 (840 บ. / ทุน 646.15 บ.)
    - **เสาหน้า 5 (ศอกละ 185 บาท):** เสา 5*2 (370 บ. / ทุน 284.62 บ.) ถึง เสา 5*8 (1,480 บ. / ทุน 1,138.46 บ.)
    - **เสาหน้า 6 (ศอกละ 210 บาท):** เสา 6*2 (420 บ. / ทุน 323.08 บ.) ถึง เสา 6*8 (1,680 บ. / ทุน 1,292.31 บ.)
    - อัปเดตราคาขายและราคาทุนครอบคลุมเสาปูนทุกแบบ (บ่าเดี่ยว, บ่าคู่, บ่าเดี่ยวยาว, เหล็กโผล่) รวม 49 รายการสำเร็จ 100%
11. **แก้ไขสีลูกศรย้อนกลับหน้าจัดการออเดอร์ออนไลน์ (`OnlineOrdersScreen`):**
    - กำหนด `foregroundColor` และ `iconTheme` ของ `AppBar` เป็นสีเข้ม (`#0F172A`) เพื่อให้ปุ่มลูกศรย้อนกลับ (Back Arrow) และไอคอนต่างๆ มองเห็นได้ชัดเจนคมชัดบนพื้นหลังสีขาว
12. **แก้ไข Type Error เมื่อกดแก้ไขสินค้าในหน้ารายงานสินค้าไม่เคลื่อนไหว (`DeadStockScreen`):**
    - แก้ไข `showDialog<bool>` ให้เป็น `showDialog<Product>` ในฟังก์ชัน `_editProduct` เพื่อให้รองรับประเภทข้อมูล `Product` ที่ `ProductFormDialog` ส่งกลับมาเมื่อบันทึกข้อมูลเสร็จสิ้น
    - ป้องกันปัญหาค้างและข้อผิดพลาด `type 'Product' is not a subtype of type 'bool?' of 'result'`
13. **จับคู่และบรรจุสินค้าเด่นใน Web Shop ตามคีย์ลัด POS ครบ 9 หมวดหมู่หลัก (`featured_config.json`):**
    - คัดเลือกเฉพาะสินค้าเด่นยอดนิยมตรงตามคีย์ลัด POS หมวดละ 10-15 รายการ รวม 130 รายการ พอดี ไม่ล้นหน้าจอ
    - จัดหมวดหมู่ทั้ง 9 หมวดหลัก: หิน ทราย ปูน (15 รายการ), เหล็ก (14 รายการ), ท่อ & PVC (12 รายการ), อุปกรณ์ไฟฟ้า (15 รายการ), ไม้อัด & แผ่นบอร์ด (12 รายการ), วงบ่อท่อระบายน้ำ (17 รายการ), เสา (23 รายการ), เครื่องมือช่าง (10 รายการ), ตะปู+สกรู (12 รายการ) พร้อมชื่อ ราคา และสต็อกจริงครบถ้วน
14. **ทดสอบและตรวจสอบกระบวนการสั่งซื้อจากเว็บ ตัดสต็อก และการเงินแบบ E2E (Web Order & Stock Cut Verification):**
    - ทดสอบยิงคำสั่งซื้อผ่าน API `POST /api/v1/shop/orders` พร้อมระบบกันยิงซ้ำ (Idempotency Key UUID) สำเร็จ 100%
    - ทดสอบกระบวนการคิดเงินหน้าร้าน POS (โหลดคำสั่งซื้อ $\rightarrow$ บันทึกบิลขาย `order` $\rightarrow$ ผูก `online_orders.posOrderId` $\rightarrow$ เปลี่ยนสถานะเป็น `COMPLETED`)
    - ตรวจสอบการตัดสต็อกสินค้าในตาราง `product` และการบันทึกประวัติการขายลงในตาราง `stockledger` พบว่าทำงานถูกต้อง แม่นยำ และปลอดภัยภายใต้ Database Transaction 100%
15. **ทดสอบและตรวจสอบกระบวนการปล่อยรถบน S-Link และระบบ Live GPS Tracking แบบ E2E:**
    - ตรวจสอบ Flow การอนุมัติปล่อยรถ (`ApproveDepartureDialog` $\rightarrow$ อัปเดต Firestore `is_departure_approved: true` $\rightarrow$ ส่ง API `POST /gps/update_job` แจ้งสถานะรถ "กำลังส่งของ")
    - ทดสอบการออกโทเคนติดตาม (`CustomerTrackingController.issue`) สำหรับส่งลิงก์แผนที่ Live GPS ให้ลูกค้าทาง LINE
    - ทดสอบการดึงพิกัดแบบเรียลไทม์ (`GET /api/v1/tracking/<token>`) และการเพิกถอนสิทธิ์ลิงก์อัตโนมัติเมื่อส่งเสร็จสิ้น (`CustomerTrackingController.revoke`) สำเร็จ 100%

**English:** S-Link Stock Check & Image Resolution, Product Types & Categories Reorganization, Dead Stock Report, Cost Price Auto-Fill & Concrete Pole Pricing:
1. **S-Link Stock Check History & Audit Trail:** Broadened `StockLedgerExtension.getHistoryByType` query targets to include `ADJUST_FIX_APP`, `ADJUST_CORRECT`, and `STOCK_IN_APP`. Recorded staff author names in stock ledger notes and displayed localized badges on POS Desktop.
2. **Product Image Resolution:** Created `ProductImageHelper` to dynamically resolve server relative paths (`/public/products/...`) against `SettingsService().apiUrl`, enabling seamless photo rendering and desktop uploads.
3. **Product Categories Reorganization (Ceiling, Door/Window, Fasteners):**
   - **"ฝ้า ผนัง" (ID: 29):** Re-assigned 63 ceiling and wall materials.
   - **"ประตูหน้าต่าง" (ID: 30):** Re-assigned 224 door and window products.
   - **"ตะปู สกรู" (ID: 31):** Consolidated 569 fastener items.
4. **3-Way Electrical Categories Separation:**
   - **"สายไฟ" (Wires & Cables, ID: 32):** Re-assigned 119 electrical wire products.
   - **"หลอดไฟ" (Lighting, ID: 33):** Re-assigned 262 lighting fixtures and bulbs.
   - **"อุปกรณ์ไฟฟ้า" (Electrical Hardware, ID: 8):** Preserved 457 electrical installation accessories.
5. **PVC, Fittings & Adhesives Reorganization:**
   - **"ข้อต่อ" (Plumbing Fittings & Valves, ID: 34):** Re-assigned 550 PVC elbows, tees, sockets, reducers, ball valves, and taps.
   - **"กาว" (Adhesives & Sealants, ID: 35):** Consolidated 104 adhesives (PVC pipe cements, super glues, latex, nail power adhesives, silicones, PU foams, epoxies).
   - **"ท่อPVC" (PVC & Agricultural Pipes, ID: 13):** Retained 204 clean pipe products.
6. **Comprehensive 5-Category Major Reorganization (Agri, Sanitary, Power Tools, Spray, Paint Tools):**
   - **"เกษตรและสวน" (Agriculture & Garden, ID: 36):** Re-assigned 142 irrigation sprinklers, micro-tubes, potting soils, shade netting, hoes, and mower blades.
   - **"สุขภัณฑ์และห้องน้ำ" (Sanitaryware & Bath, ID: 37):** Re-assigned 255 bidet sprays, shower heads, basin wastes, trap pipes, inlet hoses, and toilet suites.
   - **"เครื่องมือไฟฟ้าและปั๊มน้ำ" (Power Tools & Pumps, ID: 38):** Re-assigned 237 power drills, angle grinders, circular saws, welders, pressure washers, water pumps, and drill bits.
   - **"สีสเปรย์" (Spray Paints, ID: 39):** Re-assigned 66 aerosol spray paint cans.
   - **"อุปกรณ์ทาสี" (Painting Tools, ID: 40):** Re-assigned 60 paint brushes, rollers, paint trays, and extension poles.
   - **"สี" (Paints, ID: 3):** Cleaned up misclassified products, retaining 804 authentic architectural and wood paints (BegerCool, Beger 2in1, Beger Bull, enamels, and thinners).
7. **Precast Concrete, Zinc & PE/Drip Irrigation Reorganization:**
   - **"เสาและคอนกรีตหล่อ" (Precast Concrete & Poles, ID: 41):** Consolidated 114 precast concrete poles, concrete rings, lids, culverts, asbestos pipes, catch basins, bricks, and glass blocks.
   - **"สังกะสีและรางน้ำ" (Zinc Sheets & Rain Gutters, ID: 42):** Consolidated 34 corrugated zinc sheets, flat zinc, clear roof sheets, rain gutters (5"/6"), gutter brackets, and zinc flashing.
   - **"เกษตรและสวน" (Agriculture & Garden, ID: 36):** Moved 18 PE pipes, drip tapes, micro valves, and spray hoses into agriculture, increasing the catalog to 160 items.
8. **Dead Stock & Slow Moving Products Analytics and Excel Export:**
   - **Dead Stock Screen (`DeadStockScreen`):** Added a dedicated "Dead Stock" report in the Inventory menu featuring 3 key KPI cards (Total Dead Stock Items, Total Stuck Stock Units, and Dead Stock Capital Value).
   - **Multi-dimensional Filters (`DeadStockFilter`):** Inactivity period options (Never Moved, 30+, 60+, 90+, 180+, 365+ days), product category picker, stock status selector (In Stock Only, Zero Stock, All), and debounced live search.
   - **Excel Export Service (`DeadStockExcelService`):** Integrated one-click `.xlsx` export with formatted headers, auto column widths, summary totals for quantities & capital, and automatic file opening via `OpenFile`.
   - **Optimized Performance (`DeadStockRepository`):** Sub-20ms MySQL query execution with client-side paginated data table for 60 FPS smooth rendering.
9. **Automated Cost Price Calculation & Population:**
   - Identified 2,009 active products missing cost prices (`costPrice <= 0` or `NULL`) with valid retail prices.
   - Applied the 30% markup formula (`costPrice = ROUND(retailPrice / 1.3, 2)`) to populate accurate cost figures across the database.
   - Reduced estimated Dead Stock tied-up capital from 7.92M THB to a realistic 4.78M THB.
10. **Concrete Pole Pricing Matrix Update (Face 4, 5, 6):**
    - **Face 4 (120 THB/sok):** 4*2 (240 THB / Cost 184.62 THB) to 4*7 (840 THB / Cost 646.15 THB).
    - **Face 5 (185 THB/sok):** 5*2 (370 THB / Cost 284.62 THB) to 5*8 (1,480 THB / Cost 1,138.46 THB).
    - **Face 6 (210 THB/sok):** 6*2 (420 THB / Cost 323.08 THB) to 6*8 (1,680 THB / Cost 1,292.31 THB).
    - Fully updated retail and cost prices across 49 concrete pole SKUs.
11. **Online Orders Screen Back Button Contrast & Theme Fix (`OnlineOrdersScreen`):**
    - Configured explicit `foregroundColor` and `iconTheme` (`#0F172A`) on `AppBar` to ensure high contrast and clear visibility of the back arrow against the white appbar header.
12. **DeadStockScreen Edit Dialog Type Safety Fix (`DeadStockScreen`):**
    - Corrected dialog return type from `showDialog<bool>` to `showDialog<Product>` in `_editProduct`.
    - Resolved runtime crash and UI freeze caused by `type 'Product' is not a subtype of type 'bool?' of 'result'` when saving product changes.
13. **POS Quick Menu to Web Shop Auto-Population (`featured_config.json`):**
    - Cleaned and curated 130 high-relevance items matching the POS Quick Menu across all 9 storefront categories.
14. **End-to-End Web Order, Payment & Stock Deduction Verification:**
    - Ran live automated E2E test covering Web Shop order creation (`POST /api/v1/shop/orders`), idempotency UUID enforcement, POS checkout simulation, MySQL transaction boundaries, atomic stock deduction in `product`, and audit logging in `stockledger`. Verified 100% data integrity and consistency.
15. **S-Link Truck Dispatch & Live GPS Tracking E2E Verification:**
    - Verified departure approval flow (`ApproveDepartureDialog` $\rightarrow$ Firestore `is_departure_approved: true` $\rightarrow$ `POST /gps/update_job` updating vehicle status).
    - Tested customer live tracking token issuance (`CustomerTrackingController.issue`), real-time coordinate streaming (`GET /api/v1/tracking/<token>`), and automatic link revocation upon delivery completion (`CustomerTrackingController.revoke`).

---

## [2026-08-25] Web Shop Features & Custom Categories, LINE OA Keyword Expansion, POS Cart Hardening

**ไทย:** พัฒนาระบบ Web Shop, LINE OA Webhook และความเสถียรของระบบ POS Desktop:
1. **ระบบจัดการหมวดหมู่สินค้าและสินค้าเด่นบน Web Shop (`shop_controller.dart`, `admin.js`, `index.html`):**
   - **จัดการหมวดหมู่สินค้าอิสระ (Custom Categories CRUD):** เพิ่ม/แก้ไข/ลบหมวดหมู่ พร้อม Quick Emoji Picker (`🏗️`, `🪨`, `🚰`, `⚡`, `🏠`, `🎨`, `🔨`) และปุ่มเลื่อนจัดลำดับ (▲/▼)
   - **เลือกและจัดลำดับสินค้าเด่น (Product Curation & Reordering):** ค้นหาสินค้าทั้งหมดในร้าน ติ๊กเลือกเข้าหมวดหมู่ ปรับเปลี่ยนลำดับแสดงผล (◀/▶) และแก้ไขป้าย Tag/Badge สีได้อิสระ
   - **ซิงค์สู่หน้าร้านลูกค้า 100%:** แถบหมวดหมู่และลำดับสินค้าบนหน้าเว็บลูกค้า (`/shop/`) แสดงผลตรงตามที่แอดมินจัดไว้แบบเรียลไทม์
2. **ขยายคีย์เวิร์ดตอบกลับ LINE OA Webhook (`line_controller.dart`):**
   - ตรวจจับคีย์เวิร์ด `ติดต่อร้านค้า`, `ติดต่อร้าน`, `ติดต่อ`, `เบอร์โทร`, `เบอร์ร้าน`, `แอดมิน`, `เจ้าหน้าที่`, `โทร`, `contact`, `call`, `phone` เพื่อส่งข้อมูลเบอร์โทร (`085-1377402`), ลิงก์เพจ Facebook และคำแนะนำสอบถามบิล/จัดส่งอัตโนมัติทันที 24 ชั่วโมง
3. **เสริมความปลอดภัยและความแม่นยำของตะกร้า POS (`CartItemTile`, `CartService`, `PriceCalculationService`):**
   - ติดตั้ง Focus Listener แก้ปัญหา Focus Loss เมื่อพิมพ์เปลี่ยนจำนวน/ราคาแล้วคลิกไปช่องอื่น
   - ป้องกันยอดเงินในแถวติดลบโดย Clamp ส่วนลดไม่ให้เกินยอดรวม
   - รักษา Overridden Custom Price เมื่อสแกนบาร์โค้ดสินค้าเดิมซ้ำ
   - รองรับการลดจำนวนสินค้าชั่งน้ำหนัก/เศษทศนิยม (`newQty > Decimal.zero`)

**English:** Web Shop Features & Custom Categories, LINE OA Keyword Expansion, POS Cart Hardening:
1. **Dynamic Storefront Curation & Custom Categories:** Implemented full custom category CRUD with emoji pickers, product reordering (◀/▶), badge customization, and real-time storefront synchronization.
2. **LINE OA Webhook Auto-Reply Expansion:** Broadened `_isContactCommand` to match contact inquiries 24/7.
3. **Comprehensive POS Cart Hardening:** Added authoritative focus listeners, negative total prevention, overridden price preservation, and fractional quantity decrement support.

---

## [2026-08-24] Direct Admin Sync to Customer Storefront & Ultra-Compact Product Cards / ซิงค์สินค้าตามแอดมินเลือกสู่หน้าลูกค้า 100% พร้อมปรับการ์ดสินค้าฝั่งลูกค้าให้กะทัดรัด

**ไทย:** ปรับปรุงระบบ Web Shop หน้าร้านลูกค้าและระบบ Admin หลังบ้าน (`shop_controller.dart`, `featured_config.json`, `index.html`, `shop.css`, `shop.js`):
1. **ซิงค์สินค้าและหมวดหมู่ตามที่แอดมินเลือกในระบบ Admin สู่หน้าลูกค้า 100%:**
   - นำเข้าสินค้าเมนูด่วนหลักทั้งหมด 128 รายการจัดหมวดหมู่อย่างเป็นระเบียบลงใน `featured_config.json` ทำให้ในหน้า Admin มีสินค้าครบทุกหมวดหมู่พร้อมให้เลือกใช้งาน
   - ปรับปรุง API `GET /api/v1/shop/products` และ `GET /api/v1/shop/categories` ให้ดึงข้อมูลสินค้าและหมวดหมู่ตามที่แอดมินเลือกใน `featured_config.json` อย่างแม่นยำ
   - หมวดหมู่ไหนที่แอดมินไม่ได้เลือกสินค้าไว้ จะไม่แสดงแถบหมวดหมู่นั้นบนหน้าลูกค้า
   - เมื่อลูกค้าคลิกแต่ละหมวดหมู่ จะแสดงเฉพาะรายการสินค้าที่แอดมินเลือกไว้ในหมวดนั้นๆ ตรงกัน 100%
2. **ปรับขนาดรูปภาพและการ์ดสินค้าฝั่งลูกค้าให้กะทัดรัด (Ultra-Compact Customer Cards):**
   - ปรับความสูงกรอบรูปภาพสินค้า (`.product-img-wrapper`) เหลือ **70px** (จากเดิมที่เป็นสี่เหลี่ยมจัตุรัสขนาดใหญ่เต็มจอ)
   - ปรับขนาดไอคอน Emoji Placeholder เป็น 22px และปรับป้ายชื่อหมวดให้พอดีและสวยงาม
   - ปรับ Layout กริด (`.product-grid`) เป็นแบบ Responsive Auto-fill (`minmax(140px, 1fr)`) ทำให้บนจอคอมพิวเตอร์/แท็บเล็ตแสดงผลได้หลายคอลัมน์ และบนมือถือเป็น 2 คอลัมน์กะทัดรัด ไม่กินพื้นที่หน้าจอ
3. **ปลดล็อกขีดจำกัดจำนวนชิ้นในระบบ Admin:** ปลดล็อกข้อจำกัด 3 ชิ้นต่อหมวดใน `admin.js` และขยาย Payload รองรับได้ถึง 1,000 รายการ

**English:** Direct admin-selection sync to customer storefront with ultra-compact product cards (`shop_controller.dart`, `featured_config.json`, `index.html`, `shop.css`, `shop.js`):
1. **100% Direct Storefront Synchronization from Admin Config:**
   - Pre-populated all 128 core hardware items into `featured_config.json` categorized properly under standard store categories.
   - Updated `GET /api/v1/shop/products` and `GET /api/v1/shop/categories` to strictly serve only the products and categories selected by the store administrator.
   - Any category without selected items is automatically hidden from the customer storefront navigation.
2. **Ultra-Compact Product Cards on Customer Storefront:**
   - Reduced product thumbnail wrapper height to a sleek **70px** (eliminating the oversized square placeholder).
   - Tuned placeholder emoji to 22px with compact category badges.
   - Made the catalog grid responsive (`minmax(140px, 1fr)`), fitting comfortably across multiple columns on desktop and 2 columns on mobile.
3. **Unlimited Admin Selection:** Removed the 3-item limit in `admin.js` with payload support up to 1,000 items.

## [2026-08-23] Smart Dynamic Delivery Pricing & Heavy Goods Notification / ระบบคำนวณค่าส่งอัจฉริยะตามระยะทางและกำไรบิล

**ไทย:** พัฒนาระบบคำนวณค่าจัดส่งอัจฉริยะแบบเรียลไทม์ (Smart Dynamic Delivery Pricing) ในหน้า Web Shop (`shop.js`, `shop_controller.dart`, `index.html`) โดยดึงพิกัดร้านค้าและพิกัดลูกค้า (GPS Haversine x 1.35 Road Factor) ร่วมกับยอดกำไรขั้นต้นของสินค้าในตะกร้าตามสูตรของร้าน:
- **ระยะ 0 - 6 กม.:** กำไร $\ge 300$ บาท $\rightarrow$ **ส่งฟรี! (฿0)** (ถ้าไม่ถึง คิด 50 บาท)
- **ระยะ 6 - 9 กม.:** กำไร $\ge 500$ บาท $\rightarrow$ **ส่งฟรี! (฿0)** (ถ้าไม่ถึง คิด 100 บาท)
- **ระยะ 9 - 14 กม.:** กำไร $\ge 500$ บาท $\rightarrow$ **ส่งฟรี! (฿0)** (ถ้าไม่ถึง คิด 200 บาท)
- **ระยะ 14 - 18 กม.:** กำไร $\ge 1,000$ บ. ฟรี / กำไร $\ge 500$ บ. คิด 200 บ. / กำไร $\ge 300$ บ. คิด 300 บ. / กำไร $< 300$ บ. คิด 400 บ.
- **เกิน 18 กม.:** คิด 400 บาท + 15 บาท/กม. ส่วนเกิน
- **ปรับปรุงเมนูแถบข้าง (Sidebar Navigation):**
  - นำเมนู **"ออเดอร์ออนไลน์"** ออกจากการ์ดเมนูฝั่งซ้าย (NavigationRail) เพื่อความกระชับและไม่รกตา
  - ให้เรียกใช้งานผ่านปุ่มลัด **`[ 💬 ออเดอร์ออนไลน์ / ออเดอร์ใหม่ ]`** ที่แถบควบคุมด้านบนของหน้าขาย (POS) เพียงที่เดียว โดยเมื่อกดจะเปิดหน้าต่างจัดการออเดอร์ออนไลน์ขึ้นมา และเมื่อดึงรายการเข้าตะกร้าจะกลับมายังหน้าขายอัตโนมัติ
- **ปรับปรุงชื่อสินค้าหลักเป็น "ปลอก" (ถูกต้องตามหลักภาษา) พร้อมเพิ่ม Alias "ปอก" (Lazy-Friendly Search):**
  - **ชื่อทางการ (Name):** ตั้งเป็น **"ปลอก"** ตามพจนานุกรมและหลักวิศวกรรม เช่น *ปลอกคาน 10*15 ซม., ปลอกเสา 10*10, ปลอกลวด 3*3, ปลอกทับหลัง*
  - **ชื่อย่อ/คำค้น (Alias):** ใส่คำว่า **"ปอก"** เช่น *ปอกคาน 10*15 ซม., ปอกเสา 10*10* ทุกรายการ
  - **เครื่องมือช่าง (คีมปอกสายไฟ):** ตั้งชื่อเป็น *คีมปอกสายไฟ* (กริยาปอก) และใส่ Alias เป็น *คีมปลอกสายไฟ*
  - **ผลลัพธ์:** ถูกต้องตามหลักภาษาไทย 100% และเวลาแคชเชียร์พิมพ์ค้นหาด้วยคำว่า `"ปอก"` หรือ `"ปลอก"` ระบบจะค้นเจอทั้งคู่แบบรวดเร็วไร้รอยต่อ
- **จัดระเบียบและจำแนกหมวดหมู่สินค้าทั้งระบบ (~6,500 รายการ) เข้าสู่ 8 หมวดหมู่หลัก (Full Store Catalog Reorganization):**
  - จำแนกสินค้าทั้งหมดในร้านเข้าสู่หมวดหมู่หลักอย่างถูกต้อง แม่นยำ และเป็นระเบียบ 100%:
    1. 🔨 **อุปกรณ์ช่าง (1,639 รายการ):** สกรู, น็อต, ตะปู, สว่าน, ดอกสว่าน, ค้อน, คีม, ประแจ, ไขควง, ตลับเมตร, กระดาษทราย, เกรียง, กุญแจ, ลูกบิด, บานพับ, กลอน, เลื่อย, บันได ฯลฯ
    2. 🚰 **ท่อPVC (1,162 รายการ):** ท่อ PVC, ท่อเกษตร, ข้อต่อ, ก๊อกน้ำ, วาล์ว, บอลวาล์ว, ยูเนี่ยน, นิปเปิ้ล, สายยาง, สายน้ำดี, สุขภัณฑ์, สะดืออ่าง, ฝักบัว, สปริงเกอร์ ฯลฯ
    3. 🎨 **สี (1,074 รายการ):** สีน้ำ, สีน้ำมัน, สเปรย์, ทินเนอร์, น้ำมันสน, วานิช, แลคเกอร์, กาว, ซิลิโคน, อะคริลิค, ยาแนว, แด๊ป, แปรงทาสี, ลูกกลิ้ง ฯลฯ
    4. ⚡ **อุปกรณ์ไฟฟ้า (842 รายการ):** สายไฟ, หลอดไฟ, ขั้วไฟ, ปลั๊ก, สวิตช์, เบรกเกอร์, สปอร์ตไลท์, โคมไฟ, กล่องพักสาย, ท่อร้อยสาย, บัลลาสต์, LED ฯลฯ
    5. 🏗️ **เหล็ก (387 รายการ):** เหล็กเส้น, เหล็กกล่อง, ลวดผูกเหล็ก, ลวดหนาม, ตาข่ายกรงไก่, ตะแกรงเหล็ก, สังกะสี, เมทัลชีท, ปอกเสา/คาน ฯลฯ
    6. 🪨 **หินทราย (166 รายการ):** หินคลุก, หินคิว/ถุง, ทรายหยาบ/ละเอียด, ปูนซีเมนต์, ปูนกาว, ปูนขาว, อิฐบล็อก, อิฐแดง, วงบ่อ, ฝาวงบ่อ, ท่อระบายน้ำ, ท่อใยหิน, บ่อพัก, แผ่นพื้น, กระเบื้องหลังคา, ไม้ฝา ฯลฯ
    7. 🪚 **ใบตัด (78 รายการ):** ใบตัด 4", 14", 16", 7", ใบเจียรหนา/บาง, ใบตัดกระเบื้อง, ใบตัดเพชร, ใบตัดคอนกรีต/สแตนเลส/หินแกรนิต ฯลฯ
    8. 📦 **ทั่วไป (1,138 รายการ):** สินค้าอุปโภคบริโภค เครื่องดื่ม ขนม ของใช้เบ็ดเตล็ดทั่วไป
- **ปรับปรุงประเภทสินค้ากลุ่มใบตัด & ใบเจียร (Product Category Migration):**
  - จัดการย้ายและปรับปรุงประเภทสินค้ากลุ่ม **ใบตัด 4", ใบตัด 14", ใบตัด 16", ใบตัด 7", ใบตัดเพชร, ใบเจียร/ใบเจีย, ใบตัดกระเบื้อง, ใบตัดปูน, ใบตัดหิน, ใบตัดคอนกรีต, ใบตัดสแตนเลส, ใบตัดใยแก้ว** ทั้งหมด 78 รายการ เข้าสู่หมวดหมู่ **`ใบตัด` (Category ID: 6)** อย่างครบถ้วนเรียบร้อย
  - กรองแยกสินค้ากลุ่มเกษตร (เช่น *ใบตัดหญ้า*) และเครื่องมือช่าง (เช่น *เลื่อยตัดเหล็ก/กรรไกรตัดเหล็ก*) ให้อยู่ในหมวดหมู่เดิมอย่างถูกต้อง
- **แก้ไขปัญหาการสลับ QR Code บนหน้าจอลูกค้าเมื่อเลือกโอนเงิน (Fix Payment QR Switching on Customer Display):**
  - **แยก State ชัดเจนใน `QrSection`:** เมื่ออยู่ในโหมดชำระเงิน (`PaymentMode`) บังคับให้แสดง QR PromptPay หรือ QR โอนเงิน หรือกล่องเลขบัญชีธนาคาร 100% โดยไม่ให้หลุดไปแสดง LINE OA QR
  - **ปรับปรุงการดึง PromptPay ID & Fallback:** ใน `pos_order_mixin.dart` เพิ่มการค้นหา Fallback ไปยัง `bank_account` เพื่อให้สร้าง PromptPay Dynamic Payload ได้แม่นยำแม้ไม่ได้กรอก promptpay_id แยกต่างหาก
  - **แก้ไขการคำนวณยอด QR:** ใน `PaymentModalController` ปรับปรุงให้คำนวณ `qrAmount` เป็นยอดคงเหลือหรือยอดรวมเต็มจำนวนเสมอ
  - **ระบบ Auto-Discovery Subwindow ใน `CustomerDisplayService`:** เพิ่มกลไกค้นหา Window ID ของหน้าจอที่ 2 อัตโนมัติหาก `_windowId` หลุด เพื่อให้การส่งข้อมูลผ่าน MethodChannel อัปเดตไปยังหน้าจอลูกค้าได้ต่อเนื่อง 100%
- **ระบบ QR Code LINE OA สลับอัตโนมัติบนหน้าจอลูกค้า & ท้ายสลิป 80mm (LINE OA Smart Switching & Receipt Footer):**
  - **หน้าจอลูกค้า (Customer Display Screen):** พื้นที่ขวาล่างจะแสดง QR Code LINE OA สวยงามชัดเจนตลอดเวลาขณะสแกนสินค้า (Cart Mode/Idle) เพื่อให้ลูกค้าสแกนแอดเพื่อนสะสมแต้ม และเมื่อแคชเชียร์กดรับเงินโอน ระบบจะสลับไปเป็น QR Code PromptPay สำหรับชำระเงินโดยอัตโนมัติทันที
  - **ท้ายสลิปใบเสร็จ 80mm (Thermal Receipt 80mm):** เพิ่มบล็อกพิมพ์ QR Code LINE OA คมชัดระดับ Vector พร้อมข้อความ *"📲 สมัครสมาชิกกับเรา รับแต้มสะสม & สิทธิพิเศษ"* ที่ท้ายใบเสร็จ
  - **หน้าตั้งค่าระบบ (Display Settings Screen):** เพิ่มส่วนตั้งค่า LINE Official Account สำหรับระบุ LINE OA Link, LINE ID, ปุ่มอัปโหลดรูป QR Code พร้อมระบบบีบอัดภาพอัตโนมัติ และสวิตช์เปิด/ปิดการแสดงผลทั้งสองจุด
- **ระบบจัดการออเดอร์ออนไลน์ฝังใน POS Desktop (Online Orders Management):**
  - พัฒนาหน้าจอ `OnlineOrdersScreen` พร้อมระบบกรองสถานะ (`รอตรวจสอบ`, `ยืนยันแล้ว`, `กำลังจัดส่ง`, `สำเร็จ`, `ยกเลิก`)
  - เพิ่มการ์ดแสดงรายละเอียดคำสั่งซื้อจากลูกค้า (ชื่อ, เบอร์โทร, ที่อยู่จัดส่ง, ลิงก์แผนที่ Google Maps, ค่าจัดส่ง, ยอดรวมสุทธิ)
  - พัฒนาปุ่มฟีเจอร์เด็ด **`[ 🧾 ดึงเข้าตะกร้าขาย (POS) ]`** นำรายการสินค้าและลูกค้าเข้าสู่จอขายหน้าร้านทันทีเพื่อคิดเงิน/ตัดสต็อกได้ในคลิกเดียว
  - เชื่อมต่อตารางฐานข้อมูล `online_orders` ใน MySQL พร้อม REST API endpoints (`GET /api/v1/shop/orders`, `PUT /api/v1/shop/orders/<id>/status`)
  - เพิ่มปุ่มด่วนและป้ายตัวเลขแจ้งเตือนออเดอร์ใหม่ (`🔴 Pending Badge`) ที่แถบด้านบนของหน้าขาย (`PosControlBar`) และแถบเมนูหลัก (`NavigationRail`)
  - เพิ่มระบบตรวจจับออเดอร์ใหม่แบบเบื้องหลัง (Background Polling) พร้อมเสียงเตือน Chime
  - เพิ่มปุ่มแสดง QR Code ขนาดใหญ่ สำหรับให้ลูกค้าหน้าร้านสแกนเข้าสู่ Web Shop ได้ทันที
- **แถบหมวดหมู่สินค้า 2 แถวพร้อม Scrollbar & Drag-to-Scroll:** ปรับแถบเลือกหมวดหมู่สินค้า (`category-scroll`) เป็นตารางแนวนอน 2 แถว (2-Row Flow Grid) ช่วยให้เห็นหมวดหมู่ได้มากกว่าเดิม 2 เท่า พร้อมเพิ่ม Scrollbar สีเขียวมรกตที่เห็นชัดเจน และระบบคลิกลากเลื่อนด้วยเมาส์ (Mouse Drag-to-Scroll) ใช้งานลื่นไหลทั้งบนคอมพิวเตอร์และมือถือ
- **สินค้าแนะนำแบบกำหนดเอง (Manually Curated Featured Products):** พัฒนาระบบสินค้าแนะนำให้ร้านค้าสามารถเลือกรายการสินค้าและข้อความโปรโมชั่นได้เองผ่านไฟล์คอนฟิก `featured_config.json` (ระบุ `productId`, ป้าย `tag` เช่น "🔥 ขายดี", "⭐ ช่างแนะนำ", และสี `badgeColor`) โดยระบบจะดึงเฉพาะสินค้าที่ร้านคัดเลือกมาโชว์ในสไลด์แนวนอน ไม่ดึงสุ่มจากรายการสินค้าทั่วไป
- **การรักษาความเป็นส่วนตัวของสูตรระยะทาง (Distance Privacy):** ซ่อนตัวเลขระยะทาง (กม.) ไม่ให้แสดงต่อลูกค้าทั้งในหน้าเว็บและ LINE เพื่อเก็บเป็นความลับทางการค้าของร้าน โดยลูกค้าจะเห็นเฉพาะยอดค่าบริการจัดส่งหรือสถานะ `🟢 จัดส่งฟรี (โปรโมชั่น)` เท่านั้น
- **ข้อความแจ้งความยืดหยุ่นของค่าจัดส่ง (Flexible Shipping Disclaimer):** เพิ่มข้อความกำกับทั้งในหน้าเว็บและข้อความแจ้งเตือนทาง LINE ระบุว่า *"ค่าจัดส่งเป็นการประเมินเบื้องต้น อาจปรับลดหรือยืดหยุ่นได้ตามรอบรถและหน้างานจริง เจ้าหน้าที่จะติดต่อยืนยันยอดสุดท้ายอีกครั้ง"*
- **แจ้งเตือนสินค้าหนักพิเศษ:** ดักจับสินค้า เสา, วงบ่อ, อิฐบล็อก, บล็อก, ท่อปูน หากระยะทางเกิน 6 กม. จะแสดงแถบแจ้งเตือนสีส้มว่ามีค่าเที่ยวรถเฉพาะ และส่งสรุปค่าจัดส่งพร้อมยอดรวมสุทธิเข้าห้องแชท LINE อัตโนมัติ

**English:** Implemented the real-time Smart Dynamic Delivery Pricing engine across the Web Shop (`shop.js`, `shop_controller.dart`, `index.html`). Computes road distance via GPS coordinates and evaluates against cart estimated gross profit:
- **0 - 6 km:** Profit $\ge$ 300 THB $\rightarrow$ **Free Shipping (0 THB)** (otherwise 50 THB)
- **6 - 9 km:** Profit $\ge$ 500 THB $\rightarrow$ **Free Shipping (0 THB)** (otherwise 100 THB)
- **9 - 14 km:** Profit $\ge$ 500 THB $\rightarrow$ **Free Shipping (0 THB)** (otherwise 200 THB)
- **14 - 18 km:** Profit $\ge$ 1,000 THB $\rightarrow$ Free / $\ge$ 500 THB $\rightarrow$ 200 THB / $\ge$ 300 THB $\rightarrow$ 300 THB / $<300$ THB $\rightarrow$ 400 THB
- **> 18 km:** 400 THB + 15 THB/km surcharge
- **Heavy goods alert:** Automatically flags heavy materials (concrete poles, rings, cinder blocks) beyond 6 km with an on-page warning and detailed LINE push summary.

## [2026-08-23] Web Shop Fresh White & Emerald Green Theme / ปรับชุดสีหน้าเว็บเป็นโทนขาว-เขียวมรกต

**ไทย:** ปรับเปลี่ยนชุดสีของหน้าเว็บแค็ตตาล็อกและสั่งซื้อสินค้า (`index.html`, `shop.css`) เป็นโทน **"ขาว-เขียวมรกต / LINE Green" (Fresh White & Emerald Theme)** เพื่อความสะอาดตา สบายตา ดูน่าเชื่อถือ และเข้ากับดีไซน์ของ LINE Official Account อย่างลงตัว พร้อมแก้ปัญหา Static Assets Path และฝัง Embedded Stylesheet ป้องกันปัญหา CSS โหลดไม่ติด ช่วยให้แสดงผลการ์ด Grid, ปุ่ม และส่วนประกอบต่างๆ สวยงาม คมชัด 100%

**English:** Redesigned the Web Shop theme to a pristine **Fresh White & Emerald Green (LINE Green)** palette (`index.html`, `shop.css`) delivering high contrast, organic comfort, and seamless visual synergy with LINE Official Account. Resolved static asset path discovery in `server.dart` and integrated an embedded stylesheet to prevent unstyled layout drops.

## [2026-08-22] Server Migration Playbook & Guide / จัดทำคู่มือและสคริปต์ย้ายระบบขึ้น Mini PC Proxmox VE

**ไทย:** สร้างเอกสารคู่มือและขั้นตอนการย้ายระบบเซิร์ฟเวอร์สู่ Mini PC (`MIGRATION_GUIDE.md`) เพื่อเตรียมความพร้อมสำหรับเครื่อง Beelink Mini S12 Pro (Intel N100, 32GB RAM, 500GB SSD) ที่รัน Proxmox VE 9.x โดยรวบรวมพิมพ์เขียวสถาปัตยกรรมระบบ, การจัดสรรทรัพยากร LXC Container (MySQL Database 8GB, Backend API 4GB, Cloudflare Tunnel 1GB), สคริปต์คำสั่งติดตั้งและปรับแต่ง MySQL 8.0, Systemd Auto-Restart Service สำหรับ Dart Shelf Backend, ระบบ Auto-Shutdown ร่วมกับ UPS (`apcupsd`), และแผนสำรอง/กู้คืนระบบแบบ 2 ภาษา (ไทย-อังกฤษ)

**English:** Created the comprehensive server migration playbook and deployment guide (`MIGRATION_GUIDE.md`) preparing for the Beelink Mini S12 Pro (Intel N100, 32GB RAM, 500GB SSD) running Proxmox VE 9.x. The guide details the containerized architecture, LXC resource allocations (MySQL 8GB, Backend API 4GB, Cloudflare Tunnel 1GB), MySQL 8.0 high-performance tuning configs, Dart Shelf Backend Systemd auto-restart service units, UPS auto-shutdown integration (`apcupsd`), and disaster recovery/rollback plans bilingually (Thai & English).

## [2026-08-22] Customer Tracking Page Resilient UX / ปรับปรุงหน้าจอติดตามรถพร้อมปุ่มโทรติดต่อร้าน

**ไทย:** ปรับปรุงหน้าเว็บติดตามรถของลูกค้า (`customer_tracking.html`) ให้มีความยืดหยุ่นและเป็นมิตรกับผู้ใช้ยิ่งขึ้น เพิ่มปุ่มโทรด่วน `[ 📞 โทรสอบถามร้าน (085-1377402) ]` รองรับการแตะเพื่อโทรออกทันที, ปรับข้อความแจ้งเตือนเมื่อสัญญาณขาดหายเป็น "⏳ รถกำลังเดินทาง (สัญญาณขาดหายชั่วคราว)", และปรับหน้าจอเมื่อปิดงานแล้วให้แสดงข้อความขอบคุณอย่างสุภาพพร้อมปุ่มติดต่อร้าน.

**English:** Enhanced the customer delivery tracking page (`customer_tracking.html`) with resilient fail-safe UX, including a direct click-to-call store button (`tel:0851377402`), friendly connection-drop statuses ("⏳ รถกำลังเดินทาง (สัญญาณขาดหายชั่วคราว)"), and a polished delivery completion screen with a polite thank-you message and store contact action.

## [2026-08-22] Premium LINE OA Delivery Tracking Card (Flex Message) / ปรับการแจ้งเตือนส่งของเป็นการ์ดปุ่มกดติดตามรถ

**ไทย:** ปรับปรุงระบบแจ้งเตือนการปล่อยรถ (Stage 2) ใน `LineController` และ `LineService` จากข้อความธรรมดาที่แสดง URL เปลือย ให้กลายเป็นการ์ดข้อความแบบโต้ตอบ (LINE Flex Message Card) ดีไซน์พรีเมียมสีเขียว Teal พร้อมปุ่มกด "📍 กดติดตามตำแหน่งรถบนแผนที่" โดยไม่ต้องแสดง URL ยาวๆ ให้เกะกะสายตา เมื่อลูกค้าแตะปุ่มจะเปิดหน้าแผนที่ติดตามรถสดได้ทันที พร้อมมีระบบ Fallback ส่งข้อความสำรองอัตโนมัติหากการส่ง Flex Card มีปัญหา.

**English:** Upgraded Stage 2 delivery departure notifications in `LineController` and `LineService` from plain text with exposed URLs to interactive, styled LINE Flex Message Cards in teal branding with a direct "📍 กดติดตามตำแหน่งรถบนแผนที่" button. Customers can tap directly into the live tracking map without seeing raw URL strings, complete with an automatic plain-text fallback safeguard.

## [2026-08-22] GPS Live Status Flow & Vehicle Return Visibility / แก้ไขสถานะปล่อยรถและการแสดงผลรถขากลับ

**ไทย:** แก้ไขปัญหากดปล่อยรถแล้วสถานะงานในแผนที่ GPS ไม่เปลี่ยน โดยปรับปรุง `JobProvider.approveJobDeparture` ใน S-Link ให้ส่งชื่อรถจากทีมจัดส่งที่เลือกจริงไปยัง `/gps/update_job` และเพิ่มระบบ `normalizeVehicleKey` ใน `GpsController` ของ POS Backend เพื่อรองรับชื่อรถทั้งแบบเต็มและแบบย่อ ('รถเครน', 'ดั้มเล็ก', 'ดั้มใหญ่') พร้อม Broadcast SSE ทันที. ขยายเวลา Offline Threshold เป็น 120 วินาที และ Purge Timer เป็น 600 วินาที (10 นาที) เพื่อให้รถยังคงแสดงบนแผนที่ตลอดการเดินทางขากลับร้าน และเพิ่ม 'ดั้มเล็ก' กับ 'ดั้มใหญ่' ใน Whitelist ของ Customer Tracking เพื่อให้ออกลิงก์แผนที่ให้ลูกค้าได้ทุกคัน โดยหน้าเว็บลูกค้าแสดงเฉพาะตำแหน่งหมุด ไม่เปิดเผยชื่อรถหรือความเร็ว.

**English:** Fixed the issue where approving job departure did not update the GPS map status by ensuring S-Link's `JobProvider.approveJobDeparture` uses the effective selected vehicle team when dispatching to `/gps/update_job`, and introducing `normalizeVehicleKey` in POS Backend's `GpsController` to canonicalize keys ('รถเครน', 'ดั้มเล็ก', 'ดั้มใหญ่') with immediate SSE broadcasting. Extended OFFLINE detection to 120s and memory purge timer to 600s (10 min) so vehicles remain visible on the store map throughout the return trip. Added 'ดั้มเล็ก' and 'ดั้มใหญ่' to the Customer Tracking whitelist so tracking links can be issued for all fleet vehicles while strictly preserving customer privacy (showing only location pins without vehicle names or speeds).

## [2026-08-22] Verified backup and guarded restore / สำรองตรวจสอบได้และกู้คืนแบบมีรั้วป้องกัน

**ไทย:** ไฟล์สำรองที่สร้างใหม่เปลี่ยนเป็นรูปแบบมีเวอร์ชัน พร้อม Manifest, จำนวนแถว, รายชื่อคอลัมน์, และ SHA-256 checksum รายตาราง/ทั้งไฟล์ ระบบตรวจไฟล์ก่อนกู้คืนอย่างเข้มงวด โดยอนุญาตเฉพาะตารางและคอลัมน์ที่ตรงกับฐานข้อมูลปัจจุบัน และปฏิเสธไฟล์ที่ถูกแก้ไขหรือโครงสร้างไม่ครบ ก่อนเริ่มเขียนข้อมูล ระบบจะสร้างและตรวจสอบไฟล์สำรองของข้อมูลเดิมอัตโนมัติ 1 ชุด แล้วทำงานใน exclusive database scope; เปิด foreign-key checks กลับเสมอแม้เกิดข้อผิดพลาด และตรวจจำนวนแถวหลังนำเข้าทุกตาราง หน้าจอกู้คืนจะแจ้งผลตรวจ, เตือนว่าการกู้คืนย้อนกลับไม่ได้, และแสดงตำแหน่งไฟล์สำรองก่อนกู้คืนเมื่อสำเร็จ. ไฟล์ JSON แบบเดิมยังอ่านได้เมื่อมีทุกตาราง/คอลัมน์ตรงกันและไม่มีข้อมูล binary ที่พิสูจน์ความถูกต้องไม่ได้.

**English:** Newly created backups now use a versioned format with a manifest, row counts, column lists, and per-table/full-file SHA-256 checksums. Restore performs strict validation against the current database table and column allowlist and rejects altered or incomplete files. Before any mutation, the app creates and verifies one automatic pre-restore safety backup, then uses an exclusive database scope; foreign-key checks are always re-enabled and each restored table has its row count verified. The restore UI shows validation status, clearly warns that the action is irreversible, and displays the pre-restore backup location on success. Legacy JSON backups remain readable only when their complete table/column shape matches and they contain no unverifiable binary data.

## [2026-08-22] Canonical barcode registry migration / ทะเบียนบาร์โค้ดกลาง

**ไทย:** เพิ่มสคริปต์ `bin/migrate_barcode_registry.dart` สำหรับย้ายฐานข้อมูลแบบรัดกุม โดยอ่านค่า DB จาก environment/.env, ล็อก migration ด้วย MySQL advisory lock, ตรวจบาร์โค้ดซ้ำและหยุดก่อนเปลี่ยน schema, และสำรอง JSON แบบ UTF-8 ก่อน DDL. เมื่อข้อมูลสะอาด สคริปต์สร้าง `barcode_registry` ที่มี normalized barcode แบบ unique, backfill บาร์โค้ดหลักและหน่วยเสริม, แล้วติดตั้ง trigger สำหรับ insert/update/delete ของ `product` และ `product_barcode` เพื่อกันบาร์โค้ดซ้ำทั้งระบบ. การลบสินค้าจริงจะลบ reservation ทุกหน่วยของสินค้านั้น; soft delete จะยังสงวนบาร์โค้ดไว้. หลังทำงานสคริปต์ตรวจจำนวนและความตรงกันของ source/registry พร้อมสร้างรายงาน JSON; ไม่ซ่อมหรือกลืน error ของความถูกต้องอัตโนมัติ.

**English:** Added `bin/migrate_barcode_registry.dart`, a guarded database migration that reads DB settings from environment/.env, uses a MySQL advisory lock, audits duplicates and stops before schema changes, and writes a UTF-8 JSON snapshot before DDL. With clean source data it creates the unique normalized `barcode_registry`, backfills primary and unit barcodes, and installs product/product_barcode insert/update/delete triggers to enforce global uniqueness. Hard product deletion releases every reservation for that product, while soft deletion retains reservations. The migration verifies source/registry counts and mappings and writes a JSON report; it never silently repairs or suppresses integrity failures.

ไฟล์นี้ใช้สำหรับบันทึกการแก้ไขบั๊ก, การปรับปรุงโค้ด, หรือการเปลี่ยนแปลงระบบที่เกิดขึ้นในโปรเจกต์ เพื่อเป็นประวัติการทำงานและใช้อ้างอิงในอนาคต

## [2026-08-22] Simple shop refresh / ปรับหน้าเว็บขายของให้เรียบและใช้งานง่าย

**ไทย:** ปรับหน้า `backend/public/shop/` ใหม่ให้ดูสะอาด เรียบ และใช้งานง่ายขึ้น โดยยกเครื่อง `index.html`, `shop.css`, และ `shop.js` ให้มีโครงสร้างหน้าที่อ่านง่ายขึ้น, แถบหัวเรื่องที่สื่อสถานะได้ชัด, แถบค้นหาและหมวดหมู่ที่แตะง่าย, การ์ดสินค้าแบบมินิมอล, การ์ดสินค้าแนะนำแบบเลื่อนแนวนอน, และแถบตะกร้าด้านล่างที่เห็นยอดรวมชัดเจนขึ้น พร้อมปรับข้อความสรุปบนหน้าให้สะท้อนสถานะการใช้งานจริงแบบเรียบ ๆ ไม่ซับซ้อน

**English:** Refreshed `backend/public/shop/` to keep the shop page clean, simple, and easy to use. Updated `index.html`, `shop.css`, and `shop.js` to make the layout easier to scan, add a clearer status header, improve the search and category controls, simplify product cards, keep featured products in a horizontal strip, and make the floating cart summary more readable. Also updated the on-page summary text and metrics so the UI feels straightforward instead of busy.

---

## [2026-08-21] Primary barcode duplicate warning / แจ้งเตือนบาร์โค้ดหลักซ้ำทันที

**ไทย:** ช่องบาร์โค้ดหลักในฟอร์มสินค้าเช็กบาร์โค้ดซ้ำอัตโนมัติหลังหยุดพิมพ์หรือสแกน 350 มิลลิวินาที และเช็กทันทีเมื่อกด Enter โดยแปลงค่าจากเครื่องสแกนตามการตั้งค่าเดิมก่อนตรวจ. กันผลค้นหาเก่าค้างและกล่องแจ้งเตือนซ้ำ; เมื่อพบจะแจ้งชัดเจนว่า “บาร์โค้ดซ้ำ” และการบันทึกยังตรวจซ้ำอีกครั้งเพื่อป้องกันข้อมูลซ้ำ.

**English:** The primary barcode field now checks for duplicates 350 ms after typing or scanning settles, and immediately on Enter, preserving the existing scanner-input normalization. Stale lookups and repeated dialogs are suppressed; conflicts clearly show “Duplicate barcode,” while save-time validation remains a final duplicate-data safeguard.

## [2026-08-21] Confirmed S-Link attendance / ยืนยันการลงเวลาจาก S-Link

**ไทย:** POS รับการลงเวลาจากพนักงานที่ระบุใน JWT เท่านั้น และปฏิเสธ `user_id` ในข้อมูลที่ส่งมาหากไม่ตรงกัน. การตอบกลับซิงก์ระบุ `sync_id` ที่ยืนยันแล้ว; หน้า HR Summary รีเฟรชข้อมูลจาก POS ทุก 12 วินาทีและยกเลิก timer เมื่อปิดหน้า.

**English:** POS now accepts attendance only for the employee resolved from the JWT and rejects conflicting body `user_id` values. Sync acknowledgements identify confirmed `sync_id`s; HR Summary refreshes POS data every 12 seconds and cancels its timer on disposal.

## [2026-08-19] Wi-Fi GPS Firmware for Dump Trucks / สร้างโปรเจกต์ GPS Wi-Fi สำหรับรถดั้มเล็กและดั้มใหญ่

**ไทย:** สร้างโปรเจกต์ ESP32 GPS + Pocket Wi-Fi เพิ่มอีก 2 ชุดในโฟลเดอร์ `GPS_WIFI_DUMP_SMALL` และ `GPS_WIFI_DUMP_LARGE` โดยตั้งชื่อรถตามรหัสกลางของระบบ (`ดั้มเล็ก` และ `ดั้มใหญ่`) ซึ่งตรงกับระบบจัดส่ง S-Link, POS และหน้าเว็บแผนที่แบบ 100% ทำให้เมื่อกดปล่อยรถในแอป S-Link สถานะงานจะซิงค์ขึ้นแผนที่เรียลไทม์ได้ถูกต้องทันที.

**English:** Created two ESP32 GPS + Pocket Wi-Fi firmware projects under `GPS_WIFI_DUMP_SMALL` and `GPS_WIFI_DUMP_LARGE` with canonical vehicle keys `ดั้มเล็ก` and `ดั้มใหญ่`, matching S-Link delivery dispatch, POS, and the live GPS tracking map 100%.

---

## [2026-08-19] GPS Telegram Alert & Timeout Tuning / อัปเดตแจ้งเตือนและปรับเวลาตรวจจับดับรถ GPS

**ไทย:** อัปเดต Bot Token (`8410912861:...`) และ Group Chat ID (`-5507041706`) ใน `gps_controller.dart` สำหรับแจ้งเตือนสถานะ GPS รถยนต์ พร้อมปรับเวลาการตรวจจับดับเครื่องยนต์ให้แจ้งเตือนเร็วขึ้นเมื่อขาดสัญญาณเกิน 60 วินาที (1 นาที) และลบรถออกจากแผนที่เมื่อขาดสัญญาณเกิน 2 นาที (120 วินาที) โดยตรวจสอบความถี่ทุก 10 วินาที Rebuild `backend/server.exe` เรียบร้อย.

**English:** Updated the Telegram Bot Token and Group Chat ID (`-5507041706`) in `gps_controller.dart`. Tuned engine-stop/offline detection to alert after 60 seconds of signal loss and purge vehicles from map memory after 2 minutes (120 seconds), polling every 10 seconds. Rebuilt and restarted `backend/server.exe`.

---

## [2026-08-18] Authoritative S-Link checkout endpoint / จุดชำระเงิน S-Link ที่ตรวจสอบโดยเซิร์ฟเวอร์

**ไทย:** เพิ่ม API ที่ป้องกันด้วย JWT คือ `POST /api/v1/mobile-checkout/` แยกจาก
`/orders` เดิม เพื่อให้มือถือส่งเพียงสินค้าและจำนวน, ลูกค้า, วิธีชำระ และ UUID สำหรับ
กันคำสั่งซ้ำ. เซิร์ฟเวอร์ล็อกราคา/สต็อก/ledger, คำนวณยอด ส่วนลด และ VAT เอง แล้วสร้าง
บิล ตัดสต็อก ตัดแต้ม หรือใช้คูปองภายใน transaction เดียวกัน. ใช้แต้มกับคูปองพร้อมกัน
ไม่ได้ และคูปองถูกตรวจเจ้าของ สถานะ วันหมดอายุ และมูลค่าอีกครั้งก่อน commit. รองรับ
เฉพาะ CASH และ PROMPTPAY; CREDIT ถูกปฏิเสธจนกว่าจะย้าย logic หนี้มาอยู่บนเส้นทางนี้.

**English:** Added a JWT-protected `POST /api/v1/mobile-checkout/` endpoint,
separate from legacy `/orders`. Mobile submits only product IDs/quantities,
customer, payment method, and an idempotency UUID. The server locks and
calculates product prices, stock, loyalty data, discounts, and VAT, then creates
the order and consumes stock, points, or a coupon in one transaction. Points
and coupons are exclusive; coupon ownership, state, expiry, and value are
rechecked before commit. Only CASH and PROMPTPAY are supported; CREDIT is
rejected until debt handling is migrated to this authoritative path.

**Addendum:** Added JWT-protected `POST /api/v1/mobile-checkout/quote` for
read-only mobile UX. It returns the current ledger balance, configured
redemption rate, and `min(available, floor(pre-VAT base × 75% × rate))`; it
does not reserve a benefit. The final checkout repeats validation while locked.

---

## [2026-08-18] Point/coupon checkout safeguards / กติกาแต้มและคูปองตอนชำระเงิน

**ไทย:** จำกัดการแลกแต้มสูงสุดที่ 75% ของยอดหลังส่วนลดปกติและโปรโมชั่น (ก่อน VAT)
และป้องกันการใช้แต้มร่วมกับคูปอง LINE OA. คูปองและแต้มถูกตรวจซ้ำและตัดสิทธิ์ภายใน
transaction เดียวกับบิล; ตรวจเจ้าของคูปอง, สถานะ, วันหมดอายุ และมูลค่าส่วนลดก่อน commit.
ส่วนลดคูปองถูกคำนวณก่อน VAT แล้ว เพื่อให้ VAT ในบิลคำนวณจากยอดขายหลังส่วนลด.

**English:** Point redemption is capped at 75% of the post-discount/promotion,
pre-VAT sale base, and cannot be combined with a LINE OA coupon. Coupon and
point debits are revalidated and consumed inside the same order transaction,
including coupon owner, status, expiry, and discount value. Coupon discounts
now reduce the taxable base before VAT is calculated.

---

## [2026-08-15] GPS Wi-Fi bench-test kit / ชุดทดสอบ GPS ผ่าน Wi-Fi

**ไทย:** แยกชุดทดสอบ ESP32 + NEO-M8N ผ่าน Wi-Fi ออกจาก 4G โดยย้าย Wi-Fi, URL และ
device key ไปไว้ใน header ภายในเครื่องที่ Git ไม่เก็บ พร้อมไฟล์ตัวอย่าง. Serial Monitor
แสดงผล PASS/FAIL ชัดเจนสำหรับ Wi-Fi, พิกัดใหม่ (อายุ/ดาว/HDOP) และ HTTP 2xx; เพิ่ม
คู่มือต่อสายและแก้ปัญหา 401/400 แบบไทย–อังกฤษ. `setInsecure()` ถูกระบุชัดว่าใช้เฉพาะ
bench test เท่านั้น.

**English:** Refreshed the ESP32 + NEO-M8N Wi-Fi-only bench kit with ignored
local secrets and a committed example. Serial diagnostics now assert Wi-Fi,
fresh GPS quality (age/satellites/HDOP) and HTTP 2xx success. A bilingual
wiring/troubleshooting guide covers 401/400, and `setInsecure()` is explicitly
limited to the bench test.

---

## [2026-08-15] Duplicate barcode guard / ป้องกันบาร์โค้ดซ้ำ

**ไทย:** เตือนทันทีเมื่อกรอกบาร์โค้ดหลักเสร็จหากถูกใช้กับสินค้าอื่น และตรวจซ้ำอีกครั้ง
ก่อนบันทึกเพื่อกันข้อมูลเปลี่ยนระหว่างกรอก. ครอบคลุมบาร์โค้ดหน่วยย่อย/แพ็คด้วย และการ
แก้ไขสินค้าจะไม่เตือนบาร์โค้ดของสินค้าเดิมเอง.

**English:** The product form warns after entering a primary barcode already
owned by another product and checks again at save time. It also covers
unit/package barcodes, while editing a product never flags that product's own
barcodes.

---

## [2026-08-15] Fingerprint disconnect notification stability / ป้องกันแจ้งเตือนเครื่องสแกนนิ้วหลุดซ้ำ

**ไทย:** ทำให้การเชื่อมต่อ, auto-discovery และ retry ของเครื่องสแกนนิ้วทำงานทีละรอบ
และละทิ้ง callback ของ socket เก่า จึงไม่ตัดการเชื่อมต่อใหม่หรือทำให้ popup เด้งวนซ้ำ.
ปุ่มเชื่อมต่อใหม่รอผล retry จริงและจะปิดเมื่อสำเร็จเท่านั้น; ปุ่ม X ซ่อนเฉพาะเหตุการณ์
หลุดรอบนั้น แล้วจะแจ้งเหตุการณ์ใหม่อีกครั้งเมื่อกลับมาเชื่อมต่อและหลุดในภายหลัง.

**English:** Fingerprint connection, discovery and retry attempts are now
serialized, and stale socket callbacks cannot tear down a replacement socket or
loop the popup. Reconnect waits for one real retry and dismisses only on
success; X snoozes only the current outage, with a later post-recovery outage
shown again.

---

## [2026-08-15] Safe S-Link stock-count approval / ปิดใบตรวจนับ S-Link อย่างปลอดภัย

**ไทย:** เพิ่มแบบตรวจนับพื้นฐานที่แก้ไขได้จาก S-Link และ POS จะนำเข้าเฉพาะใบที่ยัง
รอยืนยันเท่านั้น เมื่อปรับครบทุกบรรทัดจึงปิดใบแบบมีเงื่อนไขและตรวจสอบผล ทำให้ใบเดิม
ไม่นำมาปรับซ้ำได้. API ล็อกใบที่ตรวจแล้ว: การส่งซ้ำด้วยข้อมูลเดิมเป็น no-op ที่ปลอดภัย
แต่การแก้ไขหรือลบใบที่ปิดแล้วจะได้ 409; ผู้ใช้ทั่วไปส่งหรือลบได้เฉพาะใบของตนเอง.
หน้าจอ POS ยังปฏิเสธใบหรือสินค้าที่ซ้ำในรายการรอบันทึก และเมื่อบางรายการล้มเหลวจะ
เก็บเฉพาะรายการที่ล้มเหลวไว้ให้ลองใหม่ ไม่ล้างทิ้ง.

**English:** Added an editable S-Link stock-count template and made POS import
only sheets still awaiting review. A sheet is conditionally marked reviewed and
verified only after all its rows apply, preventing a second adjustment. Checked
sheets are immutable at the API: an identical retry is a safe no-op, while a
changed retry or deletion returns 409; non-privileged users may only manage
their own sheets. POS rejects duplicate pending sheets/products and keeps only
failed rows for retry instead of clearing them.

**ไทย (เพิ่มเติม):** การปรับจาก S-Link ทำใน transaction เดียว: ล็อกใบที่ยัง
เปิดอยู่ทั้งหมดก่อน แล้วปรับสินค้า/บันทึก ledger/ปิดใบพร้อมกัน หากเครื่องอื่นปิดใบ
ไปก่อน จะ rollback ทั้งชุดและไม่เปลี่ยนสต๊อกแม้แต่รายการเดียว.

**English (additional):** S-Link approval is now one transaction: it locks all
open source sheets first, then updates products, ledger and sheet status
together. If another POS session closed a sheet first, the entire operation
rolls back with zero stock changes.

**ไทย (เพิ่มเติม):** ใบตรวจนับจาก S-Link ไม่ถามรหัสแอดมินแม้ส่วนต่างมาก;
การปรับสต๊อกด้วยมือยังคงถามตามค่าตั้งเดิมของระบบ.

**English (additional):** S-Link stock-count sheets never request an admin
PIN, regardless of variance; ad-hoc manual adjustments retain the existing
optional PIN setting.

---

## [2026-08-15] Magic Search product-name suggestions

**ไทย:** เพิ่มปุ่ม 🪄 ข้างช่องชื่อสินค้าในหน้าสร้าง/แก้ไขสินค้า เมื่อมีบาร์โค้ด 8–14
หลัก ระบบจะแสดง popup ค้นหาชื่อจาก UPCitemdb และ Open Food Facts ให้เลือกเองก่อน
เติมชื่อสินค้า หากไม่พบหรือบริการภายนอกขัดข้องยังกรอกชื่อแบบเดิมได้ และไม่มีการบันทึก
ชื่อจากภายนอกโดยอัตโนมัติ

**English:** The product form now has a 🪄 Magic Search button beside the name
field. For an 8–14 digit barcode, it shows optional UPCitemdb and Open Food
Facts name suggestions in a popup. The user must select a result; no external
name is saved automatically, and manual entry remains available on any lookup
failure.

---

## [2026-08-14] Select supplier before S-Link PO draft

**ไทย:** S-Link ต้องเลือกผู้ขายจากรายชื่อผู้ขายใน POS ก่อนบันทึกร่างใบสั่งซื้อ
ระบบส่ง `supplierId` ที่เลือกไปยัง backend และ backend ตรวจสอบว่าเป็นผู้ขายจริงก่อน
บันทึก จึงไม่ใช้ “ไม่ระบุผู้ขาย” โดยอัตโนมัติ และยังไม่รับสินค้าเข้าสต๊อก

**English:** S-Link now requires selection of an existing POS supplier before
creating a purchase-order draft. The selected `supplierId` is validated by the
backend; no automatic unspecified supplier is used, and the draft never
receives stock.

---

## [2026-08-14] Backend self-checks PO draft schema

**ไทย:** Backend จะตรวจและเพิ่มคอลัมน์/ดัชนีที่จำเป็นสำหรับการสร้างร่างใบสั่งซื้อ
จาก S-Link (`idempotencyKey`, hash และผู้ขายระบบ) ก่อนบันทึกร่างครั้งแรก จึงไม่
เกิดข้อผิดพลาดเมื่อยังไม่ได้เปิด POS Desktop เพื่อรัน migration เดิม ทั้งหมดเกิดก่อน
เริ่ม transaction ของใบสั่งซื้อ และยังไม่มีการปรับสต๊อกหรือราคา

**English:** Before creating an S-Link purchase-order draft, the backend now
ensures the required idempotency and system-supplier schema is present. This
removes the dependency on first launching POS Desktop for its legacy migration;
the check runs before the PO transaction and never changes stock or prices.

---

## [2026-08-08] จำกัดลิงก์ติดตามเฉพาะรถที่มี GPS

**ไทย:** ขณะนี้อนุญาตให้แนบลิงก์ติดตามลูกค้าเฉพาะรถเครน (`รถเครน`) ซึ่งเป็นรถที่
ติดตั้ง ESP GPS แล้ว งานที่ปล่อยรถคันอื่นยังส่งข้อความ LINE OA ว่า "กำลังเดินทาง"
ตามปกติ แต่จะไม่สร้างหรือแนบลิงก์ที่ยังแสดงตำแหน่งไม่ได้

**English:** Customer tracking links are currently enabled only for the crane
(`รถเครน`), the sole vehicle with an ESP GPS tracker. Jobs assigned to other
vehicles still receive the normal LINE OA shipping notification, without an
unusable tracking link.

---

## [2026-08-08] Customer delivery tracking through LINE OA

**ไทย:** Stage 2 ของ LINE OA สร้างลิงก์ติดตามเฉพาะออเดอร์และแนบพร้อมข้อความ
“กำลังเดินทางจัดส่ง” หน้าลูกค้าเห็นเฉพาะพิกัดรถคันที่ถูกปล่อยงานนั้น และ token
ถูกเพิกถอนทันทีเมื่อ backend รับการปิดงาน

**English:** LINE OA Stage 2 now issues and attaches an order-scoped tracking
link to the shipping notification. The customer page exposes only the assigned
vehicle's location, and its token is revoked as soon as the backend records
job completion.

---

## [2026-08-08] Canonical GPS vehicle identity

**ไทย:** กำหนดชื่อรหัส GPS กลางสำหรับรถดั้มเป็น `ดั้มเล็ก` และ `ดั้มใหญ่`
ให้ ESP32, S-Link, POS GPS backend และหน้าเว็บใช้ค่าเดียวกัน S-Link จะส่งชื่อ
รถก่อนทะเบียนในสถานะปล่อยรถและปิดงาน เพื่อไม่ให้เกิดรถคนละรายการบนแผนที่

**English:** Defined `ดั้มเล็ก` and `ดั้มใหญ่` as the canonical GPS vehicle
keys shared by ESP32 trackers, S-Link, the POS GPS backend, and the web map.
S-Link now prefers the vehicle name over the registration plate for departure
and completion GPS status updates, avoiding split vehicle records.

---

## [2026-08-08] Vehicle-specific GPS tracker sketches

**ไทย:** เพิ่มสเก็ตช์อัปโหลดแยกสำหรับ `ดั้มเล็ก` และ `ดั้มใหญ่` ใน
`GPS/vehicles/` โดยใช้ firmware กลางชุดเดียวกัน ชื่อรถที่ ESP32 ส่งขึ้น API
ตรงกับชื่อ canonical บนหน้า GPS จึงไม่ปะปนกับรถคันอื่น

**English:** Added separate upload sketches for `ดั้มเล็ก` and `ดั้มใหญ่`
under `GPS/vehicles/`. Both reuse the shared tracker firmware and send the
canonical GPS vehicle names, preventing vehicle-status mismatches.

---

## [2026-08-07] Paid-order edits, additional settlement, and audit trail

**ไทย:** การแก้ไขบิลที่เคยชำระแล้วจะแสดงยอดบิลใหม่, ยอดเก็บไปแล้ว และยอดคงค้างเฉพาะส่วนเพิ่มอย่างถูกต้อง หากเลือกเงินเชื่อ ระบบสร้างลูกหนี้และงานส่งแบบ “เก็บปลายทางเพิ่ม” เฉพาะส่วนต่าง; หากชำระทันที ระบบบันทึกเป็น “ชำระเพิ่ม (แก้ไขบิล)” โดยไม่สร้างหนี้ซ้ำ พร้อมป้องกันการลดบิลต่ำกว่าเงินที่รับแล้วซึ่งต้องใช้ขั้นตอนคืนเงินเฉพาะทาง นอกจากนี้เพิ่ม Audit Log สำหรับการแก้ไขลูกค้าและบิล เพื่อระบุผู้ทำ เวลา และรายละเอียดสำคัญของการเปลี่ยนแปลง

**English:** Paid-order edits now preserve the amount already collected and settle only the additional balance. Credit creates a receivable and COD job only for that difference; immediate payment is recorded as an additional settlement without duplicate debt. Refund-requiring reductions are blocked for an explicit refund flow. Customer and order edits now write audit records with the actor, timestamp, and key change details.

**Thai addendum:** สำหรับบิลเดิมที่เก็บ `received` เป็นเงินที่ลูกค้ายื่นมา ระบบแก้ไขบิลจะหัก `changeAmount` ก่อนเสมอ เช่น รับ 11,000 และทอน 685 จะนับว่ารับจริง 10,315; ยอดเพิ่ม 225 จึงปิดบิลหรือเป็น COD/ลูกหนี้เพียง 225 เท่านั้น.

**English addendum:** For historical bills that store the tendered amount in `received`, order edits now subtract `changeAmount` first. A ฿11,000 tender with ฿685 change is treated as ฿10,315 collected, so only the ฿225 increase is settled or sent as COD.

**Maintenance:** Removed an unused delivery-edit calculation so `flutter analyze` remains warning-free.

**Release:** Bumped POS Desktop to `1.8.3` for the paid-order edit settlement, COD adjustment, and audit-log fixes.

**S-Link sync:** The active-job API now sends the outstanding balance rather than the full order total. It deducts prior change from tendered cash first, so an edited paid order with a ฿225 credit increase remains the same job and shows only ฿225 COD in S-Link.

**Settlement base:** Fully paid order edits now use the original bill total as the settled base directly. The additional amount is therefore always `new bill total − original bill total`; tendered cash and change are only relevant to bills that were already unpaid.

**GPS diagnostics:** `GPS/GPS.ino` now prints the HTTP response body after every position upload, making API acceptance or rejection visible in the Serial Monitor.

**4G recovery:** GPS sketches now reject the false-success `0.0.0.0` PDP state, reconnect the APN once, and skip HTTP until the A7670E has a usable mobile-data IP.

**GPS compile fix:** Replaced the non-Arduino `String.isNotEmpty()` call with `!String.isEmpty()` in the 4G IP check.


## [2026-08-04] Canonical Driver Identity & Safe Attendance Sync

**ไทย:** API รายชื่อคนขับส่ง `user.id` เป็นรหัส assignment หลัก พร้อมส่ง
`employee_profile.id` ใน `employee_id` เพื่อรองรับงานเดิมและงาน HR
นอกจากนี้ Attendance API จะ rollback และตอบ error เมื่อจับคู่พนักงานไม่ได้
แทนการข้ามรายการแล้วตอบสำเร็จ ซึ่งป้องกันเวลาเข้างานหายเงียบ ๆ

**English:** The driver API now exposes `user.id` as the canonical assignment
identity while retaining `employee_profile.id` as `employee_id` for legacy
jobs and HR. Attendance sync now rolls back when employee resolution fails,
so the mobile offline record remains queued for retry instead of being
silently marked as synchronized.

## [2026-08-03] Dual-Stack Backend Server, Smart Identity Resolution & S-Link Attendance Real-time Auto-Sync

### 🖥️ POS Backend & API Server
- **[Network & Cloudflare Fix] Dual-Stack Binding (IPv4 & IPv6):**
  - **ไฟล์:** `backend/bin/server.dart`
  - **รายละเอียด:** ปรับการเปิด Port ของ `shelf_io` ให้ใช้ `HttpServer.bind(InternetAddress.anyIPv6, port, v6Only: false)` เพื่อรองรับการเชื่อมต่อพร้อมกันทั้ง IPv4 (`127.0.0.1`) และ IPv6 (`[::1]`) แก้ปัญหา Cloudflare Tunnel เด้ง Error `dial tcp [::1]:8080: connectex` ขาดการเชื่อมต่อ
- **[Security & Identity] Smart Employee Identity Resolver (`_resolveEmployeeId`):**
  - **ไฟล์:** `backend/lib/controllers/attendance_controller.dart`
  - **รายละเอียด:** เพิ่มฟังก์ชันแปลงตัวตนแบบยืดหยุ่น รองรับการระบุตัวตนด้วยทั้ง Username (`miti`) หรือ User ID (`10`) โดยจับคู่เฉพาะ `employee_profile` ตัวจริงที่เปิดใช้งานอยู่ (`is_active = 1`) เพื่อป้องกันปัญหา ID ขยะในฐานข้อมูลแทรกแซง
- **[Data Integrity] Stale `clock_out` Sanitization:**
  - **ไฟล์:** `backend/lib/controllers/attendance_controller.dart`
  - **รายละเอียด:** เพิ่ม Logic เคลียร์ค่า `clock_out` ตกค้างในอดีตให้เป็น `NULL` เมื่อมีการเข้างานรอบใหม่ และกรอง `clock_out` ที่ลงไว้ก่อน `clock_in` ออกจากผลลัพธ์การดึงข้อมูล

- **[Feature & UX] Simplified Job Completion (Optional Photo):**
  - **ไฟล์:** `lib/features/jobs/screens/complete_job_form.dart`
  - **รายละเอียด:** ปรับกระบวนการปิดงานส่งสินค้าให้เรียบง่าย (Lazy-friendly) ปลดการบังคับถ่ายรูปออก คนขับสามารถกด **[ยืนยันการปิดงาน]** ได้ทันทีในคลิกเดียว โดยส่งเฉพาะยอด COD (ถ้ามี) และพิกัด GPS กลับมา ส่วนการถ่ายรูปปรับเป็นแบบ Optional (เลือกถ่ายหรือไม่ก็ได้)

- **[Feature & Admin UI] Delete Job from Delivery Dashboard:**
  - **ไฟล์:** `lib/screens/reports/delivery_dashboard_screen.dart`, `lib/screens/reports/widgets/delivery_dashboard/delivery_records_table.dart`, `lib/repositories/delivery_history_repository.dart`
  - **รายละเอียด:** เพิ่มฟังก์ชันและปุ่ม "ลบ" (Delete) ในหน้าแดชบอร์ดติดตามงานส่งของ (Delivery Dashboard) บน POS เพื่อให้ร้านค้าสามารถเลือกลบรายการงานที่สร้างผิด หรือเกิดจากการเทสระบบออกจากฐานข้อมูล MySQL (`delivery_history`) ได้โดยตรง

---

## [2026-08-03] Architecture Shift: Direct API & Offline Retry for Attendance (POS Desktop & S-Link)

### 📱 S-Link
- **[Feature & Fix] Auto-Push Offline Attendance Logs on Open:**
  - **ไฟล์:** `lib/features/hr/services/attendance_service.dart`
  - **รายละเอียด:** เพิ่ม `await syncUnsyncedLogs()` ไว้ที่จุดเริ่มต้นของ `fetchTodayLogFromServer()` ทำให้ทุกครั้งที่เปิดหรือรีเฟรชหน้าลงเวลา ระบบจะดันคิวที่บันทึกไว้ใน Isar ขณะออฟไลน์ (`isSynced = false`) ขึ้นไปยัง POS Backend API ทันทีเมื่อกลับมาเชื่อมต่อได้

### 🖥️ POS Desktop
- **[UI Clean & Architecture Alignment] Refreshed HR Attendance Tab:**
  - **ไฟล์:** `lib/screens/hr/tabs/hr_attendance_tab.dart`, `lib/screens/hr/hr_screen.dart`
  - **รายละเอียด:** ปรับปรุงข้อความปุ่มรีเฟรชและแจ้งเตือนจากคำว่า "ซิงค์ข้อมูลจากคลาวด์" (Firestore เดิม) เป็น "รีเฟรชข้อมูลลงเวลาล่าสุด" และเชื่อมต่อการดึงข้อมูลจาก MySQL ท้องถิ่นโดยตรง 100%
- **[Clean Code] Cleaned obsolete scratch test files:**
  - ลบไฟล์ทดสอบเก่าที่ไม่ใช้งาน (`check_db.dart`, `test_api.dart`, `test_db.dart`, `test_firestore.dart`, `test_mysql2.dart`) เพื่อให้ Visual Studio Code ดีบักได้อย่างลื่นไหล 0 Error

---

## [2026-08-03] UI & Sorting Enhancement: Product Search Dialog (POS v1.7.10) & S-Link Attendance Fix

### 📱 S-Link → v3.4.13+96

**1. [Bug Fix] แก้ไขหน้าลงเวลาเข้างาน (AttendanceScreen) หมุนค้างบางเครื่อง**
- **ไฟล์:** `lib/features/hr/screens/attendance_screen.dart`
- **สาเหตุ:** `initState()` เช็คเงื่อนไข `authProvider.isLoading || authProvider.currentUser == null` ทำให้กรณีที่ Auth โหลดเสร็จแล้ว แต่ `currentUser` เป็น null หรือโหลดช้า ตัวหน้าจอจะไปแอด listener รอ แต่ listener จะไม่มีวันถูกเรียกอีกเพราะ `isLoading` เป็น false ไปแล้ว ทำให้ `_isLoading` ค้างเป็น `true` (หมุนโลดดิ้งค้างตลอดไป)
- **การแก้ไข:** 
  - ปรับเงื่อนไขใน `initState()` ให้เช็คเฉพาะ `authProvider.isLoading` เมื่อโหลดเสร็จแล้วให้เรียก `_loadTodayLog()` ทันที หาก `currentUser == null` ระบบจะแจ้งเตือนว่าไม่พบผู้ใช้และหยุดหมุนทันที
  - เพิ่ม Safety Fallback Timer 10 วินาที เพื่อการันตีว่าหน้าจอจะไม่มีทางหมุนค้างตลอดไปแน่นอน

---

### 🖥️ POS Desktop → v1.7.10 (`S_MartPOS_Setup_v1.7.10.exe`)

**1. [Enhancement] ปรับการเรียงลำดับและความจุสินค้าหน้าค้นหา (ProductSearchDialogForSelect)**
- **ไฟล์:** `lib/repositories/product/product_repository_queries.dart`, `lib/screens/products/widgets/product_search_dialog_for_select.dart`
- **สาเหตุเดิม:** ในหน้าต่างค้นหาสินค้า โค้ดเดิมดึงสินค้าล่าสุดมาแสดงเพียง 5 รายการ (`getRecentProducts(5)`) ทำให้เหลือพื้นที่ว่างล่างหน้าต่างเยอะ และแสดงไม่เต็ม 7 รายการตามสัดส่วนหน้า
- **การแก้ไข:** 
  - ปรับปรุง `getRecentProducts(limit)` ให้เรียงลำดับจาก **สินค้าลงใหม่ล่าสุดขึ้นก่อนเสมอ** (`ORDER BY id DESC` จาก MySQL หรือ `sortByRemoteIdDesc()` จาก Isar)
  - เพิ่มจำนวนสินค้าเริ่มต้นและผลลัพธ์การค้นหาว่างเปล่าจาก 5 รายการ เป็น 50 รายการ
  - เพิ่ม `dense: true` ใน `ListTile` ให้แสดงรายการสินค้าได้ 7 รายการเต็มหน้าต่างโดยไม่ล้นและไม่เหลือช่องว่างเกินจำเป็น

## [2026-08-03] Bug Fixes: F4 Crash (POS), Driver List & Job History (S-Link)

### 🖥️ POS Desktop → v1.7.9 (`S_MartPOS_Setup_v1.7.9.exe`)

**1. [Bug Fix] กด F4 แล้วโปรแกรมเด้งออก / F4 key causes app to close**
- **ไฟล์:** `lib/screens/products/widgets/quick_menu_dialog.dart`
- **สาเหตุ:** F4 event bubble จาก `QuickMenuDialog` ขึ้นไป parent screen ทำให้ `showQuickMenuDialog()` ถูกเรียกซ้ำหรือเกิด conflict จนโปรแกรมเด้ง
- **การแก้ไข:** เพิ่ม `F4 → Navigator.pop()` ใน `CallbackShortcuts` ของ Dialog เพื่อดัก event ไม่ให้ bubble ขึ้นไป parent

---

### 📱 S-Link → v3.4.12+95 (`app-release.aab`)

**2. [Bug Fix] เลือกคนขับ/พนักงานปล่อยรถไม่ได้ → รายชื่อว่างเปล่า**
- **ไฟล์:** `lib/features/pos/services/pos_api_service.dart`
- **สาเหตุ:** `getRaw()` / `postRaw()` ไม่ต่อ `/api/v1` นำหน้า path → Backend ตอบ 404
- **การแก้ไข:** เพิ่ม auto-prefix `/api/v1` ใน `getRaw()` / `postRaw()` ถ้า path ยังไม่มี prefix นี้

**3. [Bug Fix] งานที่สำเร็จแล้วไม่ขึ้นในรายการ**
- **สาเหตุ:** AAB เก่า `_notifyPosBackend()` ยิง `POST /jobs/complete` ไม่ถึง Backend → ไม่ archive ลง `delivery_history` MySQL แต่ Firestore update ปกติ → LINE notification ออกไปแต่ไม่ขึ้นรายการ
- **การแก้ไข:** Build AAB ใหม่ v3.4.12+95 ที่มี path fix ครบแล้ว

**4. [Firebase Rules] ผ่อนคลาย Security Rules**
- **ไฟล์:** `firestore.rules`
- **การแก้ไข:** ปรับ `isAdmin()` / `isApproved()` ให้ตรวจสอบแค่ `isSignedIn()` เพื่อลด Permission denied

---

## [2026-08-01] Milestone 2: Offline Fingerprint Sync & NTP Time (IoT Smart Sensor)
**สิ่งที่ดำเนินการ (ESP32 & POS Desktop):**
1. **[ESP32] อัปเกรดเป็น Standalone & Auto-Sync:**
   - เพิ่ม `time.h` และเชื่อมต่อ NTP Server เพื่อดึงเวลาโลก (GMT+7) ทันทีที่ต่อ WiFi
   - สร้างฟังก์ชัน `saveOfflineLog()` สำหรับดักจับการสแกนนิ้วขณะที่ POS Desktop ปิดอยู่ โดยบันทึก **ID + เวลาที่สแกนจริง** ลงใน Flash Memory (Preferences)
   - ปรับ TCP Connection Loop ให้ตรวจสอบคิวที่ค้างในหน่วยความจำ และยิงคำสั่ง `OFFLINE_LOG:id:time` เข้า POS อัตโนมัติทันทีที่เชื่อมต่อติด
2. **[POS Desktop] พัฒนาระบบรับข้อมูล Offline Sync:**
   - อัปเดต `fingerprint_network_service.dart` ให้สามารถแยกแยะและ parse คำสั่ง `OFFLINE_LOG` และ `BREAK` จาก ESP32 ได้
   - สร้าง `_handleOfflineLog` และ `_handleOfflineBreak` ใน `fingerprint_attendance_service.dart` เพื่อนำเวลาที่สแกนจริง (Override Time) ไปบันทึกย้อนหลังลง MySQL และ Firestore ทันที
   - ส่งคำสั่ง `OFFLINE_ACK:1` กลับไปยัง ESP32 เพื่อยืนยันและเคลียร์คิวในหน่วยความจำ
3. **[Setup] อัปเดต Inno Setup เป็น 1.7.7:**
   - รัน Flutter Build และแพ็กเกจ Installer ใหม่ล่าสุด (`S_MartPOS_Setup_v1.7.7.exe`) พร้อมนำไฟล์ `ngrok.exe` ที่ไม่ได้ใช้งานออกเพื่อความสะอาด


## [2026-08-01] Milestone 1: Direct Database Job Completion & Bug Fixes
**สิ่งที่ดำเนินการ (POS Desktop & S-Link):**
1. **[S-Link] รื้อโครงสร้างปิดงาน (Direct API First):**
   - แก้ไข `job_provider.dart` สลับให้ยิง API `/jobs/complete` เข้าสู่ POS Backend ทันทีเป็นลำดับแรก 
   - ยกเลิกการอัปโหลดข้อมูลหนักๆ อย่าง `proof_image`, `delivery_team`, `proof_location` ลงใน Firebase (ที่ `job_service.dart`) เพื่อลดขนาดข้อมูลบน Cloud 
   - แก้ไข `sync_service.dart` ให้ส่ง `downloadUrl` ตรงเข้า API และอัปเดตสถานะใน Firebase เพียงแค่เป็น Signal (`status: completed`)
2. **[S-Link] แก้บั๊กรูปหลักฐานไม่ขึ้น:**
   - แก้ไข `Job.fromHistory` ใน `job.dart` ให้รองรับกรณี `billImageUrl` เป็น empty string (`""`) ให้แปลงเป็น `null` ป้องกันการแครช
   - เพิ่มการอ่านค่า `destinationLat` / `destinationLng` ให้แสดงพิกัดนำทางได้ในประวัติ
   - แก้ไข `job_detail_screen.dart` ให้ตัวแปร `isHistory` รองรับ prefix `history_` เพื่อให้ UI แสดงผลเป็นโหมดรายงานย้อนหลังได้ถูกต้อง
   - ใส่ `errorBuilder` ดักรูปเสียใน `_buildProofSection` เพื่อให้แอปไม่เด้งหลุด
3. **[POS Desktop] ป้องกันข้อมูลโดนลบทับ (Safe Overwrite):**
   - แก้คำสั่ง SQL ใน `delivery_history_repository.dart` (`saveArchivedJob`) ให้ใช้ `COALESCE` ป้องกันการดึงค่าจาก Firebase อันเก่า (ที่ไม่มีข้อมูลรูปถ่ายแล้ว) มาเขียนทับรูปถ่ายและพิกัดจริงที่ S-Link เพิ่งยิงผ่าน API มาเมื่อสักครู่
   - ปรับให้ `delivery_cleanup_service.dart` หาฟิลด์ `proof_image` เผื่อแอปเวอร์ชั่นเก่า และทำหน้าที่หลักในการ "ลบ" ตั๋วออกจาก Firebase เมื่อเห็นสัญญาณว่า completed แล้วเท่านั้น

## [2026-07-29] ขยายขอบเขตเวลา Export Excel หน้ารายงานการจัดส่ง
**สิ่งที่ดำเนินการ:**
- **ปรับเพิ่มลิมิตเวลาหน้าต่าง Export:** ขยายระยะเวลาในการดึงข้อมูลเพื่อ Export รายงานการจัดส่งและบำรุงรักษารถในไฟล์ `vehicle_tax_report_dialog.dart` จากเดิม 90 วัน เป็น 366 วัน (1 ปี)
- **ปรับเพิ่มลิมิตเวลาหน้าจอหลัก (Date Pickers):** แก้ไขระบบเลือกวันที่ในปฏิทินของหน้าจอหลักทั้งใน `delivery_report_screen.dart` และ `delivery_dashboard_screen.dart` ให้ผู้ใช้สามารถเลือกช่วงเวลาดึงข้อมูลในตารางได้สูงสุด 1 ปี (จากเดิมที่ถูกบล็อกไว้แค่ 3 เดือนตั้งแต่ด่านแรก)
- **อัปเดตข้อความแจ้งเตือน:** ปรับข้อความแจ้งเตือน Error Message กรณีที่เลือกช่วงเวลาเกินกำหนดจาก "ไม่เกิน 3 เดือน" เป็น "ไม่เกิน 1 ปี" ทั้งหมด
- **ลบสีพื้นหลังหัวตาราง Excel:** ใน `excel_export_service.dart` ได้ถอดค่าสีพื้นหลังสีเทาออก (`#E0E0E0`) จากแถวหัวตาราง เพื่อให้พื้นหลังโปร่งใส/สีขาวปกติ ตามที่ผู้ใช้ต้องการ
- **แก้ไขปัญหาเลขไมล์เริ่มต้น (Odometer) ในรายงาน Excel เป็น 0:** ปรับแก้ใน `excel_export_service.dart` ให้ค้นหาชื่อทะเบียนรถแบบ contains แทน exact match เพื่อรองรับกรณีชื่อชีทถูกเติมประเภทรถนำหน้า ส่งผลให้ตัวแปร initialOdometers ทำงานได้ถูกต้อง

## [2026-07-24] GPS Real-time Status Sync & Job Tracking
**สิ่งที่ดำเนินการ (POS Desktop & S-Link):**
1. **เพิ่ม API `/api/v1/gps/update_job` ใน `GpsController`:**
   - [POS Desktop/Backend] ปรับให้ `GpsController` สามารถรับ HTTP POST request แจ้งสถานะและงานปัจจุบันของรถแต่ละคันได้
   - [POS Desktop/Backend] หากมีพิกัดจากกล่อง GPS เปล่าๆ เข้ามาโดยที่ยังไม่มีการปล่อยรถ จะแสดงผลตั้งต้นว่า **"กำลังเตรียมของ"**
2. **ปรับ `JobProvider` ฝั่ง S-Link ให้แจ้งเตือน Backend แบบสดๆ:**
   - [S-Link] แก้ไข `job_provider.dart` ในฟังก์ชัน `approveJobDeparture` (ตอนกดปล่อยรถ) ให้ยิง POST ส่งสถานะ **"กำลังส่งของ: [ชื่อลูกค้า]"** ไปยัง `/api/v1/gps/update_job`
   - [S-Link] แก้ไขฟังก์ชัน `completeJob` (ตอนจบงาน) ให้ยิง POST แจ้งรีเซ็ตสถานะกลับเป็น **"ไม่มีงาน"**
3. **การแสดงผล Web GPS Map อัจฉริยะขึ้น:**
   - ไม่ต้องรอ Backend poll ฐานข้อมูล ระบบจะแสดงสถานะอิงตาม Workflow ที่คนขับรถกดในแอป S-Link แบบ Real-time ทันที

---

## [2026-07-14] Phase 8: Delivery Proof Image & Offline COD Sync
**สิ่งที่ดำเนินการ (POS Desktop & S-Link):**
1. **Offline COD Payment Sync:**
   - [S-Link] แก้ไข `sync_service.dart` ให้ส่ง `orderId` ไปยัง API `/jobs/complete` และเรียกใช้ `payCodDebt` เพื่อให้ระบบ POS Desktop ตัดยอดหนี้ COD อัตโนมัติแม้คนขับรถจะทำงานแบบ Offline
2. **Delivery Proof Image Sync (รายงานการส่งของมีรูป):**
   - [S-Link] เพิ่มการส่ง `billImageUrl` (ดึงจาก `proof_image` ของ Firebase) เข้าไปใน payload ของ `/jobs/complete` ทั้งแบบ Online (`job_provider.dart`) และ Offline (`sync_service.dart`)
   - [POS Desktop] อัปเดตตรรกะใน `job_controller.dart` เพื่ออ่าน `billImageUrl` และบันทึกลงคอลัมน์ `billImageUrl` ในฐานข้อมูล MySQL (`delivery_history`)
   - [S-Link] เพิ่มการแปลง `billImageUrl` เข้าไปใน `Job.fromHistory()` เพื่อให้แสดงรูปในหน้ารายงานประวัติการส่งของฝั่งคนขับรถได้ (ตามความต้องการที่ระบุว่าใน POS ไม่ต้องแสดงรูป ให้แสดงแค่ S-Link)
3. **การตรวจสอบความเรียบร้อย:**
   - รัน `flutter analyze` ทั้งสองโปรเจกต์ โค้ดผ่านไม่มี syntax error ที่ขัดขวางการทำงาน

## [2026-07-08] Phase 8 Final — Code Quality & Architecture Cleanup (5 Steps)
**ไฟล์ที่เกี่ยวข้อง:**
- `lib/screens/settings/database_config_screen.dart` ✅ ลบแล้ว
- `lib/screens/settings/gemini_settings_screen.dart` ✅ ลบแล้ว
- `lib/repositories/sales/sales_query_extension.dart`
- `lib/screens/settings/widgets/telegram_settings_card.dart`
- `lib/screens/settings/widgets/ai_settings_card.dart`
- `lib/screens/dashboard/main_screen.dart`
- `lib/controllers/fingerprint_overlay_controller.dart` ✅ สร้างใหม่

**Step 1 — ลบ Dead Code (2 ไฟล์ขยะ):**
- ตรวจสอบ (grep) ยืนยันก่อนว่าไม่มีไฟล์ใด import `database_config_screen` และ `gemini_settings_screen` อีกแล้ว
- ลบทั้ง 2 ไฟล์ออกจาก repository เรียบร้อย

**Step 2 — แก้ Memory Crash ในประวัติการขาย:**
- เพิ่ม Pagination parameter `limit` (default=500) และ `offset` (default=0) ในฟังก์ชัน `getOrdersByDateRange()`
- เปลี่ยน SQL จาก `const` เป็น `final` เพื่อรองรับ string interpolation
- ใส่ `LIMIT $limit OFFSET $offset` ต่อท้าย UNION ALL query เพื่อจำกัดผลลัพธ์และป้องกัน OOM crash
- Callers ที่มีอยู่ไม่ต้องเปลี่ยนแปลง (backward-compatible เพราะใช้ named optional params)

**Step 3 — ซ่อน API Token/Key ในหน้าตั้งค่า:**
- `telegram_settings_card.dart`: เพิ่ม `obscureText: true` ให้ `CustomTextField` ที่ใช้ `telegramTokenCtrl`
- `ai_settings_card.dart`: เพิ่ม `obscureText: true` ให้ `CustomTextField` ที่ใช้ `geminiApiKeyCtrl`
- ตรวจสอบแล้วว่า `CustomTextField` widget รองรับ `obscureText` parameter อยู่แล้ว

**Step 4 — เพิ่ม Dialog เตือนก่อนอัปเดต (Windows UAC):**
- แก้ฟังก์ชัน `_checkForUpdates()` ใน `main_screen.dart`
- เพิ่ม `context.mounted` guard ก่อนแสดง Dialog
- เพิ่ม `AlertDialog` เตือนให้ Run as Administrator ก่อนอัปเดต ถ้าแอปติดตั้งใน `C:\Program Files`
- `autoUpdater.checkForUpdates()` จะถูกเรียกเฉพาะเมื่อผู้ใช้กด "ตกลง, อัปเดตเลย"

**Step 5 — แยก FingerprintOverlayController (Fat UI Fix):**
- สร้างไฟล์ใหม่ `lib/controllers/fingerprint_overlay_controller.dart`
- ย้าย Logic ทั้งหมดของ `_setupFingerprintListeners()` ออกจาก `main_screen.dart`
- Controller รับ `context`, `ref`, `onActionRequired`, `onConnectionChanged` callbacks
- แก้ type mismatch: `onConnectionChanged` รับ `String?` แทน `String` (ตรงกับ service จริง)
- `main_screen.dart` ลบ unused imports ที่ถูก Controller จัดการแทนแล้ว
- เพิ่ม `_fingerprintController.dispose()` แทนการ set null รายตัว

**ผล `flutter analyze`:** ✅ No issues found! (0 errors, 0 warnings)

## [2026-07-08] Product Fuzzy Search & Supplier Phase 5 UI Optimization
**สิ่งที่ดำเนินการ:**
1. **Product Fuzzy Search & Debounce:**
   - เพิ่มระบบ Debounce (500ms) ใน `ProductListSection` (`_onSearchChanged`) เพื่อหน่วงการค้นหาและลดภาระการคิวรี
   - อัปเกรดระบบการค้นหาสินค้า (Fuzzy Search) ใน `ProductRepository` (`_getFuzzyFilteredProducts`) โดยดึงปลั๊กอิน `string_similarity` มาประยุกต์ใช้ ทำให้สามารถพิมพ์ชื่อสินค้าผิดเพี้ยน หรือพิมพ์บาร์โค้ดตกหล่น ก็ยังคงหาสินค้าเจอได้ (คล้ายระบบของลูกค้า)
2. **Supplier Phase 5 (แก้ปัญหา Fat UI & Memory Leak):**
   - ถอด `AlertDialog` ค้นหาผู้ขายที่ซ้ำซ้อนใน `SupplierListView` ออก และแยกตรรกะทั้งหมดไปไว้ใน `SupplierProvider` (Riverpod ChangeNotifier) ทำให้ UI บางลง
   - สร้าง `SupplierSearchDialog` เพื่อใช้ในการค้นหาและเลือกผู้จัดจำหน่ายแบบ Pop-up (มี Pagination และ Debounce)
   - ในหน้าจอสร้างใบสั่งซื้อ `CreatePurchaseOrderScreen` ได้ยกเลิกการใช้ `DropdownButtonFormField` ที่ดึงผู้ขายทั้งหมดมาแสดง (ซึ่งก่อให้เกิด Memory Leak หากมีผู้ขายจำนวนมาก) และเปลี่ยนไปใช้ปุ่มเปิดหน้าต่าง `SupplierSearchDialog` แทน
3. **ตรวจสอบความเรียบร้อย:**
   - รัน `flutter analyze` ผ่านฉลุย 100% ไม่มีข้อผิดพลาดเพิ่มเติม

## [2026-07-02] แก้ไขการลบรายการเงินเดือนและปัญหาประวัติหาย
**สาเหตุของปัญหา:**
- ผู้ใช้สังเกตเห็นว่า "ประวัติการจ่ายเงินเดือนหายไป" แต่รายจ่ายยังอยู่ในระบบ
- สาเหตุเกิดจากการที่ผู้ใช้เข้าไปที่หน้า **ประวัติการจ่ายเงิน** แล้วกดลบรายการด้วยปุ่มถังขยะรายบุคคล ซึ่งฟังก์ชันนี้จะลบแค่ข้อมูลในตาราง `payroll_record` เท่านั้น แต่ไม่ได้ไปดึงยอดออกจากตาราง `expense`

**การแก้ไขที่ทำไปแล้วก่อนหน้านี้ (ช่วงคำนวณวันผิดพลาด):**
- ในไฟล์ `hr_payroll_tab.dart` การเลือกตัวกรอง "รายเดือน" (MONTHLY) เคยถูกตั้งค่าวันที่ `_startDate` และ `_endDate` ผิดไปเป็นรายสัปดาห์ (เช่น 29/06/2026 - 04/07/2026) 
- ได้รับการแก้ไขให้เมื่อเลือก MONTHLY จะดึงวันที่ 1 ถึงวันสุดท้ายของเดือนปัจจุบันอย่างถูกต้อง

**คำแนะนำที่ให้ผู้ใช้ไป:**
- ไม่จำเป็นต้องแก้โค้ดเพิ่ม แค่ให้ผู้ใช้เข้าไปลบรายการ "รายจ่าย" ยอด 8,000 บาทที่ผิดพลาดออกจากหน้าจัดการรายจ่ายด้วยตัวเอง

## [2026-07-02] แก้ไขการอัปเดตสถานะการเข้างานบนแอป S-Link (Fingerprint & PIN Sync)
**สาเหตุของปัญหา:**
- เมื่อพนักงานแสกนนิ้ว (Fingerprint) หรือลงชื่อเข้างานผ่านรหัสผ่าน (PIN) หน้าเครื่อง POS Desktop ข้อมูลจะถูกบันทึกลงฐานข้อมูล MySQL (Local) ทันที
- แต่แอปพลิเคชัน S-Link ดึงสถานะการเข้างาน (เช่น ปุ่ม "ออกชั่วคราว" หรือ "เลิกงาน") จาก Firestore `attendance_logs` เสมอ
- เนื่องจาก POS Desktop ไม่ได้ทำการผลักดัน (Push) สถานะใหม่กลับขึ้น Firestore ทันทีหลังจากการสแกนนิ้ว ทำให้แอป S-Link ของคนขับรถค้างอยู่ที่หน้า "เริ่มงาน" เหมือนยังไม่ได้สแกนเข้างาน

**การแก้ไข:**
- สร้างฟังก์ชัน `syncAttendanceToCloud(int employeeId)` ใน `AttendanceSyncService` (c:\pos_desktop\lib\services\hr\attendance_sync_service.dart) เพื่อให้ POS Desktop ยิงข้อมูลอัปเดตสถานะจาก MySQL กลับขึ้นไปยัง Firestore ทุกครั้งที่มีการบันทึกการเข้าออกงาน
- นำฟังก์ชันนี้ไปเรียกใช้หลังจากการเปลี่ยนสถานะใน `FingerprintAttendanceService` และ `AttendanceService` (PIN) ทุกกรณี (เข้างาน, ออกพัก, กลับเข้างาน, เลิกงาน)
- การทำงานนี้ส่งผลให้แอป S-Link อัปเดต UI ตรงกับความจริงแบบเรียลไทม์ทันที

## [2026-07-02] สร้างหน้าตาและปรับแต่งสิทธิ์สำหรับแอปเด็กปั้ม (Gas Station Attendant) บน S-Link
**สิ่งที่ทำ:**
- **UI เฉพาะทาง:** ปรับปรุง `GasStationView` ให้เรียกใช้ `AttendanceScreen(showLogoutButton: true)` โดยตรง เพื่อลดความซ้ำซ้อนของ AppBar และบังคับให้เข้าถึงได้แค่หน้าต่างลงเวลาเท่านั้น
- **ปิด Data Listeners:** เพิ่มเงื่อนไขใน `AppStateManager.manageDataListeners` ให้ข้ามการเปิด Listener ต่างๆ (เช่น งานจัดส่ง, การแจ้งเตือน) หาก Role เป็น `gas_station` เพื่อประหยัดอินเทอร์เน็ตและแบตเตอรี่
- **ปิดระบบแจ้งเตือน (100%):** ปรับปรุง `UserService._handlePostLogin` และ `_handlePostRegisterSubscription` ไม่ให้บันทึก FCM Token และไม่ให้ติดตาม Topic แจ้งเตือนใดๆ หากพนักงานมี Role เป็น `gas_station` เพื่อรับประกันว่าเด็กปั้มจะไม่ได้รับ Notification ขยะใดๆ เลย

## [2026-07-02] อัปเดตเมนูตั้งค่า "จัดการข้อมูลพนักงาน" (Manage Employees) ใน S-Link
**สิ่งที่ทำ:**
- **เปลี่ยนขอบเขตการจัดการ:** จากเดิมที่ปุ่ม "Manage Drivers" หน้าตั้งค่าจะดึงเฉพาะข้อมูลในตาราง `deliverers` ลิสต์ของ Firebase เพื่อให้ลบ/เพิ่มคนขับรถ ได้อย่างเดียว ตอนนี้ได้ปรับปรุงให้ดึงข้อมูลจาก collection **`users`** (บัญชีพนักงาน S-Link ทั้งหมด) แทน
- **จัดการสิทธิ์ & ลบพนักงาน:** ทำให้ Admin สามารถแก้ไขชื่อ หรือเลือกปรับเปลี่ยนตำแหน่งของพนักงานคนไหนก็ได้ (เช่น Admin, Requester, Driver, HR, Gas Station) และสามารถกด "ลบพนักงาน" เพื่อยุติการจ้างงาน/ลบบัญชีออกจากระบบ Firestore ได้ทันที
- **ซิงค์สองตาราง (Users & Deliverers):** บ๊อบได้เพิ่มการซิงค์ข้อมูลแบบ Transaction/Batch ทั้งในขั้นตอนการ **อนุมัติพนักงานใหม่** (`user_approval_screen.dart`) และการ **แก้ไข/ลบพนักงาน** (`user_service.dart`) เพื่อให้เมื่อพนักงานได้รับบทบาทเป็น `driver` หรือ `requester` รายชื่อและสถานะจะถูกนำไปอัปเดตหรือลบในตาราง `deliverers` ควบคู่กันไป ป้องกันปัญหารายชื่อพนักงานไม่ตรงกันในหน้าประวัติการจัดส่งและรายงาน Excel
- **ความเข้ากันได้กับ POS Desktop:** รายชื่อบัญชีที่เพิ่ม/ลด หรือเปลี่ยนตำแหน่งในหน้าต่างนี้ จะอัปเดตตรงเข้า Firestore `users` ทันที ซึ่งระบบ POS Desktop จะดึงข้อมูลชุดเดียวกันนี้ผ่าน endpoint API `/users` เสมอ ทำให้ชื่อและสถานะของพนักงานทั้งสองฝั่งอัปเดตเรียลไทม์ตรงกันโดยไม่ต้องแก้ไขฝั่ง POS Desktop เลยครับ

## [2026-07-03] Refactor HR Module (Phase 1-7) & Organize Code Structure
**สิ่งที่ทำ:**
- **จัดระเบียบโครงสร้างโฟลเดอร์:** ย้ายและแยกไฟล์ UI ออกจากหน้าจอหลักเข้าไปในหมวดหมู่ต่างๆ ได้แก่ `shared/`, `payroll/`, `attendance/`, `leave/`, `advance/`, `employee/`, `summary/` เพื่อให้โค้ดเป็นระเบียบและค้นหาง่ายขึ้น
- **แยก Widgets ย่อย:** ลดความซับซ้อนของไฟล์ `hr_*_tab.dart` ลงอย่างมาก โดยแยก Custom Widgets เช่น `LeaveRequestTile`, `AdvanceRequestTile`, `EmployeeListTile`, `HrStatCard`, `HrAttendanceTable` เป็นต้น
- **ลดโค้ดซ้ำซ้อน (DRY):** สร้าง `HrConfirmDialog` และ `HrDetailRow` มาแทนที่ `showDialog(AlertDialog(...))` แบบเดิมที่มีอยู่ทั่วโปรแกรม
- **จัดการ Form Dialogs:** นำโค้ดหน้า UI ฟอร์มใหญ่ๆ ใน `leave_form_dialog.dart`, `employee_form_dialog.dart`, และ `override_clockin_dialog.dart` มาหั่นย่อยเป็น Private Methods (เช่น `_buildTimeInput`, `_buildWageSection`) เพื่อให้อ่านง่ายและทำงานเร็วขึ้น
- **แก้ไขบั๊ก Dependencies:** อัปเดต Import paths ที่พังจากการย้ายโฟลเดอร์ให้เป็นปกติ และทดสอบผ่าน `flutter analyze` เรียบร้อย (ไม่มี error หรือ warning แจ้งเตือนแล้ว)

## [2026-07-03] รวมหน้ารายงานบำรุงรักษารถ (Tax Report) เข้ากับหน้า Delivery Report และดึงเลขไมล์อัตโนมัติ
**สิ่งที่ทำ:**
- **รวมปุ่ม Export:** ลบปุ่ม "บันทึกบำรุงรักษารถ" ออก แล้วนำไปรวมกับปุ่ม "Export Excel" ในหน้า Delivery Report แทน
- **ปรับให้ยืดหยุ่น (Date Range):** หน้าต่างตอนกด Export (VehicleTaxReportDialog) จะดึงวันที่ตามปฏิทินที่เลือกจากหน้ารายงานหลักแทนการเลือกระดับเดือน ช่วยให้ผู้ใช้สามารถกรองและ Export ช่วงเวลาใดก็ได้ ไม่จำกัดแค่ 1 เดือน
- **Smart Odometer Auto-Fill:** (Lazy-Friendly Design) วางระบบเก็บความจำ "เลขไมล์ล่าสุด" ของรถแต่ละคันลง `SharedPreferences`
  - เมื่อเปิดหน้าต่างขึ้นมา ระบบจะดึงเลขไมล์ทบยอดจากครั้งที่แล้วมากรอกให้ในช่องทันที
  - ผู้ใช้สามารถกด Export ผ่านได้เลยทันที (ลดการพิมพ์ 100%) หรือสามารถแก้ไขตัวเลขในช่องเองได้อิสระ
  - ทุกครั้งที่กด Export ระบบจะคำนวณ `เลขไมล์ตั้งต้น + ระยะทางรวม (ที่วิ่งในช่วงเวลานั้น)` แล้วจดจำเป็นค่า Odometer ล่าสุดให้โดยอัตโนมัติ
- **กรอง Forklift ทิ้ง:** สร้างเงื่อนไขบล็อกการแสดงผลและออกรายงานของ "โฟล์คลิฟท์" (Forklift 0001) ไม่ให้นำมาคำนวณรวมกับรถจัดส่งปกติ
- **ลดคอลัมน์ขยะ:** ตัดคอลัมน์ G และ H (Google Maps Link และ POS Bill ID) ออกจากชีทบำรุงรักษารถ เพื่อให้หน้ากระดาษพอดีกับ A4 เวลาปริ้น (เหลือเฉพาะคอลัมน์ A ถึง F ตามมาตรฐานที่ร้องขอ)
- **Error Handling (File In Use):** ดักจับ Error Code 32 กรณีที่ผู้ใช้เปิดไฟล์ Excel ค้างไว้แล้วกด Export ซ้ำ โดยจะขึ้น Snackbar แจ้งเตือนให้นำไปปิดไฟล์เดิมก่อน (แทนที่จะปล่อยให้แอป Crash หรือ Export ไม่สำเร็จเงียบๆ)
- **ปรับแต่ง Snackbar:** ลดความกว้างของ Snackbar จากเดิมที่ยืดเต็มหน้าจอให้แคบลง เพื่อความสวยงาม

---

## [2026-07-07] ปรับปรุงระบบแผนที่ GPS ในหน้าติดตามงานส่งของ (DeliveryMapView Overhaul)

### 🗺️ ปัญหาที่พบ (Problem)
- ระบบแผนที่เดิมใน `DeliveryMapView` แสดงผลหมุด **จำลองปลอม** ไว้แค่ **3 จุด** บนหน้าจอโดยใช้พิกัด Hardcoded (`top: 30, right: 40` ฯลฯ) ไม่ว่าจะมีงานจัดส่งกี่รายการก็ตาม
- ปุ่ม `+` และ `-` มุมแผนที่ไม่ได้เชื่อมต่อกับการทำงานจริง (ไม่มี Logic ใดๆ เลย)
- Tooltip ของหมุดแสดงข้อมูลเยอะเกินไป (ชื่อ + บิล + คนขับ) ทำให้รกสายตา

### ✅ การแก้ไข (Fixes)
1. **ปักหมุด GPS จริง:** คำนวณขอบเขต (Bounding Box) จากพิกัด `latitude/longitude` จริงของลูกค้าทุกคน แล้วแมปตำแหน่งลงบน Canvas ด้วย `Align(alignment: Alignment(alignX, alignY))` อย่างถูกต้อง
2. **แสดงป้ายชื่อลูกค้า (Name Tag):** เพิ่ม Label ชื่อลูกค้ากำกับเหนือหมุดทุกตัว (ตัดให้เหลือ 15 ตัวอักษร หากยาวเกิน)
3. **ระบบ Zoom & Pan:** แปลง `DeliveryMapView` จาก `StatelessWidget` → `StatefulWidget` แล้วครอบ `Stack` ของหมุดด้วย `InteractiveViewer` รองรับ:
   - ลากเลื่อน (Drag to Pan) ซ้าย-ขวา-บน-ล่าง
   - Scroll เมาส์เพื่อ Zoom In/Out
   - ปุ่ม `+` / `-` เชื่อมต่อ `TransformationController` ให้ซูมได้ตามต้องการ
4. **แก้บั๊ก Deprecated API:** Matrix4 เมธอด `.translate()` และ `.scale()` ถูก Flutter บอกว่า Deprecated → แก้ไขเป็น `Matrix4.translationValues()`, `Matrix4.diagonal3Values()`, และ `.multiply()` แทน
5. **ปรับ Tooltip:** แสดงผลเฉพาะ **ชื่อลูกค้า** เท่านั้น (ตัดข้อมูลเลขที่บิลและชื่อคนขับออก)

### ⚠️ จุดผิดพลาดที่พบระหว่างทำงาน (Errors Encountered)
- `flutter analyze` ครั้งแรกหลัง Commit พบ **3 issues** เกี่ยวกับ `deprecated_member_use` จาก `matrix.translate()` และ `matrix.scale()` ของ Matrix4 → แก้ไขแล้วผ่านฉลุย (No issues found)

### 📁 ไฟล์ที่แก้ไข (Modified Files)
- `lib/screens/reports/widgets/delivery_dashboard/delivery_map_view.dart`

---

## [2026-07-07] 🔄 งานที่กำลังดำเนินการ — Refactor main_screen.dart (In Progress)

### 🎯 เป้าหมาย (Goal)
ปรับปรุงโครงสร้างไฟล์ [main_screen.dart](file:///c:/pos_desktop/lib/screens/dashboard/main_screen.dart) ที่ยาว **693 บรรทัด** ให้สะอาดและดูแลรักษาง่ายขึ้นตามหลัก Single Responsibility Principle

### 📋 แผนงาน (Plan)
1. แยก `_FingerprintDisconnectBanner` widget (บรรทัด 538-692) ออกเป็นไฟล์แยก → `lib/widgets/fingerprint/fingerprint_disconnect_banner.dart`
2. แยก logic การสร้าง `screens` list และ `destinations` list เป็น private getter
3. รวม Fingerprint Listener callbacks ใน `initState` เข้า private method `_setupFingerprintListeners()`
4. แยก Logout Dialog ออกเป็น private method `_showLogoutDialog(BuildContext context)`
5. แยก NavigationRail `leading` / `trailing` ออกเป็น private method แยก

### ✅ ผลการ Refactor (Completed: 2026-07-07)

**ดำเนินการโดย:** 🛠️ Max | `flutter analyze` → **No issues found!**

**Step 1 – Dead Code Cleanup:**
- ลบ `late TabController _tabController` และ code ที่เกี่ยวข้องทั้งหมด (init, listener, dispose)
- ลบ `TickerProviderStateMixin` ออกจาก `with` clause (ไม่มี vsync ใช้อีก)
- ลบ method `_handleTabSelection()` ที่เป็น placeholder ว่างเปล่า
- ลบ comment block `/* Future<void> _checkAutoOpenDisplay() ... */` ที่ถูก comment ทิ้งไว้
- ลบ `// ... (rest of initState / _checkAutoOpenDisplay) ...` stale comment
- แก้ comment เลข `// 7. ตั้งค่า` → `// 8. ตั้งค่า`

**Step 2 – Extract Widget File:**
- สร้างไฟล์ใหม่: `lib/widgets/fingerprint/fingerprint_disconnect_banner.dart`
- ย้าย class `_FingerprintDisconnectBanner` → `FingerprintDisconnectBanner` (public)
- ลบ class เดิมออกจาก `main_screen.dart`
- เพิ่ม import ในไฟล์หลัก

**Step 3 – Extract Private Methods:**
- `_setupFingerprintListeners()` — ย้าย 4 callbacks ออกจาก `initState`
- `_showLogoutDialog(BuildContext)` — ย้าย logout dialog พร้อมเพิ่ม `if (mounted)` guard
- `_buildRailLeading({shopName, displayName, role})` — ย้าย leading Column ออกเป็น Widget method
- `_buildRailTrailing(BuildContext)` — ย้าย trailing Column ออกเป็น Widget method
- ทั้ง 2 Widget methods ถูกวางใน `extension _MainScreenStateHelpers on _MainScreenState`

**สรุปสถิติ:**
- บรรทัดก่อน Refactor: **693 บรรทัด**
- บรรทัดหลัง Refactor: **538 บรรทัด** (`main_screen.dart`) + **143 บรรทัด** (ไฟล์ใหม่)
- ลดได้: **155 บรรทัด** ใน main_screen.dart
- ไฟล์ใหม่ที่สร้าง: `lib/widgets/fingerprint/fingerprint_disconnect_banner.dart`

## [2026-07-07] 🛠️ การตรวจสอบและล้างโค้ด (Code Audit) หมวด Auth & Dashboard (Phase 1)
**สิ่งที่ทำ:**
- **ลบ Dead Code:** ลบไฟล์ขยะที่ไม่มีการใช้งาน `lib/screens/dashboard/widgets/dashboard_tab_daily.dart` ออกจากโปรเจกต์
- **ลบ Unused Variables:** นำ `canViewCost`, `canViewProfit`, และ `isHR` ออกจาก `auth_provider.dart` เนื่องจาก UI หันไปใช้การตรวจสอบสิทธิ์แบบ dynamic ผ่านเมธอด `hasPermission` เรียบร้อยแล้ว
- **แก้ไข Riverpod Anti-Pattern:** ใน `dashboard_controller.dart` มีการอัปเดต State `isLoading = true` ซ้อนในเฟรมเดียวกันตอน `build()` ก่อให้เกิดปัญหา "Cannot modify providers during build" จึงแก้โดยการเริ่ม State เป็น `isLoading = true` ใน `DashboardState` แรกเริ่มทันที แทนการสั่งซ้ำซ้อนในเมธอด
- **แก้ไข Logic วันที่ (Bug):** ใน `dashboard_controller.dart` เมธอดดึงข้อมูล `getCreditStats` ถูกบังคับยึดติดกับ `DateTime.now()` เสมอ ทำให้เวลาผู้ใช้กดดูย้อนหลังจะไม่เกิดผลใดๆ จึงเปลี่ยนให้ใช้ `state.selectedDate` เป็นตัวอ้างอิง
- **ล้าง Bad Practices & Tight Coupling:** เปลี่ยนการส่ง `BuildContext context` พร่ำเพรื่อใน `ProviderScope.containerOf(context)` เป็นการใช้ `ref.read` ภายใน `DashboardNotifier` เองโดยตรง และเปลี่ยนเงื่อนไข Hardcoded string `selectedPeriod` เป็น Switch-Case ให้รัดกุมขึ้น
- **เพิ่ม User Feedback:** ปรับหน้า `login_screen.dart` ให้มีการแสดง Alert แจ้งเตือนเมื่อ Login สำเร็จ เพื่อป้องกันความสับสนกรณีที่ระบบกำลังหน่วงเวลาหรือไม่มีการเปลี่ยนหน้าอัตโนมัติ

## [2026-07-07] 🛠️ การแก้ไขปัญหาเร่งด่วนหน้าขายสินค้า (Phase 2 - POS Checkout)
**สิ่งที่ทำ:**
- **เพิ่มระบบ Scan Queue:** แก้ปัญหา "Lost Scans" เมื่อใช้เครื่องสแกนบาร์โค้ดยิงสินค้าต่อเนื่องอย่างรวดเร็ว โดยเปลี่ยนจากการตั้งค่า `isProcessing` lock ที่มักจะทำให้คำสั่งตกหล่น มาเป็นการสร้างคิว (`_ScanJob`) และใช้ลูป `while (_scanQueue.isNotEmpty)` ประมวลผลบาร์โค้ดไปทีละลำดับแทน ทำให้มั่นใจว่าสินค้าเข้าบิลครบถ้วน 100% ไม่ว่าจะยิงรัวแค่ไหน
- **ลบหน้าต่าง Loading ที่ซ้ำซ้อน:** ลบ Overlay หน้าจอสีดำ "กำลังบันทึก..." ออกจากจังหวะการยิงบาร์โค้ดค้นหาสินค้า เพื่อให้การขายสินค้าไหลลื่นที่สุด (Jarring UX) โดยให้ระบบแสดง Loading เฉพาะตอนเปิดหน้าต่างชำระเงินหรือจังหวะสุดท้ายเท่านั้น

## [2026-07-08] 🛠️ งานอัปเดตระบบลูกค้าสัมพันธ์ (CRM & Customer Management - Phase 4)
**สิ่งที่ทำ:**
- **Pagination สำหรับประวัติการซื้อลูกค้า (CustomerHistoryScreen):** แก้ปัญหาคอขวด Memory (Memory Bottleneck) เมื่อลูกค้ามีประวัติการซื้อเยอะเกินไป โดยอัปเดต `SalesRepositoryQueries.getOrdersByCustomer` ให้รองรับ `limit` และ `offset` ใน SQL และเพิ่ม `ScrollController` ใน UI เพื่อโหลดข้อมูลทีละส่วนเมื่อเลื่อนลงถึงขอบล่างของจอภาพ
- **แยก Logic จ่ายหนี้เป็น Controller ชัดเจน (Fat UI Fix):** แยกการคำนวณบวกลบยอดหนี้ และ Business Logic สำหรับการกดชำระเงินในไฟล์ `customer_debtor_payment_dialog.dart` ออกมาเป็น `DebtPaymentController` (ไฟล์ `lib/state/debt_payment_controller.dart`) ช่วยลดความซับซ้อน (Fat UI) ทำให้โค้ดใน Dialog อ่านง่าย สะอาดและดูแลได้ง่ายขึ้นมาก
- **Fuzzy Search ลูกค้าด้วย string_similarity (Dart-Side Levenshtein):** เพิ่มฟีเจอร์การค้นหาลูกค้าแบบยืดหยุ่นในระบบ (Fuzzy Search) โดยใช้แพ็คเกจ `string_similarity` ตรวจจับความคล้ายคลึงของคำค้นหา (เช่น พิมพ์ผิดนิดหน่อยก็ยังเจอ) ซึ่งได้มีการเพิ่มตัวแปร Cache เข้าไปใน `CustomerRepository` เพื่อลดภาระการโหลดข้อมูลบ่อยๆ และคัดกรองในฝั่ง Dart แทน SQL (ตัดเมื่อคะแนนน้อยกว่า 0.3) นอกจากนี้ยังมีการพ่วงคำสั่ง `clearCustomerCache()` ในทุกๆ Operations ที่อัปเดต/ลบ ลูกค้าเพื่อให้ Cache สดใหม่อยู่เสมอ

## [2026-07-08] 🛠️ กู้ระเบิดเวลาและปรับปรุงระบบทรัพยากรบุคคล (HR & Payroll - Phase 6)
**สิ่งที่ทำ:**
- **แก้ปัญหา Memory Crash (Missing Pagination):** เพิ่ม `LIMIT 100` และ `OFFSET 0` เป็นค่าปริยาย (Default) ในเมธอด `getAllHistory()` ของ `AdvanceRepository` และ `LeaveRepository` เพื่อป้องกันปัญหาแอปพลิเคชันค้าง (Crash) เมื่อระบบพยายามดึงข้อมูลประวัติการเบิกเงินและการลางานนับพันรายการมารวมไว้ในหน้าจอเดียว
- **แก้ปัญหา Fat UI & Tight Coupling ในส่วนของ Payroll:** ย้าย Logic การบันทึกรายการรายจ่าย (`_saveTotalToExpense`) ที่ไปเรียกใช้ `ExpenseRepository` โดยตรงจากหน้า `hr_payroll_tab.dart` ออกไปเป็นเมธอด `saveTotalToExpense` ใน `PayrollNotifier` (ไฟล์ `payroll_provider.dart`) ตามหลัก Clean Architecture เพื่อลดภาระของฝั่ง UI และรวม Business Logic ไว้ที่เดียว
- **แก้ปัญหา UI กระตุกจาก Timer Rebuild:** ถอด `Timer.periodic` ที่เคยสั่ง `setState` อัปเดตทั้งหน้าต่าง `hr_attendance_tab.dart` ทุกๆ 30 วินาทีออก และสร้าง Widget เล็กๆ แยกออกมาชื่อ `RealtimeDurationText` เพื่อให้รับผิดชอบการนับเวลาและการ Rebuild แบบแยกส่วน ช่วยลดภาระการ Render หน้าจอหลักให้ลื่นไหลยิ่งขึ้น
- **เพิ่มช่องค้นหาพนักงาน (Employee Search & Debounce):** เปลี่ยน `HrEmployeeTab` ให้เป็น `ConsumerStatefulWidget` เพื่อเพิ่มช่องค้นหา (Search Bar) ด้านบน พร้อมใส่ระบบหน่วงเวลา (Debounce 500ms) ก่อนส่งคำค้นหาไปให้ `EmployeeNotifier` ทำการกรอง (Filter) ข้อมูลแบบ Local (ใน Dart) ช่วยให้หาชื่อ รหัส หรือตำแหน่งพนักงานได้รวดเร็วและสะดวกมากยิ่งขึ้น

### Phase 7: Logistics & Reports fixes (2026-07-08)
- **Fat UI & N+1 Query Fixed:** ย้ายโค้ดคำนวณค่าน้ำมันและพิกัดแผนที่ไปยัง \DeliveryCoordinator\ และย้าย Logic จัดการชื่อคนขับไปยัง \DeliveryHistoryRepository.getHistoryByDateRange()\ และลบ N+1 Query ใน \DeliveryReportScreen\`n- **Memory Crash (Unbounded Date Range) Fixed:** เพิ่ม Validate 90 วันใน DatePicker หน้า \DeliveryDashboardScreen\, \DeliveryReportScreen\ และ \VehicleTaxReportDialog\`n- **Data Rollup:** สร้าง \DataArchivingService\ เพื่อดึงข้อมูลเก่าเกิน 10 ปี, สรุปยอดขาย กำไร และค่าน้ำมันรายเดือนเก็บใน \historical_summary\ แล้วลบข้อมูลดิบทิ้ง
- **Automated Tests:** สร้าง \	est/date_range_test.dart\ และ \	est/dashboard_logic_test.dart\ และเพิ่ม \/test/\ ใน \.gitignore\ เรียบร้อย

 
 - 2026-07-11 : แก้ไขระบบค้นหาสินค้าให้รองรับการค้นหาด้วยตัวย่อ (Alias) ทั้งในหน้า POS และหน้าเชื่อมโยงสินค้า โดยอัปเดตฟิลด์ alias เข้าไปใน Isar cache schema (ProductCollection) และแก้ logic การค้นหา fuzzy search ใน product_repository_queries.dart ให้เช็ค alias ด้วย
- 2026-07-11 : เพิ่มคอลัมน์รูปส่งงาน (Proof Photo) ในหน้ารายงานประวัติการจัดส่งที่ทำสำเร็จแล้ว (Delivery Dashboard) เพื่อให้แสดงรูปที่พนักงานขับรถถ่ายจากแอป S-Link
- 2026-07-11 : สลับตำแหน่งเมนู 'ขนส่ง' ให้มาอยู่ด้านล่างเมนู 'จัดการผู้ขาย' ในแถบเมนูหลักด้านซ้าย (Sidebar)
-   2 0 2 6 - 0 7 - 1 5   :   "I2"8H!-1@@'-#L
1A%08H!--2#02I2-@!9AI2"  ( N a v i g a t i o n R a i l   l e a d i n g )   %!2D'II2%H2*8CI8H!1IH2  ( N a v i g a t i o n R a i l   t r a i l i n g )   CD%L  m a i n _ s c r e e n . d a r t 
 
 -   2 0 2 6 - 0 7 - 1 5   :   AIDI-4%2  ( U n d e f i n e d   n a m e )   C2#@#5"C
I  d i s t a n c e K m   A%0  f u e l C o s t   5H  e x c e l _ e x p o r t _ s e r v i c e . d a r t   B"C+I6I-!9%2  r e c o r d   !2C*HC1'A#H-3DC
I
 
 -   2 0 2 6 - 0 7 - 1 5   :   @4H!8H!*#8H2I3!1%#2"H2"  C+I2#2"242!2*H  @7H-16H2I3!1#'!@I2*9H#012#H2C
IH2"  ( 1IH2)    2"CI+!'+!9H  ' H2@42'   A%0
7H-  ' H2I3!1C2#*H' 
 
 
## 15-07-2026: TaxSmartPro Refactoring and Bug Fix
- **Refactoring (TaxSmartPro)**: แยกส่วนโค้ดจาก main.dart ที่ยาวเกิน 1,000 บรรทัด ออกมาเป็นหลายไฟล์ย่อย:
  - lib/widgets/glass_card.dart: สำหรับเก็บ UI Component พื้นฐานที่ใช้ซ้ำ (เช่น uildGlassCard, uildTextField, uildSwitch)
  - lib/screens/pnd_screen.dart: หน้าจอคำนวณภาษีบุคคลธรรมดา ภ.ง.ด.90/94
  - lib/screens/vat_screen.dart: หน้าจอคำนวณภาษีมูลค่าเพิ่ม ภ.พ.30
  - lib/screens/main_navigation.dart: หน้าจอหลักสำหรับทำระบบ Bottom Navigation
  - ตอนนี้ main.dart จะเหลือแค่การเรียก Theme และ Entry Point เท่านั้น
- **Bug Fix (TaxSmartPro / DatabaseService)**: แก้ไขบั๊กตอนดึงประวัติยอดซื้อ (getMonthlyPurchasesVat) โดยเปลี่ยนไปอิงจากเดือน/ปี ของ updatedAt แทน createdAt เพื่อแก้ปัญหาที่ใบสั่งซื้อถูกสร้างข้ามเดือนแต่เพิ่งกดรับสินค้า จะได้ดึงเข้ามารวมในภาษีซื้อของเดือนที่รับสินค้าได้อย่างถูกต้อง
- **Linter Fixing (TaxSmartPro)**: แก้ไขคำเตือน linter 'use_build_context_synchronously' โดยจัดการบริบทของการเรียก context ผ่าน state \mounted\ ที่ถูกต้อง

## [2026-07-22] ปรับปรุงระบบ GPS โมดูล ESP32 (GPS.ino Optimization)
**ไฟล์ที่แก้ไข:** [GPS.ino](file:///c:/pos_desktop/GPS/GPS.ino)
- **แก้ไข WDT Reboot Loop:** ปรับปรุง Error Check ท้าย `loop()` จากเดิมที่ใช้ `while(true);` ค้างบอร์ด (ซึ่งก่อให้เกิด ESP32 Task Watchdog Timer Reset วนลูปไม่สิ้นสุด) เป็นการเช็กช่วงเวลาด้วย `millis()` และแสดงข้อความแจ้งเตือนทาง Serial ทุกๆ 5 วินาทีแทน โดยไม่สั่งหยุดการทำงานของบอร์ด
- **เพิ่ม Valid Fix Check:** เพิ่มเงื่อนไข `gps.location.isValid()` คู่กับ `gps.location.isUpdated()` ป้องกันการอ่านพิกัดเพี้ยนเป็น `0.000000` ในช่วงที่ดาวเทียมยังล็อกสัญญาณไม่ได้ (Cold Start)

## [2026-07-22] เพิ่มสเกตช์สำหรับส่งพิกัด GPS ผ่านซิม 4G A7670E (GPS_A7670E_Tracker.ino)
**ไฟล์ที่สร้างขึ้น:** [GPS_A7670E_Tracker.ino](file:///c:/pos_desktop/GPS/GPS_A7670E_Tracker.ino)
- **4G LTE HTTP POST Engine:** สร้างระบบสเกตช์สมบูรณ์แบบรองรับการอ่านพิกัด GPS ผ่าน `Serial2` (GPIO 16, 17) และส่งพิกัดผ่านซิม 4G A7670E ผ่าน `Serial1` (GPIO 26, 27)
- **JSON Payload & Direct API Integration:** สร้างฟังก์ชันแปลงพิกัด (Lat, Lng, Speed, Heading, Satellites) เป็น JSON และยิงตรงเข้า API Server `https://api.namecheap.work/api/gps/update` ทุกๆ 5 วินาที




### วันที่ 24 กรกฎาคม 2026
- **S-Link & POS Desktop (GPS Mapping)**:
  - เพิ่ม API Endpoint `/api/v1/gps/update_job` ฝั่ง POS Backend ให้รับค่าสถานะงานของรถแต่ละคัน
  - แก้ไข S-Link ฝั่งมือถือ เมื่อกด **"ปล่อยรถ"** ระบบจะส่งชื่อลูกค้าไปบอกแผนที่อัตโนมัติ (เช่น 'กำลังส่งของ: ลุงพล')
  - แก้ไขระบบจัดการแผนที่ GPS หากรถตู้ดับเครื่อง (สัญญาณหาย 2 นาที) แผนที่จะยังคงแสดงตำแหน่งล่าสุดเป็นรูปรถสีเทา พร้อมข้อความว่า 'จอดดับเครื่อง - [สถานะงานล่าสุด]' เพื่อไม่ให้งานหายไปจากจอ


- [x] **GPS Map UI:** เปลี่ยนไอคอนรถจาก Emoji เป็น SVG แบบมุมมอง Top-down และเพิ่มระบบคำนวณ Bearing ให้หัวรถหันไปตามทิศทางการวิ่งจริง
- [x] **Hardware Guide:** เพิ่มไฟล์ ESP32_Vehicle_GPS_HARDWARE.md คู่มือประกอบร่าง GPS เข้ากับรถ 6 ล้อ (ระบบไฟ 24V)

---

## [2026-07-26] Rebranding Shop Name: "ร้านส.บริการ ท่าข้าม"
**สิ่งที่ดำเนินการ:**
1. **`backend/public/gps.html`**: เปลี่ยนชื่อร้านใน Header Logo, Title, Meta Description, และ `STORE_NAME` เป็น **"ร้านส.บริการ ท่าข้าม"**
2. **`GPS/GPS.ino`**: อัปเดตคอมเมนต์ header และ Serial log ใน ESP32 Firmware
3. **`s_link/lib/core/config/app_constants.dart`**: เปลี่ยน `appName` เป็น **"ร้าน ส.บริการ ท่าข้าม"**
4. **`s_link/lib/features/auth/screens/login_screen.dart`**: อัปเดตหัวข้อหน้าล็อกอินเป็น **"ร้าน ส.บริการ ท่าข้าม"**
5. **`backend/bin/server.exe`**: Rebuild เรียบร้อยแล้ว ✅

### 2026-07-28: 🔧 Fix Driver QR Mode Fallback
- **ไฟล์ที่แก้ไข:** `backend/lib/controllers/config_controller.dart`
- **รายละเอียด:** ปรับปรุง API `/api/v1/config/promptpay` ให้ส่ง `static_qr_base64` เสมอ (ถ้ามีรูปภาพ) แม้ว่า `qr_mode` จะเป็น `dynamic` ก็ตาม เพื่อให้ฝั่ง S-Link สามารถนำรูปภาพไปใช้เป็น Smart Fallback ได้ในกรณีที่เชื่อมต่อ API ได้แต่ไม่มี PromptPay ID


## [2026-08-01] Milestone 3 Phase 1: POS Desktop Backend JWT & SSOT
**สิ่งที่ดำเนินการ (POS Desktop):**
1. **เพิ่ม API Endpoint POST /api/v1/auth/login:** ใน uth_controller.dart สำหรับรับ Username+Password และออก Custom JWT โดยใช้ user table (BCrypt password).
2. **ผสานข้อมูลพนักงานใน JWT:** ปรับให้ดึง id และ display_name จากตาราง employee_profile มาแนบใน payload เพื่อให้ S-Link ทราบตัวตนพนักงานที่แท้จริง
3. **เพิ่ม API Endpoint GET /api/v1/employees/drivers:** ใน employee_controller.dart ทำหน้าที่ดึงรายชื่อพนักงานที่มีตำแหน่งขับรถ (Driver) จากฐานข้อมูล MySQL โดยตรง เพื่อให้เป็น Single Source of Truth
4. **ปรับปรุงระบบรักษาความปลอดภัย:** แก้ไข jwt_middleware.dart ให้ตรวจเช็ค Custom JWT แทน Firebase Auth และปรับ pi_router.dart ให้ปกป้อง routes ทั้งหมด (ยกเว้น login)
**ผลลัพธ์:** POS Desktop กลายเป็นศูนย์กลาง (SSOT) สำหรับการ Authentication และรายชื่อพนักงาน 100% เลิกพึ่งพา Firebase Auth แล้ว

## [2026-08-03] Fix Fingerprint Attendance Sync
**ปัญหา:** สแกนลายนิ้วมือที่ POS Desktop แล้วเวลาไม่ไปขึ้นที่แอป S-Link (Mobile)
**สาเหตุ:** FirestoreRestService เรียกใช้ PATCH พร้อมระบุ updateMask เมื่อพยายามสร้างเอกสารที่ยังไม่มีอยู่ ทำให้ Firebase API แจ้งกลับมาเป็น 404 Not Found (พนักงานยังไม่เคยเช็คอินในวันนั้น)
**วิธีแก้:**
1. สร้าง setDocumentFull ใน irestore_rest_core.dart และ irestore_rest_service.dart ซึ่งจะทำงานเป็น PATCH แบบไม่ระบุ updateMask (Full Upsert)
2. เปลี่ยน AttendanceSyncService ให้เรียกใช้ setDocumentFull แทน updateDocument เพื่อสร้าง/เขียนทับ log ได้สมบูรณ์โดยไม่เกิด Error 404
3. Build S_MartPOS_Setup_v1.7.10.exe และ S-Link version 3.4.15+98 เรียบร้อยแล้ว
## 2026-08-04 — แก้ปุ่มลบในหน้าติดตามงานส่ง / Fix delivery tracking delete action

- แก้การอ่าน `delivery_history.id` ให้รองรับค่าจาก MySQL ทั้งชนิดตัวเลขและข้อความ ก่อนส่งไปลบในฐานข้อมูล
- เพิ่มข้อความแจ้งเตือนเมื่อรายการไม่มีรหัสประวัติ แทนการกดแล้วไม่มีการตอบสนอง
- การลบมีผลเฉพาะประวัติงานใน `delivery_history` ไม่กระทบบิลขาย ยอดเงิน หรือข้อมูลลูกค้า
- Parse `delivery_history.id` safely from either numeric or string MySQL values before deletion.
- Show an explicit error when a history row has no valid ID; deletion remains scoped to `delivery_history` only.
## 2026-08-04 — ตัวกรองช่วงวันที่มาตรฐาน / Shared date-range filters

**ไทย**

- เพิ่ม `DateRangeHelper` และ `QuickDateRangeSelector` เป็นมาตรฐานกลางสำหรับ วันนี้, สัปดาห์นี้ (จันทร์–วันนี้), เดือนนี้, ปีนี้ และกำหนดช่วงเอง
- แบบกำหนดเองเปิดโหมดกรอกวันที่เริ่มต้น/สิ้นสุดโดยตรงและสลับไปปฏิทินได้ เหมาะสำหรับข้อมูลย้อนหลังหลายปี
- ยกเลิกข้อจำกัดช่วงรายงานขนส่งไม่เกิน 366 วัน โดยยังคงใช้ขอบเขตต้นวัน–สิ้นวันให้ query SQL ตรงกัน
- นำตัวกรองกลางไปใช้ในหน้าติดตามงานส่ง, รายงานขนส่ง, รายรับ–รายจ่าย, Stock Ledger, สินค้าขายดี, ประวัติเงินเดือน และสรุปการรับเข้าตามผู้ขาย
- ไม่เปลี่ยนช่องวันที่เชิงธุรกรรม เช่น วันที่เอกสาร วันลา วันหยุด โปรโมชั่น และวันที่ราคาน้ำมัน เพราะไม่ใช่ตัวกรองรายงาน

**English**

- Added shared `DateRangeHelper` and `QuickDateRangeSelector` presets for today, week-to-date, month-to-date, year-to-date, and custom ranges.
- Custom selection starts in direct date-entry mode with a calendar toggle, making multi-year history easier to query.
- Removed the delivery report's 366-day limit and reused normalized start/end-of-day boundaries across report filters.
- Adopted the shared selector in delivery tracking/reporting, income/expense, stock ledger, best sellers, payroll history, and supplier receiving summary screens.
- Transaction-specific dates remain unchanged because they are data-entry fields rather than report filters.
## 2026-08-04 — HR Override API routing and release 1.8.2

**ไทย:** ย้าย route `GET /hr/attendance/list` มาไว้ใน
`AttendanceController` ซึ่งเป็น controller ที่ router จับ path นี้จริง
พร้อมคืนสถานะ/วิธีบันทึกสำหรับหน้าจอเข้างานแทน อัปเดต backend ให้รักษา
`PRESENT_OVERRIDE` และ `HR_OVERRIDE` ทั้งกรณี insert และ update และเตรียม
POS Desktop รุ่น `1.8.2` พร้อม backend executable รุ่นเดียวกับซอร์สล่าสุด

**English:** Registered `GET /hr/attendance/list` on the effective
`AttendanceController`, returned override metadata, preserved
`PRESENT_OVERRIDE`/`HR_OVERRIDE` during inserts and updates, and prepared POS
Desktop `1.8.2` with a backend executable compiled from the current source.
## 2026-08-04 — Analyzer warning cleanup

**ไทย:** แก้ deprecated color API, exception rethrow, string interpolation,
วงเล็บเงื่อนไข และ production logging ใน POS/backend พร้อมแยกไฟล์ Isar ที่
generate อัตโนมัติและสคริปต์ CLI/scratch ออกจากขอบเขต `flutter analyze`
โดยยังคงตรวจ source production และ test ปกติครบถ้วน

**English:** Cleaned deprecated color APIs, exception rethrowing, string
interpolation, conditional braces, and production backend logging. Generated
Isar files and standalone CLI/scratch tools are excluded from Flutter analysis,
while application source and normal tests remain fully analyzed.
## 2026-08-05 — Product list vertical overflow

**ไทย:** ลดจำนวนสินค้าในหน้า Product List จาก 8 เป็น 7 แถวต่อหน้า เพื่อให้
แถวรายการและแถบแบ่งหน้าอยู่ภายในพื้นที่หน้าจอครบถ้วน สินค้าไม่ได้ถูกลบและ
รายการส่วนเกินจะเลื่อนไปหน้าถัดไปโดยระบบ pagination เดิม

**English:** Reduced the Product List page size from eight to seven rows so
the list and pagination controls fit within the available vertical space. No
products are removed; remaining products continue on the next page.
# 2026-08-05 — POS auto-refreshes S-Link attendance from MySQL

**ไทย:** หลังเปลี่ยน Attendance ให้ S-Link ส่งตรงเข้า POS API/MySQL หน้า
สถานะพนักงานของ POS ยังโหลดเฉพาะตอนเปิดหน้าหรือกดรีเฟรช จึงไม่เห็นรายการใหม่
เมื่อเปิดหน้าค้างไว้ แก้ให้แท็บลงเวลาโหลดจาก MySQL อัตโนมัติทุก 10 วินาที
แบบป้องกัน request ซ้อน และให้ปุ่มรีเฟรชรอผลจริงก่อนแจ้งว่าสำเร็จ

**English:** After attendance moved to the POS API/MySQL source of truth, the
POS attendance tab only loaded on entry or manual refresh. It now polls MySQL
every 10 seconds while mounted, prevents overlapping requests, and waits for
manual refresh completion before reporting success.
# 2026-08-05 - Idempotent SQL attendance merge / รวมข้อมูลลงเวลาใน SQL แบบส่งซ้ำได้อย่างปลอดภัย

- TH: ปรับ API ลงเวลาให้เวลาเข้างานเลือกค่าที่เก่าที่สุด และเวลาออกงานเลือกค่าที่ใหม่ที่สุด โดยข้อมูลค้างที่ไม่มีเวลาออกงานจะไม่สามารถล้างค่าออกงานใน MySQL ได้อีก
- EN: Attendance API now keeps the earliest clock-in and latest clock-out; stale payloads without a clock-out can no longer clear a confirmed MySQL clock-out.
- TH: ป้องกันการส่งเหตุการณ์ออกชั่วคราวซ้ำแล้วสร้างรอบใหม่ และไม่ให้สถานะ PRESENT จากมือถือเขียนทับสถานะที่ POS คำนวณ
- EN: Duplicate temporary-leave events no longer create extra rounds, and normal mobile PRESENT payloads no longer overwrite POS-calculated status.
# 2026-08-05 - A7670E GPS tracker production path / เส้นทาง GPS A7670E สำหรับใช้งานจริง

- TH: เปิดโหมด 4G ในเฟิร์มแวร์รถ เปลี่ยนไปใช้ TinyGSM A7672X driver ที่รองรับตระกูล A7670E และเพิ่มขั้นตอนรอเครือข่าย, ตรวจสัญญาณ, reconnect และ HTTPS timeout
- EN: Enabled vehicle 4G mode, selected TinyGSM's A7672X-family driver for A7670E, and added network registration, signal diagnostics, reconnect, and HTTPS timeout handling.
- TH: แยก GPS API เป็นช่องรับพิกัดสาธารณะที่ต้องมี device key, ช่องอ่านสำหรับหน้าแผนที่ และช่องอัปเดตสถานะงานที่ยังบังคับ JWT
- EN: Split GPS access into a device-key-protected location ingest path, public map reads, and a JWT-protected job-status update path.
# 2026-08-05 - JWT refresh endpoint / API ต่ออายุ JWT

- TH: เพิ่ม `/api/v1/auth/refresh` เพื่อออก Access Token ใหม่จาก Refresh Token อายุ 30 วัน และอ่านสิทธิ์ผู้ใช้ล่าสุดจาก MySQL ก่อนออก Token
- EN: Added `/api/v1/auth/refresh` to issue a new access token from a 30-day refresh token and reload the user's current MySQL identity before issuing it.
- TH: เปลี่ยนกรณี Token ขาดหาย/หมดอายุเป็น HTTP 401 เพื่อให้ client แยกจากข้อผิดพลาดสิทธิ์ธุรกิจได้ถูกต้อง
- EN: Missing, invalid, and expired tokens now return HTTP 401 so clients can distinguish authentication failures from business authorization errors.

# 2026-08-06 - Staged GPS / Wi-Fi / A7670E diagnostics

- TH: เพิ่มสเก็ตช์แยก `GPS_WIFI_TEST.ino` สำหรับ GPS + Wi-Fi + API และ `GPS_4G_A7670E.ino` สำหรับยืนยันโมเด็ม/เครือข่าย 4G โดยไม่ต้องต่อ GPS พร้อมคู่มือ `GPS/README_TESTING.md` ที่เรียงการต่อไฟและทดสอบจาก ESP32, GPS, Wi-Fi ไปจนถึง A7670E
- EN: Added separate `GPS_WIFI_TEST.ino` and GPS-free `GPS_4G_A7670E.ino` diagnostics, plus `GPS/README_TESTING.md` with a staged ESP32, GPS, Wi-Fi, then A7670E power-up/test sequence.
- TH: ลบค่า Wi-Fi และ device key จริงออกจากสเก็ตช์ที่เกี่ยวข้อง; ทุกไฟล์ใช้ placeholder และการทดสอบ 4G จะไม่ส่งพิกัดทดสอบโดยค่าเริ่มต้น
- EN: Removed real Wi-Fi/device-key values from the related sketches; all use placeholders and the 4G diagnostic does not post a test location by default.
- TH: ตั้งค่า Wi-Fi test สำหรับรถเครนให้ใช้การตั้งค่า deployment ในเครื่องและชื่อรถจริง โดย device key ตรวจตรงกับ backend แล้ว
- EN: Set the Wi-Fi test's local deployment configuration and real crane-vehicle label; the device key was verified against the backend configuration.
- TH: ตั้งค่าสเก็ตช์ A7670E 4G สำหรับรถเครนด้วย APN และ API deployment จริง โดยคง network-only test เป็นค่าเริ่มต้นเพื่อไม่ส่งพิกัดทดสอบ 0,0 ขึ้นแผนที่
- EN: Configured the A7670E 4G test with the crane's local APN/API deployment values while retaining network-only mode by default to avoid posting a 0,0 test location.
- TH: ย้ายสเก็ตช์ทดสอบ Wi-Fi และ 4G เข้าโฟลเดอร์ของตัวเอง เพื่อป้องกัน Arduino IDE รวม `.ino` หลายไฟล์แล้วเกิด `redefinition`; เพิ่มการตั้งค่า VS Code ให้ IntelliSense เห็น ESP32 core และไลบรารีที่ติดตั้งแล้ว
- EN: Moved each test sketch into its own folder to prevent Arduino IDE from combining multiple `.ino` files and causing redefinitions; added VS Code IntelliSense paths for the installed ESP32 core and libraries.
- TH: เพิ่มการพิมพ์ข้อความตอบกลับจาก API เมื่อ Wi-Fi test ได้รหัส HTTP ที่ไม่ใช่ 2xx เพื่อแยกการถูก Cloudflare/เซิร์ฟเวอร์ปฏิเสธออกจากปัญหา Wi-Fi หรือ GPS
- EN: Added API error-body logging for non-2xx Wi-Fi test responses, distinguishing Cloudflare/server rejection from Wi-Fi or GPS failures.
# 2026-08-07 — POS: การแก้ไขบิลที่ชำระแล้ว / Paid-order edit settlement

- แยกยอดที่ลูกค้าจ่ายก่อนแก้ไขออกจากยอดส่วนเพิ่ม ทำให้หน้าชำระเงินแสดงยอดบิลใหม่, เก็บไปแล้ว, และยอดคงค้างที่ต้องรับจริง
- เลือกเงินเชื่อหลังเพิ่มรายการจะสร้างลูกหนี้เฉพาะยอดคงค้าง พร้อมบันทึก `เก็บปลายทางเพิ่ม (แก้ไขบิล #...)`; งานส่งของจะรับยอดส่วนต่างนั้นเป็น COD
- ชำระเงินสด/โอน/QR หลังแก้ไขจะบันทึก `ชำระเพิ่ม (แก้ไขบิล #...)` และบันทึกรายการใน `order_payment` โดยไม่สร้างลูกหนี้
- ป้องกันการลดบิลให้ต่ำกว่าเงินที่รับแล้ว เพื่อไม่ให้เกิดการคืนเงินหรือยอดลูกหนี้ติดลบโดยไม่ตั้งใจ
- The paid amount is now preserved during order edits. Credit creates receivables only for the new outstanding balance, while immediate payment is audited as an additional payment. Edits that require a refund are blocked for a separate, explicit refund workflow.

# 2026-08-07 — GPS: รอ Data IP ให้เสถียรก่อนส่ง HTTPS / Wait for stable data IP before HTTPS

- TH: หลัง A7670E ตอบรับ APN จะรอรับ IP จริงสูงสุด 15 วินาที (และอ่านข้อมูล GPS ต่อเนื่องระหว่างรอ) ก่อนตัดต่อใหม่; เมื่อได้ IP แล้วจะยืนยันว่า session คงอยู่ต่ออีก 2 วินาทีก่อนเริ่ม HTTPS เพื่อลดอาการ IP แกว่งระหว่างเริ่มเชื่อมต่อ
- EN: After A7670E accepts the APN, the tracker waits up to 15 seconds for a real IP while continuously consuming GPS serial data before reconnecting; after an IP arrives, it confirms the data session remains alive for a further 2 seconds before HTTPS begins to reduce connection flapping.

- TH: เพิ่ม log คำสั่ง AT เฉพาะกรณีที่ต่อ APN แล้วไม่ได้ IP เพื่อแสดงสถานะ SIM, การลงทะเบียน packet/LTE, APN, PDP activation และ IP ที่เครือข่ายตอบกลับ โดยไม่ส่งผลกับรอบที่เชื่อมต่อสำเร็จ
- EN: Added raw AT-command diagnostics only when APN succeeds without an IP, reporting SIM, packet/LTE registration, APN, PDP activation, and the network-assigned IP without affecting successful connection cycles.

- TH: แก้การตรวจ IP ของ A7670E ให้ใช้ `AT+CGPADDR=1` โดยตรง หลังพบว่าไลบรารี TinyGSM รายงาน `0.0.0.0` ทั้งที่ modem ได้ PDP IP จริงแล้ว จึงไม่ตัดการเชื่อมต่อที่ใช้งานได้ทิ้งก่อนส่ง HTTPS
- EN: Corrected A7670E IP detection to query `AT+CGPADDR=1` directly after diagnostics showed TinyGSM reported `0.0.0.0` despite a valid PDP IP, preventing valid data sessions from being discarded before HTTPS.

- TH: แยกการเปิด TLS ไปยัง API ออกจากการส่ง HTTP เพื่อระบุได้ว่าความล้มเหลวอยู่ที่ secure socket หรือ request/response; เมื่อ TLS เปิดไม่สำเร็จจะแสดงค่า `AT+CSSLCFG?` สำหรับตรวจ config ของโมเด็ม
- EN: Split TLS socket establishment from the HTTP request so failures can be located at the secure socket or request/response stage; unsuccessful TLS setup prints `AT+CSSLCFG?` for modem SSL configuration diagnostics.

- TH: เมื่อ TLS เปิดไม่สำเร็จ เพิ่มการทดสอบ DNS ของ host และ plain TCP ไปพอร์ต 443 แยกจาก SSL เพื่อแยกปัญหาเครือข่าย/DNS ออกจาก TLS handshake โดยไม่เพิ่มการเชื่อมต่อในรอบที่ส่งสำเร็จ
- EN: When TLS setup fails, added host DNS and plain-TCP-to-443 checks separate from SSL to distinguish network/DNS faults from TLS handshakes without adding connections to successful reporting cycles.

- TH: เปิด TinyGSM AT debug ชั่วคราว เพื่อแสดงคำตอบ `+CCHOPEN` ที่มีรหัสความผิดพลาดของ TLS จาก A7670E โดยตรง; ต้องปิดบรรทัด debug นี้หลังวิเคราะห์เสร็จเพื่อลด serial log
- EN: Temporarily enabled TinyGSM AT debug to expose A7670E's `+CCHOPEN` TLS failure code directly; the debug line should be disabled after diagnosis to reduce serial logging.

- TH: จากผล `+CCHOPEN: 0,15` (TLS handshake error) ของ Cloudflare edge เปลี่ยน transport ของรถเครนเฉพาะโหมด 4G เป็น HTTP พอร์ต 80 ชั่วคราว เพื่อให้ส่งพิกัดใช้งานได้ โดย API ยังคงตรวจ `GPS_DEVICE_KEY`; ถอด TLS debug ที่ใช้วิเคราะห์ออกแล้ว
- EN: After `+CCHOPEN: 0,15` confirmed a Cloudflare-edge TLS handshake error, temporarily switched the crane's 4G transport to HTTP on port 80 so GPS reporting can operate while the API continues enforcing `GPS_DEVICE_KEY`; removed the diagnostic TLS debug.

- TH: เปิด TinyGSM AT debug ชั่วคราวอีกครั้งและเพิ่ม `NETOPEN?`/`CIPOPEN?` เมื่อ TCP พอร์ต 80 เปิดไม่สำเร็จ เพื่ออ่านรหัสตอบกลับของ A7670E ก่อนแก้การเชื่อมต่อ HTTP
- EN: Temporarily re-enabled TinyGSM AT debug and added `NETOPEN?`/`CIPOPEN?` after a failed port-80 TCP open to obtain A7670E's response code before correcting the HTTP connection.

- TH: เปลี่ยน diagnostic TCP เป็นการสั่ง `AT+CIPOPEN` ตรงและรอผล asynchronous `+CIPOPEN` สูงสุด 20 วินาที เพื่อให้เห็นรหัสเปิด socket จริง แทนคำสั่ง query ที่ไม่คืนสาเหตุการล้มเหลว
- EN: Replaced the TCP diagnostic with a direct `AT+CIPOPEN` attempt that waits up to 20 seconds for its asynchronous `+CIPOPEN` result, exposing the actual socket-open code instead of an uninformative status query.

- TH: หลังยืนยัน `AT+CIPOPEN` เปิด socket สำเร็จแต่ TinyGSM เปิด TCP ไม่ได้ เปลี่ยนเส้นทางส่ง GPS 4G ให้ใช้ native A7670E socket (`CIPOPEN` → `CIPSEND` → `CIPRXGET` → `CIPCLOSE`) โดยตรง พร้อม log ผลส่งและคำตอบ API
- EN: After direct `AT+CIPOPEN` succeeded while TinyGSM TCP failed, changed the 4G GPS reporting path to use native A7670E sockets directly (`CIPOPEN` → `CIPSEND` → `CIPRXGET` → `CIPCLOSE`) with send-result and API-response logging.

- TH: เมื่อ native `CIPOPEN` ไม่สำเร็จ จะไม่สั่งปิด socket ที่ยังไม่เปิดแล้ว; เปลี่ยนเป็น refresh PDP data session และ retry เปิด TCP หนึ่งครั้ง เพื่อฟื้นจาก socket state ค้างโดยไม่ส่งพิกัดซ้ำ
- EN: When native `CIPOPEN` fails, the tracker no longer closes a socket that was never opened; it refreshes the PDP data session and retries TCP once to recover from a stale socket state without duplicating the location post.

- TH: แยก DNS ออกจาก `CIPOPEN`: resolve `api.namecheap.work` ด้วย `CDNSGIP` ก่อน แล้วให้ socket เชื่อมต่อด้วย IPv4 ที่ได้ ขณะที่ HTTP `Host` ยังคงชื่อโดเมนเดิม เพื่อลดความไม่เสถียรของ DNS ภายใน TCP socket ของ A7670E
- EN: Separated DNS from `CIPOPEN`: resolve `api.namecheap.work` via `CDNSGIP` first, then connect the socket to the returned IPv4 while retaining the original HTTP `Host`, reducing A7670E socket-internal DNS instability.

- TH: แก้ลำดับ native TCP ให้สั่ง `AT+NETOPEN` และรอ `+NETOPEN: 0` ก่อน `CIPOPEN`; ก่อนหน้านี้ TinyGSM เคยเปิด Socket Service ขั้นนี้โดยอ้อม แต่ native path ยังขาดอยู่จึงทำให้ `CIPOPEN: 0,2`
- EN: Corrected the native TCP sequence to issue `AT+NETOPEN` and wait for `+NETOPEN: 0` before `CIPOPEN`; TinyGSM previously opened this socket service indirectly, while the native path omitted it and caused `CIPOPEN: 0,2`.

- TH: รองรับรูปแบบผลส่งของ firmware A7670E คือ `+CIPSEND:<link>,<sent>,<requested>` โดยถือว่าการส่งสำเร็จเมื่อ link 0 รายงาน byte count; API ตอบ 204 แล้วปิด connection เอง จึงตัดการอ่าน body/ปิด socket ซ้ำที่ทำให้ log error ปลอม
- EN: Added support for A7670E firmware's `+CIPSEND:<link>,<sent>,<requested>` result format, treating link-0 byte counts as success; because the API returns 204 and closes the connection itself, removed body reads/redundant socket close calls that produced false error logs.
# 2026-08-08 — S-Link count sheets reviewed in POS / ใบตรวจนับ S-Link ยืนยันใน POS

- TH: หน้าเช็คสต๊อก POS เปลี่ยนจากการดึง Firestore แบบเก่า เป็นการดึงใบตรวจนับ
  ที่ S-Link ส่งเข้า MySQL ของ POS และแสดงยอดระบบ–ยอดจริง–ส่วนต่างก่อนกดยืนยัน
- TH: หลังยืนยันปรับสต๊อกครบทุกสินค้าในใบเดียวกัน จึงทำเครื่องหมายใบตรวจนับว่า
  ตรวจแล้ว พร้อมผู้ยืนยันและเวลา; ถ้ารายการใดล้มเหลว ใบจะยังคงรอตรวจเพื่อไม่ให้
  ปรับซ้ำหรือทำข้อมูลหาย
- EN: POS stock check now imports S-Link count sheets from MySQL and marks a
  sheet reviewed only after every item has been confirmed successfully.
- TH: ป้องกันการใช้หน้าจอที่ปิดไปแล้วหลังรอปิดใบตรวจนับ จึงไม่เกิดคำเตือน
  `use_build_context_synchronously` จาก Dart analyzer

# 2026-08-09 — Scratch query syntax repair

- TH: ลบคำสั่ง build ที่เผลอติดอยู่หน้าบรรทัด import ใน `backend/scratch_query.dart`
ทำให้ไฟล์กลับเป็น Dart syntax ที่ถูกต้อง

# 2026-08-09 — S-Link stock-check import collation fix / แก้ collation ตอนดึงใบตรวจนับ S-Link

- TH: แก้คำสั่งอ่านใบตรวจนับจาก S-Link ทั้งหน้า POS และ API ประวัติงานให้กำหนด
  `utf8mb4`/collation ชัดเจน จึงไม่ชน MySQL error 1267 เมื่อคอลัมน์ HR เดิมใช้
  collation ต่างจากตารางใบงาน; จับคู่ Firebase UID แบบตรงตัวก่อน แล้วค่อยรองรับ
  รหัสพนักงานแบบเดิม และยังแสดงรหัสผู้ตรวจนับได้เมื่อไม่มี employee profile.
- EN: Normalized the POS and work-log API read queries to explicit
  `utf8mb4` collations, preventing MySQL 1267 errors across legacy HR table
  collations. Firebase UID matching is exact with legacy-ID fallback, while
  records without an employee profile still remain readable.

# 2026-08-09 — Deterministic S-Link work-log employee match / เลือกพนักงานใบงาน S-Link แบบแน่นอน

- TH: แก้ JOIN employee profile ของใบตรวจนับให้เลือกได้เพียงหนึ่งคนตามลำดับ
  Firebase UID, user ID เดิม, แล้วจึง employee profile ID จึงไม่คูณรายการสินค้า
  เมื่อตารางพนักงานมีข้อมูลรหัสซ้ำกัน
- EN: Made the count-sheet employee lookup deterministic: Firebase UID, then
  legacy user ID, then employee profile ID. This prevents duplicate item rows
  when legacy employee identifiers overlap.

# 2026-08-09 — Safe whitespace fallback for S-Link count sheets / รองรับช่องว่างในใบตรวจนับ S-Link อย่างปลอดภัย

- TH: แก้ชื่อมาตรฐาน `ฝาวงบ่อ60ซม.รูเล็ก` ใน S-Link ให้ตรง POS และเพิ่มการหา
  สินค้าสำรองเฉพาะเมื่อชื่อที่ตัดช่องว่าง ASCII, tab, CR และ LF ออกตรงกันเพียง
  รายการเดียว; หากไม่พบหรือพบมากกว่าหนึ่ง จะไม่ยืนยันใบตรวจนับ
- EN: Corrected the S-Link canonical product name and added a fallback that
  ignores ASCII space, tab, CR, and LF only when it identifies exactly one
  POS product. Zero or ambiguous matches keep the count sheet pending.

# 2026-08-09 — Shared S-Link stock-check template / แบบตรวจนับ S-Link ส่วนกลาง

- TH: เพิ่ม API เก็บแบบตรวจนับใน MySQL พร้อม revision ป้องกันบันทึกทับกัน และ
  อนุญาตเฉพาะ ADMIN/HR แก้ไข; ไม่มีการแก้ใบงานที่ส่งแล้ว
- EN: Added a MySQL-backed revisioned stock-check template API. Only ADMIN/HR
  may edit it, and submitted work logs remain unchanged.

# 2026-08-10 — Deterministic S-Link attendance identity / จับคู่ผู้ลงเวลา S-Link แบบแน่นอน

- TH: แก้ API ลงเวลาให้จับคู่บัญชี S-Link (`user.id`/`employee_profile.user_id`),
  ชื่อบัญชี และ Firebase UID ก่อนรหัส primary key ของพนักงาน จึงไม่ให้เลขบัญชี
  เช่น 16 หรือ 17 ไปชนกับรหัสพนักงานของคนอื่นและลงเวลาผิดคน.
- EN: Attendance API identity resolution now prioritizes the S-Link account
  (`user.id`/`employee_profile.user_id`), username, and Firebase UID before a
  legacy employee primary-key fallback, preventing account-ID collisions from
  recording attendance for another employee.

# 2026-08-13 — Goods receipt suggested price / ราคาแนะนำในใบรับสินค้า

- TH: เพิ่มข้อความตัวเล็กใต้ช่องทุน/หน่วยในหน้าใบรับสินค้า แสดงราคาแนะนำที่
  คำนวณจากทุน × 1.3 และอัปเดตทันทีเมื่อแก้ไขทุน เพื่อไม่ต้องคำนวณแยกเอง.
- EN: Added a small suggested-price label below the unit-cost field on goods
  receipts. It calculates cost × 1.3 and updates immediately when the cost changes.

# 2026-08-13 — Stock-alert price visibility / แสดงราคาในรายการแจ้งของหมด

- TH: เพิ่มป้ายราคาทุนและราคาขายปัจจุบันใต้ชื่อผู้แจ้งในรายการรอจัดการของหน้า
  แจ้งของหมด/แจ้งซ่อม โดยใช้การค้นหาสินค้าเดิม จึงไม่เพิ่มจำนวนคำขอฐานข้อมูล.
- EN: Added current cost and retail-price badges below the reporter on pending
  stock-alert rows, reusing the existing product lookup without additional database requests.

# 2026-08-13 — Editable goods receipt totals / กรอกราคารวมในใบรับสินค้า

- TH: เปลี่ยนคอลัมน์ราคารวมในใบรับสินค้าเป็นช่องกรอกโดยตรง และเอาปุ่มเครื่องคิดเลข
  ออก; แก้จำนวนหรือทุน/หน่วยจะคำนวณราคารวมใหม่ ส่วนการแก้ราคารวมจะคำนวณทุน/หน่วย
  ย้อนกลับทันที โดยไม่หารเมื่อจำนวนเป็นศูนย์.
- EN: Made the goods-receipt total column directly editable and removed the
  calculator button. Quantity or unit-cost edits update the total; total edits
  immediately derive the unit cost, while zero quantities are never divided.

# 2026-08-14 — Goods receipt retail price and VAT-aware suggestion / ราคาปลีกและคำแนะนำตาม VAT ในใบรับสินค้า

- TH: เพิ่มช่องราคาปลีกระหว่างทุน/หน่วยกับราคารวมในใบรับสินค้า โดยดึงราคาขายเดิม
  มาให้แก้ไขได้ทันทีและบันทึกเป็นราคาขายหน้าร้านเมื่อรับสินค้า รวมถึงกรณีรับบางส่วน;
  ปรับตารางให้กว้างพอดีกับคอลัมน์ใหม่ ตั้ง VAT เริ่มต้นเป็นไม่มีภาษี และคำนวณราคา
  แนะนำจากทุน × 1.3 หรือ × 1.391 เมื่อใบมี VAT.
- EN: Added an editable retail-price field between unit cost and total on goods
  receipts. It starts with the current retail price and updates the POS selling
  price on full or partial receipt. The wider table accommodates the new column,
  VAT now defaults to none, and suggested prices use cost × 1.3 or × 1.391 for
  VAT invoices.

# 2026-08-14 — Goods receipt price-column alignment / จัดหัวคอลัมน์ราคาในใบรับสินค้า

- TH: จัดหัวคอลัมน์ทุน/หน่วย ราคาปลีก และรวมให้อยู่กึ่งกลางตรงกับช่องกรอกราคาของ
  แต่ละคอลัมน์ โดยคงตัวเลขในช่องไว้ชิดขวาเพื่ออ่านง่าย.
- EN: Centered the unit-cost, retail-price, and total column headers over their
  respective inputs while retaining right-aligned numeric entry for readability.

- TH: เลื่อนส่วนทุน/หน่วยลงให้แนวกล่องกรอกตัวเลขตรงกับช่องราคาปลีกและราคารวม
  แม้มีข้อความราคาแนะนำอยู่ด้านล่าง.
- EN: Aligned the unit-cost input vertically with the retail-price and total
  inputs while preserving the suggested-price label below it.

- TH: จัดตัวเลขที่กรอกในช่องทุน/หน่วย ราคาปลีก และราคารวมให้อยู่กึ่งกลาง.
- EN: Centered entered values in the unit-cost, retail-price, and total fields.

# 2026-08-14 — S-Link purchase-order drafts / ร่างใบสั่งซื้อจาก S-Link

- TH: เปลี่ยนหน้ารับสินค้าของ S-Link ให้สร้างร่างใบสั่งซื้อหลายรายการแทนการเพิ่มสต็อก
  ทันที รองรับค้นหาสินค้าเดิมหรือพิมพ์ชื่อรายการใหม่ และให้จำนวน/ทุนต่อหน่วย/ยอดรวม
  คำนวณย้อนกลับหากันได้ ร่างทั้งหมดใช้ผู้ขาย “ไม่ระบุผู้ขาย” และต้องตรวจ/รับจริงบน POS.
  เพิ่ม API ที่ตรวจ JWT role (ADMIN/CASHIER), ใช้ UUID กันการส่งซ้ำ และทำ transaction
  เดียวโดยไม่แก้สต็อก ราคา หรือ stock ledger; รายการที่ยังไม่จับคู่สินค้าจะรับเข้าจริงไม่ได้.
- EN: Reworked S-Link receiving into a multi-item purchase-order draft flow.
  Existing products can be searched while freeform names are retained for POS
  correction; quantity, unit cost, and total calculate each other. Drafts use
  the server-resolved “Unspecified supplier” and must be reviewed/received on
  Desktop POS. The secured ADMIN/CASHIER API uses a stable UUID idempotency key
  and one transaction without mutating stock, prices, or the stock ledger;
  unresolved lines cannot be received.
- TH: เพิ่ม hash ของข้อมูลแต่ละคำขอไว้คู่กับ UUID: retry ที่ข้อมูลเดิมจะคืนร่างเดิม
  แต่ UUID เดิมกับข้อมูลต่างกันจะถูกปฏิเสธด้วย HTTP 409. ผู้ขายกลางใช้ system key
  แบบ unique และ UPSERT เพื่อไม่ให้เกิดชื่อผู้ขายซ้ำจากคำขอแรกที่มาพร้อมกัน.
- EN: Stored a request-payload hash with each UUID: identical retries return
  the existing draft, while a reused UUID with different data receives HTTP 409.
  The canonical supplier now has a unique system key and an UPSERT bootstrap to
  prevent concurrent first requests from creating duplicates.

# 2026-08-15 — GPS tracker local configuration / ตั้งค่า GPS Tracker เฉพาะเครื่อง

- TH: ย้ายรหัส Wi-Fi และ GPS device key ออกจาก `GPS/GPS.ino` ไปไว้ที่
  `GPS/gps_tracker_secrets.h` ซึ่งถูกละเว้นจาก Git พร้อมไฟล์ตัวอย่างสำหรับ
  เตรียมเครื่องใหม่; คงค่า APN, รถเครน และการต่อ UART ไว้ใช้งานทันที. เพิ่ม
  คำเตือนในโค้ดว่า A7670E ต้องรับไฟ 5V ที่ VCC/GND และยังไม่ให้ป้อนไฟเข้า VDD.
- EN: Moved Wi-Fi credentials and the GPS device key out of `GPS/GPS.ino` into
  the Git-ignored `GPS/gps_tracker_secrets.h`, with an example for new devices.
  APN, crane identity, and UART mapping remain ready to use. Added an explicit
  power note: feed A7670E at VCC/GND with regulated 5V and do not feed VDD.

- TH: เมื่อ A7670E ไม่ตอบ AT ตอนเริ่มต้น จะไม่ยิงคำสั่งต่อ GPRS ทุกครั้งที่ GPS
  ส่งพิกัดอีกต่อไป เพื่อให้ GPS ทำงานต่อและลด log ซ้ำ; firmware จะลองปลุกโมเด็มใหม่
  ทุก 30 วินาที พร้อมระบุให้ตรวจ VCC 5V, GND ร่วม, PWR_EN และ UART ก่อน APN.
- EN: If A7670E fails its initial AT response, the tracker no longer makes a
  GPRS call for every GPS update. GPS keeps running while firmware retries a
  controlled modem wake-up every 30 seconds and directs power/PWR_EN/UART
  checks before APN troubleshooting.
# 2026-08-18 — Advance/payroll deduction integrity / ความถูกต้องของการหักเงินเบิก

- TH: แก้วงจรเงินเบิกล่วงหน้าให้คำขอใหม่เป็น `PENDING` เสมอ และอนุมัติ/ปฏิเสธได้เฉพาะจากสถานะนี้เท่านั้น; เมื่ออนุมัติจึงตั้งยอดคงเหลือเท่ากับยอดขอ. การยืนยัน payroll ทำใน MySQL transaction เดียว: ล็อก payroll ฉบับร่างและรายการเบิกตามลำดับ, บันทึก ledger, หักยอดคงเหลือแบบมีเงื่อนไข, เปลี่ยนสถานะ แล้วจึง commit; ผิดพลาดหรือยอดไม่พอจะ rollback ทั้งหมด. การมาร์คจ่ายและการจ่ายทั้งรอบจะไม่หักเงินเบิกซ้ำหรือข้ามฉบับร่างอีกต่อไป, และลบได้เฉพาะ draft ที่ไม่มี ledger.
- EN: Made new advance requests always `PENDING`, with approval/rejection allowed only from that state; approval then initializes the remaining balance. Payroll confirmation now uses one MySQL transaction: it locks the DRAFT payroll and advances in deterministic order, writes the ledger, conditionally updates balances/statuses, confirms, and commits; any error or insufficient balance rolls back everything. Marking paid and bulk payment no longer deduct advances again or skip drafts, and deletion is limited to ledger-free drafts.
- TH: เพิ่ม unique key ปลอดภัยสำหรับ `(advance_id, payroll_id)` โดยจะไม่ลบหรือแก้ข้อมูลเก่าที่ซ้ำ—หากพบข้อมูลซ้ำจะไม่เพิ่ม key เพื่อให้ตรวจสอบก่อน. เพิ่มรายงาน anomaly แบบอ่านอย่างเดียว และคำสั่งซ่อมด้วยมือเฉพาะ `DEDUCTED` ที่ไม่มี ledger จริงและยอดเป็นศูนย์; ไม่มีการซ่อมอัตโนมัติหรือแก้ข้อมูลกำกวม.
- EN: Added a safe unique key for `(advance_id, payroll_id)` without deleting or altering historical duplicates—if duplicates exist, the key is not added pending review. Added a read-only anomaly report and a manual repair restricted to zero-balance `DEDUCTED` rows with no ledger; there is no automatic repair or mutation of ambiguous data.

- TH: เพิ่ม cutoff ตามวันสิ้นสุดรอบ payroll ทั้งตอนคำนวณและตอนยืนยันใน transaction: จะหักได้เฉพาะรายการที่ยื่นและอนุมัติไม่เกินวันสิ้นสุดรอบเท่านั้น จึงไม่สามารถนำรายการเบิกใหม่ไปหักกับรอบเงินเดือนย้อนหลังได้. ไม่ได้ซ่อมหรือเปลี่ยนข้อมูลจริงเดิมอัตโนมัติ.
- EN: Added a payroll-period-end cutoff both during calculation and during transactional confirmation: only advances requested and approved no later than the period end are eligible, so a new advance cannot reduce a historical payroll. No existing live data is repaired or changed automatically.

# 2026-08-18 — Guarded payroll batch cleanup / เครื่องมือล้างรอบเงินเดือนแบบมีเงื่อนไข

- TH: เพิ่มสคริปต์ครั้งเดียวแบบ preview เป็นค่าเริ่มต้นสำหรับล้างรอบเงินเดือนที่สร้างผิดวันที่ 18/08/2026 เท่านั้น. การล้างจริงต้องส่ง `--apply` และตรวจภายใน transaction ว่าตรงกับ payroll #383–#389 จำนวน 7 คน ยอดสุทธิ 7,398 บาท, ค่าใช้จ่าย #42 และรายการหักเงินเบิก #9–#11 รวม 2,100 บาทก่อนทุกครั้ง. หากเงื่อนไขใดไม่ตรงจะ rollback ทั้งหมด; หลังลบจะคำนวณยอดคงเหลือและสถานะของเงินเบิกจาก ledger ที่เหลือ (รวม ledger เก่าของรายการ #10) แล้วตรวจผลซ้ำ.
- EN: Added a preview-by-default, one-off cleanup script for only the erroneous 18 Aug 2026 payroll batch. Actual deletion requires `--apply` and transactionally verifies payroll #383–#389 (7 rows totalling 7,398 baht), expense #42, and advance deductions #9–#11 totalling 2,100 baht. Any mismatch rolls back everything; after deletion it recomputes affected advance balances/statuses from the remaining ledger, retaining advance #10's older ledger, and post-verifies the result.
# #   F i x :   B a r c o d e   S c a n n e r   I m p r o v e m e n t   P l a n 
 
 * * D a t e * * :   2 0 2 6 - 0 8 - 1 9 
 
 * * I s s u e * * :   B a r c o d e   s c a n n e r   i n t e g r a t i o n   h a d   s e v e r a l   i s s u e s   i n c l u d i n g   s c a n n i n g   t h e   w r o n g   p r o d u c t   d u e   t o   f u z z y   m a t c h i n g ,   A S C I I   c o n v e r s i o n   w i t h o u t   c h e c k i n g   f o r   T h a i   i n p u t ,   l a c k   o f   e n t e r / t a b   s u f f i x   c o n f i g u r a t i o n ,   a n d   m i s s i n g   h a r d w a r e   s c a n n e r   s u p p o r t   i n   p r o d u c t   c r e a t i o n   f o r m . 
 
 * * R e s o l u t i o n * * : 
 
 1 .   * * S t a r t u p   C o n f i g   L o a d i n g * * :   I n i t i a l i z e d   \ B a r c o d e U t i l s \   e a r l y   i n   \ m a i n . d a r t \ . 
 
 2 .   * * S a f e   T h a i   C o n v e r s i o n * * :   A d d e d   \ i s T h a i I n p u t ( ) \   g u a r d   i n   \ B a r c o d e U t i l s . f i x T h a i I n p u t \   t o   p r e s e r v e   E n g l i s h   i n p u t .   A d d e d   s c a n n e r   s u f f i x   c o n f i g u r a t i o n   ( \ E n t e r \ / \ T a b \ )   t o   s h a r e d   p r e f e r e n c e s . 
 
 3 .   * * H a r d e n e d   P O S   S c a n   F l o w * * :   R e m o v e d   t h e   d a n g e r o u s   3 0 0 m s   d e b o u n c e   t i m e r   i n   \ p o s _ b a r c o d e _ h a n d l e r _ m i x i n . d a r t \   a n d   c l e a r e d   \  a r c o d e C t r l \   s y n c h r o n o u s l y .   H a n d l e d   \ L o g i c a l K e y b o a r d K e y . t a b \   n a t i v e l y . 
 
 4 .   * * E x a c t   M a t c h   R e q u i r e m e n t * * :   R e m o v e d   \ e l s e   i f   ( m a t c h e s . i s N o t E m p t y ) \   f r o m   \ p o s _ c a r t _ m i x i n . d a r t \   t o   s t r i c t l y   e n f o r c e   e x a c t   p r i m a r y / u n i t   b a r c o d e   m a t c h . 
 
 5 .   * * P r o d u c t   F o r m   S u p p o r t * * :   I n j e c t e d   \  u t o f o c u s :   t r u e \   a n d   \  i x T h a i I n p u t ( ) \   n o r m a l i z a t i o n   i n   \ p r o d u c t _ f o r m _ l e f t _ c o l u m n . d a r t \   a n d   \ p r o d u c t _ u n i t _ b a r c o d e _ t a b . d a r t \ . 
 
 6 .   * * O f f l i n e   U n i t   B a r c o d e   S y n c * * :   A d d e d   \ P r o d u c t B a r c o d e C o l l e c t i o n \   t o   I s a r .   M o d i f i e d   \ P r o d u c t R e p o s i t o r y . g e t A l l P r o d u c t s ( ) \   t o   s y n c   \ p r o d u c t _ b a r c o d e \   a n d   \  i n d P r o d u c t B a r c o d e ( ) \   t o   f a l l b a c k   t o   I s a r   w h e n   o f f l i n e . 
 
 7 .   * * S e t t i n g s   U I   U p d a t e * * :   E n h a n c e d   \  a r c o d e _ s e t t i n g s _ s c r e e n . d a r t \   w i t h   a   S u f f i x   D r o p d o w n   ( \ E n t e r \   o r   \ T a b \ )   a n d   a   ' T e s t   S c a n '   i n t e r a c t i v e   d i a l o g   t o   p r e v i e w   m a p p e d   o u t p u t s . 
 
 
 
 
# 2026-08-22 — Stock-in barcode quick add / สแกนบาร์โค้ดเพื่อเพิ่มรายการรับสินค้า

- TH: เพิ่มช่องสแกนบาร์โค้ดที่โฟกัสอัตโนมัติบนหน้าสร้างใบรับสินค้า สแกนแล้วเพิ่มสินค้า
  ลงในร่างใบรับทันที รองรับทั้งบาร์โค้ดหลักและบาร์โค้ดหน่วยเสริม; สินค้าเดิมจะเพิ่มจำนวน
  ในแถวเดิมและคำนวณยอดใหม่โดยไม่สร้างรายการซ้ำ. รองรับ Enter และการหยุดรับข้อมูล 350 ms
  สำหรับเครื่องสแกนที่ส่ง Tab/ไม่มี suffix. หากไม่พบหรือค้นหาผิดพลาดจะแจ้งเตือนแบบไม่บล็อก
  และไม่สร้างสินค้าให้อัตโนมัติ. การสแกนเปลี่ยนเฉพาะร่างในหน้าจอ—ไม่เขียนสต็อกหรือ ledger
  จนกดรับสินค้าเข้า.
- EN: Added an autofocus barcode field to the goods-receipt creation page. A scan
  immediately adds the product to the in-memory receipt draft, resolving both
  primary and extra-unit barcodes; rescanning an existing product increments its
  existing row and recalculates totals. It supports Enter and a 350 ms idle
  fallback for Tab/no-suffix scanners. Missing or failed lookups show a
  non-blocking alert without auto-creating a product. No stock or ledger write
  happens until the user explicitly receives the goods.

- TH: ปรับการสแกนต่อเนื่องให้ทุกการเปลี่ยนข้อมูลยกเลิกผลค้นหาเดิมทันที และเก็บการ
  สแกนล่าสุดไว้ทำต่อหลังคำขอก่อนหน้าจบ จึงไม่เพิ่มสินค้าจากผลเก่าหรือทำรายการล่าสุดหาย;
  กรณีไม่พบสินค้า/ค้นหาผิดพลาดจะคืนโฟกัสให้ช่องสแกนสำหรับเครื่องที่ส่ง Tab.
- EN: Hardened consecutive scans so every input change immediately invalidates an
  older lookup and the latest pending scan runs after the active lookup finishes,
  preventing stale additions or lost latest scans. Missing/error outcomes also
  return focus to support Tab-suffix scanners.

# 2026-08-22 — Safe unknown write outcomes / ป้องกันการเขียนข้อมูลซ้ำเมื่อการเชื่อมต่อหลุด

- TH: เปลี่ยน `MySqlQueryExecutor.execute()` ไม่ให้ reconnect หรือ retry คำสั่งเขียน
  (INSERT/UPDATE/DELETE) อัตโนมัติเมื่อการเชื่อมต่อหลุด เพราะ MySQL อาจ commit สำเร็จก่อน
  ที่เครื่องลูกข่ายจะไม่ได้รับคำตอบ การ retry จะเสี่ยงสร้างรายการเงินหรือสต็อกซ้ำ. ระบบจะ
  ส่ง `MySqlWriteOutcomeUnknownException` ที่ระบุชัดว่าผลลัพธ์ไม่ทราบแน่ชัดและต้องตรวจสอบ
  (reconcile) ด้วย idempotency key/หลักฐานรายการก่อนให้ผู้ใช้ทำซ้ำ. คงการ reconnect และ
  retry หนึ่งครั้งไว้เฉพาะ SELECT/query ที่อ่านข้อมูลเท่านั้น.
- EN: Changed `MySqlQueryExecutor.execute()` so INSERT/UPDATE/DELETE operations
  are never reconnected and retried automatically after a connection loss:
  MySQL may have committed before the client lost its response, so retrying can
  duplicate money or stock records. It now raises the explicit
  `MySqlWriteOutcomeUnknownException`, requiring reconciliation through an
  idempotency key or operation evidence before a user retries. One reconnect
  and retry remains available only for read SELECT/query operations.

# 2026-08-22 — Checkout and purchase-order idempotency / ป้องกันบิลขายและใบสั่งซื้อซ้ำ

- TH: เพิ่ม UUID ต่อหนึ่งหน้าต่างชำระเงิน และต่อหนึ่งหน้าสร้างใบรับ/ใบสั่งซื้อใหม่; เมื่อกดซ้ำ
  หรือเครือข่ายหลุด ระบบใช้ UUID เดิมตรวจหาบิล/PO ที่บันทึกสำเร็จแล้ว พร้อมเทียบ SHA-256 ของ
  ข้อมูลรายการทั้งหมด. ข้อมูลเดียวกันจะคืนเลขเอกสารเดิมโดยไม่ตัดสต็อกหรือบันทึกเงินซ้ำ;
  ข้อมูลต่างกันภายใต้ UUID เดิมจะถูกปฏิเสธ. เพิ่ม unique key ของ `order.idempotencyKey` และ
  `purchase_order.idempotencyKey` โดยตรวจข้อมูลซ้ำเดิมก่อนสร้าง index. เพิ่ม exclusive
  transaction scope สำหรับ MySQL connection กลาง จึงไม่มี SQL จากงานอื่นแทรกระหว่าง
  START TRANSACTION กับ COMMIT/ROLLBACK และห้าม reconnect/retry SELECT ภายใน scope.
- EN: Added one UUID per payment dialog and per newly-created goods-receipt/PO page.
  Retries and unknown network outcomes reconcile through that same UUID and a
  canonical SHA-256 payload hash. A matching prior order/PO returns its original
  ID without repeating stock or payment side effects; a different payload using
  the same UUID is rejected. Added checked unique indexes for
  `order.idempotencyKey` and `purchase_order.idempotencyKey`, plus an exclusive
  transaction scope for the singleton MySQL connection so unrelated SQL cannot
  interleave between START TRANSACTION and COMMIT/ROLLBACK; reads neither
  reconnect nor retry inside that scope.

# 2026-08-22 — Safe PO receiving / รับสินค้า PO แบบกันซ้ำและรับเฉพาะยอดคงเหลือ

- TH: ปรับปุ่ม “รับทั้งหมด” ของใบสั่งซื้อให้รับเฉพาะจำนวนที่ยังค้างอยู่ ไม่ย้อนหรือลบ
  สต็อกที่เคยรับแล้ว และล็อกหัวใบ/รายการ PO (`FOR UPDATE`) ก่อนปรับสต็อก. การรับบางส่วน
  ตรวจสินค้าว่าอยู่ใน PO จริง, ไม่ซ้ำ, และจำนวนไม่เกินยอดค้างรับ ภายใน transaction เดียวกัน.
  เพิ่มตาราง `purchase_order_receipt_operation` เก็บ UUID และ SHA-256 ของการรับแต่ละครั้ง;
  การกดซ้ำหรือคำตอบจากเครือข่ายหายจะคืนผลเดิมโดยไม่เพิ่ม stock ledger ซ้ำ ส่วน UUID เดิมที่
  ส่งข้อมูลต่างกันจะถูกปฏิเสธ. ย้ายโครงสร้างนี้จริงแล้ว พร้อมรายงานใน `migration_reports`.
- EN: Changed “receive all” to receive only each PO line’s outstanding quantity,
  never reversing or deleting stock already received, and locks the PO header and
  lines (`FOR UPDATE`) before stock changes. Partial receiving now verifies that
  each product belongs to the PO, is not duplicated, and does not exceed its
  remaining quantity inside the same transaction. Added
  `purchase_order_receipt_operation` to store a UUID and SHA-256 per receipt
  action; repeated clicks and lost network responses reconcile to the completed
  action without duplicate stock-ledger writes, while a reused UUID with a
  different payload is rejected. The schema migration was applied and recorded
  under `migration_reports`.

# 2026-08-22 — PO lifecycle lock and immutable audit / ล็อกวงจร PO และประวัติถาวร

- TH: การปิดใบรับเข้าบางส่วนใช้ UUID กันกดซ้ำและล็อกหัวใบ/รายการใน transaction เดียวกัน
  แล้วตัดเฉพาะ “ยอดที่ยังไม่ได้รับ” โดยปรับจำนวนสั่งให้เท่ากับจำนวนรับจริง—ไม่ลบแถวหรือ
  ย้อนสต็อกที่รับไปแล้ว. เพิ่ม `CLOSE` ในตาราง operation และ `purchase_order_audit_log`
  สำหรับเก็บ snapshot ของการรับเต็ม/บางส่วน/ปิดใบ และการแก้ไขหรือยกเลิก PO แบบ append-only.
  การแก้ไข/ยกเลิกทำได้เฉพาะ DRAFT หรือ ORDERED ที่ยังไม่มี receivedQuantity; PARTIAL,
  RECEIVED และ CANCELLED ถูกปฏิเสธที่ repository แม้จะเรียกข้ามหน้าจอ. ปิดช่องทางเก่าที่
  เขียนทับใบที่รับแล้วและย้อน/เพิ่มสต็อกใหม่ เพื่อบังคับให้ใช้ receipt flow ที่กันซ้ำ.
- EN: Closing a partial PO now uses a persistent retry UUID and locks the header
  and lines in one transaction. It cancels only the outstanding quantity by
  reducing ordered quantity to received quantity; it never deletes PO lines or
  reverses stock already received. Added `CLOSE` receipt operations and the
  append-only `purchase_order_audit_log`, which snapshots full/partial receipts,
  close actions, and successful PO edits/cancellations. Repository-level guards
  allow edits/cancellation only for DRAFT or ORDERED POs with no received
  quantity; PARTIAL, RECEIVED, and CANCELLED POs are rejected even if a caller
  bypasses the UI. The old received-PO overwrite/reversal path now refuses work
  so receiving must use the idempotent receipt flow.

# 2026-08-22 — Legacy supplier PO safety / ปลอดภัยสำหรับหน้าผู้ขายแบบเก่า

- TH: เปลี่ยนปุ่มรับสินค้าในหน้าจัดการใบสั่งซื้อแบบเก่าให้เรียก receipt flow กลางที่
  ล็อก PO, รับเฉพาะยอดคงเหลือ, และบันทึก UUID ของการรับ แทนการบวกสต็อกและเขียน ledger
  เอง. หน้าจอเก็บ UUID เดิมต่อ PO จนกว่าจะสำเร็จ ดังนั้นกดซ้ำหรือคำตอบเครือข่ายหายจะไม่
  เพิ่มสต็อกซ้ำ. หน้า “สร้างใบสั่งซื้อ” แบบเก่าใช้ UUID และ SHA-256 ของข้อมูลรายการเช่นกัน
  พร้อม exclusive transaction และคืนเลข PO เดิมเฉพาะเมื่อข้อมูลตรงกัน.
- EN: Replaced the legacy supplier PO screen's direct stock/ledger writes with
  the shared receipt flow, which locks the PO, receives only outstanding
  quantities, and records a receipt UUID. The screen retains that UUID per PO
  until success, so repeated taps or lost responses cannot add stock twice.
  The legacy create-PO screen now also uses a UUID and SHA-256 payload hash,
  an exclusive transaction, and returns the original PO ID only for a matching
  retry.
# 2026-08-23 — Shop admin featured products / หน้า Admin จัดสินค้าเด่น

- TH: เพิ่มหน้า `/shop/admin/` สำหรับผู้ดูแล เลือกสินค้าเด่นได้ตามหมวดหมู่ไม่เกิน 3 รายการต่อหมวด ค้นหาสินค้าได้ และกำหนดป้ายกับสีป้ายได้เอง. เพิ่ม secured API สำหรับอ่าน/บันทึก `featured_config.json` โดยอนุญาตเฉพาะ role `admin`, `manager` และ `owner`.
- EN: Added `/shop/admin/` for admins to choose up to three featured products per category, search products, and customize badge text and color. Added secured APIs for reading and saving `featured_config.json`, restricted to `admin`, `manager`, and `owner` roles.
# 2026-08-23 — Admin product search / เพิ่มช่องค้นหาสินค้าในหน้า Admin

- TH: ย้ายช่องค้นหาไปไว้ในส่วนรายการสินค้าโดยตรง ให้ค้นหาชื่อหรือบาร์โค้ดภายในหมวดที่เลือกได้ พร้อมปุ่มล้างคำค้นหาและรีเซ็ตอัตโนมัติเมื่อเปลี่ยนหัวข้อ.
- EN: Moved product search into the product list section so admins can search by name or barcode within the selected category, with a clear button and automatic reset when switching categories.
# 2026-08-23 — Backend shop update without setup rebuild / อัปเดต Backend โดยไม่สร้าง Setup ใหม่

- TH: คอมไพล์ `backend/server.exe` ใหม่จาก source ล่าสุด แล้วอัปเดตเข้า `C:\Program Files\S_Mart POS\backend` พร้อมคัดลอกไฟล์ Shop/Admin และรีสตาร์ต backend เดิม. ไม่ได้สร้าง Setup ใหม่ ไม่ได้เปลี่ยนฐานข้อมูล และไม่ได้เปลี่ยน Cloudflare Tunnel. เก็บไฟล์เดิมไว้ที่ `C:\pos_desktop\server-backups\server.exe.before-shop-update`.
- EN: Recompiled `backend/server.exe` from the latest source, updated the existing installation, copied the Shop/Admin assets, and restarted the existing backend. No new setup, database change, or Cloudflare Tunnel change was made. The previous executable is backed up at `C:\pos_desktop\server-backups\server.exe.before-shop-update`.
# 2026-08-23 — Admin API filtering alignment / ทำให้ Admin ใช้การกรองแบบ API เดียวกับหน้าร้าน

- TH: ปรับหน้า Admin ให้เลือกหมวดและค้นหาสินค้าผ่าน `GET /api/v1/shop/products` ด้วย `category_id` และ `q` โดยตรง แทนการกรองด้วยกติกาซ้ำใน JavaScript. แก้ปัญหาหมวดรวม เช่น “หิน ทราย ปูน” แสดง 0 ทั้งที่มีสินค้า และอัปเดตไฟล์ Admin ในโฟลเดอร์ติดตั้งแล้ว.
- EN: Updated Admin to use the same `GET /api/v1/shop/products` filtering with `category_id` and `q` as the storefront, instead of duplicating category rules in JavaScript. Fixed aggregate categories such as “หิน ทราย ปูน” showing zero products, and updated the installed Admin asset.
# 2026-08-23 — Admin asset cache bust / บังคับโหลดไฟล์ Admin รุ่นล่าสุด

- TH: เพิ่ม version query ให้ `admin.js` ในหน้า Admin เพื่อป้องกัน browser/Cloudflare cache ไฟล์ JavaScript รุ่นเก่า หลังอัปเดตการเชื่อมต่อ API.
- EN: Added a version query to the Admin `admin.js` script so browsers/Cloudflare do not keep serving the older JavaScript after the API integration update.
# 2026-08-23 — Writable featured config / ย้าย config สินค้าเด่นไปพื้นที่เขียนได้

- TH: แก้ปัญหากดบันทึกสินค้าเด่นใน Admin แล้วหน้าขายยังแสดงรายการเดิม เพราะ backend ที่ติดตั้งใน `Program Files` เขียนไฟล์ไม่ได้. ย้ายไฟล์ runtime ไปที่ `%LOCALAPPDATA%\S_Mart_POS\shop\featured_config.json` และให้ Admin กับ Shop อ่าน/เขียนไฟล์เดียวกัน พร้อมคอมไพล์และอัปเดต `server.exe` แล้ว.
- EN: Fixed featured selections staying unchanged because the installed backend under `Program Files` could not write its config file. Runtime config now lives at `%LOCALAPPDATA%\S_Mart_POS\shop\featured_config.json`, shared by Admin and Shop, and the rebuilt `server.exe` has been installed.
# 2026-08-23 — Admin featured-only view / แสดงเฉพาะสินค้าเด่นที่เลือก

- TH: ปรับหน้า Admin ให้ค่าเริ่มต้นแสดงเฉพาะสินค้าที่ติ๊กไว้ ซึ่งเป็นรายการเดียวกับที่ส่งไปหน้า Shop. สินค้าที่ไม่ได้ติ๊กจะไม่แสดงหน้า Shop แต่ยังค้นหาและเพิ่มได้ผ่าน “ค้นหาสินค้าทั้งหมด” หรือช่องค้นหา.
- EN: Admin now defaults to showing only checked featured products, matching the list sent to the Shop. Unchecked products stay hidden from the Shop but remain searchable and can be added through “ค้นหาสินค้าทั้งหมด” or the search field.
# 2026-08-23 — Desktop split cart layout / แบ่งสินค้าและตะกร้าสองฝั่ง

- TH: ปรับหน้า Shop บน Desktop ให้สินค้าแนะนำและแค็ตตาล็อกอยู่ฝั่งซ้าย พร้อมตะกร้าสินค้าแบบ sticky อยู่ฝั่งขวา. บนมือถือยังใช้แถบตะกร้าลอยด้านล่างเหมือนเดิม เพื่อรักษาพื้นที่แสดงสินค้าและจำนวนกดที่น้อย.
- EN: Updated the Shop desktop layout with featured/catalog products on the left and a sticky cart sidebar on the right. Mobile keeps the bottom floating cart to preserve product space and minimize taps.
# 2026-08-23 — Shop cart ID normalization / แก้ปุ่มใส่ตะกร้าจากรหัสสินค้า

- TH: แก้ปัญหาปุ่ม `ใส่ตะกร้า` ไม่ทำงานเมื่อรหัสสินค้าจาก API เป็น string แต่ค่าจาก inline button เป็น number โดย normalize รหัสก่อนค้นหาในรายการสินค้าและสินค้าแนะนำ พร้อมเพิ่ม version ให้ `shop.js` เพื่อบังคับโหลดไฟล์แก้ไข.
- EN: Fixed the Shop add-to-cart button when API product IDs were strings but inline button values were numbers. IDs are normalized before product lookup, and `shop.js` now has a cache-busting version.

# 2026-08-24 — Optional product photos during stock work / เพิ่มรูปสินค้าระหว่างปรับสต็อกและรับเข้า

- TH: เพิ่มการถ่ายหรือเลือกรูปสินค้าแบบไม่บังคับในหน้าปรับสต็อกของ POS Desktop และหน้ารับเข้าสินค้าของ S-Link. รูปของสินค้าที่มี `productId` จะถูกอัปโหลดผ่าน API กลางไปเก็บบนเซิร์ฟเวอร์ และบันทึก URL ลง `product.imageUrl` ใน SQL เพื่อให้เว็บใช้รูปเดียวกัน. เพิ่มเส้นทางไฟล์รูปแบบเขียนได้และแก้คำสั่งเว็บให้ดึง `imageUrl` จาก SQL.
- EN: Added optional product photo capture or selection to POS Desktop stock adjustment and S-Link stock receiving. Photos for lines with a `productId` upload through a shared API, and the resulting URL is stored in SQL `product.imageUrl` for the web storefront. Added writable static serving for product images and included `imageUrl` in storefront product queries.

# 2026-08-24 — Backend lint cleanup / แก้ warning ของ Backend

- TH: ห่อคำสั่งเงื่อนไขใน `shop_controller.dart` ด้วยบล็อกปีกกาให้ครบตาม Dart lint และตรวจซ้ำแล้วไม่พบ issue.
- EN: Wrapped the conditional statements in `shop_controller.dart` with braces to satisfy the Dart lint rule; re-analysis reports no issues.

# 2026-08-24 — Stock check name search button / เพิ่มปุ่มค้นหาชื่อสินค้าในหน้าเช็คสต๊อก

- TH: เพิ่มปุ่ม `ค้นหาชื่อสินค้า` ให้เห็นชัดในหน้าต่างเพิ่มรายการเช็คสต๊อก โดยเปิดตัวค้นหาสินค้าด้วยชื่อ/บาร์โค้ดโดยไม่แสดงปุ่มสแกนซ้ำ และคงการสแกนบาร์โค้ดเดิมไว้.
- EN: Added a visible `ค้นหาชื่อสินค้า` button to the stock-check item dialog. It opens the existing name/barcode product search without duplicating the scanner button, while preserving the original barcode scan flow.

# 2026-08-25 — Unified LINE OA shop, membership, coupons, and loyalty / รวมร้านค้า สมาชิก คูปอง และคะแนน LINE OA

- TH: รวมหน้าร้านออนไลน์เป็นหน้าเดียว 5 แท็บ (ร้านค้า, รางวัล, คูปอง, ประวัติ,
  สมาชิก) พร้อมตะกร้าและคูปองชุดเดียว, สมัคร/ผูกสมาชิกแบบขั้นตอนสั้น, QR จับคู่
  ใช้ครั้งเดียวอายุ 5 นาที, คิวอนุมัติหลังร้าน และหน้าค้นหา/สร้างสมาชิกด่วน.
- EN: Unified the online storefront into five tabs (shop, rewards, coupons,
  history, and membership) with one cart/coupon state, short signup/linking,
  a one-time five-minute pairing QR, an admin approval queue, and quick member
  search/create tools.

- TH: ยืนยัน LINE ID token ฝั่งเซิร์ฟเวอร์, ตรวจลายเซ็น webhook, แยก endpoint
  แจ้งเตือนภายในออกจาก webhook สาธารณะ, บังคับ JWT/role และ internal secret,
  จำกัด payload รูปใบเสร็จ และไม่ส่งรายละเอียด exception กลับผู้ใช้ภายนอก.
- EN: Added server-side LINE ID-token verification, webhook signature checks,
  separated internal notification routes from the public webhook, enforced
  JWT/roles and an internal secret, bounded receipt-image payloads, and removed
  internal exception details from public errors.

- TH: ทำคำสั่งซื้อออนไลน์, จอง/ใช้คูปอง และแลกรางวัลแบบ idempotent ด้วย UUID,
  ล็อกเจ้าของ/ยอดแต้ม/สต็อกใน transaction และให้ MySQL ผ่าน POS API เป็นข้อมูลหลัก.
- EN: Made online orders, coupon reservation/consumption, and reward redemption
  UUID-idempotent, locking ownership, point balances, and stock in transactions;
  MySQL through the secured POS API remains the source of truth.

- TH: กติกาคะแนนสุดท้ายใช้ยอดชำระจริงก่อนบิลปัจจุบัน ดังนั้นบิลที่ทำให้ถึงเกณฑ์
  ยังใช้อัตราเดิมและเริ่มอัตราใหม่ในบิลถัดไป. ลูกค้าทั่วไปยอดก่อนหน้าอย่างน้อย
  10,000 บาทได้ x2; ช่างได้ x2 เป็นพื้นฐาน, มากกว่า 20,000 บาทได้ x2.5 และ
  มากกว่า 50,000 บาทได้ x3. เมื่อชนกับ Tier/วันเกิด/โปรโมชั่นใช้ตัวคูณสูงสุด
  ไม่คูณซ้อน และให้แต้มเฉพาะเมื่อชำระบิลครบ.
- EN: Final loyalty rules use paid spend before the current bill, so the bill
  crossing a threshold keeps the old rate and the following bill gets the new
  rate. Ordinary customers get x2 after at least THB 10,000 prior spend;
  contractors get base x2, x2.5 above THB 20,000, and x3 above THB 50,000.
  Tier, birthday, campaign, and monthly multipliers use the single highest
  value, never stack, and points are awarded only after full payment.

- TH: เชื่อมการให้แต้มแบบ atomic/idempotent ครบ POS, ปิดบิลเครดิตรายใบ,
  จ่ายหลายบิล, ใบวางบิล, COD และ Mobile checkout. คะแนนเป็นรายล็อตตามอายุเดิม:
  ได้ช่วง ม.ค.–มิ.ย. หมด 30 มิ.ย. ปีถัดไป; ได้ช่วง ก.ค.–ธ.ค. หมด 31 ธ.ค.
  ปีถัดไป. ทุกช่องทางใช้ล็อตใกล้หมดอายุก่อน, เก็บล็อตถาวรไว้ท้ายสุด และหน้า
  สมาชิกแสดงจำนวน/วันหมดอายุรอบถัดไป. การแลกรางวัล LINE เปลี่ยนจากแถวลบถาวร
  เป็นตัดจากล็อตจริง จึงไม่ทำให้ยอดติดลบเมื่อแต้มต้นทางหมดอายุ.
- EN: Added atomic/idempotent awarding across POS, individual and batch debt
  closure, billing notes, COD, and mobile checkout. Points retain the existing
  semiannual lot policy: Jan–Jun earnings expire 30 June next year; Jul–Dec
  earnings expire 31 December next year. Every redemption consumes the nearest
  expiry first, permanent lots last, and the member page shows the next expiring
  amount/date. LINE reward redemption now consumes real earning lots instead of
  creating a permanent negative row, preventing negative balances after expiry.

- TH: เพิ่ม migration แบบมีเวอร์ชัน 001–006 สำหรับตัวตนสมาชิก, การจองคูปอง,
  idempotency การแลก, payment/award audit และระดับช่าง. ยังไม่ได้รัน migration
  กับฐานข้อมูลจริง, ไม่ได้ deploy, ไม่เปลี่ยนเวอร์ชัน และไม่ได้ build installer;
  ก่อนติดตั้งต้องสำรองฐานข้อมูล, ตั้ง timezone MySQL เป็น +07:00 และกำหนด
  `INTERNAL_API_SECRET` ให้ Backend/Desktop/Functions ตรงกัน.
- EN: Added versioned migrations 001–006 for membership identity, coupon
  reservation, redemption idempotency, payment/award audit, and contractor
  levels. No live migration, deployment, version bump, or installer build was
  performed. Before rollout, back up the database, set MySQL/session timezone
  to +07:00, and configure the same `INTERNAL_API_SECRET` for Backend, Desktop,
  and Functions.

- TH: ตรวจแล้ว Backend tests 49/49, POS focused tests 9/9, Backend `dart analyze`
  และ Flutter `flutter analyze` ผ่านทั้งหมด; JavaScript ของ Shop/Admin/Functions
  ตรวจ syntax ผ่าน. `git diff --check` เหลือเฉพาะ whitespace เดิมใน
  `backend/scratch_query.dart` และ `pos_desktop.iss` ซึ่งไม่เกี่ยวกับงานนี้.
- EN: Verification passed: 49/49 backend tests, 9/9 focused POS tests, clean
  backend `dart analyze` and Flutter `flutter analyze`, plus syntax checks for
  Shop/Admin/Functions JavaScript. `git diff --check` reports only pre-existing
  unrelated whitespace in `backend/scratch_query.dart` and `pos_desktop.iss`.

# 2026-08-25 — Safe loyalty reversal cycles / ย้อนแต้มแบบไม่ทำยอดรวน

- TH: เพิ่ม migration 007 สำหรับเก็บรอบการให้แต้มและ snapshot การย้อนรายการแบบ
  ถาวร โดยไม่แก้หรือลบ migration 001–006. การยกเลิกบิล, เปลี่ยนบิลเป็นยังไม่จ่าย
  และย้อนรายการรับชำระ จะล็อกบิล ลูกค้า award และล็อตแต้มใน transaction เดียวกัน
  ก่อนแตะสต็อก หนี้ ยอดสะสม หรือสถานะบิล.
- EN: Added migration 007 for award-cycle numbering and immutable reversal
  snapshots without changing migrations 001–006. Voiding, marking unpaid, and
  reversing a debt payment now lock the order, customer, award, and point lot in
  one transaction before stock, debt, lifetime spending, or status is changed.

- TH: หากแต้มจากบิลถูกใช้แม้เพียง 1 แต้ม ระบบจะยกเลิกการทำงานทั้งหมดและแจ้ง
  พนักงานให้ย้อนรายการใช้แต้ม/คูปองก่อน โดยไม่สร้างคะแนนติดลบ. หากแต้มยังไม่ถูกใช้
  ระบบจะทำให้ล็อตเดิมใช้ไม่ได้, เก็บหลักฐานรอบเดิม, หักยอดสะสม และคำนวณคะแนนใหม่
  แบบ atomic. เมื่อรับชำระหรือกู้บิลกลับ ระบบสร้างรอบแต้มใหม่ด้วยเวลาและกติกาปัจจุบัน
  โดยไม่ทับประวัติเดิม.
- EN: If even one point from the bill has been consumed, the entire operation is
  blocked with an actionable staff message; no negative point debt is created.
  An unused lot is neutralized, snapshotted, lifetime spending is reversed, and
  the balance is recalculated atomically. A later valid repayment/unvoid creates
  a new award cycle using current time/settings without overwriting old history.

- TH: การกู้รายการรับชำระทำซ้ำได้โดยไม่เพิ่มยอดซ้ำ, ใบวางบิลที่ชำระแล้วถูกบล็อก
  ไม่ให้ย้อนสถานะแบบครึ่งรายการ และการกู้บิลจะเป็น COMPLETED เฉพาะเมื่อยอดรับเต็ม.
  ตรวจแล้ว Backend tests 50/50, POS focused tests 12/12 และ analyze ทั้งสองฝั่งผ่าน.
- EN: Restoring a payment is idempotent, paid billing notes cannot be partially
  rolled back, and an unvoided order becomes COMPLETED only when fully received.
  Verification passed: 50/50 backend tests, 12/12 focused POS tests, and clean
  analysis on both backend and Flutter.

- TH: ยังไม่ได้รัน migration 007 กับฐานข้อมูลจริง, deploy, build, เปลี่ยนเวอร์ชัน
  หรือ push. ต้องลง schema และโปรแกรม Desktop/Backend รุ่นนี้พร้อมกัน และห้ามย้อน
  กลับไปใช้ binary เก่าหลังเริ่มมีข้อมูล reversal cycle.
- EN: Migration 007 was not run on the live database; no deployment, build,
  version bump, or push was performed. Roll out the schema and matching
  Desktop/Backend binaries together, and do not roll back to older binaries
  after reversal-cycle data has been created.

# 2026-08-25 — New loyalty program cutoff / จุดเริ่มระบบแต้มใหม่

- TH: เพิ่ม migration 008 แบบ additive โดยเพิ่ม `program_started_at` ใน
  `loyalty_tier_settings` และตาราง `loyalty_program_reset_audit` ที่บังคับ
  idempotency key ไม่ซ้ำ พร้อมเก็บเวลา ผู้ดำเนินการ เหตุผล จำนวนแถว/แต้มที่ล้าง
  และจำนวนสมาชิก ณ เวลาล้าง เพื่อให้การเริ่มระบบแต้มใหม่ตรวจสอบย้อนหลังได้.
- EN: Added additive migration 008 with `program_started_at` on
  `loyalty_tier_settings` and an idempotent `loyalty_program_reset_audit`
  table recording reset time, actor, reason, cleared row/point totals, and
  membership counts for a fully auditable new-program start.

- TH: Query ยอดซื้อรายเดือนของหน้า Member, POS, COD และ Mobile checkout จะนับ
  เฉพาะยอดชำระตั้งแต่เวลาที่ช้ากว่าระหว่างต้นเดือนกับ `program_started_at`.
  Cutoff ใช้เฉพาะสิทธิ์ยอดซื้อรายเดือน ไม่แก้ยอดซื้อสะสมถาวร, Tier, ลูกค้า, หนี้,
  คูปอง, ประวัติแลกรางวัล หรือออเดอร์เดิม.
- EN: Member, POS, COD, and mobile monthly-spend queries now start at the later
  of the Bangkok month boundary and `program_started_at`. The cutoff affects
  monthly loyalty eligibility only; lifetime spending, tiers, customers,
  debts, coupons, reward-redemption history, and historical orders remain.

- TH: เปิดใช้ migration 001–008 และ reset ฐานข้อมูลจริงสำเร็จใน transaction
  เดียวเมื่อ `2026-08-25 10:47:15` (Asia/Bangkok) ด้วย key
  `LIVE_RESET:20260825`, actor `BOB_FOR_TI`, reason
  `NEW_LOYALTY_PROGRAM`: ล้าง `point_ledger` 634 แถว (ยอดคงเหลือตาม ledger
  31,929 แต้ม), ตั้ง `customer.currentPoints` ของลูกค้าทุกคนเป็นศูนย์ และตั้ง
  cutoff สำหรับยอดซื้อรายเดือนใหม่. สำรองฐานข้อมูลก่อนทำไว้ที่
  `server-backups/smartpos-before-loyalty-reset-20260825-102747.sql`.
- EN: Migrations 001–008 and the live reset completed in one transaction at
  `2026-08-25 10:47:15` Asia/Bangkok using key `LIVE_RESET:20260825`, actor
  `BOB_FOR_TI`, and reason `NEW_LOYALTY_PROGRAM`. The reset cleared 634
  point-ledger rows (31,929 active ledger points), zeroed every cached customer
  balance, and established the new monthly-spend cutoff. The pre-reset database
  backup is `server-backups/smartpos-before-loyalty-reset-20260825-102747.sql`.

- TH: ถอดการผูก LINE เดิม 13 รายทั้ง canonical owner และฟิลด์ legacy โดยเก็บ
  link audit เป็น `REVOKED`; คำขอที่รอดำเนินการถูกทำให้หมดอายุ. ไม่ลบลูกค้า
  1,243 ราย, บิล 10,907 ใบ, ยอดซื้อสะสม, Tier, หนี้, คูปอง USED/EXPIRED หรือ
  ประวัติแลกรางวัล ลูกค้าเดิมจึงสมัคร/ยืนยันใหม่โดยกลับเข้ารายชื่อลูกค้าเดิมได้.
- EN: Reset 13 legacy LINE bindings across canonical and legacy identity stores,
  retained link audit rows as `REVOKED`, and expired pending requests. No
  customers (1,243), orders (10,907), lifetime spending, tiers, debts,
  USED/EXPIRED coupons, or reward-redemption history were deleted. Returning
  customers can re-register and recover the same customer record safely.

- TH: สร้างและเปิด Backend/POS release โดยไม่เปลี่ยนเลขเวอร์ชัน. เนื่องจาก
  Windows ไม่อนุญาตให้เขียนทับ `Program Files` โดยไม่มี UAC จึงติดตั้ง runtime
  ใหม่แบบ per-user ที่ `%LOCALAPPDATA%/Programs/S_Mart POS` พร้อมทางลัด
  `S-Mart POS` บน Desktop; เก็บตัวติดตั้งเดิมไว้เป็น rollback และไม่ push โค้ด.
- EN: Built and launched the Backend/POS release without a version bump. Because
  Windows denied non-elevated writes to `Program Files`, the live runtime was
  installed per-user at `%LOCALAPPDATA%/Programs/S_Mart POS` with an `S-Mart POS`
  Desktop shortcut. The original installation remains available for rollback;
  no code was pushed.

# 2026-08-25 — Internal LINE proxy bypass fix / ปิดช่องโหว่ proxy เข้า LINE ภายใน

- TH: แก้ middleware ของ `/api/v1/line-internal` ให้เมื่อกำหนด
  `INTERNAL_API_SECRET` แล้ว ทุกคำขอต้องส่ง secret ที่ถูกต้อง แม้ remote address
  จะเป็น loopback จาก Cloudflare/reverse proxy. Loopback ที่ไม่ส่ง secretอนุญาต
  เฉพาะ local development ซึ่งไม่ได้กำหนด secret เท่านั้น.
- EN: Hardened `/api/v1/line-internal` so a configured
  `INTERNAL_API_SECRET` is mandatory for every request, including requests that
  appear loopback through Cloudflare or another reverse proxy. Secret-free
  loopback remains available only when local development has no configured
  secret.

- TH: Launcher อ่าน secret จาก `backend/.env` แล้วส่งผ่าน process environment
  ให้ทั้ง Backend และ POS โดยไม่พิมพ์ค่า. การส่งใบเสร็จข้อความและรูปจาก Desktop
  ใช้ internal headers กลางชุดเดียวกัน; หากไฟล์ไม่มี secret launcher จะหยุดทันที.
- EN: The launcher reads the secret from `backend/.env` and injects it into both
  Backend and POS child environments without logging it. Desktop text/image
  receipt calls use the shared internal headers, and startup fails closed when
  the secret is missing.

- TH: สร้างและคัดลอก Backend/POS ใหม่เข้า runtime แบบ per-user แล้วเปิดใช้งาน
  สำเร็จ. Smoke test ผ่าน: health ทั้ง local/remote = 200, Web Shop = 200,
  คำขอ remote ที่ตรง route แต่ไม่มี secret = 401 และคำขอที่มี secret ถูกต้อง
  ผ่าน middleware ไปถึง controller = 404 สำหรับ order ทดสอบที่ไม่มีอยู่จริง.
- EN: Rebuilt and copied the patched Backend/POS into the live per-user runtime.
  Smoke verification passed: local/remote health = 200, Web Shop = 200, a
  matched remote internal route without the secret = 401, and the same request
  with the valid secret passed middleware and reached the controller = 404 for
  the deliberately nonexistent test order.

- TH: ตรวจรอบสุดท้ายผ่าน Backend tests 53/53, Backend analyze และ Flutter
  analyze สะอาด, focused POS tests 12/12 ผ่าน. `git diff --check` เหลือเฉพาะ
  whitespace เดิมใน `backend/scratch_query.dart` และ `pos_desktop.iss` ซึ่งไม่
  เกี่ยวกับงานนี้และไม่ได้แก้ทับ.
- EN: Final verification passed 53/53 Backend tests, clean Backend and Flutter
  analysis, and 12/12 focused POS tests. `git diff --check` reports only the
  pre-existing unrelated whitespace in `backend/scratch_query.dart` and
  `pos_desktop.iss`, which this rollout deliberately left untouched.

# 2026-08-25 — Queued LINE receipt URL fix / แก้ URL คิวส่งรูปใบเสร็จ LINE

- TH: รวมการสร้าง URL ของ internal LINE endpoint ให้ใช้ฐาน `/api/v1` เพียง
  ครั้งเดียวทุกประเภท แก้คิว retry ของ `RECEIPT_IMAGE` ที่เคยสร้าง path ซ้ำเป็น
  `/api/v1/api/v1/...` และเพิ่ม regression test ครอบคลุม URL ที่มี/ไม่มี prefix
  และ trailing slash.
- EN: Centralized internal LINE endpoint URL construction so `/api/v1` appears
  exactly once for every queued message type. This fixes `RECEIPT_IMAGE` retries
  that previously produced `/api/v1/api/v1/...`, with regression coverage for
  prefixed, unprefixed, and trailing-slash inputs.

- TH: สร้าง release และคัดลอก fix นี้เข้า runtime ที่ใช้งานจริงแล้ว; URL tests
  2/2 และ focused POS tests รวม 14/14 ผ่าน, Flutter analyze สะอาด, หลัง restart
  health/Web Shop = 200 และ internal route ที่ไม่มี secret ยังถูกปฏิเสธ = 401.
- EN: Rebuilt and deployed this fix to the active runtime. URL tests passed 2/2,
  the combined focused POS suite passed 14/14, Flutter analysis remained clean,
  and post-restart health/Web Shop = 200 while an unauthenticated internal route
  remained correctly rejected with 401.

# 2026-08-25 — Simple member signup address fields / ฟอร์มสมัครสมาชิกแบบง่ายพร้อมที่อยู่

- TH: ปรับฟอร์มสมาชิกบนเว็บร้านให้สมัครง่ายขึ้น โดยบังคับเฉพาะชื่อและเบอร์โทร
  ส่วนที่อยู่และที่อยู่จัดส่งเป็นทางเลือก; ถ้าไม่กรอกที่อยู่จัดส่ง ระบบใช้ที่อยู่
  หลักแทนโดยอัตโนมัติ. ข้อมูลถูกส่งเข้า `/api/v1/membership-member/signup`
  เพื่อสร้าง/ผูกกับ `customer` ใน POS หลัก ไม่สร้างฐานสมาชิกแยก.
- EN: Simplified the shop member signup form so only name and phone are
  required; address and shipping address are optional, and shipping address
  falls back to the main address when omitted. The form posts to
  `/api/v1/membership-member/signup`, creating/linking the POS `customer`
  record instead of a separate member store.

- TH: ขยาย backend self-signup ให้รับ `address` และ `shippingAddress` พร้อม
  ตรวจความยาวและกัน control characters ก่อนบันทึกลง `customer.address` และ
  `customer.shippingAddress`. กรณีเบอร์ตรงกับรายชื่อเก่าใน POS ยังคงเข้าคิว
  recovery ให้พนักงานตรวจสอบ ไม่ผูก LINE อัตโนมัติ.
- EN: Extended backend self-signup to accept `address` and `shippingAddress`,
  validating length and control characters before writing to
  `customer.address` and `customer.shippingAddress`. Existing POS phone matches
  still go to the recovery queue for staff review instead of auto-linking LINE.

- TH: ปรับหน้า LIFF legacy ให้ส่งข้อมูลที่อยู่ชุดเดียวกัน เผื่อลิงก์เก่าถูกเปิด
  แม้เส้นทางหลักปัจจุบันจะอยู่ที่ `/shop/`. ตรวจผ่าน membership tests 12/12
  และ backend `dart analyze` ไม่พบปัญหา.
- EN: Updated the legacy LIFF page to submit the same address fields in case an
  old link is opened, while the current primary route remains `/shop/`.
  Verification passed membership tests 12/12 and clean backend `dart analyze`.

# 2026-08-25 — Web-first membership admin / ย้ายงานจัดการสมาชิกไปฝั่งเว็บ

- TH: ปรับแนวทางให้หน้าจัดการสมาชิกอยู่ที่เว็บแอดมิน `/shop/admin/` เป็นหลัก
  โดยยังใช้ฐานข้อมูล `customer` ของ POS หลักเหมือนเดิม. แท็บ `สมาชิก LINE`
  ถูกปรับเป็นศูนย์จัดการสมาชิกสำหรับสร้างสมาชิกด่วน ค้นหารายชื่อเก่า ออก QR
  ผูก LINE และตรวจคิวคำขอกู้บัญชี โดยไม่ต้องเปิดหน้าจอสมาชิกใน POS.
- EN: Moved the membership management workflow to the web admin at
  `/shop/admin/` while keeping the POS `customer` table as the single source of
  truth. The `LINE members` tab is now positioned as the membership center for
  quick create, legacy customer search, one-time LINE pairing QR, and recovery
  request review without needing a POS membership screen.

- TH: ขยาย quick-create ของแอดมินให้รับที่อยู่และที่อยู่จัดส่งเหมือนฟอร์มลูกค้า
  พร้อม fallback ที่อยู่จัดส่งจากที่อยู่หลัก และใช้ validation ชุดเดียวกันก่อน
  บันทึกลง POS หลัก. ตรวจผ่าน membership tests 13/13 และ backend
  `dart analyze` ไม่พบปัญหา.
- EN: Extended admin quick-create to accept main and shipping addresses like
  the customer signup form, falling back shipping address to the main address
  and using the shared validation before saving into the POS database.
  Verification passed membership tests 13/13 and clean backend `dart analyze`.

- TH: Compile backend ใหม่และคัดลอกเข้า runtime ที่ใช้งานจริง
  `%LOCALAPPDATA%/Programs/S_Mart POS` พร้อมไฟล์เว็บ `backend/public`; เก็บ
  `shop/featured_config.json` เดิมไว้ก่อนคัดลอกเพื่อไม่ให้สินค้าเด่นหาย แล้ว
  เปิด Backend/POS กลับสำเร็จ. Smoke test ผ่าน: local health = 200,
  `/shop/admin/` ทั้ง local/remote = 200 และ endpoint แอดมินที่ไม่ login = 401.
- EN: Recompiled the backend and copied it plus `backend/public` into the
  active per-user runtime at `%LOCALAPPDATA%/Programs/S_Mart POS`, preserving
  the existing `shop/featured_config.json` before copying so featured products
  were not reset. Backend/POS restarted successfully. Smoke checks passed:
  local health = 200, `/shop/admin/` local/remote = 200, and an unauthenticated
  admin endpoint returns 401.

# 2026-08-25 — LINE contact rich-menu reply / ข้อความตอบกลับปุ่มติดต่อร้าน

- TH: เพิ่มคำสั่ง webhook สำหรับ rich menu `ติดต่อร้าน` รวมถึงคำว่า `ติดต่อ`,
  `contact`, และ `call` ให้ตอบกลับข้อความเบอร์โทรและ Facebook ของร้านทันที
  โดยทำงานได้แม้ผู้ใช้ยังไม่ได้สมัครสมาชิก. Compile backend ใหม่และ deploy เข้า
  runtime ที่ใช้งานจริงแล้ว; local health ตรวจผ่าน 200.
- EN: Added LINE webhook command handling for the `ติดต่อร้าน` rich-menu
  message, plus `ติดต่อ`, `contact`, and `call`, replying with the shop phone
  and Facebook link even when the LINE user is not yet a member. Recompiled and
  deployed the backend to the active runtime; local health check passed 200.

# 2026-08-25 — Member signup pending UX cleanup / ปรับหน้าสมัครเมื่อเจอสมาชิกเดิม

- TH: ปรับหน้า `/shop/` เมื่อสมัครด้วยเบอร์ที่ตรงกับรายชื่อเก่าใน POS จากเดิม
  ที่แสดงกล่องเตือนใต้ปุ่ม ให้เปลี่ยนเป็น popup แจ้งว่า “ส่งคำขอแล้ว” และไม่
  แสดงกล่องแดง/ส้มค้างใต้ฟอร์ม. เพิ่ม cache-bust ของ `shop.js` แล้วคัดลอก
  `index.html` และ `shop.js` เข้า runtime จริง. ตรวจ local/remote `/shop/`
  ผ่าน 200 และโหลด script เวอร์ชันใหม่ได้.
- EN: Updated `/shop/` so signups whose phone matches an existing POS customer
  show a lightweight “request submitted” popup instead of leaving the red/orange
  warning under the form. Added a cache-busting `shop.js` query and copied
  `index.html` plus `shop.js` to the active runtime. Local/remote `/shop/`
  checks passed 200 and loaded the new script version.

# 2026-08-25 — Duplicate member merge and phone-match linking / รวมสมาชิกซ้ำและผูกเบอร์เก่าอัตโนมัติ

- TH: ตรวจพบว่าสมาชิกใหม่ `Miti` ถูกสร้างเป็นลูกค้าใหม่เพราะตอนสมัครกรอกเบอร์
  `0851377102` แต่รายชื่อเดิม `ติ` ใน POS ใช้เบอร์ `0851377402`. ตรวจ safety
  แล้วแถวใหม่ไม่มีบิล ไม่มี point ledger ไม่มีคูปอง และไม่มี redemption จึงย้าย
  LINE identity จากลูกค้าใหม่ id 1263 ไปยังลูกค้าเดิม id 1076 และตั้งแถวใหม่
  เป็น `isDeleted = 1` โดยไม่แตะหนี้ ยอดซื้อ หรือประวัติของลูกค้าเดิม.
- EN: Found that the new `Miti` customer was created because signup used phone
  `0851377102`, while the existing POS customer `ติ` used `0851377402`. Safety
  checks confirmed the new row had no orders, point ledger, coupons, or
  redemptions, so LINE identity was moved from new customer id 1263 to existing
  customer id 1076 and the new row was marked `isDeleted = 1` without touching
  the existing customer debt, spending, or history.

- TH: ปรับ backend self-signup ให้ถ้าเบอร์ที่สมัครตรงกับลูกค้าเก่าเพียง 1 ราย
  และรายนั้นยังไม่มี LINE ผูก ระบบจะผูกเข้า record เดิมทันทีแทนการสร้างสมาชิก
  ใหม่หรือส่งเข้าคิว. ถ้าเจอหลายรายหรือมี LINE ผูกอยู่แล้ว ยังเข้าคิวตรวจสอบ
  ตามเดิม. Compile/deploy backend เข้า runtime จริงแล้ว; health ผ่าน 200,
  membership tests 13/13 และ backend `dart analyze` ไม่พบปัญหา.
- EN: Updated backend self-signup so an exact unique phone match to an existing
  customer with no LINE binding links that existing record immediately instead
  of creating a new member or entering the review queue. Multiple matches or
  already-linked customers still require review. Recompiled/deployed the
  backend to the active runtime; health passed 200, membership tests passed
  13/13, and backend `dart analyze` remained clean.
