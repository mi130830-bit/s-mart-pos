"""Standalone Accounting AI Extractor (Bill / Slip / Text -> Structured Voucher Draft)."""
from __future__ import annotations

import json
import re
from datetime import date
from typing import Any

from google import genai
from google.genai import types

from .config import settings

_SYSTEM_PROMPT = """คุณคือ AI ผู้ช่วยบัญชีของ "บริษัท ส.บริการ ท่าข้าม จำกัด" (ร้านวัสดุก่อสร้าง)
หน้าที่ของคุณคืออ่านรูปภาพบิลเงินสด, ใบเสร็จ, สลิปโอนเงิน หรือข้อความรายการจ่าย แล้วแยกข้อมูลออกมาเป็น JSON ตามมาตรฐานบัญชีไทยอย่างแม่นยำ

กติกาการเลือก doc_type:
- "PV" (ใบสำคัญจ่าย): เมื่อผู้ขายเป็นนิติบุคคล/หจก./บริษัท หรือมี "ใบกำกับภาษี" / "บิลที่มี VAT" ชัดเจน
- "RV" (ใบสำคัญรับเงิน): เมื่อจ่ายเงินให้บุคคลธรรมดา/ช่าง/ร้านค้าไม่มีบิล และยอดรวม > 1,000 บาท หรือเป็นค่าบริการ/ค่าจ้าง/ค่าเช่าที่อาจต้องหัก ภ.ง.ด.3 หรือมีเลขบัตรประชาชน
- "SR" (ใบรับรองแทนใบเสร็จ บช.111): เมื่อจ่ายรายจ่ายเบ็ดเตล็ด/จุกจิก ยอดรวม <= 1,000 บาท และไม่มีใบเสร็จสมบูรณ์ (เช่น ปะยาง น้ำแข็ง ค่าน้ำ ค่าจ้างขนของย่อย)

ตอบกลับเป็น JSON เท่านั้น ห้ามใส่ markdown fence รูปแบบดังนี้:
{
  "doc_type": "RV" | "PV" | "SR",
  "doc_date": "YYYY-MM-DD",
  "counterparty_name": "ชื่อผู้ขาย/ผู้รับเงิน (ถ้าไม่ทราบใส่ค่าว่าง)",
  "counterparty_id_card": "เลขบัตร ปชช. หรือเลขผู้เสียภาษี 13 หลัก ถ้าเห็นในรูป",
  "counterparty_address": "ที่อยู่ผู้รับเงิน/ผู้ขาย ถ้าเห็น",
  "payment_method": "CASH" | "TRANSFER" | "PETTY_CASH",
  "bank_name": "ชื่อธนาคาร ถ้าเป็นสลิปโอน",
  "slip_ref_no": "เลขอ้างอิงสลิป ถ้าเห็น",
  "attachment_label": "สลิปโอนเงิน" | "บิลเงินสด" | "ใบกำกับภาษี" | "ภาพถ่ายหน้างาน",
  "items": [
    {
      "description": "รายละเอียดรายการ",
      "location_vendor": "ชื่อร้าน/สถานที่จ่าย",
      "reason_no_receipt": "เหตุผลที่ไม่มีใบเสร็จ (เฉพาะกรณี SR หรือบิลไม่สมบูรณ์)",
      "amount": 0.00,
      "wht_rate": 0.0
    }
  ],
  "eric_advice": "คำแนะนำสั้นๆ จากมุมมองนักบัญชี เช่น ต้องขอสำเนาบัตร ปชช. เพิ่ม หรือควรหัก ภ.ง.ด.3 3%"
}
"""


def _extract_json(text: str) -> dict[str, Any]:
    cleaned = text.strip()
    cleaned = re.sub(r"^```(?:json)?\s*", "", cleaned)
    cleaned = re.sub(r"\s*```$", "", cleaned)
    m = re.search(r"\{.*\}", cleaned, flags=re.DOTALL)
    if m:
        cleaned = m.group(0)
    data = json.loads(cleaned)
    if not isinstance(data, dict):
        raise ValueError("Invalid JSON object from AI")
    return data


