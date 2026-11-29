"""Pure Black & White A4 PDF Generator for all 5 Accounting Forms + Page-Break Attachments."""
from __future__ import annotations

import base64
import html
import io
import os
from datetime import date, datetime
from typing import Any

from PIL import Image, ImageOps
from weasyprint import HTML

from .config import settings
from .thai_baht import thai_baht_text


def _fmt_date(val: Any) -> str:
    if not val:
        return "-"
    if isinstance(val, datetime):
        dt = val.date()
    elif isinstance(val, date):
        dt = val
    else:
        dt = date.fromisoformat(str(val)[:10])
    return f"{dt.day:02d}/{dt.month:02d}/{dt.year + 543}"


def _fmt_money(val: Any) -> str:
    return f"{float(val or 0):,.2f}"


def _esc(val: Any) -> str:
    return html.escape(str(val or ""))


def _chk(checked: bool) -> str:
    return '<span class="box-chk">✓</span>' if checked else '<span class="box-chk">&nbsp;</span>'


def _image_to_data_uri(file_path: str, max_px: tuple[int, int] = (1400, 1800)) -> str | None:
    if not file_path or not os.path.exists(file_path):
        return None
    try:
        with Image.open(file_path) as img:
            img = ImageOps.exif_transpose(img)
            if img.mode not in ("RGB", "L"):
                img = img.convert("RGB")
            # Keep crisp B&W grayscale to match monochrome forms and shrink PDF size
            img = img.convert("L")
            img.thumbnail(max_px, Image.Resampling.LANCZOS)
            buf = io.BytesIO()
            img.save(buf, format="JPEG", quality=85, optimize=True)
            b64 = base64.b64encode(buf.getvalue()).decode("ascii")
            return f"data:image/jpeg;base64,{b64}"
    except Exception:
        return None


def _base_css() -> str:
    fdir = settings.fonts_dir.replace("\\", "/")
    return f"""
    @font-face {{
      font-family: 'SarabunDoc';
      src: url('file://{fdir}/Sarabun-Regular.ttf') format('truetype');
      font-weight: 400;
    }}
    @font-face {{
      font-family: 'SarabunDoc';
      src: url('file://{fdir}/Sarabun-Medium.ttf') format('truetype');
      font-weight: 500;
    }}
    @font-face {{
      font-family: 'SarabunDoc';
      src: url('file://{fdir}/Sarabun-Bold.ttf') format('truetype');
      font-weight: 700;
    }}
    @page {{
      size: A4 portrait;
      margin: 13mm 14mm;
    }}
    * {{ box-sizing: border-box; margin: 0; padding: 0; }}
    body {{
      font-family: 'SarabunDoc', 'Waree', 'Tahoma', sans-serif;
      font-size: 10.2pt;
      line-height: 1.42;
      color: #000;
      background: #fff;
    }}
    .page {{
      position: relative;
      min-height: 268mm;
      display: flex;
      flex-direction: column;
    }}
    .page-break {{ page-break-before: always; }}
    .doc-header {{
      display: flex;
      justify-content: space-between;
      align-items: flex-start;
      border-bottom: 1.8px solid #000;
      padding-bottom: 9px;
      margin-bottom: 11px;
    }}
    .company-info h1 {{ font-size: 13.5pt; font-weight: 700; margin-bottom: 2px; }}
    .company-info p {{ font-size: 9pt; }}
    .doc-title-box {{ text-align: right; }}
    .doc-badge {{
      display: inline-block;
      border: 1.8px solid #000;
      padding: 4px 13px;
      font-size: 12pt;
      font-weight: 700;
      background: #fff;
    }}
    .doc-sub {{ font-size: 8pt; margin-top: 3px; letter-spacing: 0.3px; }}
    .doc-meta {{ margin-top: 5px; font-size: 9.2pt; }}
    .info-box {{
      border: 1px solid #000;
      padding: 8px 11px;
      margin-bottom: 11px;
      font-size: 9.5pt;
      background: #fff;
    }}
    .info-grid {{
      display: grid;
      grid-template-columns: 1fr 1fr;
      gap: 4px 16px;
    }}
    .info-row {{ margin-bottom: 2px; }}
    .lbl {{ font-weight: 700; }}
    table {{
      width: 100%;
      border-collapse: collapse;
      font-size: 9.3pt;
      margin-bottom: 10px;
    }}
    th, td {{
      border: 1px solid #000;
      padding: 5px 7px;
      vertical-align: top;
      background: #fff;
      color: #000;
    }}
    th {{
      font-weight: 700;
      text-align: center;
      border-bottom: 1.5px solid #000;
    }}
    .text-center {{ text-align: center; }}
    .text-right {{ text-align: right; }}
    .text-bold {{ font-weight: 700; }}
    .summary-split {{
      display: flex;
      border: 1px solid #000;
      margin-bottom: 11px;
    }}
    .summary-left {{
      flex: 6;
      padding: 8px 10px;
      border-right: 1px solid #000;
      font-size: 9.3pt;
    }}
    .summary-right {{
      flex: 4;
      padding: 8px 10px;
      font-size: 9.3pt;
    }}
    .sum-line {{ display: flex; justify-content: space-between; margin-bottom: 3px; }}
    .sum-total {{
      border-top: 1px solid #000;
      padding-top: 4px;
      margin-top: 4px;
      font-weight: 700;
      font-size: 10.8pt;
    }}
    .checklist-box {{
      border: 1px solid #000;
      padding: 7px 10px;
      margin-bottom: 10px;
      font-size: 9pt;
    }}
    .chk-grid {{ margin-top: 5px; line-height: 1.8; }}
    .chk-item {{ display: inline-block; margin-right: 16px; margin-bottom: 2px; }}
    .box-chk {{
      display: inline-block;
      width: 12px;
      height: 12px;
      border: 1.2px solid #000;
      text-align: center;
      line-height: 10px;
      font-size: 9pt;
      font-weight: 700;
      background: #fff;
      margin-right: 4px;
      vertical-align: middle;
    }}
    .kpi-strip {{
      display: grid;
      grid-template-columns: repeat(3, 1fr);
      gap: 9px;
      margin-bottom: 11px;
    }}
    .kpi-box {{ border: 1px solid #000; padding: 6px 9px; text-align: center; }}
    .kpi-box .k-lbl {{ font-size: 8.5pt; }}
    .kpi-box .k-val {{ font-size: 11.2pt; font-weight: 700; margin-top: 2px; }}
    .spacer {{ flex: 1; }}
    .sig-row {{
      display: flex;
      justify-content: space-between;
      gap: 16px;
      margin-top: 18px;
      padding-top: 6px;
    }}
    .sig-col {{ flex: 1; text-align: center; font-size: 9pt; }}
    .sig-line {{ border-bottom: 1px solid #000; height: 24px; width: 82%; margin: 0 auto 5px; }}
    .att-frame {{
      border: 1px solid #000;
      padding: 8px;
      margin-bottom: 12px;
      text-align: center;
    }}
    .att-caption {{
      font-size: 9.2pt;
      font-weight: 700;
      border-bottom: 1px solid #000;
      padding-bottom: 4px;
      margin-bottom: 8px;
      text-align: left;
    }}
    .att-img {{
      max-width: 100%;
      max-height: 112mm;
      object-fit: contain;
    }}
    """


