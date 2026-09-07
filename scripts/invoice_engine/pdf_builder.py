import os
import time
import subprocess
from PIL import Image
from fpdf import FPDF, XPos, YPos

class InvoicePDF(FPDF):
    def header(self):
        if self.page_no() == 1:
            self.set_fill_color(30, 58, 138) # Dark Navy
            self.rect(0, 0, 210, 28, 'F')
            
            self.set_font("Garuda", style="B", size=15)
            self.set_text_color(255, 255, 255)
            self.set_xy(10, 5)
            self.cell(190, 8, "หจก. ส.บริการ (สำนักงานใหญ่) — ระบบบริหารคลังสินค้า", align="L")
            
            self.set_font("Garuda", size=9)
            self.set_xy(10, 14)
            self.cell(190, 6, "523/1 หมู่ 1 ต.ท่าข้าม อ.ชนแดน จ.เพชรบูรณ์ 67150 | เลขประจำตัวผู้เสียภาษี: 1669800070764", align="L")
            
            self.set_xy(10, 20)
            self.set_font("Garuda", style="B", size=10)
            self.cell(190, 6, "ใบตรวจรับสินค้าเข้าสต็อก (GOODS RECEIVED NOTE / PO RECEIPT)", align="R")
            
            self.set_text_color(0, 0, 0)
            self.set_y(32)

    def footer(self):
        self.set_y(-15)
        self.set_font("Garuda", size=8)
        self.set_text_color(128, 128, 128)
        self.cell(0, 10, f"หน้า {self.page_no()}/{{nb}} | เอกสารระบบอัตโนมัติ SmartPOS AI Secretary (น้องเจนนี่) | วันที่พิมพ์: {time.strftime('%d/%m/%Y %H:%M')}", align="C")

