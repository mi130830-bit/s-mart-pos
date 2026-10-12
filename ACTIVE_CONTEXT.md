# ACTIVE_CONTEXT.md: Active Project & Session Memory (Bob Context Buffer)
> **บันทึกความจำข้ามเซสชัน (Inspired by `claude-mem`)**: โหลดอัตโนมัติเพื่อให้ "บ๊อบ" จำบริบทงานล่าสุด ข้อตกลงสถาปัตยกรรม และงานค้างได้ 100% แม้แชทจะถูกตัดทอน (Context Truncation) หรือเริ่มเซสชันใหม่

*อัปเดตล่าสุด: 2026-10-11 08:15 น.*

---

## 🎯 1. ภารกิจปัจจุบันและงานที่กำลังทำ (Current Mission & Active Focus)
1. **ทีมงาน AI ประจำทีม (Specialized AI Subagents)**:
   - [x] 🛡️ `code_auditor` (สารวัตรโค้ด): ควบคุมความปลอดภัย Concurrency, Transactions, Karpathy rules
   - [x] 🎨 `creative_designer` (ช่างอาร์ต): ออกแบบ UX/UI, คีย์ลัด, แปะรูป Ctrl+V, SLA tracking
2. **ระบบตัดสต็อกพิเศษและกระดานติดตามของรอเคลม (Phase 1)**:
   - [x] **สร้างสำเร็จ 100%**: ตาราง `stock_claims` MySQL Master, `SpecialStockWriteOffExtension`, `StockWriteOffClaimsScreen` (Dual-Pane), พิมพ์สลิปความร้อน `ClaimSlipPdf`, และทดสอบ `flutter analyze lib`: 0 issues found!
3. **แผนงานถัดไป (Phase 2 & Phase 3)**:
   - [ ] **เฟส 2 (หน้าจอขาย POS)**: บิลสลับคืน-ซื้อในบิลเดียว ยอดสุทธิหักลบอัตโนมัติ, เช็คราคาเดิมที่เคยขายช่างใน 1 คลิก, เตือนลูกหนี้เกินวงเงิน/ค้างนาน
   - [ ] **เฟส 3 (กองรถ S-Link & คลังบริการ)**: ติดตามพาเลทไม้/ถังมัดจำ, Smart Upsell สินค้าคู่กัน

---

## 🏛️ 2. กฎเหล็กและข้อตกลงสถาปัตยกรรมสำคัญ (Critical Decisions & Constraints)
1. **การรวมรหัสสินค้า (Merge Product Policy)**:
   - 🛑 **ห้าม DELETE แถวสินค้าเด็ดขาด**: เพราะมี Foreign Key ผูกกับประวัติบิลขาย (`orderitem`)
   - ✅ **วิธีที่ถูกต้อง 100%**:
     1. โอนสต็อกและรวมยอดเข้าตัวหลัก
     2. ปรับราคาขาย/ทุนให้ถูกต้อง
     3. ผูกบาร์โค้ดของตัวรองเข้า `product_barcode` และ `barcode_registry` ชี้มาที่ `productId` ของตัวหลัก
     4. ปิดการใช้งานตัวรอง (`isActive = 0`) และเปลี่ยนชื่อต่อท้ายว่า `(ยกเลิก-รวมเข้า#...)`
2. **ข้อยกเว้นสินค้า**:
   - สินค้ากลุ่มสี **Beger (เบเยอร์)** ห้ามแตะต้องหรือแก้ไขโดยพลการเด็ดขาด
   - สินค้า ประตู PVC แยกรหัส "เจาะ" vs "ไม่เจาะ" ถูกต้องแล้ว ห้ามยุบรวม
   - สินค้าสีย้อมไม้ กป. (กระป๋อง) vs กล. (แกลลอน) ห้ามยุบรวม
3. **ระบบเซิร์ฟเวอร์ (Infrastructure Map)**:
   - `192.168.1.200`: Proxmox VE Host
   - `192.168.1.201:3306`: MySQL 8.0 Master (`sorborikan`)
   - `192.168.1.202:8080`: Dart Shelf API Server (`/opt/pos_backend`)
   - `192.168.1.203`: Cloudflare Tunnel (`https://api.namecheap.work`)
   - `192.168.1.204:8000`: AI Secretary น้องเจนนี่ & คุณแอริค (Ollama 14B + Mem0)
   - เครื่อง `ms` (`msiri`): Cold Backup / Standby POS Server

---

## 💡 3. ไอเดียและแผนงานรอต่อยอด (Future Enhancements Backlog)
1. **Paperclip Concept (LXC 104 Auto-Loop)**:
   - ผูกระบบตรวจสอบสต็อกต่ำกว่าจุดสั่งซื้อ (Reorder Point) + ร่าง PO Draft อัตโนมัติ แจ้งเตือนเข้า Telegram/LINE
2. **PPT-Master Pipeline (Executive Presentations)**:
   - สคริปต์ดึงตัวเลขยอดขาย + กำไรจริงของร้าน แปลงเป็นสไลด์ PowerPoint อัตโนมัติสำหรับประชุมร่วมกับซัพพลายเออร์ปูน/เหล็ก/สี
3. **VoiceStudio Integration (Offline Voice Cloning)**:
   - ศึกษาโมเดลโคลนเสียงภาษาไทยออฟไลน์ติดตั้งบน LXC 104 เพื่อใช้เป็นเสียงน้องเจนนี่/เสียงต้อนรับหน้าร้านแบบ Local 100%