def _header_html(shop: dict[str, str], title_th: str, subtitle_en: str, doc_no_label: str, doc_no: str, date_label: str, date_val: str, extra_meta: str = "") -> str:
    return f"""
    <div class="doc-header">
      <div class="company-info">
        <h1>{_esc(shop['name'])}</h1>
        <p>{_esc(shop['address'])}</p>
        <p>เลขประจำตัวผู้เสียภาษี: {_esc(shop['tax_id'])} | โทร: {_esc(shop['phone'])}</p>
      </div>
      <div class="doc-title-box">
        <div class="doc-badge">{_esc(title_th)}</div>
        <div class="doc-sub">{_esc(subtitle_en)}</div>
        <div class="doc-meta">
          <div><strong>{_esc(doc_no_label)}:</strong> {_esc(doc_no)}</div>
          <div><strong>{_esc(date_label)}:</strong> {_esc(date_val)}</div>
          {extra_meta}
        </div>
      </div>
    </div>
    """


def _status_suffix(status: str) -> str:
    s = (status or "DRAFT").upper()
    if s == "APPROVED":
        return ""
    if s == "VOID":
        return " — ยกเลิก (VOID)"
    return " — ฉบับร่าง (DRAFT)"


def _attachments_pages_html(doc_no: str, doc_date_str: str, attachments: list[dict[str, Any]]) -> str:
    valid_items: list[tuple[dict[str, Any], str]] = []
    for att in attachments:
        if not att.get("include_in_pdf", 1):
            continue
        uri = _image_to_data_uri(att.get("file_path") or "")
        if uri:
            valid_items.append((att, uri))
    if not valid_items:
        return ""

    pages_html: list[str] = []
    # 2 images per page
    for i in range(0, len(valid_items), 2):
        chunk = valid_items[i : i + 2]
        page_num = (i // 2) + 1
        blocks = []
        for offset, (att, uri) in enumerate(chunk, start=i + 1):
            label = att.get("attachment_label") or att.get("original_filename") or f"หลักฐานที่ {offset}"
            blocks.append(
                f"""
                <div class="att-frame">
                  <div class="att-caption">หลักฐานแนบ #{offset}: {_esc(label)}</div>
                  <img class="att-img" src="{uri}" />
                </div>
                """
            )
        pages_html.append(
            f"""
            <div class="page page-break">
              <div class="doc-header" style="margin-bottom:10px; padding-bottom:6px;">
                <div class="company-info">
                  <h1>เอกสารหลักฐานประกอบการจ่ายเงิน</h1>
                  <p>อ้างอิงเอกสารเลขที่: <strong>{_esc(doc_no)}</strong> | วันที่: {_esc(doc_date_str)}</p>
                </div>
                <div class="doc-title-box">
                  <div class="doc-badge" style="font-size:10.5pt;">เอกสารแนบท้ายบิล (หน้า {page_num})</div>
                </div>
              </div>
              {''.join(blocks)}
            </div>
            """
        )
    return "\n".join(pages_html)


def render_document_pdf(
    doc: dict[str, Any],
    items: list[dict[str, Any]],
    attachments: list[dict[str, Any]],
    shop: dict[str, str],
    settings_map: dict[str, str],
) -> bytes:
    """Render RV, PV, SR, or PC document (plus attachment pages if enabled) as B&W PDF bytes."""
    doc_type = (doc.get("doc_type") or "").upper()
    status = (doc.get("status") or "DRAFT").upper()
    doc_no = doc.get("doc_no") or "-"
    doc_date_str = _fmt_date(doc.get("doc_date"))
    approver_default = doc.get("approved_by_name") or settings_map.get("default_approver_name") or "................................................"
    creator_name = doc.get("created_by_name") or "................................................"

    body_html = ""

    if doc_type == "RV":
        ev = doc.get("evidence_flags") or {}
        pm = (doc.get("payment_method") or "TRANSFER").upper()
        rows_html = []
        for idx, it in enumerate(items, start=1):
            rate = float(it.get("wht_rate") or 0)
            wht_amt = float(it.get("wht_amount") or 0)
            wht_str = f"{rate:g}% ({_fmt_money(wht_amt)})" if rate > 0 else "0% (0.00)"
            rows_html.append(
                f"""
                <tr>
                  <td class="text-center">{idx}</td>
                  <td>{_esc(it.get('description'))}</td>
                  <td class="text-right">{_fmt_money(it.get('amount'))}</td>
                  <td class="text-right">{wht_str}</td>
                  <td class="text-right text-bold">{_fmt_money(it.get('net_amount'))}</td>
                </tr>
                """
            )
        while len(rows_html) < 4:
            rows_html.append(f'<tr><td class="text-center">{len(rows_html)+1}</td><td style="height:24px;"></td><td></td><td></td><td></td></tr>')

        body_html = f"""
        <div class="page">
          {_header_html(shop, 'ใบสำคัญรับเงิน', 'RECEIPT VOUCHER' + _status_suffix(status), 'เลขที่เอกสาร', doc_no, 'วันที่', doc_date_str)}
          <div class="info-box">
            <div class="info-grid">
              <div class="info-row"><span class="lbl">ข้าพเจ้า (ผู้รับเงิน):</span> {_esc(doc.get('counterparty_name') or '................................................')}</div>
              <div class="info-row"><span class="lbl">เลขประจำตัวประชาชน:</span> {_esc(doc.get('counterparty_id_card') or '-')}</div>
            </div>
            <div class="info-row"><span class="lbl">ที่อยู่ตามบัตรประชาชน:</span> {_esc(doc.get('counterparty_address') or '-')}</div>
            <div class="info-row"><span class="lbl">เบอร์โทรศัพท์:</span> {_esc(doc.get('counterparty_phone') or '-')}</div>
            <div class="info-row" style="margin-top:4px; font-weight:700;">ได้รับเงินจาก {_esc(shop['name'])} ไว้เป็นการครบถ้วนถูกต้องตามรายการดังต่อไปนี้:</div>
          </div>
          <table>
            <thead>
              <tr>
                <th style="width:7%;">ลำดับ</th>
                <th style="width:45%;">รายละเอียดรายการ (สินค้า / บริการจากบุคคลธรรมดา)</th>
                <th style="width:16%;">จำนวนเงิน (บาท)</th>
                <th style="width:15%;">หัก ณ ที่จ่าย (ภ.ง.ด.3)</th>
                <th style="width:17%;">ยอดจ่ายสุทธิ (บาท)</th>
              </tr>
            </thead>
            <tbody>{''.join(rows_html)}</tbody>
          </table>
          <div class="summary-split">
            <div class="summary-left">
              <div><span class="lbl">จำนวนเงินสุทธิ (ตัวอักษร):</span> <span class="text-bold">{_esc(thai_baht_text(doc.get('net_amount')))}</span></div>
              <div style="margin-top:6px;"><span class="lbl">ช่องทางชำระเงิน:</span> {_chk(pm == 'CASH')} เงินสด &nbsp;&nbsp; {_chk(pm == 'TRANSFER')} โอนเงินผ่านธนาคาร</div>
              <div style="margin-top:2px;">บัญชีผู้รับ: {_esc(doc.get('bank_name') or '-')} {_esc(doc.get('bank_account_no') or '')} | เลขอ้างอิงสลิป: {_esc(doc.get('slip_ref_no') or '-')}</div>
            </div>
            <div class="summary-right">
              <div class="sum-line"><span>รวมเป็นเงินทั้งสิ้น:</span><span class="text-bold">{_fmt_money(doc.get('gross_amount'))}</span></div>
              <div class="sum-line"><span>หักภาษี ณ ที่จ่าย (ภ.ง.ด.3):</span><span>{'-' + _fmt_money(doc.get('wht_total')) if float(doc.get('wht_total') or 0) > 0 else '0.00'}</span></div>
              <div class="sum-line sum-total"><span>ยอดจ่ายสุทธิ:</span><span>฿{_fmt_money(doc.get('net_amount'))}</span></div>
            </div>
          </div>
          <div class="checklist-box">
            <span class="lbl">หลักฐานประกอบแนบ:</span>
            <div class="chk-grid">
              <span class="chk-item">{_chk(bool(ev.get('id_card_copy')))} สำเนาบัตรประชาชนผู้รับเงิน (เซ็นรับรองสำเนาถูกต้อง)</span>
              <span class="chk-item">{_chk(bool(ev.get('transfer_slip')))} สลิปโอนเงิน</span>
              <span class="chk-item">{_chk(bool(ev.get('wht_50_tawi')))} หนังสือรับรอง 50 ทวิ (กรณีหัก ณ ที่จ่าย)</span>
              <span class="chk-item">{_chk(bool(ev.get('job_photo')))} ภาพถ่ายงาน/สินค้าประกอบ</span>
            </div>
          </div>
          {f'<div style="font-size:9pt; margin-bottom:8px;"><strong>หมายเหตุ:</strong> {_esc(doc.get("note"))}</div>' if doc.get('note') else ''}
          <div class="spacer"></div>
          <div class="sig-row">
            <div class="sig-col">
              <div class="sig-line">&nbsp;</div>
              <div class="text-bold">( {_esc(doc.get('counterparty_name') or '................................................')} )</div>
              <div>ผู้รับเงิน</div>
              <div>วันที่ ....... / ....... / ...........</div>
            </div>
            <div class="sig-col">
              <div class="sig-line">&nbsp;</div>
              <div class="text-bold">( {_esc(creator_name)} )</div>
              <div>ผู้จ่ายเงิน / ผู้จัดทำ</div>
              <div>วันที่ ....... / ....... / ...........</div>
            </div>
            <div class="sig-col">
              <div class="sig-line">&nbsp;</div>
              <div class="text-bold">( {_esc(approver_default)} )</div>
              <div>ผู้อนุมัติ</div>
              <div>วันที่ ....... / ....... / ...........</div>
            </div>
          </div>
        </div>
        """

    elif doc_type == "PV":
        ev = doc.get("evidence_flags") or {}
        pm = (doc.get("payment_method") or "TRANSFER").upper()
        rows_html = []
        for idx, it in enumerate(items, start=1):
            rate = float(it.get("wht_rate") or 0)
            wht_amt = float(it.get("wht_amount") or 0)
            wht_str = f"{rate:g}% ({_fmt_money(wht_amt)})" if rate > 0 else "0.00 (0%)"
            rows_html.append(
                f"""
                <tr>
                  <td class="text-center">{idx}</td>
                  <td>{_esc(it.get('description'))}</td>
                  <td class="text-right">{_fmt_money(it.get('amount'))}</td>
                  <td class="text-right">{wht_str}</td>
                  <td class="text-right text-bold">{_fmt_money(it.get('net_amount'))}</td>
                </tr>
                """
            )
        while len(rows_html) < 3:
            rows_html.append(f'<tr><td class="text-center">{len(rows_html)+1}</td><td style="height:24px;"></td><td></td><td></td><td></td></tr>')

        body_html = f"""
        <div class="page">
          {_header_html(shop, 'ใบสำคัญจ่าย', 'PAYMENT VOUCHER' + _status_suffix(status), 'เลขที่ใบสำคัญจ่าย', doc_no, 'วันที่จ่าย', doc_date_str)}
          <div class="info-box">
            <div class="info-grid">
              <div class="info-row"><span class="lbl">จ่ายให้แก่ (ผู้ขาย / เจ้าหนี้):</span> {_esc(doc.get('counterparty_name') or '-')}</div>
              <div class="info-row"><span class="lbl">เลขผู้เสียภาษี / ปชช.:</span> {_esc(doc.get('counterparty_id_card') or '-')}</div>
            </div>
            <div class="info-row"><span class="lbl">ที่อยู่:</span> {_esc(doc.get('counterparty_address') or '-')}</div>
            <div class="info-row"><span class="lbl">อ้างอิงใบสั่งซื้อ (PO) / ใบแจ้งหนี้:</span> {_esc(doc.get('pos_po_no') or '-')}</div>
          </div>
          <table>
            <thead>
              <tr>
                <th style="width:7%;">ลำดับ</th>
                <th style="width:45%;">รายละเอียดการจ่ายเงิน</th>
                <th style="width:16%;">ยอดก่อนหัก (บ.)</th>
                <th style="width:15%;">หัก ณ ที่จ่าย</th>
                <th style="width:17%;">ยอดจ่ายสุทธิ (บ.)</th>
              </tr>
            </thead>
            <tbody>{''.join(rows_html)}</tbody>
          </table>
          <div class="summary-split">
            <div class="summary-left">
              <div><span class="lbl">จำนวนเงินสุทธิ (ตัวอักษร):</span> <span class="text-bold">{_esc(thai_baht_text(doc.get('net_amount')))}</span></div>
              <div style="margin-top:6px;"><span class="lbl">วิธีชำระเงิน:</span> {_chk(pm == 'CASH')} เงินสด &nbsp; {_chk(pm == 'TRANSFER')} โอนบัญชีบริษัท &nbsp; {_chk(pm == 'CHEQUE')} เช็ค</div>
              <div style="margin-top:2px;">บัญชีที่จ่าย: {_esc(doc.get('bank_name') or '-')} {_esc(doc.get('bank_account_no') or '')} | เลขอ้างอิงสลิป/เช็ค: {_esc(doc.get('slip_ref_no') or '-')}</div>
            </div>
            <div class="summary-right">
              <div class="sum-line"><span>รวมยอดจ่ายทั้งสิ้น:</span><span class="text-bold">{_fmt_money(doc.get('gross_amount'))}</span></div>
              <div class="sum-line"><span>หักภาษี ณ ที่จ่าย:</span><span>{_fmt_money(doc.get('wht_total'))}</span></div>
              <div class="sum-line sum-total"><span>ยอดจ่ายสุทธิ:</span><span>฿{_fmt_money(doc.get('net_amount'))}</span></div>
            </div>
          </div>
          <div class="checklist-box">
            <span class="lbl">หลักฐานประกอบแนบ:</span>
            <div class="chk-grid">
              <span class="chk-item">{_chk(bool(ev.get('tax_invoice')))} ใบกำกับภาษี / ใบเสร็จรับเงิน</span>
              <span class="chk-item">{_chk(bool(ev.get('receipt_voucher')))} ใบสำคัญรับเงิน (RV)</span>
              <span class="chk-item">{_chk(bool(ev.get('substitute_receipt')))} ใบรับรองแทนใบเสร็จ (บช.111)</span>
              <span class="chk-item">{_chk(bool(ev.get('transfer_slip')))} สลิปโอนเงิน</span>
              <span class="chk-item">{_chk(bool(ev.get('wht_50_tawi')))} หนังสือรับรอง 50 ทวิ</span>
            </div>
          </div>
          {f'<div style="font-size:9pt; margin-bottom:8px;"><strong>หมายเหตุ:</strong> {_esc(doc.get("note"))}</div>' if doc.get('note') else ''}
          <div class="spacer"></div>
          <div class="sig-row">
            <div class="sig-col">
              <div class="sig-line">&nbsp;</div>
              <div class="text-bold">( {_esc(creator_name)} )</div>
              <div>ผู้จัดทำ</div>
              <div>วันที่ ....... / ....... / ...........</div>
            </div>
            <div class="sig-col">
              <div class="sig-line">&nbsp;</div>
              <div class="text-bold">( ................................................ )</div>
              <div>ผู้ตรวจสอบ / ผู้จ่ายเงิน</div>
              <div>วันที่ ....... / ....... / ...........</div>
            </div>
            <div class="sig-col">
              <div class="sig-line">&nbsp;</div>
              <div class="text-bold">( {_esc(approver_default)} )</div>
              <div>ผู้อนุมัติจ่าย</div>
              <div>วันที่ ....... / ....... / ...........</div>
            </div>
          </div>
        </div>
        """

    elif doc_type == "SR":
        batch_no = doc.get("petty_cash_batch_no") or "-"
        extra_meta = f"<div><strong>อ้างอิงใบเบิกเงินสดย่อย:</strong> {_esc(batch_no)}</div>"
        rows_html = []
        for idx, it in enumerate(items, start=1):
            desc = _esc(it.get("description") or "")
            loc = (it.get("location_vendor") or "").strip()
            if loc:
                desc += f" ({_esc(loc)})"
            rows_html.append(
                f"""
                <tr>
                  <td class="text-center">{idx}</td>
                  <td class="text-center">{_esc(_fmt_date(it.get('item_date') or doc.get('doc_date')))}</td>
                  <td>{desc}</td>
                  <td class="text-right text-bold">{_fmt_money(it.get('amount'))}</td>
                  <td>{_esc(it.get('reason_no_receipt') or 'ไม่มีใบเสร็จรับเงิน')}</td>
                </tr>
                """
            )
        while len(rows_html) < 4:
            rows_html.append(f'<tr><td class="text-center">{len(rows_html)+1}</td><td style="height:24px;"></td><td></td><td></td><td></td></tr>')

        body_html = f"""
        <div class="page">
          {_header_html(shop, 'ใบรับรองแทนใบเสร็จรับเงิน (บช.111)', 'CERTIFICATE IN LIEU OF RECEIPT' + _status_suffix(status), 'เลขที่เอกสาร', doc_no, 'วันที่', doc_date_str, extra_meta)}
          <div class="info-box">
            <div class="info-grid">
              <div class="info-row"><span class="lbl">ข้าพเจ้า (ผู้เบิกจ่าย):</span> {_esc(doc.get('counterparty_name') or '................................................')}</div>
              <div class="info-row"><span class="lbl">ตำแหน่ง:</span> {_esc(doc.get('counterparty_position') or 'พนักงาน')}</div>
            </div>
            <div style="margin-top:4px;">
              ขอรับรองว่า ข้าพเจ้าได้จ่ายเงินตามรายการด้านล่างนี้ไปจริง <strong>เพื่อกิจการของ {_esc(shop['name'])} โดยแท้</strong> และไม่อาจเรียกใบเสร็จรับเงินจากผู้รับเงินได้ตามเหตุผลที่ระบุไว้
            </div>
          </div>
          <table>
            <thead>
              <tr>
                <th style="width:7%;">ลำดับ</th>
                <th style="width:13%;">วัน/เดือน/ปี</th>
                <th style="width:35%;">รายละเอียดรายจ่าย (ระบุสินค้า/บริการ และสถานที่จ่าย)</th>
                <th style="width:14%;">จำนวนเงิน (บ.)</th>
                <th style="width:31%;">เหตุผลที่ไม่มีใบเสร็จรับเงิน</th>
              </tr>
            </thead>
            <tbody>{''.join(rows_html)}</tbody>
          </table>
          <div class="summary-split">
            <div class="summary-left">
              <div><span class="lbl">รวมจำนวนเงิน (ตัวอักษร):</span> <span class="text-bold">{_esc(thai_baht_text(doc.get('net_amount')))}</span></div>
              <div style="margin-top:5px;"><strong>หมายเหตุ:</strong> {_esc(doc.get('note') or '-')}</div>
            </div>
            <div class="summary-right">
              <div class="sum-line sum-total" style="border-top:none; margin-top:0;">
                <span>รวมยอดรับรองทั้งสิ้น:</span><span>฿{_fmt_money(doc.get('net_amount'))}</span>
              </div>
            </div>
          </div>
          <div class="spacer"></div>
          <div class="sig-row">
            <div class="sig-col">
              <div class="sig-line">&nbsp;</div>
              <div class="text-bold">( {_esc(doc.get('counterparty_name') or '................................................')} )</div>
              <div>ผู้จ่ายเงิน / ผู้ขอเบิกรับรองรายการ</div>
              <div>วันที่ ....... / ....... / ...........</div>
            </div>
            <div class="sig-col">
              <div class="sig-line">&nbsp;</div>
              <div class="text-bold">( {_esc(approver_default)} )</div>
              <div>ผู้อนุมัติจ่าย</div>
              <div>วันที่ ....... / ....... / ...........</div>
            </div>
          </div>
        </div>
        """

    elif doc_type == "PC":
        limit = float(settings_map.get("petty_cash_limit") or 1000.0)
        max_tx = float(settings_map.get("petty_cash_max_per_tx") or 1000.0)
        spent = float(doc.get("net_amount") or 0.0)
        remaining_calc = max(0.0, limit - spent)
        cash_counted = doc.get("cash_counted_in_box")
        cash_counted_val = float(cash_counted) if cash_counted is not None else remaining_calc
        p_start = _fmt_date(doc.get("period_start") or doc.get("doc_date"))
        p_end = _fmt_date(doc.get("period_end") or doc.get("doc_date"))
        extra_meta = f"<div><strong>งวดวันที่:</strong> {_esc(p_start)} – {_esc(p_end)}</div>"

        rows_html = []
        for idx, it in enumerate(items, start=1):
            rows_html.append(
                f"""
                <tr>
                  <td class="text-center">{idx}</td>
                  <td class="text-center">{_esc(_fmt_date(it.get('item_date')))}</td>
                  <td class="text-center">{_esc(it.get('note') or '-')}</td>
                  <td>{_esc(it.get('description'))}</td>
                  <td class="text-center">{_esc(it.get('location_vendor') or '-')}</td>
                  <td class="text-center">{_esc(it.get('reason_no_receipt') or 'บช.111')}</td>
                  <td class="text-right">{_fmt_money(it.get('net_amount'))}</td>
                </tr>
                """
            )
        rows_html.append(
            f"""
            <tr class="text-bold">
              <td colspan="6" class="text-right">รวมยอดเบิกจ่ายจริงในรอบนี้ (ขอเบิกชดเชยกลับเข้ากล่องเงินสดย่อย):</td>
              <td class="text-right">{_fmt_money(spent)}</td>
            </tr>
            """
        )

        body_html = f"""
        <div class="page">
          {_header_html(shop, 'ใบสรุปเบิกชดเชยเงินสดย่อย', 'PETTY CASH REPLENISHMENT SUMMARY' + _status_suffix(status), 'เลขที่รอบเบิก', doc_no, 'วันที่สรุป', doc_date_str, extra_meta)}
          <div class="info-box">
            <div class="info-grid">
              <div class="info-row"><span class="lbl">ผู้รักษาเงินสดย่อย:</span> {_esc(doc.get('counterparty_name') or settings_map.get('petty_cash_custodian_name') or '................................................')}</div>
              <div class="info-row"><span class="lbl">เพดานจ่ายสูงสุดต่อครั้ง:</span> {_fmt_money(max_tx)} บาท</div>
              <div class="info-row"><span class="lbl">วงเงินสดย่อยต่อรอบ:</span> {_fmt_money(limit)} บาท</div>
              <div class="info-row"><span class="lbl">วิธีเบิกชดเชย:</span> เติมเงินกลับให้เต็มวงเงิน {_fmt_money(limit)} บาท</div>
            </div>
          </div>
          <div class="kpi-strip">
            <div class="kpi-box"><div class="k-lbl">วงเงินสดย่อยตั้งต้น</div><div class="k-val">{_fmt_money(limit)} ฿</div></div>
            <div class="kpi-box"><div class="k-lbl">จ่ายออกจริงในรอบนี้</div><div class="k-val">{_fmt_money(spent)} ฿</div></div>
            <div class="kpi-box"><div class="k-lbl">เงินสดคงเหลือ / ขอเบิกชดเชย</div><div class="k-val" style="font-size:10.2pt;">เหลือ {_fmt_money(remaining_calc)} | ชดเชย {_fmt_money(spent)} ฿</div></div>
          </div>
          <table>
            <thead>
              <tr>
                <th style="width:6%;">ลำดับ</th>
                <th style="width:12%;">วันที่</th>
                <th style="width:15%;">เลขที่อ้างอิง</th>
                <th style="width:31%;">รายการค่าใช้จ่าย</th>
                <th style="width:13%;">ผู้เบิก</th>
                <th style="width:11%;">หลักฐาน</th>
                <th style="width:12%;">จำนวนเงิน</th>
              </tr>
            </thead>
            <tbody>{''.join(rows_html)}</tbody>
          </table>
          <div class="info-box">
            <div><span class="lbl">ยอดขอเบิกชดเชย (ตัวอักษร):</span> <span class="text-bold">{_esc(thai_baht_text(spent))}</span></div>
            <div style="margin-top:4px;"><span class="lbl">ตรวจนับเงินสดคงเหลือจริงในกล่อง:</span> เงินสดนับได้จริง <strong>{_fmt_money(cash_counted_val)} บาท</strong> + เอกสารแนบ <strong>{_fmt_money(spent)} บาท</strong> = <strong>{_fmt_money(cash_counted_val + spent)} บาท</strong></div>
          </div>
          <div class="spacer"></div>
          <div class="sig-row">
            <div class="sig-col">
              <div class="sig-line">&nbsp;</div>
              <div class="text-bold">( {_esc(doc.get('counterparty_name') or '................................................')} )</div>
              <div>ผู้รักษาเงินสดย่อย / ผู้ขอเบิกชดเชย</div>
              <div>วันที่ ....... / ....... / ...........</div>
            </div>
            <div class="sig-col">
              <div class="sig-line">&nbsp;</div>
              <div class="text-bold">( ................................................ )</div>
              <div>ผู้ตรวจนับเงินสดและหลักฐาน</div>
              <div>วันที่ ....... / ....... / ...........</div>
            </div>
            <div class="sig-col">
              <div class="sig-line">&nbsp;</div>
              <div class="text-bold">( {_esc(approver_default)} )</div>
              <div>ผู้อนุมัติจ่ายชดเชย</div>
              <div>วันที่ ....... / ....... / ...........</div>
            </div>
          </div>
        </div>
        """

    att_html = ""
    if doc.get("include_attachments_pdf", 1) and attachments:
        att_html = _attachments_pages_html(doc_no, doc_date_str, attachments)

    full_html = f"""<!DOCTYPE html><html lang="th"><head><meta charset="UTF-8"><style>{_base_css()}</style></head><body>{body_html}{att_html}</body></html>"""
    return HTML(string=full_html).write_pdf()


def render_reconciliation_pdf(rec: dict[str, Any], shop: dict[str, str], settings_map: dict[str, str]) -> bytes:
    """Render Collection & Bank Reconciliation Report (B&W A4 PDF)."""
    pos_cash = float(rec.get("pos_cash_total") or 0)
    pos_qr = float(rec.get("pos_qr_total") or 0)
    pos_tr = float(rec.get("pos_transfer_total") or 0)
    pos_total_in = pos_cash + pos_qr + pos_tr

    bank_cash = float(rec.get("bank_cash_deposited") or 0)
    bank_qr = float(rec.get("bank_qr_statement") or 0)
    bank_tr = float(rec.get("bank_transfer_statement") or 0)
    bank_total_in = bank_cash + bank_qr + bank_tr

    diff_cash = bank_cash - pos_cash
    diff_qr = bank_qr - pos_qr
    diff_tr = bank_tr - pos_tr
    diff_total = bank_total_in - pos_total_in

    pos_bv = float(rec.get("pos_before_vat") or 0)
    pos_vat = float(rec.get("pos_vat_amount") or 0)
    pos_sales = float(rec.get("pos_total_sales") or 0)

    pp30_bv = float(rec.get("pp30_before_vat") or 0)
    pp30_vat = float(rec.get("pp30_vat_amount") or 0)
    pp30_sales = float(rec.get("pp30_total_sales") or 0)

    diff_bv = pp30_bv - pos_bv
    diff_vat = pp30_vat - pos_vat
    diff_sales = pp30_sales - pos_sales

    period_label = "ประจำวัน" if (rec.get("period_type") or "").upper() == "DAILY" else "ประจำเดือน"
    period_range = f"{_fmt_date(rec.get('start_date'))} – {_fmt_date(rec.get('end_date'))}"
    extra_meta = f"<div><strong>งวดข้อมูล:</strong> {_esc(period_range)}</div>"
    approver_default = settings_map.get("default_approver_name") or "................................................"

    html_doc = f"""<!DOCTYPE html><html lang="th"><head><meta charset="UTF-8"><style>{_base_css()}</style></head><body>
    <div class="page">
      {_header_html(shop, f'ใบสรุปกระทบยอดรับเงิน{period_label}', 'COLLECTION & BANK RECONCILIATION REPORT' + _status_suffix(rec.get('status', 'DRAFT')), 'เลขที่รายงาน', rec.get('report_no', '-'), 'วันที่จัดทำ', _fmt_date(rec.get('created_at') or date.today()), extra_meta)}
      <div class="kpi-strip">
        <div class="kpi-box"><div class="k-lbl">ยอดรับเงินรวมในระบบ POS</div><div class="k-val">{_fmt_money(pos_total_in)} ฿</div></div>
        <div class="kpi-box"><div class="k-lbl">ยอดเงินเข้าบัญชี / นำฝากจริง</div><div class="k-val">{_fmt_money(bank_total_in)} ฿</div></div>
        <div class="kpi-box"><div class="k-lbl">ผลต่างสุทธิ</div><div class="k-val">{diff_total:+,.2f} ฿</div></div>
      </div>

      <div style="font-weight:700; margin-bottom:5px;">1. เปรียบเทียบยอดรับชำระเงินแยกช่องทาง (POS เทียบ Statement ธนาคาร)</div>
      <table>
        <thead>
          <tr>
            <th style="width:26%;">ช่องทางรับเงิน</th>
            <th style="width:16%;">ยอดระบบ POS (บ.)</th>
            <th style="width:16%;">Statement / นำฝาก (บ.)</th>
            <th style="width:13%;">ผลต่าง</th>
            <th style="width:29%;">สาเหตุ / หมายเหตุ</th>
          </tr>
        </thead>
        <tbody>
          <tr>
            <td class="text-bold">1. เงินสดหน้าร้าน + รับชำระหนี้สด</td>
            <td class="text-right">{_fmt_money(pos_cash)}</td>
            <td class="text-right">{_fmt_money(bank_cash)}</td>
            <td class="text-right text-bold">{diff_cash:+,.2f}</td>
            <td>{_esc(rec.get('cash_note') or ('ตรงกัน' if abs(diff_cash) < 0.01 else '-'))}</td>
          </tr>
          <tr>
            <td class="text-bold">2. QR PromptPay บัญชีบริษัท</td>
            <td class="text-right">{_fmt_money(pos_qr)}</td>
            <td class="text-right">{_fmt_money(bank_qr)}</td>
            <td class="text-right text-bold">{diff_qr:+,.2f}</td>
            <td>{_esc(rec.get('qr_note') or ('ตรงกัน' if abs(diff_qr) < 0.01 else '-'))}</td>
          </tr>
          <tr>
            <td class="text-bold">3. โอนบัญชี / รับชำระหนี้โอน</td>
            <td class="text-right">{_fmt_money(pos_tr)}</td>
            <td class="text-right">{_fmt_money(bank_tr)}</td>
            <td class="text-right text-bold">{diff_tr:+,.2f}</td>
            <td>{_esc(rec.get('transfer_note') or ('ตรงกัน' if abs(diff_tr) < 0.01 else '-'))}</td>
          </tr>
          <tr class="text-bold">
            <td>รวมยอดรับเงินทั้งหมด</td>
            <td class="text-right">{_fmt_money(pos_total_in)}</td>
            <td class="text-right">{_fmt_money(bank_total_in)}</td>
            <td class="text-right">{diff_total:+,.2f}</td>
            <td>{'ตรงกันครบถ้วน' if abs(diff_total) < 0.01 else 'มีผลต่างรอตรวจสอบ'}</td>
          </tr>
        </tbody>
      </table>
      <div style="font-size:8.8pt; margin-bottom:10px;">
        <strong>หมายเหตุยอดขายเชื่อ (ยังไม่รับเงินสด/โอน):</strong> {_fmt_money(rec.get('pos_credit_sale_total'))} บาท (ฐานข้อมูล: {_esc(rec.get('source_db'))})
      </div>

      <div style="font-weight:700; margin:6px 0 5px;">2. กระทบยอดขายเพื่อยื่นภาษีขาย (POS เทียบ รายงาน ภ.พ.30)</div>
      <table>
        <thead>
          <tr>
            <th style="width:42%;">รายการกระทบยอดภาษีขาย</th>
            <th style="width:18%;">มูลค่าก่อน VAT</th>
            <th style="width:15%;">VAT 7%</th>
            <th style="width:25%;">ยอดรวมทั้งสิ้น / หมายเหตุ</th>
          </tr>
        </thead>
        <tbody>
          <tr>
            <td>ยอดขายรวมจากระบบ POS (หลังหักยกเลิก)</td>
            <td class="text-right">{_fmt_money(pos_bv)}</td>
            <td class="text-right">{_fmt_money(pos_vat)}</td>
            <td class="text-right text-bold">{_fmt_money(pos_sales)}</td>
          </tr>
          <tr>
            <td>ยอดขายตามรายงานภาษีขาย (ภ.พ.30)</td>
            <td class="text-right">{_fmt_money(pp30_bv)}</td>
            <td class="text-right">{_fmt_money(pp30_vat)}</td>
            <td class="text-right text-bold">{_fmt_money(pp30_sales)}</td>
          </tr>
          <tr class="text-bold">
            <td>ผลต่างยอดขาย POS กับแบบ ภ.พ.30</td>
            <td class="text-right">{diff_bv:+,.2f}</td>
            <td class="text-right">{diff_vat:+,.2f}</td>
            <td class="text-center">{_esc(rec.get('pp30_note') or ('ตรงกัน 100%' if abs(diff_sales) < 0.01 else f'ต่างกัน {diff_sales:+,.2f} บ.'))}</td>
          </tr>
        </tbody>
      </table>

      <div class="spacer"></div>
      <div class="sig-row">
        <div class="sig-col">
          <div class="sig-line">&nbsp;</div>
          <div class="text-bold">( ................................................ )</div>
          <div>ผู้จัดทำ / กระทบยอด</div>
          <div>วันที่ ....... / ....... / ...........</div>
        </div>
        <div class="sig-col">
          <div class="sig-line">&nbsp;</div>
          <div class="text-bold">( {_esc(approver_default)} )</div>
          <div>ผู้อนุมัติ</div>
          <div>วันที่ ....... / ....... / ...........</div>
        </div>
      </div>
    </div></body></html>
    """
    return HTML(string=html_doc).write_pdf()