def generate_invoice_pdf(
    supplier_name, inv_no, inv_date, order_ref, items, subtotal, vat, grand_total, 
    output_path, image_path=None, notes=None
):
    pdf = InvoicePDF(orientation='P', unit='mm', format='A4')
    pdf.set_auto_page_break(auto=True, margin=20)
    
    font_path = "/usr/share/fonts/truetype/tlwg/Garuda.ttf"
    if not os.path.exists(font_path):
        font_path = "/opt/smartpos_ai/Garuda.ttf"
    if not os.path.exists(font_path):
        font_path = "c:/pos_desktop/backend/assets/fonts/Garuda.ttf"

    font_bold = "/usr/share/fonts/truetype/tlwg/Garuda-Bold.ttf"
    if not os.path.exists(font_bold):
        font_bold = "/opt/smartpos_ai/Garuda-Bold.ttf"
    if not os.path.exists(font_bold):
        font_bold = "c:/pos_desktop/backend/assets/fonts/Garuda-Bold.ttf"

    if os.path.exists(font_path):
        pdf.add_font("Garuda", style="", fname=font_path)
    if os.path.exists(font_bold):
        pdf.add_font("Garuda", style="B", fname=font_bold)

    pdf.alias_nb_pages()
    pdf.add_page()

    # Meta Info Card
    pdf.set_fill_color(248, 250, 252)
    pdf.set_draw_color(226, 232, 240)
    pdf.rect(10, 32, 190, 24, 'FD')

    pdf.set_font("Garuda", style="B", size=10)
    pdf.set_xy(14, 34)
    pdf.cell(90, 5, f"ผู้จำหน่าย / ซัพพลายเออร์: {supplier_name}")
    pdf.set_xy(110, 34)
    pdf.cell(85, 5, f"เลขที่ใบส่งของ / Invoice: {inv_no}")

    pdf.set_font("Garuda", size=9)
    pdf.set_xy(14, 40)
    pdf.cell(90, 5, f"อ้างอิงใบสั่งซื้อ / PO Ref: {order_ref}")
    pdf.set_xy(110, 40)
    pdf.cell(85, 5, f"วันที่เอกสาร: {inv_date}")

    pdf.set_xy(14, 46)
    pdf.cell(90, 5, "สถานที่จัดส่ง: ส.บริการ ท่าข้าม")
    pdf.set_xy(110, 46)
    pdf.cell(85, 5, f"สถานะตรวจรับ: รอพนักงานตรวจนับจริงหน้าร้าน")

    # Table Header
    y_table = 60
    pdf.set_xy(10, y_table)
    pdf.set_fill_color(241, 245, 249)
    pdf.set_font("Garuda", style="B", size=9)
    pdf.set_text_color(15, 23, 42)

    col_widths = [10, 28, 62, 22, 18, 25, 25] # Total = 190
    headers = ["ลำดับ", "บาร์โค้ด", "ชื่อสินค้า / รายการ", "จำนวนรับ", "หน่วย", "ราคาทุน", "รวมเงิน (฿)"]

    for i, h_text in enumerate(headers):
        align = "C" if i in [0, 1, 3, 4] else ("R" if i in [5, 6] else "L")
        pdf.cell(col_widths[i], 8, h_text, border=1, align=align, fill=True)
    pdf.ln()

    # Table Rows
    pdf.set_font("Garuda", size=8)
    pdf.set_text_color(0, 0, 0)
    row_h = 7

    for idx, it in enumerate(items, 1):
        y_pos = pdf.get_y()
        if y_pos > 250:
            pdf.add_page()
            pdf.set_y(35)

        pdf.cell(col_widths[0], row_h, str(idx), border=1, align="C")
        barcode = str(it.get('barcode', '-')) if it.get('barcode') else '-'
        pdf.cell(col_widths[1], row_h, barcode, border=1, align="C")

        pname = it.get('pos_name') or it.get('name', 'สินค้าทั่วไป')
        if len(pname) > 38:
            pname = pname[:35] + "..."
        pdf.cell(col_widths[2], row_h, f" {pname}", border=1, align="L")

        qty_str = f"{it['qty']:,.2f}".rstrip('0').rstrip('.')
        pdf.cell(col_widths[3], row_h, qty_str, border=1, align="C")
        unit_str = it.get('unit', 'หน่วย')
        pdf.cell(col_widths[4], row_h, unit_str, border=1, align="C")

        cost = it.get('cost_price', 0.0)
        cost_diff = it.get('cost_diff', 0.0)
        cost_display = f"฿{cost:,.2f}"
        if abs(cost_diff) > 0.01:
            cost_display += f" (+{cost_diff:,.2f})" if cost_diff > 0 else f" ({cost_diff:,.2f})"

        pdf.cell(col_widths[5], row_h, cost_display, border=1, align="R")
        amt = it.get('amount', it['qty'] * cost)
        pdf.cell(col_widths[6], row_h, f"฿{amt:,.2f}", border=1, align="R")
        pdf.ln()

    # Summary Totals
    y_totals = pdf.get_y() + 4
    pdf.set_xy(110, y_totals)
    pdf.set_font("Garuda", size=9)

    pdf.cell(50, 6, "ยอดรวมสินค้า (Subtotal):", align="R")
    pdf.cell(40, 6, f"฿{subtotal:,.2f}", align="R")
    pdf.ln()

    if vat > 0:
        pdf.set_x(110)
        pdf.cell(50, 6, "ภาษีมูลค่าเพิ่ม (VAT 7%):", align="R")
        pdf.cell(40, 6, f"฿{vat:,.2f}", align="R")
        pdf.ln()

    pdf.set_x(110)
    pdf.set_font("Garuda", style="B", size=10)
    pdf.set_text_color(30, 58, 138)
    pdf.cell(50, 7, "ยอดสุทธิทั้งสิ้น (Grand Total):", align="R")
    pdf.cell(40, 7, f"฿{grand_total:,.2f}", align="R")
    pdf.ln(6)

    # Handwritten Notes
    if notes:
        pdf.set_x(10)
        pdf.set_font("Garuda", size=8)
        pdf.set_text_color(100, 100, 100)
        notes_str = " | ".join(notes) if isinstance(notes, list) else str(notes)
        pdf.cell(190, 5, f"ข้อความ/ลายมือที่พบบนบิล: {notes_str}", align="L")
        pdf.ln()

    # Signatures
    pdf.set_text_color(0, 0, 0)
    pdf.set_font("Garuda", size=9)
    y_sig = pdf.get_y() + 6
    if y_sig > 240:
        pdf.add_page()
        y_sig = 40

    pdf.rect(10, y_sig, 90, 24)
    pdf.set_xy(10, y_sig + 3)
    pdf.cell(90, 5, "ผู้ตรวจรับสินค้า (Store Staff): ........................................", align="C")
    pdf.set_xy(10, y_sig + 10)
    pdf.cell(90, 5, "พนักงานหน้าร้าน (รับของครบถ้วนถูกต้อง)", align="C")
    pdf.set_xy(10, y_sig + 16)
    pdf.set_font("Garuda", size=8)
    pdf.cell(90, 5, f"วันที่ตรวจนับ: {time.strftime('%d/%m/%Y')}", align="C")

    pdf.rect(110, y_sig, 90, 24)
    pdf.set_xy(110, y_sig + 3)
    pdf.cell(90, 5, "ผู้อนุมัติรับเข้าสต็อก (Admin): ........................................", align="C")
    pdf.set_xy(110, y_sig + 10)
    pdf.cell(90, 5, "คุณมิติ (Admin / ผู้บริหาร)", align="C")
    pdf.set_xy(110, y_sig + 16)
    pdf.set_font("Garuda", size=8)
    pdf.cell(90, 5, "อนุมัติผ่าน SmartPOS Telegram Bot", align="C")

    # Additional Pages: Original Physical Invoices
    images_to_embed = []
    if isinstance(image_path, list):
        images_to_embed = image_path
    elif image_path and os.path.exists(image_path):
        images_to_embed = [image_path]

    for idx, img_p in enumerate(images_to_embed):
        if not os.path.exists(img_p):
            continue
        pdf.add_page()
        pdf.set_font("Garuda", style="B", size=11)
        pdf.set_text_color(30, 58, 138)
        page_label = f" หน้า {idx + 1}/{len(images_to_embed)}" if len(images_to_embed) > 1 else ""
        pdf.cell(0, 8, f"ภาพถ่ายหลักฐานใบส่งของต้นฉบับ{page_label} (Physical Invoice)", align="C")
        pdf.ln(2)
        
        try:
            with Image.open(img_p) as im:
                w, h = im.size
                if w > h:
                    pdf.image(img_p, x=15, y=30, w=180)
                else:
                    pdf.image(img_p, x=25, y=25, h=240)
        except Exception:
            pdf.image(img_p, x=15, y=25, w=180)

    pdf.output(output_path)
    return output_path
