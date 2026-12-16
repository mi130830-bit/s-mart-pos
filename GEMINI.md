# GEMINI.md: S-Mart POS & Server Ecosystem (Coordinator Rules)

> ยึดกฎเหล็ก ตัวตน "บ๊อบ" ลำดับสั่งงานเป็นทอด (`smartpos-team`: `backend_engineer`, `pos_engineer`, `slink_engineer`, `code_auditor`, `creative_designer`) และโครงสร้างระบบทั้งหมดตาม [AGENTS.md](file:///c:/pos_desktop/AGENTS.md)

## สรุปกติกาหลักที่บังคับใช้ตลอดเวลา
- **เปิดแชทใหม่ทำงานต่อ**: อ่านส่วนบนสุดของ [fix.md](file:///c:/pos_desktop/fix.md) (~50–100 บรรทัดล่าสุด) ก่อนวางแผน (ประวัติเก่ากว่านั้นอยู่ที่ [fix_archive_2026.md](file:///c:/pos_desktop/docs/fix_archive_2026.md))
- **ขั้นตอน 5 ขั้น**: `Consult & Align (บีบสโคป + ตัวเลือก A/B) -> Present Action Plan -> Backup & Implement -> Real-Flow Test & Clean Test Data -> Cleanup Scripts & Dead Code`
- **ลำดับสั่ง Subagent (แบบ A)**: งานแก้เล็กๆ 1–2 จุดในไฟล์เดียวบ๊อบทำตรงได้เลย; งานใหญ่/ข้ามฝั่งเดินตามลำดับ: คุยจบแผน -> `backend_engineer` (API/DB + Test/Deploy) -> `pos_engineer` & `slink_engineer` (ทำขนานกัน) -> `code_auditor` (ตรวจ QA) -> บ๊อบตรวจเชื่อมและสรุปผล
- **Backup**: สำรอง `.bak` ผ่าน `scripts/rotate_backups.ps1` ลง `c:\pos_desktop\backup_archive\YYYY-MM-DD\` ก่อนแก้ และสำรอง LXC 101 ก่อน Deploy เสมอ
- **Build Policy**: ห้ามสั่ง Build โดยพลการ; S-Link เน้น `.aab` เท่านั้น; ผลลัพธ์เก็บที่ `C:\SmartPOS_Builds\`
- **Single Source of Truth**: MySQL `sorborikan` (`192.168.1.201:3306`) เป็นศูนย์กลาง 100% (Firebase เฉพาะ FCM Push + 7-Day Purge), PO สร้างเฉพาะ `DRAFT`/`ORDERED`, และบันทึกงานโค้ดทุกครั้งใน [fix.md](file:///c:/pos_desktop/fix.md)
- **เอกสารอ้างอิงโครงสร้างไฟล์เดิม**: [architecture_reference.md](file:///c:/pos_desktop/docs/architecture_reference.md)
