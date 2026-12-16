## [2026-12-16]

### 1. ปรับปรุงเฟิร์มแวร์ ESP32 (CYD 2.8" จอเซ็นชื่อ/แสดงยอด) ให้แสดงยอดได้ทุกเครื่อง (`AUTO` โดยให้ `MITI` มาก่อน + เลือก `M1`/`M2` ได้)
- **จุดเซฟสำรองไฟล์**: สำรอง [esp32_cyd_terminal.ino](file:///c:/pos_desktop/scripts/esp32_cyd_terminal/esp32_cyd_terminal.ino) ผ่าน `scripts/rotate_backups.ps1` ลง `c:\pos_desktop\backup_archive\` เรียบร้อย
- **การแก้ไข (`scripts/esp32_cyd_terminal/esp32_cyd_terminal.ino` และซิงค์ `scripts/esp32_cyd_terminal.ino`)**:
  - เพิ่ม `stationMode` (`0 = AUTO`, `1 = M1`, `2 = M2`) เก็บใน `Preferences` (`"sta_mode"`, ค่าเริ่มต้น `0 = AUTO`) แทนการล็อกตายตัวเฉพาะ `MITI`/`MS` (`activeStation = 2`)
  - ปรับ `fetchCashierStatus()` ในโหมด `AUTO` ให้รับข้อมูลทุกเครื่อง โดยเรียงลำดับ: `SIGNING_REQUIRED` > `SCANNING`/`PAYMENT_PROMPTPAY`/`total > 0` > `COMPLETED` > `IDLE`; **หากทำรายการ/ขอลายเซ็นพร้อมกัน (`prio >= 2`) ให้เครื่องหลัก `MITI`/`MS` ชนะก่อนเสมอ**; หากจบรายการพร้อมกัน (`prio <= 1`) ให้เลือกเครื่องที่อัปเดตล่าสุด (`updatedAt`); และสั่งวาดจอใหม่ทันทีเมื่อสลับเครื่อง (`prevStation != activeStation`)
  - ปรับหน้า `Settings` ทั้งแนวนอนและแนวตั้งให้เป็นปุ่ม `AUTO` / `M1` / `M2` และปลดล็อกทัชสกรีนให้กดสลับโหมดได้จริง พร้อมแสดง `A:M1` / `A:M2` บน Navbar เมื่ออยู่ในโหมด `AUTO`
- **การคอมไพล์และ Flash**: คอมไพล์ผ่าน `arduino-cli` (`esp32:esp32:esp32:PartitionScheme=huge_app`, 1,138,267 bytes / 36%) และ Flash ลงบอร์ดบนพอร์ต `COM11` สำเร็จ (`Hash of data verified`)

### 2. ปรับโฉมหน้าจอลูกค้า (Customer Display) ตอนกดคิดเงิน สไตล์ CJ โทนเขียว-เหลือง พร้อมแสดง QR PromptPay เสมอ + ซิงค์ฟอนต์จอที่ 2
- **จุดเซฟสำรองไฟล์**: สำรองไฟล์ที่แก้ไขทั้งหมด 11 ไฟล์ผ่าน `scripts/rotate_backups.ps1` ลง `c:\pos_desktop\backup_archive\` เรียบร้อย
- **การแก้ไข**:
  - `lib/main.dart`: ซิงค์ `app_font_family` (ค่าเริ่มต้น `Sarabun`) และ `Locale('th', 'TH')` ให้ `CustomerDisplayApp` (หน้าต่างที่ 2) ใช้ฟอนต์เดียวกับหน้าหลักและรีโหลดอัตโนมัติเมื่อ `reloadSettings`
  - `lib/screens/customer_display/customer_display_provider.dart`, `lib/services/customer_display_service.dart`, `lib/services/system/hardware_service.dart`, `lib/screens/pos/mixins/pos_order_mixin.dart`: ขยาย State & IPC ส่ง `subTotal` (ยอดก่อนลด), `discount` (ส่วนลด/โปรโมชั่นรวม), `customerName` (Mask นามสกุลเหมือน CJ เช่น `มิติ สิรxxxx`), และ `customerPoints` (แต้มสะสมคงเหลือ) พร้อมเพิ่ม `showCustomerDisplayCheckout` แยกคำสั่งเฉพาะจอที่ 2 ไม่ไปทับจอ ESP32
  - `lib/screens/pos/payment_modal/controllers/payment_modal_controller.dart`: ปรับ `updateDisplayToCustomer` ให้จอที่ 2 เข้าสู่หน้าสรุปคิดเงินพร้อม QR PromptPay ทันทีที่กดคิดเงิน (ไม่ว่าจะเลือกเงินสดหรือ QR) โดยยังคงการทำงานของจอ ESP32 แยกตามประเภทการจ่ายเงิน/ขอลายเซ็นเหมือนเดิม และคืนกลับหน้ารายการตะกร้าเดิมเมื่อกดปิดหน้าคิดเงิน
  - `lib/screens/customer_display/widgets/cj_checkout_view.dart` และ `customer_display_screen.dart`: สร้างหน้าสรุปคิดเงินสไตล์ CJ โทนเขียวเข้มมรกต-เหลืองทอง (แถบซ้าย QR สมาชิก LINE "สมาชิก คุ้มกว่า สแกนเลย" + ป้ายร้าน, ด้านขวาแถบยอดต้องชำระใหญ่ + ตาราง 2 คอลัมน์ส่วนลด/สมาชิก + การ์ด `THAI QR PAYMENT` ตรงกลางโล่งๆ + โหมดชำระเงินสำเร็จแสดงรับเงิน/เงินทอน + Footer ร้าน)
  - `lib/screens/customer_display/widgets/item_list_section.dart`, `summary_section.dart`, `qr_section.dart`, `customer_display_screen.dart`: ปรับโทนสีหน้ารายการสินค้าและสรุปยอดก่อนคิดเงินจากสีน้ำเงินเป็นโทนเขียวเข้มมรกต-เหลืองทอง ให้เข้าชุดกับหน้าสรุปคิดเงินสไตล์ CJ 100%

### 3. ปรับขนาดการ์ดเมนูมาตรฐานเท่ากันทุกหน้า (ไม่ขยายเพี้ยนเวลามีการ์ดน้อย) + จัดฟอนต์และคำอธิบายสั้นกระชับ
- **การแก้ไข**:
  - `lib/widgets/common/pos_hub_menu_grid.dart`: สร้าง Shared Widget กลาง `PosHubMenuGrid` (5 คอลัมน์, `aspectRatio: 1.3`, เว้นระยะ 20px) และ `PosHubMenuCard` (ล็อกขนาดวงกลม 80px + ไอคอน 42px + ฟอนต์หัวข้อ 15.5px หนา + คำอธิบายสั้น 12.5px ไม่ยืดตามจำนวนการ์ด)
  - นำไปใช้แทนโค้ดเดิมครบทั้ง 4 หน้าเมนู: `lib/screens/products/product_management_screen.dart` (เมนูคลังสินค้า), `lib/screens/customers/customer_management_screen.dart` (จัดการลูกค้า & ลูกหนี้), `lib/screens/reports/logistics_menu_screen.dart` (ระบบขนส่ง — ปรับคำอธิบายสั้นกระชับ), และ `lib/screens/settings/settings_screen.dart` (ตั้งค่าระบบ — แก้คำสะกด "สแกนลายนิ้วมือ")
- **การตรวจสอบ**: รัน `flutter analyze --no-pub` ตรวจครบทั้ง 11 รายการที่สร้างและแก้ไขผ่าน 100% (`No issues found!`) และตรวจสอบไม่พบไฟล์ `.bak` ตกค้างใน `lib/` (ยังไม่สั่ง `flutter build` ตามกฎ)

### 4. แก้ไข Lint Warning `unrelated_type_equality_checks` ใน Backend `job_controller.dart`
- **จุดเซฟสำรองไฟล์**: สำรอง `backend/lib/controllers/job_controller.dart` ผ่าน `scripts/rotate_backups.ps1` ลง `c:\pos_desktop\backup_archive\` เรียบร้อย
- **การแก้ไข (`backend/lib/controllers/job_controller.dart` บรรทัด 232–233)**:
  - เปลี่ยนการเทียบ `j['isDepartureApproved'] == true` (`String?` vs `bool`) เป็น `j['isDepartureApproved'] == '1' || j['isDepartureApproved']?.toLowerCase() == 'true'` ให้ตรงชนิดข้อมูลจาก `row.assoc()`
- **การตรวจสอบ**: รัน `dart analyze lib/controllers/job_controller.dart` ผ่าน 0 issues (`No issues found!`)

### 5. แก้บั๊กกดปุ่ม "เปิดหน้าจอที่ 2 เดี๋ยวนี้" แล้วหน้าจอลูกค้าไม่เด้งขึ้นมา + ซิงค์ `last_topic` ใน `scripts/sql_engine/heuristic_sql.py`
- **สาเหตุ**: ใน `desktop_multi_window 0.3.0` หน้าต่างหลัก (`MainWindow`) ได้ `windowId` เป็น UUID (ไม่ใช่ `'0'`) ทำให้ `_tryFindOpenWindow()` เดิมที่เช็ก `windowId != '0'` ไปจำ UUID ของหน้าต่างหลักมาใส่ `_windowId` พอเรียก `openDisplay()` จึงติด `if (_windowId != null) return;` ไม่ยอมสร้างหน้าต่างลูก
- **จุดเซฟสำรองไฟล์**: สำรองไฟล์ทั้ง 4 ไฟล์ผ่าน `scripts/rotate_backups.ps1` ลง `c:\pos_desktop\backup_archive\` เรียบร้อย
- **การแก้ไข**:
  - `lib/services/customer_display_service.dart`: เปลี่ยนมาใช้ `_findCustomerDisplayWindow()` กรองจาก `w.arguments.contains('customer_display')` เท่านั้น, ปรับ `openDisplay()` คืนค่า `Future<bool>` พร้อมแยกโหมด **2 จอ (Fullscreen ไร้ขอบบนจอที่ 2)** และ **1 จอ (หน้าต่างปกติ `Windowed` กึ่งกลางจอ มี TitleBar ลาก/ปิดสลับทดสอบง่าย)**, และรองรับ `closeDisplay()` ปิดหน้าต่างลูกได้จริง
  - `lib/screens/customer_display/customer_display_screen.dart`: ปรับ `_setupWindow()` รองรับทั้ง `TitleBarStyle.hidden` (2 จอ) และ `TitleBarStyle.normal` (1 จอ) ด้วย `setBounds`
  - `lib/screens/settings/display_settings_screen.dart`: ตรวจผลลัพธ์จาก `openDisplay()` ก่อนแจ้งเตือนสำเร็จ
  - `scripts/sql_engine/heuristic_sql.py`: เติมบรรทัด `last_topic = get_last_active_topic(chat_id) if chat_id is not None else None` (บรรทัด 141) ให้ตรงกับไฟล์จริงบน Server LXC 104 (`/opt/smartpos_ai/sql_engine/heuristic_sql.py`) เพื่อแก้คำเตือน Pylance
- **การตรวจสอบ**: รัน `flutter analyze --no-pub` ตรวจทั้ง 4 ไฟล์ผ่าน 0 issues (`No issues found!`) และไม่พบ `.bak` ตกค้าง

### 6. แก้บั๊กมือถือพนักงาน S-Link เปิดดูรายละเอียดงานจัดส่งแล้วไม่ขึ้นรายการสินค้า (งาน `#9XZ8` / บิลที่ไม่มีหมายเหตุ) + Build POS Desktop `v3.0.8`
- **สาเหตุ**: หน้า [job_detail_screen.dart](file:///c:/s_link/lib/features/jobs/screens/job_detail_screen.dart#L356) เดิมเช็กเงื่อนไขแสดงการ์ด `รายละเอียดงาน` เฉพาะ `(details.isNotEmpty || billImageUrl != null)` โดยลืมเช็ก `items.isNotEmpty` ทำให้แอปเวอร์ชันใหม่ที่ดึงจาก MySQL `/api/v1/jobs/active` ไม่แสดงรายการสินค้าในบิลที่ไม่ได้ใส่หมายเหตุ (`note = NULL`)
- **จุดเซฟสำรองไฟล์**: สำรองไฟล์ทั้ง 4 ไฟล์ (`job_controller.dart`, `job_detail_screen.dart`, `pubspec.yaml`, `pos_desktop.iss`) ผ่าน `scripts/rotate_backups.ps1` ลง `c:\pos_desktop\backup_archive\` และสำรองบน LXC 101 (`*.bak_20261216`) เรียบร้อย
- **การแก้ไข & Deploy**:
  - `backend/lib/controllers/job_controller.dart`: เพิ่ม fallback สร้างสรุปรายการสินค้าขึ้นต้นด้วย `- ` ลงใน `'note'` เมื่อ `effectiveNote` ว่างแต่มีรายการสินค้า/ยอดเงิน (ช่วยให้มือถือพนักงานทุกเครื่องที่ติดตั้งแอปไว้แล้วเห็นรายละเอียดงานทันทีโดยไม่ต้องรออัปเดตแอป), ผ่าน `dart analyze` (0 issues) + `dart test` (140/140), และ Deploy + Restart `smartpos-backend` บน `LXC 101` (`192.168.1.202`) สำเร็จ (`/api/v1/health` = connected)
  - `c:\s_link\lib\features\jobs\screens\job_detail_screen.dart`: เพิ่มเงื่อนไข `currentJob.items.isNotEmpty || (currentJob.price != null && currentJob.price! > 0)` ถาวร, ผ่าน `flutter analyze --no-pub` (0 issues)
  - **Build POS Desktop `v3.0.8`**: อัปเลขเวอร์ชันใน `pubspec.yaml` และ `pos_desktop.iss` จาก `3.0.7` -> `3.0.8`, บิลด์ `flutter build windows --release` และแพ็กตัวติดตั้งลง `C:\SmartPOS_Builds\S_MartPOS_Setup_v3.0.8.exe` เรียบร้อย

### 7. ระบบธีม 2 โทนสี (Color Theme Preset: น้ำเงิน-ฟ้า เดิม / เขียว-เหลือง ใหม่) คลุมทั้งโปรแกรมและหน้าต่างลูกค้า (Real-time, Local แยกแต่ละเครื่อง)
- **จุดเซฟสำรองไฟล์**: สำรองไฟล์ที่เกี่ยวข้องทั้งหมด 11 ไฟล์ผ่าน `scripts/rotate_backups.ps1` ลง `c:\pos_desktop\backup_archive\` เรียบร้อย
- **การแก้ไข**:
  - `lib/theme/app_theme.dart`: เพิ่ม `AppColorTheme` (`classicBlue` ค่าเริ่มต้น / `emeraldGold`), `CustomerDisplayPalette`, และ `AppTheme.lightThemeFor` / `AppTheme.darkThemeFor` ครอบคลุม AppBar, NavigationRail, TabBar, ปุ่มหลัก, Input และ Dialog (รองรับทั้ง Light & Dark Mode)
  - `lib/state/theme_provider.dart` และ `lib/main.dart`: เพิ่มการเก็บค่า `app_color_theme` ใน `SharedPreferences` (แยกเครื่องใครเครื่องมัน), ซิงค์ไปยังหน้าต่างลูกค้า (จอที่ 2) ผ่าน `CustomerDisplayService().reloadSettings()` ทันทีที่กดสลับธีม/ฟอนต์ และอัปเดตทั้ง `PosApp` และ `CustomerDisplayApp`
  - `lib/screens/settings/display_settings_screen.dart`: เพิ่มการ์ดเลือก **"โทนสีโปรแกรม (Color Theme)"** พร้อมตัวอย่างสี 2 โทนในหมวดธีมและการแสดงผล (และเชื่อม Switch โหมดมืดเข้ากับ `themeProvider.toggleTheme`)
  - `lib/screens/dashboard/dashboard_screen.dart` และ `main_screen.dart`: ปรับจุดสี `Colors.indigo` เดิมให้วิ่งตาม `Theme.of(context).colorScheme.primary`
  - `lib/screens/customer_display/` (`customer_display_screen.dart`, `item_list_section.dart`, `summary_section.dart`, `qr_section.dart`, `cj_checkout_view.dart`): ผูกสีทุกส่วนเข้ากับ `CustomerDisplayPalette` ให้เปลี่ยนตามธีมที่เลือกทันทีทั้งโหมดยิงสินค้าและโหมดคิดเงินสไตล์ CJ
  - `lib/screens/auth/login_screen.dart`: ปรับพื้นหลัง Gradient, ไอคอน, หัวข้อ และ Checkbox หน้าล็อกอินให้เปลี่ยนตามธีม (`emeraldGold` เป็นเขียวเข้มมรกต / `classicBlue` เป็นน้ำเงิน-Indigo)
  - `windows/runner/main.cpp` และ `lib/main.dart`: แก้ Crash `0xc0000005` (`flutter_windows.dll` Access Violation) เวลาปิดหน้าต่างที่ 2 แล้วกดเปิดใหม่รอบสอง โดยลบ `static auto channel` ที่ชี้ค้างไปยัง Engine เก่าที่ถูกทำลายไปแล้ว, ถอดการลงทะเบียน `DesktopMultiWindowPlugin` ซ้ำซ้อน, เพิ่ม `ScreenRetrieverWindowsPluginCApi`, และเปลี่ยน `exit(0)` ในบล็อก `multi_window` เป็น `return` เพื่อไม่ให้ฆ่า Process หลัก

## [2026-12-15]

### 3. ภารกิจตรวจนับสต๊อก (Stock Audit 1,960 รายการ) & จัดระเบียบประเภทสินค้า POS
- อัปเดต 551 รายการใน `stock_audit_checklist` (`2026_TRANSITION_SME`) ที่เคยตรวจนับสต๊อกจริง (`ADJUST_FIX`/`ADJUST_FIX_APP`) ใน 60 วันล่าสุด ให้เป็นตรวจและอนุมัติแล้ว (`auditStatus='COUNTED'`, `isApproved=1`, `actualStock=GREATEST(0, p.stockQuantity)`) ยอดตรวจแล้วเพิ่มจาก `9/1960` เป็น `560/1960 (28.6%)` ค้างตรวจเหลือ `1,400` รายการ
- จัดระเบียบประเภทสินค้า (`product.productType`) บน POS ที่หลงหมวดจากคำพ้องรวม 526 รายการ (เช่น `สี่ทาง` / `เครื่องสีข้าว` / `ไม้เชิงชายสีครีม` / `ปืนยิงกาว` ออกจากหมวด `สี`, `กรรไกรตัดเหล็ก` / `เลื่อยตัดเหล็ก` ไป `อุปกรณ์ช่าง`, `ท่อหด` ไป `อุปกรณ์ไฟฟ้า`, `ไม้ฝา...สีซีเมนต์` ไป `ฝ้า ผนัง`, `แผ่นหลังคาเมทัลชีท` ไป `สังกะสีและรางน้ำ`, อุปกรณ์ห้องน้ำใน `ทั่วไป` ไป `สุขภัณฑ์และห้องน้ำ` ฯลฯ) และซิงค์ `stock_audit_checklist.categoryName` ครบ 23 ประเภทสินค้าตาม POS 100%
- แก้ไข Backend `stock_audit_controller.dart` (`_getCategories`, `_getItems`, `_approveAudit`, `_getReportData`) ให้ผูกประเภทสินค้าสดจาก `product` + `product_type` บน POS เสมอ และ Deploy ขึ้น LXC 101 แล้ว (สำรอง DB JSON และ `.bak` ไว้ที่ `backup_archive\2026-12-15\`)
### 1. หน้าชำระเงิน (แก้ไขบิลเก่ายอดน้อยลง / คืนเงิน)
- แก้ไข payment_modal.dart: กรณี paymentDue <= 0 (ต้องทอน/คืนเงินลูกค้า) ไม่ต้องเติมยอดอัตโนมัติในช่องรับเงิน (ปล่อยว่าง/0)
- แก้ไข payment_summary_section.dart: เปลี่ยนป้ายแสดงผลเมื่อยอดติดลบเป็น **"ทอนเงิน / คืนเงิน"** พร้อมแสดงจำนวนเงินที่ต้องคืนให้ชัดเจน
- สำรองไฟล์เดิมไว้ที่ ackup_archive\2026-12-15\*.bak และตรวจ lutter analyze --no-pub ผ่าน (No issues found)
# บันทึกการแก้ไข (Fixes & Modifications Log)

## [2026-12-15]

### 1. ดักจับ Error สต๊อกสินค้าไม่พอในหน้าขาย POS ไม่ให้หลุดเป็น Critical Exception (`APP_ERROR`)
- **สาเหตุ**: จากรายงานการบ้านเจนนี่รอบเช้า (`activity_log` `id 21309` วันที่ 2026-12-14 10:17:18) พบ `Exception: สต๊อกสินค้า "ท่อpvc4" 8.5" ไม่พอ` หลุดไป `runZonedGuarded` เนื่องจากจุดเรียก `addProductToCart` ใน `pos_checkout_screen.dart` (`onAddProduct`) และ `pos_stock_insufficient_dialog.dart` ยังไม่ได้ครอบ `try/catch`
- **จุดเซฟสำรองไฟล์**: สำรอง `pos_checkout_screen.dart` และ `pos_stock_insufficient_dialog.dart` ผ่าน `scripts/rotate_backups.ps1` ลง `c:\pos_desktop\backup_archive\` เรียบร้อย
- **การแก้ไข**:
  - `lib/screens/pos/pos_checkout_screen.dart`: เพิ่ม `try/catch` ใน `onAddProduct` แสดง `AlertService.show` (`warning` สำหรับสต๊อกไม่พอ / `error` สำหรับกรณีอื่น)
  - `lib/screens/pos/dialogs/pos_stock_insufficient_dialog.dart`: เพิ่ม `try/catch` รอบ `addProductToCart` ทั้งปุ่มเพิ่มเท่าที่มีและปุ่ม Pre-Order
- **การตรวจสอบ**: `flutter analyze --no-pub` ทั้ง 2 ไฟล์ผ่าน 0 issues (ยังไม่สั่ง `flutter build` ตามกฎ)

### 2. บันทึกประวัติการแก้ไขสต๊อกผ่านหน้าแก้ไขสินค้า (`UPDATE_PRODUCT`) ลง `stockledger` และ `activity_log`
- **จุดเซฟสำรองไฟล์**: สำรอง `product_repository_mutations.dart` ผ่าน `scripts/rotate_backups.ps1` ลง `c:\pos_desktop\backup_archive\` เรียบร้อย
- **การแก้ไข (`lib/repositories/product/product_repository_mutations.dart`)**:
  - ดึง `stockQuantity` เดิมมาเทียบกับค่าใหม่ใน `_updateProduct`
  - หากสต๊อกเปลี่ยน (`|newStock - oldStock| > 0.0001`) ให้บันทึก `MANUAL_EDIT` พร้อมส่วนต่างและข้อความ `(เดิม -> ใหม่)` ลง `stockledger` และต่อท้าย `(สต๊อก: เดิม -> ใหม่)` ใน `activity_log` (`UPDATE_PRODUCT`)

## [2026-12-14]

### 1. ย้ายระบบข้อมูลหลักทั้งหมดของ POS Desktop, Backend และ S-Link จาก Firestore ไป MySQL (SQL Single Source of Truth) — Phase 1–3
- **จุดเซฟสำรองไฟล์**: สำรองไฟล์ต้นฉบับทั้งหมดทั้ง 3 โปรเจกต์ผ่าน `scripts/rotate_backups.ps1` ลง `c:\pos_desktop\backup_archive\` และสำรองบน Server LXC 101 (`*.bak_20261214`, `server_bin.bak_20261214`) เรียบร้อย
- **Phase 1 — ระบบงานจัดส่งและรับของเองที่ร้าน (`delivery_jobs` -> MySQL 100%)**:
  - Backend (`job_controller.dart`, `job_active_handlers.dart`): เพิ่ม Endpoint `POST /jobs/create`, `POST /jobs/<id>/approve`, `POST /jobs/<id>/claim`, `PATCH /jobs/<id>`, `DELETE /jobs/<id>`, ปรับปรุง `GET /jobs/active` ให้ Auto-cancel งานรับเองที่ค้างเกิน 15 นาทีและส่งคืนข้อมูลครบถ้วน, และเพิ่ม Idempotent duplicate protection ใน `POST /jobs/complete` พร้อมปลด FK `DeliveryJob_orderId_fkey` ใน `delivery_jobs` เพื่อรองรับงานสร้างมือจากมือถือ (Negative `orderId`)
  - POS Desktop (`database_initializer.dart`, `delivery_integration_service.dart`, `delivery_cleanup_service.dart`, `delivery_dashboard_screen.dart`): อ่าน/สร้าง/แก้ไข/ลบ/ซิงค์งานจัดส่งจาก MySQL `delivery_jobs` โดยตรง 100% ไม่ง้อ Firebase Auth
  - S-Link (`pos_api_service.dart`, `pos_api_job_extension.dart`, `job.dart`, `job_service.dart`, `job_provider.dart`, `job_provider_actions_part.dart`, `job_detail_screen.dart`, `sync_service.dart`): เพิ่ม `Job.fromApi`, เปลี่ยน `JobService` เป็น SQL Broadcast Polling Stream (10 วินาที + Refresh ทันทีเมื่อมี action), ลบการอ่าน/เขียน Firestore `jobs` และ Firebase Storage fallback
- **Phase 2 — ระบบพนักงาน, วันลา, เบิกล่วงหน้า, ลงเวลา และ FCM Token (-> MySQL 100%)**:
  - POS Desktop (`main.dart`, `advance_sync_service.dart`, `leave_sync_service.dart`, `hr_advance_tab.dart`, `hr_leave_tab.dart`, `attendance_provider.dart`, `employee_provider.dart`, `system_settings_screen.dart`): ปิดการดึง/เขียน Firestore `attendance_logs`, `advance_money_requests`, `holiday_logs`, `users` ให้ทุกหน้าจออ่าน/เขียนตรงที่ MySQL
  - S-Link (`user_service.dart`, `auth_provider.dart`, `notification_service.dart`, `admin_leave_provider.dart`, `user_approval_screen.dart`): ดึงข้อมูลพนักงานจาก `/employees/directory` และ `/employees/drivers`, อัปเดต FCM token ผ่าน `PUT /employees/fcm-token` ลง MySQL, เปลี่ยน `AdminLeaveProvider` ให้ส่งใบลาเข้า `/hr/leaves` อย่างเดียว, ปรับ `UserApprovalScreen` ให้ดูรายชื่อจาก MySQL
- **Phase 3 — คำสั่งพิมพ์ระยะไกล, รถขนส่ง, ค้นหาลูกค้า, เวอร์ชันแอป และแจ้งของหมด (-> MySQL 100%)**:
  - Backend (`api_router.dart`, `print_controller.dart`, `config_controller.dart`): Mount `/print` ใต้ `storeStaffGuard` พร้อม `POST /print/command` (ลงตาราง `pos_commands`), เพิ่ม `GET /config/mobile-version` อ่านจาก MySQL `system_settings`
  - POS Desktop (`command_service.dart`, `delivery_coordinator.dart`, `vehicle_normalizer.dart`, `connection_settings_controller.dart`, `shortage_repository.dart`): ตัด Firestore ในการดึงคำสั่งพิมพ์/ข้อมูลรถ/พิกัดร้าน/แจ้งของหมด (`stock_alerts`), ใช้ MySQL (`pos_commands`, `vehicle_settings`, `system_settings`, `product_shortages`) ทั้งหมด
  - S-Link (`payment_success_dialog.dart`, `master_data_service.dart`, `master_data_provider.dart`, `version_check_service.dart`, `attendance_service.dart`): ส่งคำสั่งพิมพ์เข้า `POST /print/command`, ตัด Firestore fallback สำหรับรถขนส่ง/ค้นหาลูกค้า/พิกัดร้าน และอ่าน Config เวอร์ชันแอปจาก `GET /config/mobile-version`
- **การดีพลอยและทดสอบจริง (Verified)**:
  - คอมไพล์และ Restart `smartpos-backend` บน Proxmox LXC 101 (`192.168.1.202`) สำเร็จ (`/api/v1/health` = connected)
  - `dart analyze` Backend (5 ไฟล์), `dart test` Backend (+140 passed), `flutter analyze --no-pub` POS Desktop (17 ไฟล์) และ S-Link (17 ไฟล์): ผ่าน 0 issues
  - จำลองยิง API จริงครบทุก Phase (สร้างงาน -> ปล่อยรถ -> รับงาน -> แก้ไข -> ปิดงาน+กันซ้ำ -> ลบงานรับเอง+หมดอายุ 15 นาที, HR/Employee/Drivers, `POST /print/command`, Vehicles, Customers, Store Location, Mobile Version) ผ่านทั้งหมดและล้างข้อมูลทดสอบออกจาก DB เรียบร้อย (ยังไม่สั่ง `flutter build` ตามกฎ)

### 2. แยกนำเข้าใบรายงาน S-Link 3 ประเภท (`material_used` / `production` / `stock_check`) + กฎห้ามสต๊อกติดลบ + แจ้งเตือนเฉพาะ Admin + ล้าง Firestore ค้างเกิน 7 วัน
- **จุดเซฟสำรองไฟล์**: สำรองไฟล์ที่เกี่ยวข้องทั้งหมดผ่าน `scripts/rotate_backups.ps1` ลง `c:\pos_desktop\backup_archive\` และสำรองบน Server LXC 101 (`/root/pos_backend_bak_20261214/`, `/opt/pos_backend/bin/server_bin.bak`) เรียบร้อย
- **Backend (`c:\pos_desktop\backend\`)**:
  - `lib/controllers/config_controller.dart`: ปรับชื่อแม่แบบ `material_used` จาก `'โครงเสารั้ว (มัดสำเร็จแล้ว)'` เป็น `'โครงเสารั้ว'` ให้ตรง SQL `product.name` (`id=4984`) 100%, เปิดสิทธิ์บันทึกแม่แบบให้ `ADMIN`/`HR`/`OWNER`/`MANAGER`, และกันพังจาก JSON คอร์รัปต์
  - `lib/controllers/work_log_controller.dart`: ปรับ `GET /hr/worklogs` ให้ query subquery จำกัด 200 ใบงานไม่ตัดรายการสินค้าท้ายใบ, คืนค่า `stock_checked_at`, และรองรับพารามิเตอร์ `unchecked_only=1`
  - `lib/controllers/order_controller.dart` และ `bin/server.dart`: ถอดการซิงค์ออเดอร์เข้า Firestore และปิด `PrintBridgeService` (คงไว้เฉพาะ FCM Push Notification); ลบไฟล์เก่าที่ไม่ได้ใช้งาน (`firebase_config.dart`, `print_bridge_service.dart`) ออกแล้ว
  - `lib/services/firestore_cleanup_service.dart`: เพิ่มระบบลบเอกสาร Firestore เก่าเกิน 7 วันทุก 24 ชม. แบบ fail-safe (ครอบคลุม `jobs`, `commands`, `stock_alerts`, `shop_work_logs`, `holiday_logs`, `advance_money_requests`, `attendance_logs`, `orders`)
- **POS Desktop (`c:\pos_desktop\`)**:
  - `lib/screens/products/cloud_stock_import_dialog.dart`: อัปเกรดหน้าต่างดึงใบรายงาน S-Link เป็น 3 แท็บ (`งานหล่อ (+)`, `ใช้วัสดุ (-)`, `เช็คสต๊อก`), ข้ามบรรทัด `**หมายเหตุ:...**`, และส่ง `logType`/`addMode`/`deductMode` เข้าคิวปรับสต๊อก
  - `lib/screens/products/controllers/stock_adjustment_controller.dart`, `widgets/adjustment_item_list.dart`, `stock_ledger_views.dart`, `stock_ledger_extension.dart`: รองรับรายการตัดใช้วัสดุ (`USE_INTERNAL`), แสดงสี/ป้ายกำกับภาษาไทยในหน้าปรับสต๊อกและประวัติสต๊อก, และตรวจแจ้งเตือน **ห้ามสต๊อกติดลบ** ก่อนบันทึก
  - `lib/repositories/stock_repository.dart`: บังคับตรวจห้ามสต๊อกติดลบทั้งสินค้าหลักและลูกเชื่อมโยง (`product_components`) ด้วย `FOR UPDATE` ใน Atomic Transaction ทั้ง `applySLinkStockCheckAdjustments` และ `updateStockToExact`
  - `lib/state/pending_work_log_provider.dart` และ `lib/screens/dashboard/widgets/pending_work_log_floating_banner.dart`: แสดงแบนเนอร์ขนาดกะทัดรัดรวมทั้ง 3 ประเภทงาน **เฉพาะผู้ใช้สิทธิ์ `ADMIN` เท่านั้น** และผูกสถานะซ่อนแบนเนอร์ตาม `latestSyncId`
  - `lib/services/firestore/firestore_rest_logs.dart` และ `lib/services/integration/delivery_cleanup_service.dart`: เพิ่มระบบสำรองลบ Firestore เก่าเกิน 7 วันทุก 24 ชม. ผ่าน `FirestoreRestService` (ใช้สิทธิ์ Firebase Auth ของ POS)
- **S-Link (`c:\s_link\`)**:
  - `lib/features/shop_log/models/stock_check_template.dart`: ปรับ `'โครงเสารั้ว'` ให้ตรง SQL 100%
  - `lib/features/pos/screens/widgets/stock_check/stock_import_dialog.dart` และ `stock_check_ops_part.dart`: ย้ายปุ่ม "ดึงข้อมูลจากรายงาน" มาใช้ SQL `/hr/worklogs?unchecked_only=1` แยก 3 ประเภท, กันยอดซ้ำใน `stock_check`, ข้ามบรรทัดหมายเหตุ และไม่จับคู่สินค้าผิดเมื่อค้นหาไม่ตรง
  - `lib/features/auth/services/auth_service.dart`, `auth_provider.dart`, `pos_api_service.dart`, `alerts/services/alert_log_service.dart`: ถอด Dual Firebase Auth ตอน Login และถอดโค้ด Firestore ออกจาก `AlertLogService` / `syncBaseUrlFromCloud`
- **การตรวจสอบ, Deploy และ Build**:
  - `dart analyze` + `dart test` Backend (140/140), `flutter analyze --no-pub` POS Desktop (10 ไฟล์) และ S-Link (8 ไฟล์) ผ่าน 0 issues
  - Deploy Backend ขึ้น `LXC 101` (`192.168.1.202`) สำเร็จ (`/api/v1/health` connected) และทดสอบ E2E กับข้อมูลจริง (ตรวจชื่อแม่แบบ 20/20 รายการตรง `product`, ซิงค์/ดึง `material_used`/`production`, และลบข้อมูลจำลองออกจาก MySQL เหลือ 0)
  - บิลด์ไฟล์เป้าหมายลง `C:\SmartPOS_Builds\`: `s_link_v5.1.27+166.aab` และ `S_MartPOS_Setup_v3.0.7.exe`

### 3. ปรับปรุงกฎการทำงานมาตรฐานประจำทีม (`AGENTS.md`, `GEMINI.md`, `CLAUDE.md`)
- เพิ่มขั้นตอนการทำงานมาตรฐานประจำทีม 5 ขั้นตอน: **คุยให้เข้าใจทั้งหมดก่อน (พร้อมช่วยบีบสโคปและถามตัวเลือกเมื่อคำขอกว้าง) -> สรุปแผนให้เห็นชอบ -> สร้างจุดเซฟและลงมือทำ -> เทสการทำงานจริงครบโฟลว์ -> ลบสคริปต์/ไฟล์/โค้ดที่ไม่ได้ใช้ออกก่อนปิดงาน**
### 4. สร้าง Plugin ทีม Subagent ถาวร (`smartpos-team`) และปรับกฎหลักให้กระชับ
- **จุดเซฟสำรองไฟล์**: สำรองไฟล์กฎเดิมทั้ง 5 ไฟล์ (`AGENTS.md`, `GEMINI.md`, `CLAUDE.md` ของทั้ง `pos_desktop` และ `s_link`) ผ่าน `scripts/rotate_backups.ps1` ลง `c:\pos_desktop\backup_archive\2026-12-14\`
- **สร้าง Antigravity Plugin ถาวร (`C:\Users\msiri\.gemini\config\plugins\smartpos-team\`)**:
  - `plugin.json` และ `agents/*.md` ครบ 5 ตัว:
    - `backend_engineer`: ดูแล `c:\pos_desktop\backend` + MySQL `LXC 100` + API `LXC 101` (Compile/Deploy/SQL/Tests)
    - `pos_engineer`: ดูแล `c:\pos_desktop\lib` (POS Desktop Flutter Windows, MySQL Repositories, Printing/Stock/Build `.exe`)
    - `slink_engineer`: ดูแล `c:\s_link\lib` (S-Link Mobile, Provider, Offline SQLite/Isar Sync, Build `.aab`)
    - `code_auditor`: Read-Only + Verification (ตรวจ Concurrency, Race Condition, Memory Leak, Non-negative Stock, Zero Regression)
    - `creative_designer`: Read-Only UX/UI (ออกแบบคีย์ลัด, `Ctrl+V`, Micro-interactions, ตัวเลือก แบบ A/B)
- **ปรับโครงสร้างกฎหลักให้กระชับและสั่งงานเป็นทอด (Phased Delegation แบบ A)**:
  - ย้ายรายละเอียดโครงสร้างโฟลเดอร์และประวัติเดิมไปเก็บใน `c:\pos_desktop\docs\architecture_reference.md` และฝังบริบทเฉพาะทางเข้า Prompt ของ Subagent แต่ละตัว
  - ปรับขนาดกฎหลักรวมลดลง ~87%: `AGENTS.md` (`10,907 bytes`), `GEMINI.md` (`2,590 bytes`), `s_link/GEMINI.md` (`4,854 bytes`) พร้อมซิงค์ `CLAUDE.md` ทั้งสองฝั่ง
  - เพิ่มกติกา fast-path (งานแก้เล็กๆ 1–2 จุดในไฟล์เดียวบ๊อบแก้ตรงได้เลย) + กติกาอ่านต้นไฟล์ `fix.md` (~50–100 บรรทัดล่าสุด) เมื่อขึ้นแชทใหม่ที่เป็นงานต่อเนื่อง
  - **แยกเก็บประวัติ `fix.md`**: คงไฟล์ฉบับเต็มเดิม (`2,011,290 bytes`) ไว้ครบ 100% ที่ `c:\pos_desktop\docs\fix_archive_2026.md` และจัดเรียง `fix.md` ใหม่ให้เหลือเฉพาะช่วงล่าสุด (`136,436 bytes`, `474` บรรทัด รวมถึงย้าย `2026-12-13` จากท้ายไฟล์มาเรียงถูกที่) พร้อมเทส `read_file` บน `fix.md` อ่านตรงได้ทันที
  - **ตรวจสอบ**: ตรวจ JSON, Frontmatter ครบ 5 ไฟล์ และเช็ก `GetAllPlugins` RPC บน Antigravity Language Server พบ `smartpos-team` โหลดสมบูรณ์ครบทั้ง 5 Agents

## [2026-12-13] S-Link Mobile UI
- **แก้ไขแถบแจ้งเตือนแชทหลังบ้านบังปุ่มปิดงาน (c:\s_link\lib\main.dart)**: เปลี่ยน hideCurrentSnackBar() เป็น clearSnackBars() เพื่อไม่ให้แจ้งเตือนต่อคิวสะสม, ลดเวลาแสดงผลจาก 6 วินาที เหลือ 3 วินาที และเพิ่ม DismissDirection.horizontal ให้ปัดซ้าย-ขวาปิดได้ทันที


## [2026-12-13] POS Desktop UI & Focus Restoration
- **แก้ไขปัญหาโฟกัสหลุดหลังปิดหน้าพิมพ์เอกสารซ้ำ (ReprintDialog) และคืนโฟกัสหน้า POS อัตโนมัติ**:
  - เพิ่ม ocusTick/
equestPosFocus() และ shortcutInstance/roadcastShortcut() ใน lib/utils/pos_reprint_barcode_router.dart`n  - เพิ่ม onKeyPressed ใน lib/widgets/common/barcode_listener_wrapper.dart (ทำงานเฉพาะเมื่อไม่ได้สแกนบาร์โค้ดค้างอยู่ใน buffer)
  - อัปเกรด lib/screens/pos/payment_modal/widgets/reprint_dialog.dart ให้ปิดด้วย Enter / Space / Esc, สแกนบาร์โค้ด หรือกดปุ่มลัด F1–F9 แล้วส่งต่อ Shortcut ให้หน้า POS ทำงานต่อทันที
  - คืนโฟกัสกลับเข้า arcodeFocusNode ทุกครั้งหลังปิด ReprintDialog, PaymentModal, PosFrontStoreChecklistDialog, QuickMenuDialog, PosQuantityDialog และ Dialog ย่อยใน lib/screens/pos/pos_payment_panel.dart`n
- **ปลดล็อกและรองรับการแก้ไข/ลบรายการค้างรับในใบสั่งซื้อสถานะ `PARTIAL` (รับบางส่วน)**:
  - ปลดล็อกการกดเปิดดู/แก้ไขใบ `PARTIAL` ใน `lib/screens/products/stock_in/tabs/purchase_order_list_tab.dart`
  - เพิ่ม `poItemId` ใน `lib/screens/products/stock_in/models/stock_in_item.dart` และ `lib/screens/products/stock_in/pages/stock_in_create_helpers_part.dart`
  - แยกสิทธิ์รายแถวใน `lib/screens/products/stock_in/pages/widgets/stock_in_table_row.dart` และ `lib/screens/products/stock_in/pages/stock_in_create_page.dart`: รายการที่รับครบแล้วล็อกแก้/ลบ (กันสต็อกเพี้ยน), รายการที่รับบางส่วนแก้จำนวนได้ไม่ต่ำกว่ายอดรับแล้ว, รายการที่ยังไม่รับแก้จำนวน/ราคาทุน/ขายและกดลบได้อิสระ
  - เพิ่มปุ่ม "บันทึกการแก้ไข (ยังไม่รับเพิ่ม)" ใน `lib/screens/products/stock_in/pages/widgets/stock_in_summary_panel.dart` และผูกกับเมธอด `updatePartialPurchaseOrderPendingItems` ใน `lib/repositories/stock_in` (`purchase_order_command_extension.dart` และ `stock_in_create_actions_part.dart`) บันทึกเฉพาะรายการค้างรับ/เพิ่มใหม่/ลบทิ้งและหัวบิลโดยไม่กระทบสต็อกเดิม พร้อมปรับเป็น `RECEIVED` อัตโนมัติหากไม่มีค้างรับเหลือ
- **เพิ่มหน้า "วัสดุที่ใช้" และ "รายการผลิตประจำวัน" บน S-Link (เฉพาะ Role `driver`) พร้อมแยก `log_type` บน Backend & POS Desktop**:
  - **Backend (`backend/lib/controllers/config_controller.dart`, `work_log_controller.dart`)**:
    - รองรับ `?type=stock_check|material_used|production` สำหรับโหลด/บันทึกแม่แบบ 3 ชุด (`stock_check_template_v1`, `material_used_template_v1`, `production_template_v1`)
    - เพิ่มคอลัมน์ `log_type` (`stock_check` | `material_used` | `production`) ใน `shop_work_logs` และรองรับ `?log_type=...` ใน `GET /hr/worklogs`
  - **POS Desktop (`mysql_service.dart`, `database_initializer.dart`, `cloud_stock_import_dialog.dart`, `pending_work_log_provider.dart`)**:
    - กรองดึงเฉพาะ `COALESCE(l.log_type, 'stock_check') = 'stock_check'` เพื่อไม่ให้ยอด "วัสดุที่ใช้" และ "รายการผลิต" ปนเข้าหน้าตรวจนับสต็อกวันเสาร์
  - **S-Link (`main_dashboard.dart`, `create_work_log_screen.dart`, `work_log_history_screen.dart`, `stock_check_template_editor_screen.dart`, `pos_config_section.dart`, `work_log_sync_service.dart`, `alert_log_provider.dart`)**:
    - เพิ่มการ์ดเมนู **"วัสดุที่ใช้"** (โครงเสารั้ว, ปูน, ทราย, หิน) และ **"รายการผลิต"** บนหน้าแรกเฉพาะ `isDriver`
    - เพิ่มปุ่ม `- / +` ปรับเลขเร็ว + ปุ่ม **"เพิ่มรายการอื่น"** และลบแถวเฉพาะกิจบนฟอร์มบันทึก + เก็บ/ซิงค์ `logType` แบบ Offline-first
    - เพิ่มปุ่มลบรายการใน `StockCheckTemplateEditorScreen` และเมนูตั้งค่าแบบฟอร์มครบ 3 ชุดใน `PosConfigSection`
    - เพิ่มแท็บกรองประเภท (`ทั้งหมด / รายการผลิต / วัสดุที่ใช้ / เช็คของหลังบ้าน`) และป้ายสีแยกประเภทใน `WorkLogHistoryScreen`
    - คงแท็บ "เช็คของหลังบ้าน" เดิมใน `DriverView` ไว้ครบ (Zero Regression)
  - ปรับค่าเริ่มต้น "วัสดุที่ใช้" ตามรายการจริงร้าน (โครงเสารั้ว มัดสำเร็จแล้ว, โครงฝาวงบ่อ 60/80/100/120 ซม., โครงเสาไฟ เหล็ก 12 มม., ลวดดำ ลูก 2.4กก.+-) และเพิ่มตัวเลือก "เลือกจากสินค้าในร้าน (SQL)" ในหน้าเพิ่มรายการแม่แบบและฟอร์มหน้างาน
- **อัปเดตฐานข้อมูล & Deploy & Build (2026-12-13)**: เพิ่มหน่วยนับ `โครง` และสินค้าใหม่ 5 รายการ (`014338`-`014342`: โครงฝาวงบ่อ 60/80/100/120 ซม., โครงเสาไฟ เหล็ก 12 มม.) ใน MySQL (`sorborikan`), Deploy Backend (`config_controller.dart`, `work_log_controller.dart`) ขึ้น `LXC 101` สำเร็จ และ Build `s_link_v5.1.25+164.aab` ลง `C:\SmartPOS_Builds\` เรียบร้อย (ขยับเวอร์ชัน POS Desktop เป็น `3.0.7` และ S-Link เป็น `5.1.25+164`)

## [2026-12-12]

### 1. ตรวจนับสต๊อก: นับเพิ่ม (+) และเตือนสินค้าที่ใช้สต๊อกร่วมกัน (แม่/ลูก)
- ปัญหา: นับแม่แล้วไปทับยอดที่นับลูก (และกลับกัน) เพราะแม่เป็นค่าคำนวณจากลูก
- เพิ่มโหมด "นับเพิ่ม (+)" ต่อรายการ (ติ๊กในหน้าปรับสต๊อก): ยอดที่นับจะถูกบวกเข้ายอดเดิม ไม่ใช่นับแทน (แม่ 5 ลัง + ลูก 20 กก. = 110 กก.) ใช้ได้ทั้งรายการมือและที่นำเข้าจาก S-Link
- เพิ่มกล่องเตือนสีส้มในแต่ละรายการ หากสินค้านั้นผูกแม่/ลูก พร้อมอัตราส่วน
- ไฟล์: stock_repository.dart (updateStockToExact addMode, SLinkStockCheckAdjustment.addMode), stock_adjustment_controller.dart, adjustment_item_list.dart
- สำรอง: backup_archive\2026-12-12\*.bak
- S-Link (หน้าการ์ดนับสต๊อก stock_check_screen): เพิ่มปุ่ม "นับเพิ่ม (+)" ต่อการ์ด คำนวณสต๊อกใหม่ = สต๊อกเดิม + ยอดที่เจอเพิ่ม ฝั่งแอป ไม่แก้ DB/backend (ไฟล์: stock_check_screen.dart, stock_check_ops_part.dart, stock_check_item_tile.dart; สำรอง slink_*.bak) ยังไม่บิลด์ Backend product_controller.dart เพิ่มฟิลด์ linkedProducts (แม่/ลูก+อัตราส่วน) ใน GET products / search / by-barcode (ฟิลด์เพิ่ม ไม่กระทบแอปเก่า, ผิดพลาดคืนค่าว่าง) แอปแสดงกล่องเตือนสีส้มในการ์ด (pos_product.dart linkedInfo) **deploy ขึ้น LXC 101 แล้ว 2026-12-12 10:51** (สำรอง server_bin.bak_20261212 และ product_controller.dart.bak_20261212 บนเซิร์ฟเวอร์ + backup_archive) ตรวจ SQL ผูกแม่/ลูกกับ DB จริงแบบ read-only ผ่าน (เช่น ตะปู1*16 ถุง = 0.2 กก.)
## [2026-12-10]

### 3. ซิงค์กฎทีม (CLAUDE.md), Skills และ Subagents สำหรับใช้งานบน Claude Desktop
- **จุดเซฟสำรองไฟล์**: สำรอง CLAUDE.md เดิมของทั้ง pos_desktop และ s_link ไว้ที่ c:\pos_desktop\backup_archive\2026-12-10\pre_claude_sync\
- **ซิงค์ CLAUDE.md**: อัปเดต c:\pos_desktop\CLAUDE.md จาก AGENTS.md และ c:\s_link\CLAUDE.md จาก c:\s_link\GEMINI.md พร้อมข้อมูลตัวตนบ๊อบและทีมงาน Subagents
- **Skills (C:\Users\msiri\.claude\skills\)**: คัดลอก shop-catalog-reader และ unslop เพิ่มเติม ให้ครบทั้ง 4 สกิล (i-social-editor, motion-video-maker, shop-catalog-reader, unslop)
- **Subagents (C:\Users\msiri\.claude\agents\)**: สร้าง code-auditor.md (สารวัตรโค้ด) และ creative-designer.md (ช่างอาร์ต) เพื่อใช้งานร่วมกันทั้ง pos_desktop และ s_link

### 2. แก้ไข Lint / Info ในระบบ Backend (c:\pos_desktop\backend\)
- **จุดเซฟสำรองไฟล์**: สำรองไฟล์ต้นฉบับไว้ที่ c:\pos_desktop\backup_archive\2026-12-10\pre_backend_lint_fix\
- **ackend/lib/controllers/order_controller.dart**: เปลี่ยนชนิดตัวแปร userId จาก int? เป็น int (แก้ unnecessary_nullable_for_final_variable_declarations ที่บรรทัด 64)
- **ackend/test/slink_pos_master_simulation_test.dart**: เปลี่ยน QueryResponder เป็น _QueryResponder (แก้ library_private_types_in_public_api ที่บรรทัด 49)
- **การตรวจสอบ (dart analyze)**: dart analyze lib/controllers/order_controller.dart test/slink_pos_master_simulation_test.dart ผ่าน No issues found!

### 1. ปรับปรุงหน้ารับของเข้า (แท็บประวัติรับเข้า) ให้แก้ไขข้อมูลได้อิสระครบชุดและลบใบรับเข้าพร้อมคืนสต็อกได้จริง
- **จุดเซฟสำรองไฟล์**: สำรองไฟล์ต้นฉบับทั้ง 4 ไฟล์ (purchase_order_receiving_extension.dart, purchase_order_history_controller.dart, edit_received_qty_dialog.dart, purchase_order_history_actions_part.dart) ไว้ที่ c:\pos_desktop\backup_archive\2026-12-10\pre_stock_in_edit\ และรัน scripts/rotate_backups.ps1 เรียบร้อยแล้ว
- **Repository (lib/repositories/stock/purchase_order_receiving_extension.dart)**:
  - อัปเดต updateReceivedPurchaseOrderQty: ปลดล็อคเงื่อนไขข้ามวันและเหตุผลบังคับ (ยังคงบันทึก Audit Log ไว้ตรวจสอบตามปกติ), รองรับการแก้ไขข้อมูลหัวบิลครบชุด (supplierId, documentNo, supplierInvoiceNo, 	ax_invoice_date, is_disallowed_vat, owner_type, creditDays, dueDate, atType, 
ote), และรองรับการอัปเดต 
etailPrice ทั้งใน purchase_order_item และ product พร้อมซิงค์กลับ Isar
  - เพิ่ม deleteReceivedPurchaseOrder: ลบ/ยกเลิกใบรับเข้าสถานะ RECEIVED/PARTIAL (status = 'CANCELLED') พร้อมหักคืนสต็อกสินค้าที่เคยรับเข้าทั้งหมดแบบ Single Atomic Transaction (_adjustRecursive(..., -qty, 'PURCHASE_CANCEL', ...)) รวมถึงบันทึก PO_RECEIVED_DELETED ใน Audit Log และ ctivity_log
- **Controller (lib/screens/products/controllers/purchase_order_history_controller.dart)**:
  - อัปเดต deleteOrder ให้เรียก deleteReceivedPurchaseOrder แทน deletePurchaseOrder (ที่เคยติดล็อค _lockMutablePurchaseOrder)
  - อัปเดต updateReceivedOrder ให้รับและส่งต่อข้อมูลหัวบิลทั้งหมดไปยัง Repository
- **UI & Actions (edit_received_qty_dialog.dart, purchase_order_history_actions_part.dart)**:
  - ปลดล็อค Admin PIN ข้ามวันใน _editReceivedOrder ให้แก้ไขบิลรับเข้าได้อิสระทุกวัน และแสดงข้อความ Error จริงเมื่อการแก้ไขหรือลบไม่สำเร็จ
  - เพิ่มการ์ดพับ/ขยาย **ข้อมูลหัวบิล** ใน EditReceivedQtyDialog (ผู้ขาย, เลขที่เอกสาร, เลขที่บิลผู้ขาย, คลัง/เจ้าของบิล, ประเภท VAT, วันที่ใบกำกับ, ภาษีซื้อต้องห้าม, เครดิต/วันครบกำหนด, หมายเหตุ) และเพิ่มคอลัมน์แก้ **ราคาขายหน้าร้าน** ในตารางรายการสินค้า พร้อมคำนวณ VAT/ยอดสุทธิแบบ Real-time

## [2026-12-08]

### 2. ยกระดับระบบภาษีมูลค่าเพิ่ม (ภ.พ.30 / VAT ซื้อ–VAT ขาย) ตามประมวลรัษฎากร (ตัวเลือก A)
- **จุดเซฟสำรองไฟล์**: สำรองไฟล์ต้นฉบับทั้ง 14 ไฟล์ผ่าน `scripts/rotate_backups.ps1` ลง `c:\pos_desktop\backup_archive\` เรียบร้อย (ไม่มี `.bak` ค้างใน `lib/`)
- **โครงสร้างฐานข้อมูลและโมเดลภาษีซื้อ (PO + Expense + PP.30 Ledger)**:
  - `lib/services/mysql_service.dart` & `lib/repositories/stock/purchase_order_command_extension.dart` & `purchase_order_query_extension.dart`: เพิ่มคอลัมน์ `supplierInvoiceNo`, `tax_invoice_date`, `vat_base_amount`, `vat_amount`, `is_disallowed_vat`, `owner_type` ใน `purchase_order` และสร้างตาราง `pp30_monthly_ledger` (เก็บยอดภาษีซื้อยกมา, ยอดปรับปรุง, และสถานะการยื่นรายเดือน)
  - `lib/repositories/stock/purchase_order_receiving_extension.dart`: ปรับปรุงการคำนวณยอดรวมและ VAT 2 ตำแหน่ง (`_computePoVatBreakdown`, `_round2`) ใน `_updateReceiptHeader`, `receiveRemainingPurchaseOrder`, และ `updateReceivedPurchaseOrderQty` ป้องกันเศษทศนิยมคลาดเคลื่อน
  - `lib/models/expense.dart`, `lib/repositories/expense_repository.dart`, `lib/screens/settings/expense_management_screen.dart`: เพิ่มฟิลด์ `owner_type`, `has_tax_invoice`, `tax_invoice_no`, `tax_invoice_date`, `supplier_name`, `supplier_tax_id`, `vat_base_amount`, `vat_amount`, `is_disallowed_vat` พร้อมช่องกรอกในหน้าจัดการรายจ่าย
  - `lib/screens/products/stock_in/pages/stock_in_create_page.dart`, `stock_in_create_helpers_part.dart`, `stock_in_create_actions_part.dart`, `stock_in_settings_panel.dart`: เพิ่มช่องกรอกเลขที่ใบกำกับภาษีผู้ขาย, วันที่ใบกำกับภาษี (ภ.พ.30), ตัวเลือกภาษีซื้อต้องห้าม (ม.82/5), และปรับการคำนวณยอดรวมให้ปัดเศษ 2 ตำแหน่งสอดคล้องกันทั้ง PO
- **แก้ไขฝั่งภาษีขาย (Output VAT) และรายงานส่งบัญชี**:
  - `lib/repositories/sales/sales_command_extension.dart` (`_voidOrderLocked`): เมื่อยกเลิกบิล (`VOID`) ให้ยกเลิกใบกำกับภาษีเต็มรูปในตาราง `tax_invoices` (`is_cancelled = 1`, `status = 'CANCELLED'`) ภายใน Transaction เดียวกัน
  - `lib/services/accounting_export_tax_books_part.dart`: กรองรายงานภาษีขายและภาษีซื้อเฉพาะฝั่งบริษัท (`bill_entity = 'COMPANY'` / `owner_type = 'COMPANY'` เมื่อมีคอลัมน์), กรองเฉพาะใบกำกับเต็มรูป `status = 'COMPLETED'`, ใช้ยอดตามใบกำกับที่ตรวจสอบแล้วเมื่อครบเงื่อนไข และชี้แจงในชีตคืนสินค้าไม่ให้นักบัญชีหักลดหนี้ซ้ำซ้อน
- **หน้าสรุป ภ.พ.30 ประจำเดือน & Export**:
  - สร้าง `lib/models/pp30_summary.dart`, `lib/services/pp30_service.dart` (`Pp30Calculator` + `Pp30Service` พร้อม Export Excel 4 ชีตที่รองรับ `AccountingPackPdf`), และ `lib/screens/reports/tabs/pp30_summary_tab.dart` เชื่อมเป็นแท็บที่ 4 (`📊 สรุป ภ.พ.30 (VAT)`) ใน `lib/screens/reports/tax_document_hub_screen.dart` พร้อมสิทธิ์ `tax_pp30_summary` ใน `lib/state/auth_provider.dart`
  - **การทดสอบ (`flutter analyze --no-pub` & `flutter test --no-pub`)**: `flutter analyze` 19 ไฟล์ผ่าน `No issues found!`; เพิ่ม `test/services/pp30_service_test.dart` และรันเทสต์ `pp30_service_test`, `accounting_export_service_test`, `returns_audit_test`, `price_calculation_service_test`, `pos_audit_fixes_regression_test` ผ่านครบ 54/54 กรณี รวมถึง `po_same_day_edit_test` ข้อ 5 (`updatePurchaseOrderHeaderMetadata`) ผ่าน 1/1 กรณี
- **บิลด์เวอร์ชันใหม่ตามคำสั่งผู้ใช้ (3.0.5)**: อัปเดตเวอร์ชันใน pubspec.yaml และ pos_desktop.iss เป็น 3.0.5, คอมไพล์ lutter build windows --release --no-pub และแพ็กตัวติดตั้ง S_MartPOS_Setup_v3.0.5.exe ลง Desktop\SmartPOS_Builds (และ OneDrive\Desktop\SmartPOS_Builds) พร้อมซิงค์ S_Link_v5.1.23_162.apk ให้ครบทั้งสองโฟลเดอร์

### 1. สกรีนและแก้ไขบั๊กโปรแกรม POS Desktop (`c:\pos_desktop\lib/`) ครบ 10 ประเด็น
- **จุดเซฟสำรองไฟล์**: สำรองไฟล์ต้นฉบับทั้ง 18 ไฟล์ผ่าน `scripts/rotate_backups.ps1` ลง `c:\pos_desktop\backup_archive\` เรียบร้อย (ไม่มี `.bak` ค้างใน `lib/`)
- **กลุ่มบัญชี / ปิดกะ / GP / Transaction (ข้อ 1–5)**:
  - **ข้อ 1 (`costPrice` ตอนแก้บิล)**: แก้ `PosEditOrderExtension.loadOrderForEditing` (`lib/screens/pos/mixins/pos_edit_order_mixin.dart`) ให้ส่งต่อ `costPrice` (fallback `productCostPrice`) เข้า `OrderItem` ป้องกันต้นทุนขายกลายเป็น `0.00` หลังแก้ไขบิล
  - **ข้อ 2 (`paymentMethod` เมื่อปิดยอดบิลแก้เป็น `COMPLETED`)**: แก้ `SalesEditOrderExtension.updateEditedOrder` (`lib/repositories/sales/sales_edit_order_extension.dart`) ให้อัปเดต `order.paymentMethod` จาก `'CREDIT'` เป็นวิธีชำระจริง (เช่น `TRANSFER`/`CASH`) เมื่อ `newOutstanding <= 0.001`
  - **ข้อ 3 (`DeliveryCleanupService` กับการปิดกะ)**: แก้ `lib/services/integration/delivery_cleanup_service.dart` ให้ Map วิธีชำระเป็นมาตรฐาน `'CASH'` / `'TRANSFER'` / `'MIXED'` ส่งเข้า `paySpecificBill` และยกเลิกการเขียน `'cod'` ทับ `order.paymentMethod` ที่เคยทำให้ `PaymentTotalsService`/`ShiftRepository` โยน Error `'UNKNOWN'` ตอนปิดกะ
  - **ข้อ 4 (Atomic `runExclusiveTransaction` ครบ 7 จุด)**: ครอบ `runExclusiveTransaction` และ `try/catch` รอบ `ROLLBACK` ให้ `DebtorRepositoryTrash` (`deleteTransaction`, `restoreTransaction`), `StockLedgerExtension.deleteAdjustmentGroup`, `ProductRepositoryBarcodes.updateProductBarcodes`, `AttendanceRepository.saveRetroactiveAttendanceAndLeave`, `AdvanceRepository.repairExactOrphanDeducted` และ `UserRepository.setPermissions` ป้องกัน Background Timer แทรก Transaction บน Single Connection
  - **ข้อ 5 (บิลผสม 2 กอง `PERSONAL_OLD` + `COMPANY`)**: แก้ `OrderProcessingService.processOrder` (`lib/services/sales/order_processing_service.dart`) ให้คำนวณและบันทึกแต้มสะสมแยกทั้ง `orderId` (หลัก) และ `companyOrderId` (บริษัท) ด้วย `idempotency_key` คนละชุด (`$operationKey` และ `$operationKey:COMPANY`) พร้อมจัดรูปแบบทศนิยมหนี้ `.toStringAsFixed(2)`
- **กลุ่มจอลูกค้า / การเชื่อมต่อ / Resource Leaks / Legacy (ข้อ 6–10)**:
  - **ข้อ 6 (Customer Display หลังชำระเงิน)**: แก้ `PosOrderExtension.saveOrder` (`lib/screens/pos/mixins/pos_order_mixin.dart`) ให้ส่ง `total: currentTotal` แทน `grandTotal` ที่ถูก `clearCart()` รีเซ็ตเป็น `0.0`
  - **ข้อ 7 (`CashierFeedService` หยุดยิงซ้ำเมื่อ LAN ตอบ 200)**: เพิ่ม `break;` และ `return false;` หลัง HTTP `200` ใน `fetchLatestSignature()` และ `checkPaymentApproved()` (`lib/services/cashier_feed_service.dart`) ลดการยิง Cloudflare Tunnel ซ้ำทุก 1.2 วินาที
  - **ข้อ 8 (`PosStateNotifier` Dispose Cleanup)**: ผูก `ref.onDispose` ลบ Listener ของ `SettingsService` และเรียก `_deliveryService.dispose()` ใน `lib/screens/pos/pos_state_manager.dart`
  - **ข้อ 9 (`HttpClient`, Isar fractional stock, VAT Rate)**: ปิด `HttpClient` ใน `finally` ของ `DeliveryDistanceService` (`lib/services/integration/delivery_distance_service.dart`), แก้ `SyncService.pullProducts` (`lib/services/sync_service.dart`) แปลงสต็อกผ่าน `double.tryParse(...).round()`, และให้ `PaymentModalControllerMixin` (`lib/screens/pos/payment_modal/controllers/payment_modal_controller.dart`) อ่าน VAT จาก `posProvider` / `SettingsService().vatRate` แทนฮาร์ดโค้ด `7.0`
  - **ข้อ 10 (Legacy `saveOrder` & `CommandService` URL)**: ครอบ `runExclusiveTransaction` ให้ `SalesCommandExtension.saveOrder` (`lib/repositories/sales/sales_command_extension.dart`) และปรับ `CommandService._handleReprint` (`lib/services/command_service.dart`) ให้อ่าน `SettingsService().apiUrl` แทนฮาร์ดโค้ด `localhost:8080`
- **การตรวจสอบหลังแก้ไข (`Strict Verification`)**:
  - เพิ่มชุดเทสจำลอง `test/services/pos_audit_fixes_regression_test.dart` และรัน `dart analyze lib test`: **No issues found!**
  - รัน `flutter test --no-pub` 7 ชุดหลัก (รวม `pos_audit_fixes_regression_test.dart`, `debt_logic_test.dart`, `debtor_repository_test.dart`, `dual_entity_cart_splitter_test.dart`, `pos_phase3_checkout_persistence_test.dart`, `pos_returns_test.dart`, `pos_state_manager_test.dart`): **ผ่านครบ 77/77 เคส**

## [2026-12-07]

### 1. สกรีนและแก้ไขบั๊กแอป S-Link (`c:\s_link`) และ POS Backend (`c:\pos_desktop\backend`) ครบ 14 ประเด็น (ข้อ 2–15; เว้นข้อ 1 ตามคำสั่งพี่ติ)
- **จุดเซฟสำรองไฟล์**: สำรองไฟล์ต้นฉบับทั้งหมด 37 ไฟล์ (31 ไฟล์ S-Link + 6 ไฟล์ Backend) ผ่าน `scripts/rotate_backups.ps1` ลง `c:\pos_desktop\backup_archive\` (ไม่มีไฟล์ `.bak` ค้างใน `lib/`)
- **ชุดด่วนตามสั่งพี่ติ (ข้อ 2, 3, 4, 7)**:
  - **ข้อ 2 (COD 409 False-Positive)**: แก้ `pos_api_job_extension.dart` ให้ถอดรหัส JSON อ่าน `alreadySettled == true` จริงแทนการเช็ค `msg.contains('409')` และเพิ่ม `'alreadySettled': false` ใน `debt_controller.dart` กรณี COD เกินยอดค้างบิล
  - **ข้อ 3 (Walk-in รับของหลังบ้าน)**: เพิ่ม `Job.isYardPickup` ใน `job.dart`, เปิดการแจ้งเตือน `📦 มีลูกค้ากำลังเข้าไปรับของ!` ให้คนขับ (`role == 'driver'`) ใน `job_provider.dart`, ย้าย `PickupScreen` ไปใช้ `JobProvider.activeYardPickupJobs` (รวมทั้ง `pickup`/`customer_pickup` และ `ลูกค้า ทั่วไป (Walk-in)` ไม่ต้องพึ่ง Firestore Composite Index), เพิ่ม Badge นับจำนวนบนแท็บ `ลูกค้ามารับของ` และแถบแจ้งเตือนบนแท็บงานส่งของใน `driver_view.dart`, ซ่อนปุ่มปล่อยรถใน `job_detail_screen.dart` / `job_status_card.dart`, และปิดปุ่มเซ็นลงบัญชีใน `cod_payment_card.dart` เมื่อไม่มี `customerId`
  - **ข้อ 4 (COD แบ่งจ่ายเงินสด + โอน QR)**: รองรับพารามิเตอร์ `transferAmount` และคำนวณ `cashAmount` / `transferAmount` / `paymentMethod = 'MIXED'` ใน `debt_controller.dart`, `pos_api_job_extension.dart`, `complete_job_form.dart`, `job_provider.dart`, `local_db_service.dart`, และ `sync_service.dart`
  - **ข้อ 7 (สิทธิ์ Cashier / Office / Pending)**: แก้ `JwtTokenHelper.parseRole` ให้รองรับ `'PENDING'` -> `UserRole.pending` และค่าที่ไม่รู้จัก -> `UserRole.unknown` (ไม่ปัดขึ้นเป็น Cashier อัตโนมัติ), เพิ่มปุ่มออกจากระบบบนหน้า `pending`/`unknown` ใน `home_screen.dart`, และเพิ่มการ Normalize `'office'` / `'requester'` -> `'cashier'` ใน `role_middleware.dart`, `customer_controller.dart`, และ `mobile_checkout_controller.dart`
- **ชุดระบบจัดส่ง, คิวออฟไลน์ SQLite v9, และ Master Data (ข้อ 5, 6, 9, 10, 14)**:
  - **ข้อ 5 (ป้องกันรูป POD/สลิปหาย)**: เมื่ออัปโหลดรูปไม่สำเร็จตอน 4G แกว่งใน `complete_job_form.dart` ให้เข้าคิวออฟไลน์พร้อมเก็บ Local Path แทนการส่ง URL ว่าง, ให้ `SyncService` คงลิงก์ `http(s)://` เดิมหากอัปโหลดผ่านแล้วและ throw เพื่อลองใหม่เมื่ออัปโหลดไม่สำเร็จ พร้อมลบไฟล์สลิปใน `offline_proofs/` หลังซิงค์สำเร็จ
  - **ข้อ 6 (`EditJobDialog`, งานผีออฟไลน์, ชื่อลูกค้า/พิกัด SQL)**: ลบ `'items': []` ออกจาก `edit_job_dialog.dart`, ซ่อนปุ่มแก้/ลบเมื่อเป็นงานประวัติ/ออฟไลน์และอัปโหลดรูปบิลผ่าน POS API, กรอง `_locallyCompletedJobIds`/`_locallyCompletedOrderIds` ใน `job_provider.dart` ไม่ให้งานปิดแล้วเด้งกลับมาซ้ำ, และแก้ `job_controller.dart` ให้ใช้ `TRIM(CONCAT(IFNULL(c.firstName, ''), ' ', IFNULL(c.lastName, '')))` พร้อมแยก `c.gpsLocation`
  - **ข้อ 9 (SQLite v9, Static QR, `Job.isPaid`)**: อัปเกรด `local_db_service.dart` เป็น v9 เพิ่ม `customerId` ใน `local_jobs` และ `codPaymentMethod`/`transferAmount`/`signerName` ใน `sync_queue`, เปิดปุ่ม `บันทึกยอดโอนนี้` ใน `driver_qr_screen.dart` ให้ใช้ได้ทั้ง Dynamic และ Static QR, และแก้ `Job.isPaid` ไม่ให้ตีความบิลรอโอนที่ยังมียอดค้างเป็นจ่ายแล้ว
  - **ข้อ 10 (ทะเบียนรถ, พาเลท, ยานพาหนะ SQL, ปุ่มจบงานรับเอง)**: อ่าน `licensePlate` ก่อนชื่อรถใน `job_provider_actions_part.dart`, รองรับประเภท `'vehicle'`/`'staff'` ใน `job_detail_screen.dart`/`admin_job_list_screen.dart`/`job_export_service.dart`, เพิ่ม `palletOutQty`/`palletType` ใน `Job.copyWith`, เชื่อม `MasterDataService`/`MasterDataProvider` กับ `/api/v1/vehicles` พร้อมรีเฟรชรายการทันที, ป้องกัน `ids.isEmpty` ใน `job_service.dart`, และเพิ่มปุ่ม `จัดของให้ลูกค้าเรียบร้อยแล้ว` สำหรับงานรับเอง/Walk-in
  - **ข้อ 14 (คิวซิงค์ไม่ตายถาวร & Active Jobs)**: เพิ่ม `syncPendingJobs()` ใน Timer 30 วินาที, กู้คืนรายการ `failed` ที่ `retryCount < 20` พร้อมหน่วงรอบ 5 นาทีหลังลองครบ 5 ครั้งใน `sync_service.dart`/`local_db_service.dart`, และปรับ `job_controller.dart` (`_getActiveJobs`) ให้คืนงาน `PENDING` ล่าสุดสูงสุด 200 รายการโดยไม่ติดปัญหา Timezone `:since`
- **ชุดแชท SSE, Mobile POS/สต็อก, ลงเวลา HR และ Core (ข้อ 8, 11, 12, 13, 15)**:
  - **ข้อ 8 (Token 5xx & แชท SSE)**: แก้ `auth_http_client.dart` ให้ลบ Token เฉพาะ HTTP `401`/`403` (ไม่ลบทิ้งตอนเซิร์ฟเวอร์ 502/503) พร้อมเพิ่ม `AuthHttpClient.ensureFreshToken`, และแก้ `chat_api_service.dart` ให้รีเฟรช JWT อัตโนมัติก่อนต่อ SSE และเมื่อเจอ 401
  - **ข้อ 11 (Mobile POS & เช็คสต็อก)**: ส่ง `userId` พนักงานจริงใน `payment_ops_part.dart` (และ Fallback จาก JWT ใน `order_controller.dart`), งดลง `order_payment` สำหรับบิลขายเชื่อ (`CREDIT`) ที่ยังไม่รับเงิน, บันทึก `delivery_jobs` สำหรับบิลจัดส่งจาก Mobile POS, และเพิ่ม `updateStockReturningSucceeded` ใน `pos_repository.dart`/`stock_check_ops_part.dart` เพื่อแจ้งเตือนและคงเฉพาะรายการที่ล้มเหลวไว้กดส่งซ้ำ
  - **ข้อ 12 (HR Attendance)**: ป้องกัน `fetchTodayLogFromServer` เขียนทับเวลาออฟไลน์ที่ยังไม่ซิงค์ (`!existing.isSynced`), รวมรายการ HR Override (`employee:`) เข้าคิว `syncUnsyncedLogs`, และเพิ่ม GPS `timeLimit` + Fallback + ตรวจจับ `position.isMocked` ป้องกัน Fake GPS ใน `attendance_screen.dart`
  - **ข้อ 13 & 15**: เพิ่ม `_searchSeq` กันผลค้นหาเก่าทับใหม่ใน `price_check_screen.dart`, ถอด `ownerUid` จาก `jwt_token` สำหรับ Background FCM Isolate ใน `sync_service.dart`, และเพิ่ม Fallback `RootAppSetup.navigatorKey.currentContext` ใน `alert_service.dart`
- **การตรวจสอบ (`Strict Verification`)**:
  - `dart analyze` ฝั่ง S-Link ทั้ง 31 ไฟล์ + `dart analyze test`: **No issues found!**
  - `dart analyze` ฝั่ง POS Backend ทั้ง 6 ไฟล์: **No issues found!**
  - `dart test test/security_guards_test.dart` ฝั่ง POS Backend: ผ่านครบ **18/18 เคส**
- **ผูกระบบเข้าหา POS Desktop (`MySQL`) เป็นระบบหลัก (POS-Master Alignment & Rule Update)**:
  - **จุดเซฟสำรองไฟล์**: สำรองไฟล์เพิ่มอีก 9 ไฟล์ (`job_controller.dart`, `debt_controller.dart`, `order_controller.dart`, `master_data_service.dart`, `account_settings_section.dart`, `user_approval_screen.dart`, `AGENTS.md`, `GEMINI.md` ทั้ง 2 โปรเจกต์) ผ่าน `scripts/rotate_backups.ps1` ลง `c:\pos_desktop\backup_archive\` (ไม่มี `.bak` ค้างใน `lib/`)
  - **1) กติกา `delivery_jobs` & `delivery_history` (`job_controller.dart`)**: อ่าน `dj.jobType` ใน `_getActiveJobs` (Fallback เป็น `o.deliveryType`) และใน `_completeJob` ถ้า `jobType` เป็น `pickup` หรือ `customer_pickup` ให้อัปเดตเฉพาะ `delivery_jobs.status = 'COMPLETED'`, เก็บลายเซ็น/ปิดลิงก์ติดตาม แต่ **งดบันทึก `delivery_history` / ค่าขนส่ง / LINE ส่งของ** ตรงตาม `DeliveryCleanupService` ของ POS Desktop 100%
  - **2) รหัสวิธีชำระเงินมาตรฐาน (`debt_controller.dart`)**: บันทึกรหัส `paymentMethod` ของ `debt_payment_receipt` และ `debtor_transaction` เป็น `'CASH'`, `'TRANSFER'`, หรือ `'MIXED'` เท่านั้น (ปรับ `QR`/`PROMPTPAY` เป็น `'TRANSFER'` พร้อมระบุใน `note`) ตรงตาม `DebtPaymentReceipt` ของ POS Desktop
  - **3) สต็อกเชื่อมโยง & แต้มสมาชิก (`order_controller.dart`)**: เปลี่ยนการตัดสต็อก `/api/v1/orders` ให้เรียก `LinkedStockService.deductStock` (ซิงค์ตัวแม่-ตัวลูก `product_components` 2 ทาง พร้อมอัปเดต `stockledger.owner_type` และ `company_stock_qty` เมื่อ `owner_type == 'COMPANY'` และเช็ค `trackStock`) และเรียก `LoyaltyAwardService.awardClosedOrderWithinTransaction` สำหรับบิลสมาชิกที่ชำระแล้ว (`!isCredit && customerId != null`)
  - **4) เชื่อม Master Data พนักงาน/คนขับ & ปิดทางแก้ชื่อซ้ำฝั่ง Firebase (`s_link`)**: ปรับ `MasterDataService.getDeliverersOnce` ให้ดึงรายชื่อคนขับจาก POS SQL `/employees/drivers` ก่อน (Fallback Firestore เฉพาะตอนออฟไลน์), เปลี่ยนปุ่มแก้ไขชื่อใน `AccountSettingsSection` เป็นข้อความแจ้งเตือนให้แก้จาก POS Desktop แทนการโยน `StateError`, และเพิ่มแบนเนอร์แจ้งเตือนบน `UserApprovalScreen` ว่าบัญชี/สิทธิ์หลักจัดการที่ POS Desktop
  - **5) บันทึกกฎเหล็กถาวร (`AGENTS.md`, `c:\pos_desktop\GEMINI.md`, `c:\s_link\GEMINI.md`)**: เพิ่มข้อ **POS Desktop (MySQL) เป็นระบบหลัก (`Single Source of Truth`)** ลงในไฟล์กฎของทั้งสองโปรเจกต์
  - **การตรวจสอบหลังอัปเดต (`Strict Verification`)**:
    - `dart analyze` ฝั่ง POS Backend (`job_controller.dart`, `debt_controller.dart`, `order_controller.dart`): **No issues found!** และ `dart test test/security_guards_test.dart test/loyalty_award_service_test.dart` ผ่านครบ **22/22 เคส**
    - `dart analyze` ฝั่ง S-Link (`master_data_service.dart`, `account_settings_section.dart`, `user_approval_screen.dart`, `test`): **No issues found!**
- **การจำลองการเทสทำงานจริง (Simulation Tests), Deploy LXC 101 และ Build APK `v5.1.23+162`**:
  - **Simulation Regression Tests**:
    - เพิ่ม `backend/test/slink_pos_master_simulation_test.dart` จำลองยิง Shelf HTTP + DB Transaction ครบ `JobController` (`dj.jobType` & ข้าม `delivery_history` สำหรับงาน `pickup`/`customer_pickup`), `DebtController` (รหัส `'TRANSFER'`/`'MIXED'` และ Guard 409/400 `alreadySettled`), และ `OrderController` (`LinkedStockService` ตัดสต็อกเชื่อมโยง + `COMPANY` + `LoyaltyAwardService` + `CREDIT`) -> ผ่านครบทั้งชุด **`dart test` 140/140 เคส**
    - เพิ่ม `c:\s_link\test\slink_real_workflow_simulation_test.dart` จำลอง JWT Role, Walk-in/`isPaid`, COD 409/MIXED, `/employees/drivers` SQL, และ SQLite v9 + Recovery -> ผ่านครบทั้งชุด **`flutter test` 34/34 เคส**
  - **Deploy POS Backend ขึ้น LXC 101 (`192.168.1.202`)**: สำรองซอร์สโค้ดและ `bin/server_bin.bak` ไว้ที่ `/opt/pos_backend/backups/2026-12-07/`, อัปโหลด 6 ไฟล์ที่แก้ไข, คอมไพล์ Native AOT Binary (`bin/server_bin`) บนเซิร์ฟเวอร์ และรีสตาร์ท `smartpos-backend` (`active` บน Port `8080`) สำเร็จ
  - **Build S-Link Release APK**: ปรับเวอร์ชันเป็น `5.1.23+162` ใน `pubspec.yaml`, บิลด์ Release APK (`125.1 MB`), และจัดเก็บไว้ที่ `C:\Users\msiri\Desktop\SmartPOS_Builds\S_Link_v5.1.23_162.apk`

## [2026-12-05]

### 1. ปรับหน้าดูรายการบิลลูกหนี้ให้แสดงเป็นหน้าบิล PDF Preview พร้อมลายเซ็นลูกค้า
- **จุดเซฟสำรองไฟล์**: สำรอง `customer_debtor_order_detail_dialog.dart` ผ่าน `scripts/rotate_backups.ps1` ลง `backup_archive/`
- **การแก้ไข (`lib/screens/customers/dialogs/customer_debtor/customer_debtor_order_detail_dialog.dart`)**:
  - เปลี่ยนจาก `AlertDialog` รายการข้อความเดิม เป็น `Dialog` ขนาด 900x760 แสดง `PdfPreview` ของใบส่งของ (`DeliveryNoteHandler.generateDeliveryNotePdf`) ทันทีที่กดดูบิล ซึ่งดึงลายเซ็นลูกค้าที่เซ็นจาก S-Link / ESP32 ในตาราง `order_signatures` มาแสดงให้อัตโนมัติ พร้อมปุ่มพิมพ์/แชร์ PDF และปุ่ม `ออก/พิมพ์ ใบส่งของ/ใบกำกับภาษี`
- **การตรวจสอบ**: `dart analyze` ผ่าน **No issues found!**

### 2. แก้ไขระบบเจนนี่อ่านรูปสูตรสีผสม (Paint OCR) ช้าและทิ้งผล OCR เมื่อพนักงานกรอกข้อมูลระหว่างรอ (LXC 104)
- **จุดเซฟสำรองไฟล์**: สำรอง `/opt/smartpos_ai/ai_engine/llm_client.py` และ `/opt/smartpos_ai/paint_engine/review_flow.py` ไว้ที่ `/opt/smartpos_ai/backups/2026-12-05/`
- **สาเหตุที่พบ (กรณีรายการ `P2-47db160078ab438481e3`)**:
  - `call_gemini_vision` ส่งรูปต้นฉบับเต็มขนาดและเริ่มจาก `gemini-3.8-flash` / `gemini-3.7-flash` ที่เกิด Read Timeout และ 503 ติดกันหลายรอบ รวมเวลารอกว่า 2 นาที 26 วินาที กว่าจะตกมาสำเร็จที่ `gemini-3.5-flash`
  - ระหว่างรอ พนักงานกรอกบางช่องเองทำให้ `manual = True` และใน `review_flow.py` ข้าม `d['raw'] = normalize(raw)` ทั้งก้อนเมื่อ `manual == True` จึงทิ้งผล OCR ที่อ่านได้ทั้งหมด
- **การแก้ไขบนเซิร์ฟเวอร์ LXC 104 (`/opt/smartpos_ai/`)**:
  - `ai_engine/llm_client.py`: เพิ่ม `VISION_MODELS_HIERARCHY` โดยใช้ `models/gemini-3.5-flash` เป็นตัวแรก, ย่อรูปฝั่งส่ง AI ด้วย Pillow (`max 1600px`, JPEG quality 85, `exif_transpose`) โดยยังเก็บรูปต้นฉบับไว้ส่ง Telegram เหมือนเดิม และลด timeout ต่อครั้งจาก `35s` เหลือ `20s`
  - `paint_engine/review_flow.py`: ปรับให้ Merge ผล `normalize(raw)` เติมลงเฉพาะช่องที่ยังว่าง (`None`, `''`, `[]`) แม้ `manual == True` และเพิ่มข้อความ `⏳ เจนนี่กำลังอ่านรูป รอสักครู่ค่ะ (หรือกดแก้เองได้เลย)` ระหว่าง `phase == 'reading'`
- **การตรวจสอบ**: รีสตาร์ท `smartpos-face-recognition` และ `smartpos-telegram-ai` (`active` ทั้งคู่) และทดสอบยิง OCR ด้วยรูปจริงวันนี้ทั้ง 2 รูป อ่านครบทุกช่องถูกต้องใน **13.12 วินาที** (`114-4`, `BC 2In1Plus กึ่งเงา`, `B`, `2.5 GL`, `1723.5`, แม่สี `1WA 26.35 ml`, `9RC 26.35 ml`, `10YC 1.14 ml`)

## [2026-12-04]

### 1. แก้ไข Static Analysis Error และ Warning ในไฟล์ทดสอบระบบส่งออกบัญชี
- **สาเหตุ**: คลาส `TaxExpenseItem` ถูกแยกออกไปอยู่ที่ `lib/screens/reports/tax_expense_item_model.dart` แล้ว แต่ `test/services/accounting_pack_preview_test.dart` ยัง `import` จาก `tax_document_hub_screen.dart` ทำให้เกิด `undefined_shown_name` (warning) และ `undefined_identifier` (error)
- **การแก้ไข (`test/services/accounting_pack_preview_test.dart`)**: เปลี่ยน `import` ของ `TaxExpenseItem` ให้ชี้ไปยัง `package:pos_desktop/screens/reports/tax_expense_item_model.dart` โดยตรง
- **เก็บรายละเอียด `info` (12 รายการ) ให้คลีน 0 issues**:
  - `backend/bin/audit_identity_links.dart`: เปลี่ยน `../lib/db_config.dart` เป็น `package:backend/db_config.dart` และเปลี่ยน `print` เป็น `stdout.writeln` (3 จุด)
  - `backend/lib/controllers/hr_controller.dart`: ใช้ null-aware map element `'requested_clock_out': ?requestedClockOut`
  - `backend/packages/smartpos_core/lib/smartpos_core.dart`: ปรับ `library smartpos_core;` เป็น `library;`
  - `backend/test/product_search_service_test.dart`: เปลี่ยน `../lib/services/product_search_service.dart` เป็น `package:backend/services/product_search_service.dart`
  - `scratch/check_brands_and_unlinked.dart`: เปลี่ยน `print` เป็น `stdout.writeln` (5 จุด)

### 2. ย้ายรายการรับเข้าสายไฟ PO #419 เข้าสินค้าเดิม และอัปเกรดระบบตัดรายการแจ้งของหมดอัตโนมัติครบวงจร
- **จุดเซฟสำรองข้อมูลก่อนดำเนินการ**:
  - สำรองไฟล์ต้นฉบับทั้ง 19 ไฟล์ผ่าน `scripts/rotate_backups.ps1` ลง `backup_archive/` และสำรอง SQL ตารางที่เกี่ยวข้องไว้ที่ `backup_archive/2026-12-04/po419_product6746_remap_backup.sql` พร้อมสำรอง `server_bin.bak` และคอนโทรลเลอร์เดิมบน LXC 101 (`/opt/pos_backend/backup_20261204_shortage/`)
- **ย้ายรายการสายไฟ PO #419 (`#6746` ➔ `#6170`) และเพิ่มคอลัมน์ `product_id` ในฐานข้อมูล (`sorborikan`)**:
  - เพิ่มคอลัมน์ `product_id INT NULL`, `received_at DATETIME NULL` และดัชนี `idx_shortage_logs_product_id` ในตาราง `shortage_logs` พร้อม Backfill `product_id` ให้รายการแจ้งของหมดที่เปิดอยู่ (`114` รายการ)
  - ย้ายรายการใน `PO #419` (`purchase_order_item #1968`) และ `stockledger #43753` จากรหัสผิด `#6746 สายไฟ THW-A #16 iCON 100ม.` เข้าสู่สินค้าเดิม `#6170 สายดำTHW-A#16 100ม.` (`stockQuantity: 0.45 ➔ 2.45`, `costPrice: 790.00`, `averageCostPrice: 769.80`, `retailPrice: 1100.00`)
  - ซิงค์สต็อกและทุนตัวลูกแบ่งขายเมตร `#2994 สายTHW-A#16` (`stockQuantity: 45.00 ➔ 245.00`, `costPrice: 7.90`, `averageCostPrice: 7.70`, คงราคาขายปลีก `13.00`), บันทึก `product_price_history` และ `stockledger` ตัวลูก (`+200.00`)
  - ลบรหัส `#6746` ออกจาก `barcode_registry` และ `product` เรียบร้อย (ตรวจสอบก่อนลบแล้วว่าไม่เคยมีการขาย) พร้อมตัดรายการแจ้งของหมด `#969` และ `#972` เป็นสถานะ `ordered`
- **อัปเกรดระบบตัดของหมดอัตโนมัติใน POS Desktop (`lib/models/shortage_log_model.dart`, `lib/repositories/shortage_repository.dart`, `lib/state/shortage_provider.dart`, `lib/screens/stock/*`, `lib/screens/products/*`, `lib/repositories/stock_repository.dart`)**:
  - แก้ `_initTable()` ให้รองรับ MySQL 8.0 (`SHOW COLUMNS` แทน `ADD COLUMN IF NOT EXISTS`) และบันทึก `product_id` อัตโนมัติเมื่อแจ้งของหมด (`stock_alert_entry_form.dart`)
  - อัปเกรด `autoMarkShortagesAsOrdered()` ให้ขยายรหัสสินค้าผ่านตารางแม่-ลูก `product_components` (2 ทอด) และเพิ่มตัวกรองสี/ตัวเลขสเปกป้องกันตัดผิดไซส์ พร้อมสั่งรีเฟรช `shortageProvider` ทันที
  - เพิ่มกล่องยืนยันรายการชื่อคล้าย/คนละยี่ห้อ (`similar_shortage_confirm_dialog.dart`) หลังบันทึกหรือรับบิล PO ใน `StockInCreatePage` (ครบทั้ง `_processAction`, `_handleFullReceive`, `_handlePartialReceive`)
  - เพิ่มปุ่ม `กวาดเช็ครายการที่มีสต็อกแล้ว` พร้อมหน้าต่างยืนยัน (`restocked_shortage_sweep_dialog.dart`) ในแท็บ `รอจัดการ` (`stock_alert_open_tab.dart`)
  - เชื่อมการตัดของหมดเข้ากับการแก้ไข PO รับเข้า (`PurchaseOrderHistoryController`), การปรับ/นับสต็อกเพิ่ม (`StockAdjustmentController`, `StockRepository.adjustStock`)
- **อัปเกรด Backend API (LXC 101) และแอป S-Link (`c:\s_link`)**:
  - เพิ่ม `backend/lib/services/shortage_auto_resolve_service.dart` และเชื่อมเข้ากับ `shortage_controller.dart` (รับ/บันทึก `product_id`), `purchase_order_controller.dart` (สร้าง PO Draft จาก S-Link), และ `stock_controller.dart` (ปรับ/เพิ่มสต็อกจากมือถือ) พร้อมคอมไพล์และ Deploy ขึ้น LXC 101 (`smartpos-backend` สถานะ `active`)
  - อัปเดตแอป S-Link (`shortage_log_model.dart`, `shortage_repository.dart`, `alert_log_provider.dart`, `stock_alert_screen.dart`, `pending_alerts_list.dart`, `pos_api_stock_extension.dart`) ให้ส่ง `productId` คู่กับการแจ้งของหมด
- **การตรวจสอบ (`Strict Verification`)**:
  - `dart analyze` ผ่าน **No issues found!** ทั้ง 3 ส่วน (POS Desktop 12 ไฟล์, Backend 4 ไฟล์, S-Link 6 ไฟล์) และ `dart test test/security_guards_test.dart` ผ่าน 18/18 เคส

## [2026-12-03]

### 1. รีเซ็ตราคาทุนสินค้าที่เติมอัตโนมัติ (เฉพาะรายการที่ไม่เคยขายและไม่มี PO) และซิงค์ทุนตามใบ PO ล่าสุด
- **สร้างจุดเซฟก่อนแก้ไขฐานข้อมูล**:
  - สำรองตาราง `product` ของฐานข้อมูล `sorborikan` ไว้ที่ `/root/backup_product_20261203.sql` (LXC 100) และ `c:\pos_desktop\backup_archive\2026-12-03\product_before_cost_reset.sql`
- **รีเซ็ตราคาทุนเป็น `0` (`1,311` รายการ)**:
  - ปรับเฉพาะสินค้าที่ `isActive = 1` ซึ่งเคยถูกเติมราคาทุนด้วยสูตร Markup 30% (`ROUND(retailPrice / 1.3, 2)` เมื่อวันที่ 2026-08-26) และ **ไม่เคยมีการขายใน `orderitem` เลย** รวมถึง **ไม่มีประวัติรับเข้าใบ PO** ให้กลับเป็น `costPrice = 0` และ `averageCostPrice = 0` ทั้งหมด `1,311` รายการ
- **อัปเดตราคาทุนตามใบ PO ล่าสุด (`4` รายการ)**:
  - ปรับ `costPrice` และ `averageCostPrice` ของสินค้าที่มีใบ PO สถานะ `RECEIVED`/`PARTIAL` แต่ทุนปัจจุบันยังเป็นเลขสูตร `/ 1.3` ให้ตรงตามราคาทุน PO ล่าสุด: `2181` เสา4*2บ่าเดี่ยว (`120.00`), `2561` เสา6*6เหล็กโผล่ (`600.00`), `6083` ปลั๊กตัวผู้ซีเบิร์ท (กล่อง) (`500.00`), `6238` สปริงเกอร์360 เขียว (`58.00`)

## [2026-12-01]

### 1. ย้ายข้อมูลบิลขาย สต็อก และค่าเริ่มต้นในฐานข้อมูล `sorborikan` กลับเป็นฝั่งร้านเดิม (`PERSONAL_OLD`) ทั้งหมด
- **สร้างจุดเซฟก่อนแก้ไข**:
  - สำรองข้อมูล SQL ฝั่ง `COMPANY` จากฐานข้อมูล `sorborikan` (`LXC 100`) ไว้ที่ `c:\pos_desktop\backup_archive\2026-12-01\` (`orders_company_backup.sql`, `products_company_flags_backup.sql`, `po_company_backup.sql`, `stockledger_company_backup.sql`)
  - สำรองไฟล์โค้ดต้นฉบับ 4 ไฟล์ของ POS Desktop ไว้ที่ `c:\pos_desktop\backup_archive\2026-12-01\code_backups\`
- **ปรับโครงสร้างค่าเริ่มต้นและย้ายข้อมูลบน MySQL (`sorborikan` เท่านั้น ไม่แตะต้อง `sorborikan_company`)**:
  - เปลี่ยน `DEFAULT` ของคอลัมน์ `` `order`.bill_entity ``, `purchase_order.owner_type` และ `stockledger.owner_type` จาก `'COMPANY'` เป็น `'PERSONAL_OLD'` (ป้องกันเครื่องแคชเชียร์เวอร์ชันเก่าที่ไม่ได้ส่งฟิลด์ `bill_entity` ถูก MySQL เติมเป็น `COMPANY` อัตโนมัติ)
  - รัน Transaction ย้ายข้อมูลเดิมกลับเป็น `'PERSONAL_OLD'`: `` `order` `` จำนวน `226` บิล, `product` จำนวน `11` รายการ (รีเซ็ต `company_stock_qty = 0`, `company_lot_source = NULL` โดยคงสต็อกรวมเดิม), `purchase_order` จำนวน `1` ใบ, `stockledger` จำนวน `42,310` แถว และตั้งค่า `system_settings.company_transition_mode_v2 = 'RESET_ALL_PERSONAL_OLD'`
- **ปรับค่าเริ่มต้นฝั่งโค้ด POS Desktop (`c:\pos_desktop`)**:
  - `lib/services/database_initializer.dart`: เปลี่ยน schema default ของ `` `order`.bill_entity ``, `purchase_order.owner_type`, `stockledger.owner_type` เป็น `'PERSONAL_OLD'`
  - `lib/repositories/purchase_repository.dart`: เปลี่ยนค่าเริ่มต้นพารามิเตอร์ `ownerType` และ lazy migration default เป็น `'PERSONAL_OLD'`
  - `lib/repositories/stock/purchase_order_command_extension.dart`: เปลี่ยนค่าเริ่มต้น `ownerType` และ lazy migration default ทั้ง 3 จุดเป็น `'PERSONAL_OLD'`
  - `lib/repositories/stock/purchase_order_receiving_extension.dart`: เปลี่ยนค่า fallback เมื่อ `header['owner_type']` เป็น null จาก `'COMPANY'` เป็น `'PERSONAL_OLD'` ทั้ง 3 จุด
- **การตรวจสอบหลังแก้ไข**:
  - ตรวจ SQL บน `LXC 100`: คอลัมน์ default ทั้ง 4 ตารางเป็น `PERSONAL_OLD`, ยอดคงเหลือฝั่ง `COMPANY` ใน `order`, `product`, `purchase_order`, `stockledger` เท่ากับ `0` ทั้งหมด
  - `flutter analyze` บนไฟล์ที่แก้ไขทั้ง 4 ไฟล์: `No issues found!`
- **บิลด์ตัวติดตั้ง POS Desktop (เลขเวอร์ชันเดิม `3.0.3` ตามคำสั่งผู้ใช้)**:
  - สำรองตัวติดตั้งเดิมไว้ที่ `c:\pos_desktop\backup_archive\2026-12-01\S_MartPOS_Setup_v3.0.3_prev.exe`
  - บิลด์ `flutter build windows --release` + คอมไพล์ Inno Setup (`pos_desktop.iss`) สำเร็จ -> `C:\Users\msiri\Desktop\SmartPOS_Builds\S_MartPOS_Setup_v3.0.3.exe` (`29,103,371` bytes)

### 2. แก้ไขหน้าแชททีม 3 ห้องในแอป S-Link (`TeamChatScreen`) ให้เปิดและเลื่อนอยู่ที่ข้อความล่าสุดด้านล่างสุดเสมอ
- **สร้างจุดเซฟก่อนแก้ไข**:
  - สำรอง `c:\s_link\lib\features\chat\screens\team_chat_screen.dart` ไว้ที่ `c:\pos_desktop\backup_archive\2026-12-01\code_backups\team_chat_screen.dart`
- **สาเหตุและแนวทางแก้ไข (`c:\s_link\lib\features\chat\screens\team_chat_screen.dart`)**:
  - เดิมใช้ `ListView.builder` ปกติและเรียก `_scrollToBottom()` ก่อนที่ `loadMessages()` จะโหลดเสร็จ พร้อมเงื่อนไข `offset >= maxScrollExtent - 150` ทำให้เมื่อเปิดเข้าห้องหรือสลับห้องระหว่าง 3 ห้อง (`general` แชทรวม, `logistics` แชทหลังบ้าน, `storefront` แชทหน้าบ้าน) หน้าจอค้างอยู่ที่ข้อความเก่าสุดด้านบน (`offset = 0.0`)
  - เปลี่ยน `ListView.builder` เป็น `reverse: true` พร้อม `key: ValueKey('chat_list_${chat.activeChannel}')` และ `ScrollController(keepScrollOffset: false)` โดยแมปดัชนีย้อนกลับ `chronologicalIndex = msgs.length - 1 - index` เพื่อคงลำดับข้อความและ `ChatDateDivider` เหนือข้อความแรกของแต่ละวันเหมือนเดิมทุกประการ แต่ยึดจุดเริ่มต้น (`offset = 0.0`) ไว้ที่ข้อความล่าสุดด้านล่างสุดเสมอ
  - ปรับ `_scrollToBottom({bool instant = false})` ให้เลื่อนไปที่ `0.0`, อัปเดตการสลับห้อง (`_switchChannel`), ปุ่มรีเฟรช (`loadMessages(refresh: true)`), และการตรวจจับเมื่อเปิดหน้า/สลับห้อง/โหลดชุดแรกเสร็จให้ snap ลงล่างสุดทันที ส่วนข้อความใหม่ที่เข้ามาขณะอยู่ใกล้ด้านล่าง (`offset <= 150`) ให้เลื่อนตามอย่างนุ่มนวลโดยไม่กระชากหากผู้ใช้กำลังเลื่อนขึ้นอ่านประวัติ
  - แคช `ChatProvider` ใน `didChangeDependencies()` และเรียก `setChatOpen(false)` ผ่าน post-frame callback ใน `dispose()` เพื่อความปลอดภัยของ widget lifecycle
- **การตรวจสอบหลังแก้ไข**:
  - เพิ่มชุดทดสอบ `c:\s_link\test\chat\team_chat_scroll_test.dart` ทดสอบการเปิดหน้าแชท, การเลื่อนขึ้นแล้วสลับครบทั้ง 3 ห้อง (`แชทรวม` -> `แชทหลังบ้าน` -> `แชทหน้าบ้าน`), และการโหลดข้อความแบบ Async
  - `flutter analyze lib/features/chat/screens/team_chat_screen.dart test/chat/team_chat_scroll_test.dart`: `No issues found!`
  - `flutter test test/chat/`: ผ่านครบ `7/7` เคส
- **บิลด์ไฟล์ `.aab` เวอร์ชันใหม่ (`5.1.22+161` ตามคำสั่งผู้ใช้)**:
  - สำรอง `c:\s_link\pubspec.yaml` เดิมไว้ที่ `c:\pos_desktop\backup_archive\2026-12-01\code_backups\s_link_pubspec.yaml` และอัปเลขเวอร์ชันจาก `5.1.21+160` เป็น `5.1.22+161`
  - บิลด์ `flutter build appbundle --release` สำเร็จ -> `C:\Users\msiri\Desktop\SmartPOS_Builds\S_Link_v5.1.22_161.aab` (`118,767,967` bytes)

### 3. อัปเกรดระบบลายเซ็นลูกค้า (ESP32 + S-Link), ใบส่งของ/ใบกำกับภาษีฝั่งลูกหนี้ และเพิ่ม `sample_contracts.pdf`
- **สร้างจุดเซฟก่อนแก้ไข**:
  - สำรองไฟล์ฝั่ง POS Desktop & Backend (15 ไฟล์) ไว้ที่ `c:\pos_desktop\backup_archive\2026-12-01\phase1_signatures_tax_invoice\`
  - สำรองไฟล์ฝั่ง S-Link Mobile (6 ไฟล์) ไว้ที่ `c:\pos_desktop\backup_archive\2026-12-01\slink_signature\`
  - สำรอง `job_controller.dart` บน `LXC 101` ไว้ที่ `/opt/pos_backups/20261130_acct_review/job_controller.dart.bak`
- **ลิงก์เอกสารสำนักงานบัญชี (`backend/public/acct_sbk_9f4e2a7c8b1d/`)**:
  - สร้างและอัปโหลด `sample_contracts.pdf` ด้วย Edge Headless พร้อมปุ่มเปิด/ดาวน์โหลดบนหน้า `index.html` และ `sample_contracts.html` (`200 OK` ผ่าน `https://api.namecheap.work`)
- **ระบบเก็บลายเซ็นถาวร & อัปเกรดการพิมพ์ POS Desktop (`c:\pos_desktop\lib`)**:
  - `lib/services/order_signature_service.dart`: เพิ่มตาราง `order_signatures` (รองรับ Dual-DB) เพื่อเก็บลายเซ็นลูกค้าจากทั้ง `ESP32` และ `S-Link` ผูกกับ `orderId` ถาวร พร้อมตัวช่วย `isOrderCreditSale()` ตรวจสอบบิลเงินเชื่อ
  - `lib/services/pdf/pdf_helper.dart` & `delivery_note_pdf.dart`: ย้าย `_alignSignatureToBottom` มารวมที่ `PdfHelper.alignSignatureToBottom()` เพื่อใช้งานร่วมกัน
  - `lib/services/pdf/tax_invoice_pdf.dart`, `tax_invoice_handler.dart`, `delivery_note_handler.dart`, `receipt_service.dart`: เพิ่มพารามิเตอร์ `issuedAt` (ใช้วันที่ออกบิลจริงแทน `DateTime.now()`), เพิ่มช่องรูปลายเซ็น `signatureBytes` ในช่อง `ผู้รับสินค้า / บริการ` พร้อมขยายระยะห่างลงมาจากกรอบสรุปยอด (`26pt` บน A4 / `14pt` บน A5) และดึงลายเซ็นที่บันทึกไว้อัตโนมัติตอนสร้าง PDF
  - `lib/screens/pos/payment_modal.dart` & `payment_modal_controller.dart`: ปรับ ESP32 ให้ขอเซ็นชื่อเฉพาะเมื่อเลือกลงบัญชี **และไม่ได้เลือกส่งของ** (`deliveryType != DeliveryType.delivery`), แก้ลำดับให้ดึงลายเซ็นจาก ESP32 บันทึกเข้า `order_signatures` ก่อนเรียก `clearSignature()`, และส่ง `signatureBytes` + `issuedAt` ให้ทั้งใบส่งของ ใบกำกับภาษี และ LINE
  - `lib/screens/customers/debtor_list_screen.dart`, `debtor_list_controller.dart`, `customer_debtor_order_detail_dialog.dart`, `reprint_dialog.dart`, `dashboard_reprint_dialog.dart`, `pending_tax_invoices_dialog.dart`: เพิ่มเมนูออก/พิมพ์ `ใบส่งของ / ใบกำกับภาษี (A4/A5)` ในหน้าลูกหนี้ (พร้อมเตือนเมื่อบิลส่งของอยู่คนละเดือนภาษีและเช็กข้อมูล 13 หลัก/ที่อยู่) และแก้ไขหน้า Reprint + คำขอรออนุมัติให้คงหัวบิล `ใบส่งของ / ใบกำกับภาษี` พร้อมวันที่ออกบิลจริง
- **Backend & S-Link Mobile (`backend/lib/controllers/job_controller.dart`, `c:\s_link\lib`)**:
  - `backend/lib/controllers/job_controller.dart`: รองรับ `customerSignatureBase64` และ `signerName` ใน `POST /jobs/complete` บันทึกลง `order_signatures` (`source = 'SLINK'`) และ Deploy ขึ้น `LXC 101` (`smartpos-backend` สถานะ `active`, `/health` ตอบ `{"status":"ok"}`)
  - `c:\s_link\lib/features/jobs/screens/customer_signature_screen.dart` & `complete_job_form.dart`: สร้างหน้าจอเซ็นชื่อลูกค้า Pure Flutter (ไม่ต้องพึ่งแพ็กเกจเพิ่ม) และบังคับเข้าหน้าเซ็นชื่อก่อนปิดงานเมื่อเลือกชำระแบบลงบัญชี (`PaymentAction.credit`)
  - `c:\s_link\lib/core/database/local_db_service.dart` (v8), `sync_service.dart`, `job_provider.dart`, `job_provider_actions_part.dart`: รองรับการแนบลายเซ็นลูกค้าทั้งแบบออนไลน์และคิวออฟไลน์ (`sync_queue.customerSignatureBase64`)
- **การตรวจสอบและทดสอบ**:
  - `dart analyze` (POS Desktop 15 ไฟล์ที่แก้ไข): `No issues found!`
  - `dart analyze` (Backend `server.dart`, `job_controller.dart`): `No issues found!`
  - `flutter analyze` (S-Link 6 ไฟล์ที่แก้ไข): `No issues found!`
  - `flutter test test/pdf_verification_test.dart`: ผ่านครบ `6/6` เคส (และลบไฟล์ PDF ชั่วคราวหลังทดสอบแล้ว)
- **อัปเกรดเฟิร์มแวร์ ESP32 CYD 2.8" แนวนอน (`scripts/esp32_cyd_v2/esp32_cyd_v2.ino`) และแฟลชลงบอร์ด `COM3`**:
  - สำรองไฟล์เดิมไว้ที่ `c:\pos_desktop\backup_archive\2026-12-01\code_backups\esp32_cyd_v2.ino`
  - เพิ่ม `StaticJsonDocument<128> filter` ใน `fetchPosStatus()` ป้องกัน JSON Buffer Overflow (`NoMemory`) เมื่อ `/api/v1/cashier-feed/status/<station>` มีข้อมูล `signatureBase64` ขนาด ~8 KB และปรับเงื่อนไขเด้งเข้าหน้าเซ็นชื่อเป็น `!lastSigReqState || currentMode != MODE_SIGNATURE` พร้อมเสียงแจ้งเตือน `beepAlert()` (GPIO 26)
  - เพิ่มตัวกันส่งลายเซ็นว่าง (`sigPixelCount < 12`), แสดงสถานะ `SIGNATURE SAVED!` + `beepSuccess()` เมื่อส่งสำเร็จ, คงรูปลายเซ็นบนจอ (`redrawSignatureFromBitmap()`) เมื่อ Wi-Fi สะดุดเพื่อให้กดยืนยันซ้ำได้โดยไม่ต้องเซ็นใหม่
  - เพิ่ม `WiFi.setAutoReconnect(true)` + ลูปต่อ Wi-Fi อัตโนมัติทุก 15 วินาที และ **ล็อกตายตัว `ACTIVE_STATION = 1` (`Station: M1 (Cashier)` — `DESKTOP-8Q6MGQE`)** ตัดโซนแตะสลับ M1/M2 ออกป้องกันลูกค้าหรือแคชเชียร์เผลอแตะเปลี่ยนสถานี
  - คอมไพล์ผ่าน `arduino-cli` (`esp32:esp32:esp32` core `3.3.11`): `1,112,079` bytes (84% Flash) / `55,748` bytes (17% RAM) และแฟลชลงพอร์ต `COM3` (MAC `a4:f0:0f:5b:c5:a4`) สำเร็จ (`Hash of data verified`, `Hard resetting via RTS pin`)
- **อัปเกรดเฟิร์มแวร์ ESP32 CYD เวอร์ชั่นเต็ม (`scripts/esp32_cyd_terminal/esp32_cyd_terminal.ino` & `scripts/esp32_cyd_terminal.ino`)**:
  - สำรองไฟล์เดิมไว้ที่ `c:\pos_desktop\backup_archive\2026-12-01\code_backups\esp32_cyd_terminal.ino`
  - เพิ่ม `StaticJsonDocument<256> filter` ใน `fetchCashierStatus()` ข้าม `signatureBase64` (~8 KB) ป้องกันอาการ `"JSON err"` (`NoMemory`) ระหว่างดึงสถานะ และเพิ่มตัวกันส่งลายเซ็นว่าง (`sigPixelCount < 12` เตือน `PLEASE SIGN FIRST!`) แทนการส่งข้อความหลอก `"SIGNED_CONFIRMED"`
  - ล็อกให้ดึงสถานะผ่าน `/api/v1/cashier-feed/status` และคัดกรอง **เฉพาะเครื่อง `MITI` และ `MS` ทั้งคู่เท่านั้น** (ไม่รับสัญญาณจากเครื่องแคชเชียร์ `DESKTOP-8Q6MGQE`, ล็อก `station = 2` ใน NVS และตัดปุ่มสลับกลับ `M1` ใน Settings) พร้อมปรับ Y-mapping หน้าเซ็นชื่อแนวนอนให้เต็มพื้นที่
  - ตัดหน้านาฬิกา/ราคาทอง/อุณหภูมิ (`renderIdleDashboard`, `updateIdleClockDisplay`, และลูปดึง Ticker) ออกทั้งหมด ปรับเวลาเข้าพักจอหลังทำรายการเสร็จ/ว่างเหลือ **20 วินาที** (`DIM_TIMEOUT = 20000`, `ORDER_COMPLETED_TIMEOUT = 20000`) และขยายนาฬิกาพักจอหรี่ไฟ **18% PWM (`46/255`)** เป็น **Font 6 (`48 px`, `HH:MM`)** ขยับเด้งทุก 1 วิพร้อม **สลับสีสว่างตอนชนขอบ (`ขาว -> เขียว -> เหลือง`)** บนพื้นดำสนิท
  - คอมไพล์ผ่าน `arduino-cli` (`esp32:esp32:esp32`): `1,137,223` bytes (86% Flash) / `53,900` bytes (16% RAM) และแฟลชลงบอร์ดตัวเวอร์ชั่นเต็มบนพอร์ต `COM3` (MAC `a4:f0:0f:5a:f7:38`) สำเร็จ (`Hash of data verified`, `Hard resetting via RTS pin`)
- **เพิ่มกฎสไตล์การเขียนโค้ดของบ๊อบ (`AGENTS.md`, `GEMINI.md` ทั้ง 2 โปรเจกต์)**: เพิ่มข้อกำหนดเขียนโค้ดให้สั้นที่สุด กระชับที่สุดเท่าที่ทำได้ แต่ทำงานได้จริง ครบถ้วน และแม่นยำ 100% เสมอ
- **บิลด์ไฟล์ติดตั้งใหม่ด้วยเลขเวอร์ชันปัจจุบันทั้งคู่ (ตามคำสั่งผู้ใช้ — รวมฟีเจอร์เซ็นชื่อครบชุด)**:
  - สำรองไฟล์บิลด์เมื่อเช้าไว้ที่ `c:\pos_desktop\backup_archive\2026-12-01\S_Link_v5.1.22_161_morning.aab` และ `S_MartPOS_Setup_v3.0.3_morning.exe`
  - **S-Link `.aab` (`v5.1.22+161`)**: `C:\Users\msiri\Desktop\SmartPOS_Builds\S_Link_v5.1.22_161.aab` (`118,817,749` bytes, บิลด์ `12:36 น.`)
  - **POS Desktop Setup `.exe` (`v3.0.3`)**: `C:\Users\msiri\Desktop\SmartPOS_Builds\S_MartPOS_Setup_v3.0.3.exe` (`29,113,427` bytes, บิลด์ `12:40 น.`)

### 4. อัปเกรดระบบสมัครสมาชิกครั้งแรก (ชื่อ-สกุล, ชื่อที่เบอร์พ่วง, เลขบัตร ปชช. แบบข้ามได้, ที่อยู่) และสร้างหน้าเว็บ PDPA กลาง
- **สร้างจุดเซฟก่อนแก้ไข**:
  - สำรองไฟล์โค้ดและหน้าเว็บต้นฉบับไว้ที่ `c:\pos_desktop\backup_archive\2026-12-01\member_signup_pdpa\` และบน `LXC 101` ที่ `/opt/pos_backups/20261201_member_pdpa/`
- **ฐานข้อมูลและการตรวจสอบความปลอดภัยหลังบ้าน (`c:\pos_desktop\backend`)**:
  - `lib/services/database_migration_service.dart`: เพิ่ม Migration `20261201_013_customer_pdpa_tax_profile` เพิ่มคอลัมน์ `phone_owner_name`, `legal_full_name`, `pdpa_accepted_at`, `pdpa_version` บนตาราง `customer` (พร้อมซิงค์ทั้งฐานข้อมูล `sorborikan` และ `sorborikan_company` บน `192.168.1.201`)
  - `lib/services/membership_security.dart`: เพิ่ม `validateOptionalThaiNationalId()` (อนุญาตค่าว่างเพื่อข้ามได้; หากกรอกต้องครบ 13 หลักและผ่าน Mod-11 Checksum), `maskNationalId()` (`1-XXXX-XXXXX-XX-3`) และ `parsePdpaConsent()`
  - `lib/services/member_phone_auth_service.dart` & `lib/services/membership_pairing_ops.dart` & `lib/controllers/membership_controller.dart` & `lib/controllers/reward_controller.dart`: รองรับการส่ง `phoneOwnerName`, `legalFullName`, `nationalId` (`NULL` เมื่อข้าม เพื่อไม่ชน `UNIQUE KEY`), `address`, `shippingAddress`, `pdpaAccepted`, `pdpaVersion` และตรวจจับเลขบัตรซ้ำ (`409 NATIONAL_ID_EXISTS`)
  - `lib/services/member_tier_service.dart`: ส่งกลับ `phoneOwnerName`, `legalFullName`, `hasNationalId`, `nationalIdMasked`, `hasTaxProfile`, `pdpaAccepted`, `pdpaAcceptedAt`, `pdpaVersion` (ไม่เปิดเผยเลข 13 หลักเต็มผ่าน API)
  - `lib/controllers/shop_controller.dart` & `lib/controllers/shop_member_order_handlers.dart`: เพิ่ม Route `PUT/POST /api/v1/shop-member/profile` ให้สมาชิกที่ล็อกอินแล้วมาเติมหรือแก้ไขชื่อ-นามสกุลจริง, ชื่อที่เบอร์พ่วง, เลขบัตรประชาชน, และที่อยู่สำหรับออกเอกสารหัก ณ ที่จ่าย (50 ทวิ) ได้ภายหลัง
- **หน้าเว็บ PDPA กลางและหน้าสมัครสมาชิกออนไลน์ (`public/pdpa.html`, `public/shop/shop-member.js`, `public/shop/index.html`)**:
  - สร้างหน้าแจ้งเตือนนโยบายคุ้มครองข้อมูลส่วนบุคคลกลางที่ `public/pdpa.html` (เข้าถึงได้ที่ `/public/pdpa.html`) อธิบายวัตถุประสงค์การเก็บข้อมูลสำหรับสมาชิก จัดส่ง และการหักภาษี ณ ที่จ่าย / 50 ทวิ
  - ปรับ `promptNewMemberRegister`, `linkPhoneViaLineAndSetupPin`, `renderMemberProfileView`, เพิ่ม `promptEditMemberTaxProfile` และแจ้งเตือนก่อนแลกของรางวัลที่ไม่ใช่คูปองส่วนลดใน `public/shop/shop-member.js` (พร้อมอัปเดตเวอร์ชันใน `shop/index.html` เป็น `?v=20261201-pdpa1`)
- **การตรวจสอบและ Deploy**:
  - `dart analyze lib test`: `No issues found!`
  - `dart test` (7 ไฟล์ทดสอบระบบสมาชิก/ความปลอดภัย): ผ่านครบทั้ง `62` เคส (`All tests passed!`)
  - คอมไพล์ขึ้น `/opt/pos_backend/bin/server_bin` บน `LXC 101` (`smartpos-backend` สถานะ `active`), ตรวจหน้า `/public/pdpa.html` และ `/shop/` (HTTP `200`), และทดสอบ Validation `POST /api/v1/shop/register` ผ่าน HTTPS ได้ `400 INVALID_NATIONAL_ID` และ `400 PDPA_REQUIRED` ถูกต้องตามกำหนด

### 5. ปรับหน้าเว็บและชุดสัญญาตรวจเช็กส่งสำนักงานบัญชีเป็นเอกสารขาว-ดำมาตรฐานพร้อมชุดสัญญาฉบับเต็ม 5 ฉบับ
- **สร้างจุดเซฟก่อนแก้ไข**:
  - สำรองไฟล์ชุดเดิมไว้ที่ `c:\pos_desktop\backup_archive\2026-12-01\acct_bw_style\` และบน `LXC 101` ที่ `/opt/pos_backups/20261201_acct_bw_style/`
- **ปรับรูปแบบเอกสารขาว-ดำมาตรฐานและเนื้อหาจริง (`backend/public/acct_sbk_9f4e2a7c8b1d/`)**:
  - `index.html`: ตัดกล่องไฮไลต์สี แถบหัวสีเข้ม ป้ายกลม และปุ่มสีทั้งหมดออก เหลือเฉพาะเอกสารขาว-ดำแบบพิมพ์มาตรฐาน, อัปเดตสถานะข้อ 1 (`หนังสือยินยอมให้ใช้สถานที่ตั้งบริษัท 0 บาท`) ว่า **ดำเนินการและส่งพร้อมชุดจดทะเบียนเรียบร้อยแล้ว**, เพิ่มพารามิเตอร์ `?v=20261201real` ในลิงก์ไฟล์ PDF/HTML เพื่อข้ามแคช Cloudflare และคงระบบรับ-ส่งโน้ต `/acct-note/acct_sbk_9f4e2a7c8b1d` ไว้ครบถ้วน
  - `sample_contracts.html` & `sample_contracts.pdf` (`192,097` ไบต์, 10 หน้า): เปลี่ยนจากหัวข้อย่อเป็น **ชุดสัญญาและรายงานการประชุมฉบับเต็มพร้อมใช้งานจริง 5 ฉบับ** (สัญญาเช่ารถบรรทุก 3 คัน, สัญญากู้ยืมเงินทดรองจ่ายจากผู้ถือหุ้น 0%, สัญญาแต่งตั้งที่ปรึกษาอาวุโสและกรรมการบริหาร, รายงานการประชุมวิสามัญผู้ถือหุ้น ครั้งที่ 1/2569 และสัญญาจ้างแรงงานพนักงานประจำ) ตัดหมายเหตุคำแนะนำทางภาษีภายในออกให้เป็นภาษาสัญญามาตรฐานราชการ/นิติกรรม พร้อมสำเนาเก็บในโฟลเดอร์ `TaxPlaning\08_ระบบแฟ้มบัญชีและเอกสารส่งสำนักงานบัญชี\04_แฟ้มสัญญาและมติที่ประชุม_Contracts\ชุดสัญญาฉบับเต็มพร้อมใช้งานจริง_5ฉบับ.pdf`
- **การตรวจสอบและ Deploy**:
  - Deploy ขึ้น `/opt/pos_backend/public/acct_sbk_9f4e2a7c8b1d/` บน `LXC 101` ตรวจ `index.html`, `sample_contracts.html?v=20261201real`, `sample_contracts.pdf?v=20261201real`, `sample_vouchers.pdf?v=20261201real` และ `/acct-note/acct_sbk_9f4e2a7c8b1d` ตอบกลับ `HTTP 200` ครบทุกรายการ และตรวจไม่พบโค้ดสีไฮไลต์ค้างใน HTML (`ColorMatchesCount: 0`)
  - **อัปเดตต่อยอด (ภาษาทางการ + แก้ไขรายละเอียดสัญญา 4 จุด + แนบแบบฟอร์มจ่ายค่าจ้างพนักงาน):**
    - สำรองไฟล์ก่อนแก้ไขไว้ที่ `c:\pos_desktop\backup_archive\2026-12-01\acct_formal_payroll\` และ `/opt/pos_backups/20261201_acct_formal_payroll/`
    - ปรับ `sample_contracts.html` & `sample_contracts.pdf` (`193,672` ไบต์, 10 หน้า): แก้ผู้ลงนามฝั่งผู้เช่าในสัญญาเช่ารถ 3 คันและรายงานการประชุมวาระที่ 3 ให้ตรงหนังสือรับรอง DBD ข้อ 3 โดยอ้างอิงความยินยอมตาม ป.พ.พ. ม.805 (นายมิติลงนาม+ประทับตราบริษัท และคุณอรพรรณ-คุณณภัทรลงนามเป็นพยาน), ตัดคำว่า `"ทดรองจ่าย"` ออกเป็น `สัญญากู้ยืมเงินจากผู้ถือหุ้น`, คงตำแหน่ง `ที่ปรึกษาอาวุโส` และปรับชื่อตำแหน่งกรรมการเป็น `กรรมการบริหาร` (ตัดชื่อฝ่ายพ่วงท้าย), และตัดตำแหน่ง `แม่บ้าน` ออกจากสัญญาจ้างแรงงานโดยรวมงานดูแลความสะอาดพื้นที่ร้าน-สำนักงานเข้าข้อ 2.1
    - สร้างไฟล์ตัวอย่างการจ่ายค่าจ้างแรงงานขาว-ดำใหม่ `sample_payroll.html` & `sample_payroll.pdf` (`133,374` ไบต์, 2 หน้า A4 แนวนอน: ใบสำคัญจ่ายค่าจ้างรายสัปดาห์ 12 คอลัมน์ และทะเบียนสรุปเงินเดือน-ประกันสังคม สปส.1-10-ภ.ง.ด.1 ประจำเดือน) พร้อมสำเนาไว้ในโฟลเดอร์ `TaxPlaning\08_ระบบแฟ้มบัญชีและเอกสารส่งสำนักงานบัญชี\`
    - ปรับถ้อยคำใน `index.html` ทั้งหน้าเป็นภาษาทางการระดับบริษัทจำกัด เพิ่มประเด็นสอบถามข้อ 2 เรื่องการตรวจทานขั้นตอนและเอกสารจ่ายค่าจ้างแรงงานรายสัปดาห์/สรุปเงินเดือน-ประกันสังคม พร้อมลิงก์ `?v=20261201formal` และทดสอบ Live HTTPS ตอบ `HTTP 200` ครบทุกไฟล์ (`ColorMatchesCount: 0`)
- **อัปเดตเพิ่มเติม (11:48 น.) — ตัดข้อ 3.2 เวลาทำงานและวันหยุดตายตัวออกจากสัญญาจ้างแรงงาน:**
  - แก้ไข `C:\pos_desktop\backend\public\acct_sbk_9f4e2a7c8b1d\sample_contracts.html` ตัดข้อ `3.2` (ตารางเวลา 07.30–17.00 น., เสาร์ครึ่งวัน, วันอาทิตย์ และวันหยุด 13 วัน) ออกตามสภาพการจ้างงานรายวันจริงของร้าน เปลี่ยนหัวข้อ 3 เป็น `สถานที่ปฏิบัติงาน และการบันทึกเวลาทำงาน` (เหลือ `3.1` และ `3.2` ลงเวลาตามวันที่มาปฏิบัติงานจริง) และปรับ `4.1` ขึ้นต้นด้วยอัตรา `วันละ ... บาท (หรือเดือนละ ... บาท)`
  - อัปเดตลิงก์เอกสารเป็น `?v=20261201v2` และปรับคำว่า `พนักงานประจำ` ใน `index.html` ให้สอดคล้องกับลูกจ้างรายวัน/รายเดือน พร้อมสร้างไฟล์ `sample_contracts.pdf` ใหม่ (`192,669` ไบต์) อัปเดตสำเนาใน `TaxPlaning` สำรองไฟล์เดิมที่ `c:\pos_desktop\backup_archive\2026-12-01\acct_remove_clause32\` และ `/opt/pos_backups/20261201_acct_remove_clause32/` แล้ว Deploy ขึ้น `LXC 101` ตรวจรับผล Live HTTPS `HTTP 200` ครบถ้วน
- **อัปเดตเพิ่มเติม (12:28 น.) — ปรับแบบฟอร์มจ่ายค่าจ้างเป็นรายบุคคล 1 คนต่อ 1 แผ่น/เดือน (แบ่งงวดรายสัปดาห์ 5 งวด + สรุปสิ้นเดือนในใบเดียว):**
  - ปรับปรุง `C:\pos_desktop\backend\public\acct_sbk_9f4e2a7c8b1d\sample_payroll.html` และสร้าง `sample_payroll.pdf` ใหม่ (`150,201` ไบต์, 2 หน้า A4 แนวนอน ขาวดำล้วน):
    - หน้า 1 เปลี่ยนจากตารางรวมหลายชื่อ เป็น **`ใบสำคัญจ่ายค่าจ้างแรงงานรายบุคคลประจำเดือน (แบ่งงวดรายสัปดาห์)`** (`WP-2570-01-EMP001`, แยก 1 คนต่อ 1 แผ่น เพื่อรักษาความลับค่าแรงและข้อมูลส่วนบุคคล PDPA) มีตารางเซ็นรับเงินสัปดาห์ที่ 1–5 และสรุปยอดรวมทั้งเดือน+ประกันสังคม 5% (`26` วัน / Gross `11,200.00` / สปส. `560.00` / สุทธิ `10,640.00` บาท) กระทบยอดตรงกับ `EMP-001` ในหน้า 2 ทุกบาทโดยไม่ต้องออกสลิปแยกซ้ำ
    - หน้า 2 ระบุชัดเจนว่าเป็น **เอกสารสรุปภายในสำหรับนำส่งสำนักงานบัญชีเท่านั้น (ไม่เปิดเผยแก่พนักงานรายอื่น)** และอัปเดตหมายเหตุการกระทบยอดให้สอดคล้องกัน
  - ปรับข้อ `4.2` ของสัญญาจ้างแรงงานใน `sample_contracts.html` (`sample_contracts.pdf` `192,687` ไบต์) และอัปเดตตาราง + คำถามข้อ 2 + ลิงก์ `?v=20261201v3` บน `index.html` พร้อมอัปเดตสำเนาในโฟลเดอร์ `TaxPlaning` สำรองไฟล์เดิมที่ `c:\pos_desktop\backup_archive\2026-12-01\acct_individual_payroll\` และ `/opt/pos_backups/20261201_acct_individual_payroll/` แล้ว Deploy ขึ้น `LXC 101` ตรวจรับผล Live HTTPS `HTTP 200` และ `ColorMatches: 0` ครบทุกไฟล์
- **อัปเดตเพิ่มเติม (13:10 น.) — ยุบเอกสารส่งสำนักงานบัญชีเหลือ 2 ชุดถ้วน, ตัดช่องชื่อผู้บันทึกออก และสร้างระบบสร้างฟอร์มจ่ายค่าจ้าง/เงินเดือนประจำเดือนซิงค์ Web ↔ POS Desktop:**
  - **หน้าเว็บส่งสำนักงานบัญชี (`/public/acct_sbk_9f4e2a7c8b1d/`):**
    - ยุบรวมตัวอย่างใบสำคัญทั่วไป 5 แบบ (อัปเดตเลขประจำตัวผู้เสียภาษีจริง `0675569002388` ทุกหน้า) + ใบจ่ายค่าจ้างรายสัปดาห์ จ–ส รายบุคคล (1 คน/แผ่น, หน้า 6) + ใบจ่ายเงินเดือนรายเดือน งวด 1–31 รายบุคคล (1 คน/แผ่น, หน้า 7) + ทะเบียนสรุปเงินเดือน/ประกันสังคม สปส.1-10/ภ.ง.ด.1 งวด 1–31 (หน้า 8, ยอด Gross `94,500.00` / สปส. `2,475.00+2,475.00` / ภ.ง.ด.1 `458.33` / สุทธิ `91,566.67` บาท) เข้าเป็นไฟล์เดียว `sample_vouchers.html` / `sample_vouchers.pdf` (`314,034` ไบต์, 8 หน้า A4 แนวตั้ง ขาวดำล้วน) เหลือเอกสารแนบบน `index.html` แค่ **2 ชุดถ้วน** (`sample_contracts.pdf?v=20261201v4` และ `sample_vouchers.pdf?v=20261201v4`) และคัดลอกลงโฟลเดอร์ `TaxPlaning`
    - ตัดช่องกรอก `"ชื่อผู้บันทึก / สำนักงานบัญชี"` (`authorInput`) ออกจากส่วน `#note-section` ใน `index.html` ให้เหลือเฉพาะช่องโน้ตและคำถาม 5 ข้อตามที่พี่ติแจ้ง
  - **ระบบสร้างฟอร์มจ่ายค่าจ้าง/เงินเดือนเปล่าประจำเดือนตามปฏิทิน (ซิงค์ฐานข้อมูลกลาง Web ↔ POS Desktop):**
    - เพิ่ม Migration `20261201_014_monthly_payroll_sheets` ใน `backend/lib/services/database_migration_service.dart` สร้างตาราง `monthly_payroll_sheet` (`UNIQUE (\`year_month\`)`) และ `monthly_payroll_sheet_item` พร้อมคอลัมน์ `employee_profile.full_name` ทั้งบนฐาน `sorborikan` และ `sorborikan_company` (`LXC 100`)
    - สร้าง Backend Controller `backend/lib/controllers/payroll_sheet_controller.dart` (Mount ที่ `/api/v1/payroll-sheets` ผ่าน `lanOrStaffAuthMiddleware` + ตรวจสิทธิ์ `admin/owner/manager/hr` เมื่อใช้ JWT) พร้อมหน้าเว็บสร้างและสั่งพิมพ์ฟอร์ม `backend/public/payroll_sheets.html` รองรับทั้งพนักงานรายสัปดาห์ (`จ–ส` นับตามวันเสาร์ในเดือนนั้น) และพนักงานรายเดือน (`งวด 1–31`) พร้อม Unit Test `backend/test/payroll_sheet_controller_test.dart`
    - เพิ่มฝั่ง `POS Desktop` (`lib/repositories/hr/monthly_payroll_sheet_repository.dart`, `lib/services/pdf/monthly_payroll_sheet_pdf.dart`, `lib/screens/hr/widgets/payroll/monthly_payroll_sheet_dialog.dart`, ปุ่มใน `lib/screens/hr/tabs/hr_payroll_tab.dart`) อ่าน/เขียนตาราง MySQL ชุดเดียวกันให้รับรู้สถานะ "สร้างแล้ว" ตรงกัน 100% ระหว่าง Web และ POS Desktop
    - สำรองไฟล์เดิมที่ `c:\pos_desktop\backup_archive\2026-12-01\acct_two_packs_sync\` และ `/opt/pos_backups/20261201_acct_two_packs_sync/` คอมไพล์ `server_bin` และรีสตาร์ท `smartpos-backend` (`active`) เรียบร้อยแล้ว
- **อัปเดตเพิ่มเติม (14:58 น.) — ปรับเพดานประกันสังคมเป็น 17,500 บาท (875 บาท/คน/เดือน) และอัปเกรดทะเบียนสรุปรายเดือนให้ดึงยอด POS อัตโนมัติ + แก้ไขทับได้ซิงค์ Web ↔ POS Desktop:**
  - **ปรับเพดานประกันสังคม มาตรา 33 ตามกฎกระทรวง พ.ศ. 2569–2571 (1,650–17,500 บาท → สมทบ 5% สูงสุด 875 บาท/ฝ่าย/เดือน):**
    - อัปเดต `lib/services/hr/hr_payroll_rules.dart` (`ssoMaxWageBase = 17500.0`), คอมเมนต์อ้างอิงใน `lib/services/hr/monthly_payroll_summary_service.dart`, `lib/services/hr/payroll_calculation_service.dart`, `test/services/hr_payroll_rules_test.dart` (ทดสอบผ่าน 3/3), `backend/lib/controllers/payroll_sheet_controller.dart` (`PayrollCalendarHelper.computeSsoContribution`), `backend/test/payroll_sheet_controller_test.dart` (Backend Test ผ่านครบ 137/137) และ `backend/public/payroll_sheets.html`
    - เพิ่ม Dialog แก้ไขรายคนใน `lib/screens/hr/widgets/payroll/monthly_social_security_dialog.dart` (กดแก้ `วันทำงาน`, `ค่าจ้างรวมทั้งเดือน`, สิทธิ์ประกันสังคม และคำนวณ สปส. 5% สูงสุด 875 บาทใหม่ทันที)
  - **ทะเบียนสรุปเงินเดือน ค่าจ้าง ประกันสังคม และ ภ.ง.ด.1 ประจำเดือนแบบ Auto-Pull จาก POS + แก้ไขได้ซิงค์ 2 ทาง (ส่วนใบจ่ายรายสัปดาห์ จ–ส รายบุคคลคงเป็นฟอร์มเปล่าสำหรับเซ็นมือเช่นเดิม):**
    - เพิ่ม Migration `20261201_015_monthly_payroll_summary_overrides` ใน `backend/lib/services/database_migration_service.dart` เพิ่ม 8 คอลัมน์ (`auto_work_days`, `work_days`, `regular_pay`, `ot_or_extra`, `sso_employee`, `sso_employer`, `wht_pnd1`, `is_overridden`) ในตาราง `monthly_payroll_sheet_item` และรันเพิ่มคอลัมน์จริงครบทั้งฐาน `sorborikan` และ `sorborikan_company` บน `LXC 100`
    - อัปเกรด `backend/lib/controllers/payroll_sheet_controller.dart` ดึงยอดอัตโนมัติจาก `payroll_record` (Fallback `attendance_log` กรณียังไม่ปิดงวด) โดยคงค่าที่แก้ด้วยมือ (`is_overridden = 1`) ไว้เสมอ และเพิ่ม Endpoint `POST /api/v1/payroll-sheets/<yearMonth>/summary` สำหรับบันทึกยอดที่แก้ไขหรือรีเซ็ตดึงจาก POS ใหม่
    - อัปเกรด `backend/public/payroll_sheets.html` เพิ่มตารางแก้ไขยอดสรุปรายเดือนบนหน้าจอ (`#summaryEditorPanel`) คำนวณ Gross / สปส. 5% (สูงสุด 875) / สุทธิแบบเรียลไทม์ พร้อมปุ่มบันทึกและรีเซ็ตจาก POS แล้วเติมยอดลงหน้าทะเบียนสรุปและใบจ่ายรายเดือนตอนพิมพ์ (ยังคงขาวดำล้วน `NON_GRAY_COLOR_COUNT=0`)
    - อัปเกรดฝั่ง `POS Desktop` (`lib/repositories/hr/monthly_payroll_sheet_repository.dart`, `lib/screens/hr/widgets/payroll/monthly_payroll_sheet_dialog.dart`, `lib/services/pdf/monthly_payroll_sheet_pdf.dart`) ให้ดึงยอด POS อัตโนมัติ, แสดงป้าย `[POS]`/`[แก้ไขมือ]`, กดแก้รายคน/บันทึก/รีเซ็ตจาก POS ซิงค์ตารางกลางตัวเดียวกับหน้าเว็บ และพิมพ์ PDF ทะเบียนสรุปรายเดือนพร้อมยอดจริง + หมายเหตุเพดาน `17,500 / 875` บาท (`flutter analyze` 7 ไฟล์ผ่าน 0 issues; ยังไม่รัน `flutter build` ตามกฎความปลอดภัย)
    - สำรองไฟล์เดิมครบทุกไฟล์ที่ `c:\pos_desktop\backup_archive\2026-12-01\payroll_auto_editable_sso17500\` และ `/opt/pos_backups/20261201_payroll_auto_editable_sso17500/` คอมไพล์ `server_bin` และรีสตาร์ท `smartpos-backend` (`active`) บน `LXC 101` ทดสอบจริงครบทั้ง HTTPS `200`, Unauth Guard `401`, Auto-pull ข้อมูลจริงเดือน `2026-11`, Override, Persistence, Reset และลบข้อมูลทดสอบออกเกลี้ยง (`remaining_2026_11 = 0`) เรียบร้อยแล้ว
  - **อัปเดตเพิ่มเติม (15:22 น.) — ตัดรหัสพนักงาน (`EMPxxx`) และคำภาษาอังกฤษ `(Gross)` / `(Net Pay)` ออกจากเอกสารพิมพ์ทั้งหมด:**
    - ตัด `รหัสพนักงาน: EMP...` และ `(EMPxxx)` รวมถึงคำภาษาอังกฤษ `(Gross)`, `(Net)`, `(Gross Salary)`, `(Total Deductions)`, `(Net Pay)` ออกจากหน้าพิมพ์ทั้งฝั่ง Web (`backend/public/payroll_sheets.html`), POS Desktop PDF/UI (`lib/services/pdf/monthly_payroll_sheet_pdf.dart`, `lib/screens/hr/widgets/payroll/monthly_payroll_sheet_dialog.dart`), และชุดตัวอย่างส่งสำนักงานบัญชี (`backend/public/acct_sbk_9f4e2a7c8b1d/sample_vouchers.html` + สร้าง `sample_vouchers.pdf` ใหม่ขนาด `311,826` ไบต์ พร้อมซิงค์ลง `TaxPlaning`)
    - สำรองไฟล์เดิมที่ `c:\pos_desktop\backup_archive\2026-12-01\remove_emp_code_en_labels\` และ `/opt/pos_backups/20261201_remove_emp_code_en_labels/`, ตรวจ `flutter analyze` ผ่าน `0 issues`, Deploy ขึ้น `LXC 101` และตรวจรับผล Live HTTPS (`HTTP 200`, ไม่พบ `EMP-001`/`EMP016`/`(Gross)`/`(Net Pay)`) เรียบร้อยแล้ว
  - **อัปเดตเพิ่มเติม (20:39 น.) — เพิ่มเวลาทำงาน `07.30 – 16.30 น.` (สลับพัก 1 ชม.) และเงื่อนไข OT ต้องได้รับอนุมัติในสัญญาจ้างแรงงาน:**
    - อัปเดตข้อ 3 (`3.2` และ `3.3`) ใน `backend/public/acct_sbk_9f4e2a7c8b1d/sample_contracts.html` ระบุเวลาทำงานปกติ จันทร์–เสาร์ `07.30 – 16.30 น.` (วันละ 8 ชม., สัปดาห์ละ 48 ชม., สลับพัก 1 ชม. ช่วง `11.30 – 13.30 น.`) และระบุชัดว่ากรณีเข้างานก่อนเวลาหรืออยู่หลังเวลาเลิกงานโดยไม่ได้รับคำสั่ง/อนุมัติล่วงหน้าเป็นรายกรณี ไม่นับเป็น OT
    - สำรองไฟล์เดิมที่ `c:\pos_desktop\backup_archive\2026-12-01\contract_work_hours\` และ `/opt/pos_backups/20261201_contract_work_hours/`, สร้าง `sample_contracts.pdf` ใหม่ (`194,288` ไบต์), ซิงค์ลง `TaxPlaning` (`sample_contracts.pdf` และ `2_ชุดร่างสัญญาและมติที่ประชุม_5ฉบับ.pdf`), และ Deploy ขึ้น `LXC 101` (`HTTP 200`) เรียบร้อยแล้ว

## [2026-12-02]
### 1. Build ตัวติดตั้ง POS Desktop (`v3.0.3`) รอบใหม่ตามคำสั่งผู้บริหาร
- รัน `flutter build windows --release` (`393.1s`) และคอมไพล์ตัวติดตั้งผ่าน Inno Setup (`pos_desktop.iss`) รวมฟีเจอร์ HR ล่าสุด (เพดานประกันสังคม 17,500 บาท / 875 บาท, หน้าแก้ไข สปส. รายคน, ฟอร์มเงินเดือนประจำเดือนซิงค์ Web ↔ POS Desktop และ PDF ที่ตัดรหัส `EMP` ออกแล้ว)
- จัดเก็บไฟล์ตัวติดตั้งสำเร็จที่ `C:\Users\msiri\Desktop\SmartPOS_Builds\S_MartPOS_Setup_v3.0.3.exe` (`29,155,712` ไบต์)

## [2026-12-03]
### 1. เพิ่มระบบเสียงขานยอดเมื่อกดคิดเงิน & เสียงแจ้งส่วนลด (Checkout & Discount Voice Assistant) และซ่อมอัปเกรดระบบ TTS บน LXC 104
- **สร้างจุดเซฟก่อนแก้ไข**:
  - ฝั่ง POS Desktop: สำรองไฟล์ต้นฉบับ 7 ไฟล์ (`.bak`) และหมุนเวียนเก็บเข้า `c:\pos_desktop\backup_archive\` ผ่าน `scripts/rotate_backups.ps1` (ไม่มีไฟล์ `.bak` ตกค้างใน `lib/`)
  - ฝั่ง LXC 104 (`192.168.1.204`): สำรอง `/opt/smartpos_ai/face_server.py` ไว้ที่ `/opt/pos_backups/20261203_tts_upgrade/face_server.py.bak`
- **ซ่อมและเสริมความเสถียรระบบ TTS บน LXC 104 (`/opt/smartpos_ai/face_server.py`)**:
  - อัปเกรด `edge-tts` จาก `7.3.1` เป็น `7.4.2` ทั้ง system และ `/opt/smartpos_ai/venv`
  - ปรับ `tts_service()` ให้ย้ายแคชเป็นถาวรที่ `/opt/smartpos_ai/tts_cache`, เขียนไฟล์แบบ Atomic (`.tmp` → `os.replace`), คุม Timeout `edge-tts` ที่ 1.8 วินาที และเพิ่ม Auto-Fallback ไปยัง Google Translate TTS อัตโนมัติหาก `edge-tts` ล้มเหลวหรือช้า
  - รีสตาร์ท `smartpos-face-recognition.service` (`active`) และทดสอบยิงตรง (`192.168.1.204:8000/api/v1/tts`) และผ่าน Proxy (`192.168.1.202:8080/api/v1/cashier-feed/tts`) ได้ `HTTP 200` (`audio/mpeg`) ครบถ้วน
- **เพิ่ม Local Setting แยกเครื่อง (`lib/services/local_settings_service.dart`, `lib/services/settings_service.dart`)**:
  - เพิ่มคีย์ `local_checkout_voice_enabled` แยกอิสระจากเสียงแจ้งเตือนเงินเข้า (`local_payment_voice_alert_enabled`) โดยตั้งค่าเริ่มต้นเป็น **เปิดใช้งาน (`true`)**
- **อัปเกรด `PaymentVoiceService` (`lib/services/payment_voice_service.dart`)**:
  - เพิ่ม `buildCheckoutSentence()` (`"ยอดชำระ <ยอดอ่านภาษาไทย> ค่ะ"`) และ `buildDiscountSentence()` (`"มีส่วนลด <ส่วนลด> ยอดชำระที่เหลือ <ยอดคงเหลือ> ค่ะ"`, รองรับยอดคงเหลือ `0` เป็น `"ศูนย์บาท"` ไม่มีคำว่า `"บาท"` ซ้ำ)
  - เพิ่ม `speakCheckoutTotal()` และ `speakDiscountAndRemaining()` แยกชื่อไฟล์แคช (`checkout_due_th_*`, `checkout_disc_th_*`), เขียนไฟล์แบบ Atomic (`.tmp` → `rename`), มี Silent Skip เมื่อโหลดไม่ทัน (ไม่ดึงไฟล์ "ได้รับเงินเรียบร้อยแล้วค่ะ" มาเล่นแทน) และเสริม Google TTS เป็น URL สำรองอันดับสุดท้าย
  - เพิ่ม `schedulePrefetchCheckoutTotal()` / `cancelPrefetch()` แอบโหลดไฟล์เสียงขานยอดลงแคชล่วงหน้าเมื่อยอดในตะกร้านิ่ง 1.5 วินาทีเพื่อให้เสียงออกทันที 0ms ตอนกดคิดเงิน
- **เชื่อมต่อหน้าขาย POS และหน้าชำระเงิน (`lib/screens/pos/pos_checkout_screen.dart`, `lib/screens/pos/payment_modal.dart`, `lib/screens/pos/payment_modal/controllers/payment_modal_controller.dart`)**:
  - `PosCheckoutScreen`: สั่ง Pre-fetch ยอด `paymentDue` เมื่อตะกร้านิ่ง และยกเลิกใน `dispose()`
  - `PaymentModal`: ขานยอด `paymentDue` อัตโนมัติทันทีที่เปิดหน้าชำระเงิน (รองรับโหมดแก้ไขบิลและข้ามบิลคืนของ/ยอด ≤ 0), ขานส่วนลดและยอดชำระที่เหลือเมื่อใช้คูปองสำเร็จ และขานทวนยอดเดิมเมื่อกดล้างคูปอง
  - `PaymentModalControllerMixin`: ขานส่วนลดและยอดชำระที่เหลือเมื่อแลกแต้มสำเร็จ (`pointDiscountAmount > 0`) และขานทวนยอดเดิมเมื่อยกเลิกแต้ม
- **หน้าตั้งค่าทั่วไป (`lib/screens/settings/general_settings_screen.dart`)**:
  - เพิ่มสวิตช์เปิด-ปิดเสียงขานยอดเมื่อกดคิดเงิน (Local Setting, Default เปิดใช้งาน) พร้อมปุ่มทดสอบเสียงขานยอด (`1,200` บาท) และปุ่มทดสอบเสียงหักส่วนลด (`ลด 100 เหลือ 1,100` บาท)
- **การทดสอบและตรวจสอบคุณภาพ**:
  - สร้าง Unit Test `test/services/payment_voice_service_test.dart` และรัน `flutter test` รวม 3 ชุดทดสอบผ่าน `14/14`
  - รัน `flutter analyze` ทั้ง 8 ไฟล์ผ่าน `0 issues` (ยังไม่สั่ง `flutter build` ตามกฎความปลอดภัย)

### 2. เพิ่มกฎเหล็กการช่วยบีบสโคปงานและถามเจาะจงพร้อมตัวเลือก (Guided Scoping & Concrete Choices)
- **สำรองไฟล์กฎเดิม**: สำรอง `c:\pos_desktop\GEMINI.md`, `c:\pos_desktop\AGENTS.md`, และ `c:\s_link\GEMINI.md` เข้า `c:\pos_desktop\backup_archive\` ผ่าน `scripts/rotate_backups.ps1` เรียบร้อย
- **อัปเดตกฎเหล็กข้อ 3 (`คุยก่อน ทำทีหลัง`) ครบทั้ง 3 ไฟล์**:
  - เพิ่มข้อย่อย **ช่วยบีบสโคปและถามเจาะจงพร้อมตัวเลือกเมื่อคำขอกว้าง (Guided Scoping & Concrete Choices)** กำหนดว่าเมื่อคำขอหรือไอเดียยังกว้างอยู่ ห้ามถามกลับแบบปลายเปิดกว้างๆ และห้ามเดาทำเอง ให้สำรวจโค้ดจริงก่อน แล้วช่วยตีกรอบสโคปงานให้แคบลง แตกเป็นคำถามเจาะจงเฉพาะจุดด้วยภาษาหน้าร้านที่เข้าใจง่าย พร้อมยกตัวอย่างตัวเลือกที่เป็นรูปธรรม (แบบ A / B / C พร้อมคำแนะนำ) เพื่อให้ผู้ใช้เลือกเคาะได้ตรงความต้องการมากที่สุด

### 3. Build ตัวติดตั้ง POS Desktop (`v3.0.3`) รอบใหม่ตามคำสั่งผู้บริหาร
- รัน `flutter build windows --release` (`113.0s`) และคอมไพล์ตัวติดตั้งผ่าน Inno Setup (`pos_desktop.iss`, `24.250s`) รวมระบบเสียงขานยอดเมื่อกดคิดเงิน, เสียงแจ้งส่วนลดแต้ม/คูปอง, Pre-fetch 0ms และสวิตช์ตั้งค่าแยกเครื่อง
- จัดเก็บไฟล์ตัวติดตั้งสำเร็จที่ `C:\Users\msiri\Desktop\SmartPOS_Builds\S_MartPOS_Setup_v3.0.3.exe` (`29,159,540` ไบต์)

### 4. พัฒนาระบบขายล่วงหน้า / สั่งจองสินค้า (Pre-Order / Backorder Queue System)
- **สร้างจุดเซฟก่อนแก้ไข**:
  - สำรองไฟล์เดิม 13 ไฟล์เข้า `c:\pos_desktop\backup_archive\` ผ่าน `scripts/rotate_backups.ps1` เรียบร้อย (ไม่มีไฟล์ `.bak` ตกค้างใน `lib/`)
- **โครงสร้างฐานข้อมูลและ Repository (`lib/repositories/pre_order_repository.dart`, `backend/lib/services/database_migration_service.dart`)**:
  - เพิ่มตาราง `pos_pre_order_queue` (`20261203_016_pos_pre_order_queue`) พร้อม `ensureTable()` แบบ Idempotent เก็บคิวรอของ (`WAITING`, `READY`, `COMPLETED`, `CANCELLED`), จำนวนสั่ง, จำนวนที่เข้าแล้ว (`qty_fulfilled`), วันนัด (`promised_date`), และข้อมูลลูกค้า/บิล
  - เพิ่ม `matchWaitingOrdersOnStockIn()` จับคู่ตัดคิวแบบ FIFO ตาม `promised_date ASC, id ASC` อัตโนมัติเมื่อมีการรับของเข้าสต็อกหรือปรับเพิ่มสต็อก
- **Service และ Logic การขาย/รับเข้า (`lib/services/sales/pre_order_service.dart`, `lib/models/order_item.dart`, `lib/services/sales/cart_service.dart`, `lib/services/sales/order_processing_service.dart`)**:
  - เพิ่มฟิลด์ `isPreOrder` และ `promisedDate` ใน `OrderItem` (รองรับย้อนหลัง 100%) พร้อมสร้างข้อความ `รอของ — นัดวันที่ dd/MM/yyyy` ลงใน `comment` เพื่อให้พิมพ์ออกใบเสร็จ/สลิปอัตโนมัติ
  - `OrderProcessingService.processOrder()` ตัดสต็อกติดลบตามจริง (เช่น `0 - 10 = -10`) และบันทึกคิวเข้า `pos_pre_order_queue` ภายใน Transaction เดียวกัน
  - เชื่อม `PreOrderService().onStockIncreased()` เข้ากับ `StockRepository.adjustStock()`, `StockRepository.updateStockToExact()` และ `PurchaseOrderReceivingExtension._notifyReceipt()` เมื่อรับของเข้า/เพิ่มสต็อกจะจับคู่ตัดคิวและเด้ง Dialog แจ้งเตือนรายชื่อลูกค้าที่รอของทันที
- **หน้าจอขายและการจัดการคิว (`lib/screens/pos/dialogs/pos_pre_order_dialog.dart`, `lib/screens/pos/dialogs/pre_order_queue_dialog.dart`, `lib/screens/pos/dialogs/pos_stock_insufficient_dialog.dart`, `lib/screens/pos/dialogs/pos_edit_item_dialog.dart`, `lib/screens/pos/mixins/pos_barcode_handler_mixin.dart`, `lib/screens/pos/mixins/pos_cart_mixin.dart`, `lib/screens/pos/widgets/cart_item_tile.dart`, `lib/screens/pos/pos_control_bar.dart`, `lib/screens/pos/payment_modal/controllers/payment_modal_controller.dart`)**:
  - รองรับทำ Pre-Order ได้ทุกสินค้า: เด้งถามอัตโนมัติเมื่อสแกน/เลือกสินค้าที่สต็อกไม่พอ, สลับเปิด-ปิดในหน้าแก้ไขรายการ (`PosEditItemDialog`), แสดงป้าย `[⏳ dd/MM/yyyy]` ในตะกร้า, และแจ้งเตือนทันทีเมื่อสแกนสินค้าที่มีคิว Pre-Order รอรับอยู่
  - บังคับระบุลูกค้า (ชื่อ-เบอร์โทร) ในหน้าชำระเงินเมื่อมีรายการ Pre-Order ในบิล
  - เพิ่มปุ่ม `Pre-Order (N)` บนแถบควบคุม POS เปิดหน้าจัดการคิว (`PreOrderQueueDialog`) ค้นหา/กรองสถานะ และกดอัปเดต "ของมาแล้ว" / "ลูกค้ามารับ-ส่งแล้ว" / "ยกเลิก" ได้ทันที
- **การทดสอบและตรวจสอบ**:
  - สร้าง `test/services/pre_order_service_test.dart` และรัน `flutter test` (`pre_order_service_test`, `pos_phase3_checkout_persistence_test`, `pos_state_manager_test`) ผ่านครบ `22/22`
  - รัน `flutter analyze` ทั้ง 17 ไฟล์ผ่าน `0 issues` (ยังไม่รัน `flutter build` รอคำสั่งพี่ติครับ)

### 5. ทดสอบตาราง/แจ้งเตือน Pre-Order และ Build ตัวติดตั้ง POS Desktop (`v3.0.4`) รอบใหม่ตามคำสั่งผู้บริหาร
- **ทดสอบตารางและการแจ้งเตือน**:
  - ทดสอบสร้างและบันทึก/ค้นหา/ลบข้อมูลทดสอบในตาราง `pos_pre_order_queue` บนฐานข้อมูลจริงทั้ง 2 ฐาน (`sorborikan` และ `sorborikan_company` บน `LXC 100`) และลบแถวทดสอบออกเรียบร้อย (`remaining_test_rows = 0`)
  - ทดสอบ Widget (`PreOrderService.showReadyMatchesAlert`) ตรวจสอบการแสดง Dialog แจ้งเตือนรายชื่อลูกค้า, เบอร์โทร, เลขบิล และวันนัดผ่านครบถ้วน
- **Build เวอร์ชันใหม่ `v3.0.4`**:
  - อัปเดตเวอร์ชันใน `pubspec.yaml` และ `pos_desktop.iss` เป็น `3.0.4`
  - รัน `flutter build windows --release` (`92.2s`) และคอมไพล์ผ่าน Inno Setup (`29.687s`)
  - จัดเก็บไฟล์ตัวติดตั้งสำเร็จที่ `C:\Users\msiri\Desktop\SmartPOS_Builds\S_MartPOS_Setup_v3.0.4.exe` และคัดลอกไปยัง `C:\Users\msiri\OneDrive\Desktop\SmartPOS_Builds\S_MartPOS_Setup_v3.0.4.exe` เรียบร้อยแล้ว


---

> 📦 ประวัติการแก้ไขทั้งหมดก่อนหน้า (ฉบับเต็ม ~2 MB) เก็บถาวรครบถ้วนไว้ที่ `c:\pos_desktop\docs\fix_archive_2026.md`