def _normalize_ai_payload(data: dict[str, Any]) -> dict[str, Any]:
    today_iso = date.today().isoformat()
    doc_type = str(data.get("doc_type") or "SR").upper()
    if doc_type not in ("RV", "PV", "SR"):
        doc_type = "SR"
    doc_date = str(data.get("doc_date") or today_iso)[:10]
    if not re.match(r"^\d{4}-\d{2}-\d{2}$", doc_date):
        doc_date = today_iso

    pay_method = str(data.get("payment_method") or ("PETTY_CASH" if doc_type == "SR" else "TRANSFER")).upper()
    if pay_method not in ("CASH", "TRANSFER", "PETTY_CASH", "CHEQUE"):
        pay_method = "TRANSFER"

    items_raw = data.get("items") or []
    items: list[dict[str, Any]] = []
    for it in items_raw:
        if not isinstance(it, dict):
            continue
        amt = float(it.get("amount") or 0)
        if amt <= 0:
            continue
        items.append(
            {
                "description": str(it.get("description") or "ค่าใช้จ่าย"),
                "location_vendor": str(it.get("location_vendor") or ""),
                "reason_no_receipt": str(it.get("reason_no_receipt") or ("ร้านค้ารายย่อยไม่มีใบเสร็จรับเงิน" if doc_type == "SR" else "")),
                "amount": round(amt, 2),
                "wht_rate": round(float(it.get("wht_rate") or 0), 2),
            }
        )

    return {
        "doc_type": doc_type,
        "doc_date": doc_date,
        "counterparty_name": str(data.get("counterparty_name") or ""),
        "counterparty_id_card": str(data.get("counterparty_id_card") or ""),
        "counterparty_address": str(data.get("counterparty_address") or ""),
        "payment_method": pay_method,
        "bank_name": str(data.get("bank_name") or ""),
        "slip_ref_no": str(data.get("slip_ref_no") or ""),
        "attachment_label": str(data.get("attachment_label") or "หลักฐานแนบ"),
        "items": items,
        "eric_advice": str(data.get("eric_advice") or ""),
    }


def _heuristic_fallback(caption_or_text: str) -> dict[str, Any]:
    """Deterministic fallback when AI API is unavailable or quota-limited."""
    text = (caption_or_text or "").strip()
    nums = [float(x.replace(",", "")) for x in re.findall(r"\b\d{1,3}(?:,\d{3})*(?:\.\d{1,2})?\b", text)]
    amount = max(nums) if nums else 0.0
    is_tax_inv = any(k in text for k in ("ใบกำกับภาษี", "บริษัท", "หจก", "vat"))
    if is_tax_inv:
        doc_type = "PV"
    elif amount > 1000:
        doc_type = "RV"
    else:
        doc_type = "SR"
    return {
        "doc_type": doc_type,
        "doc_date": date.today().isoformat(),
        "counterparty_name": "",
        "counterparty_id_card": "",
        "counterparty_address": "",
        "payment_method": "PETTY_CASH" if doc_type == "SR" and amount <= 1000 else "TRANSFER",
        "bank_name": "",
        "slip_ref_no": "",
        "attachment_label": "บิลเงินสด/หลักฐานแนบ",
        "items": [
            {
                "description": text or "รายจ่ายจากแชท (กรุณาระบุรายละเอียด)",
                "location_vendor": "",
                "reason_no_receipt": "ไม่มีใบเสร็จรับเงิน" if doc_type == "SR" else "",
                "amount": round(amount, 2),
                "wht_rate": 0.0,
            }
        ]
        if amount > 0
        else [],
        "eric_advice": "ระบบสกัดข้อมูลเบื้องต้นจากข้อความ กรุณาตรวจสอบยอดเงินและชื่อผู้รับเงินก่อนอนุมัติ",
    }


def extract_expense_with_ai(
    text_prompt: str = "",
    image_bytes: bytes | None = None,
    mime_type: str = "image/jpeg",
) -> dict[str, Any]:
    """Analyze expense text and/or bill/slip photo using Gemini Vision."""
    keys = [k for k in (settings.gemini_api_key, settings.gemini_api_key_backup) if k]
    if not keys:
        return _heuristic_fallback(text_prompt)

    user_text = (
        f"วันที่ปัจจุบัน: {date.today().isoformat()}\n"
        f"ข้อความ/คำอธิบายจากผู้ส่ง: {text_prompt or '(ไม่มีข้อความ — โปรดอ่านจากรูปภาพ)'}\n"
        "กรุณาสกัดข้อมูลเป็น JSON ตามรูปแบบที่กำหนด"
    )

    last_err: Exception | None = None
    for api_key in keys:
        try:
            client = genai.Client(api_key=api_key)
            contents: list[Any] = [user_text]
            if image_bytes:
                contents.append(types.Part.from_bytes(data=image_bytes, mime_type=mime_type))
            resp = client.models.generate_content(
                model=settings.gemini_model,
                contents=contents,
                config=types.GenerateContentConfig(
                    system_instruction=_SYSTEM_PROMPT,
                    temperature=0.1,
                    response_mime_type="application/json",
                ),
            )
            parsed = _extract_json(resp.text or "{}")
            return _normalize_ai_payload(parsed)
        except Exception as exc:
            last_err = exc
            continue

    fallback = _heuristic_fallback(text_prompt)
    if last_err:
        fallback["eric_advice"] = f"AI Vision ชั่วคราวไม่ตอบสนอง ({type(last_err).__name__}) กรุณากรอก/ทวนรายละเอียดเพิ่ม"
    return fallback
