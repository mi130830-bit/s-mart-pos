"""Eric's Automated Thai Tax & Accounting Compliance Checker.

Validates documents against Thai Revenue Code and accounting office rules
before approval or final printing.
"""
from __future__ import annotations

import re
from dataclasses import dataclass, field
from typing import Any


@dataclass
class AuditFinding:
    level: str  # "ERROR" (blocks approval) | "WARNING" (advisory) | "PASS"
    code: str
    message: str


@dataclass
class AuditResult:
    findings: list[AuditFinding] = field(default_factory=list)

    @property
    def errors(self) -> list[AuditFinding]:
        return [f for f in self.findings if f.level == "ERROR"]

    @property
    def warnings(self) -> list[AuditFinding]:
        return [f for f in self.findings if f.level == "WARNING"]

    @property
    def can_approve(self) -> bool:
        return len(self.errors) == 0

    def to_dict(self) -> dict[str, Any]:
        return {
            "can_approve": self.can_approve,
            "error_count": len(self.errors),
            "warning_count": len(self.warnings),
            "findings": [
                {"level": f.level, "code": f.code, "message": f.message}
                for f in self.findings
            ],
        }


def is_valid_thai_id(raw_id: str | None) -> bool:
    """Validate 13-digit Thai national ID / tax ID checksum (mod 11)."""
    digits = re.sub(r"\D", "", raw_id or "")
    if len(digits) != 13:
        return False
    # Company tax IDs starting with 0 also follow mod-11 check digit
    total = sum(int(digits[i]) * (13 - i) for i in range(12))
    check = (11 - (total % 11)) % 10
    return check == int(digits[12])


_SERVICE_KEYWORDS = (
    "ซ่อม", "จ้าง", "บริการ", "ค่าแรง", "ขนส่ง", "ติดตั้ง", "เชื่อม", "ทำบัญชี",
    "ที่ปรึกษา", "เช่า", "ล้าง", "ตัด", "ทาสี", "เหมา",
)


def audit_document(
    doc: dict[str, Any],
    items: list[dict[str, Any]],
    attachments: list[dict[str, Any]],
    *,
    petty_cash_limit: float = 1000.0,
    petty_cash_max_per_tx: float = 1000.0,
    petty_cash_remaining: float | None = None,
) -> AuditResult:
    """Run Eric's tax & accounting checks on a document."""
    result = AuditResult()
    doc_type = (doc.get("doc_type") or "").upper()
    gross = float(doc.get("gross_amount") or 0)
    wht_total = float(doc.get("wht_total") or 0)
    pay_method = (doc.get("payment_method") or "").upper()
    evidence = doc.get("evidence_flags") or {}
    id_card = re.sub(r"\D", "", doc.get("counterparty_id_card") or "")

    if not items:
        result.findings.append(AuditFinding("ERROR", "NO_ITEMS", "ยังไม่มีรายการสินค้า/ค่าใช้จ่ายในเอกสาร"))
    if gross <= 0 and doc_type != "PC":
        result.findings.append(AuditFinding("ERROR", "ZERO_AMOUNT", "ยอดเงินรวมต้องมากกว่า 0.00 บาท"))

    # --- 1. ใบสำคัญรับเงิน (Receipt Voucher: RV) ---
    if doc_type == "RV":
        if not (doc.get("counterparty_name") or "").strip():
            result.findings.append(AuditFinding("ERROR", "RV_NO_PAYEE", "ต้องระบุชื่อ-นามสกุลผู้รับเงิน"))
        if len(id_card) != 13:
            result.findings.append(
                AuditFinding("ERROR", "RV_MISSING_ID13", "ใบสำคัญรับเงินต้องระบุเลขบัตรประชาชน 13 หลักของผู้รับเงิน")
            )
        elif not is_valid_thai_id(id_card):
            result.findings.append(
                AuditFinding("WARNING", "RV_ID_CHECKSUM", "เลขบัตรประชาชน 13 หลักไม่ผ่านหลักตรวจสอบ (Checksum) กรุณาทวนตัวเลข")
            )
        if not (doc.get("counterparty_address") or "").strip():
            result.findings.append(
                AuditFinding("ERROR", "RV_NO_ADDRESS", "ต้องระบุที่อยู่ตามบัตรประชาชนของผู้รับเงิน")
            )
        if pay_method == "TRANSFER" and not (doc.get("slip_ref_no") or "").strip() and not attachments:
            result.findings.append(
                AuditFinding("WARNING", "RV_NO_SLIP_REF", "จ่ายแบบโอนเงิน ควรระบุเลขอ้างอิงสลิปหรือแนบรูปสลิปโอน")
            )
        if not evidence.get("id_card_copy"):
            result.findings.append(
                AuditFinding("WARNING", "RV_NEED_ID_COPY", "อย่าลืมแนบสำเนาบัตรประชาชนพร้อมลายเซ็นรับรองสำเนาถูกต้องของผู้รับเงิน")
            )
        # Check WHT ภ.ง.ด.3 for services >= 1,000 baht
        desc_all = " ".join((it.get("description") or "") for it in items)
        if gross >= 1000 and wht_total == 0 and any(kw in desc_all for kw in _SERVICE_KEYWORDS):
            result.findings.append(
                AuditFinding(
                    "WARNING",
                    "RV_CHECK_WHT3",
                    "รายการเข้าข่ายค่าบริการ/ค่าจ้าง/ค่าเช่าตั้งแต่ 1,000 บาทขึ้นไป กรุณาตรวจสอบว่าต้องหัก ณ ที่จ่าย (ภ.ง.ด.3) หรือไม่",
                )
            )
        if wht_total > 0 and not evidence.get("wht_50_tawi"):
            result.findings.append(
                AuditFinding("WARNING", "RV_NEED_50TAWI", "มีการหัก ณ ที่จ่าย — อย่าลืมออกหนังสือรับรอง 50 ทวิ และยื่น ภ.ง.ด.3 ภายในวันที่ 7 ของเดือนถัดไป")
            )

    # --- 2. ใบรับรองแทนใบเสร็จรับเงิน (บช.111: SR) ---
    elif doc_type == "SR":
        if not (doc.get("counterparty_name") or "").strip():
            result.findings.append(AuditFinding("ERROR", "SR_NO_CLAIMANT", "ต้องระบุชื่อผู้เบิกจ่าย/ผู้รับรองรายการ"))
        for idx, it in enumerate(items, start=1):
            if not (it.get("reason_no_receipt") or "").strip():
                result.findings.append(
                    AuditFinding("ERROR", "SR_NO_REASON", f"รายการที่ {idx}: ต้องระบุเหตุผลที่ไม่อาจเรียกใบเสร็จรับเงินได้")
                )
            if not (it.get("location_vendor") or "").strip():
                result.findings.append(
                    AuditFinding("WARNING", "SR_NO_VENDOR_LOC", f"รายการที่ {idx}: แนะนำให้ระบุชื่อร้าน/สถานที่ที่จ่าย (ตามแนวทาง ม.65 ตรี (18))")
                )
        if pay_method == "PETTY_CASH":
            if gross > petty_cash_max_per_tx:
                result.findings.append(
                    AuditFinding(
                        "ERROR",
                        "SR_OVER_TX_LIMIT",
                        f"ยอดเบิก {gross:,.2f} บาท เกินเพดานเงินสดย่อยต่อครั้ง ({petty_cash_max_per_tx:,.2f} บาท) — กรุณาออกเป็นใบสำคัญรับเงิน (RV) แทน",
                    )
                )
            if petty_cash_remaining is not None and gross > petty_cash_remaining:
                result.findings.append(
                    AuditFinding(
                        "WARNING",
                        "SR_OVER_REMAINING",
                        f"ยอดจ่าย {gross:,.2f} บาท เกินเงินสดย่อยคงเหลือปัจจุบัน ({petty_cash_remaining:,.2f} บาท) — ควรสรุปเบิกชดเชยเงินสดย่อยก่อน",
                    )
                )
        elif gross > 1000:
            result.findings.append(
                AuditFinding(
                    "WARNING",
                    "SR_HIGH_AMOUNT",
                    "ยอดเกิน 1,000 บาท ไม่ควรใช้ บช.111 เดี่ยวๆ — แนะนำให้ออกใบสำคัญรับเงิน (RV) พร้อมบัตรประชาชนผู้รับเงิน",
                )
            )

    # --- 3. ใบสรุปเบิกชดเชยเงินสดย่อย (Petty Cash Summary: PC) ---
    elif doc_type == "PC":
        if gross <= 0:
            result.findings.append(AuditFinding("ERROR", "PC_EMPTY", "รอบเบิกชดเชยต้องมีรายการเบิกจ่ายอย่างน้อย 1 รายการ"))
        if gross > petty_cash_limit:
            result.findings.append(
                AuditFinding(
                    "ERROR",
                    "PC_OVER_FUND",
                    f"ยอดเบิกชดเชย {gross:,.2f} บาท เกินวงเงินสดย่อยต่อรอบ ({petty_cash_limit:,.2f} บาท)",
                )
            )
        if not (doc.get("counterparty_name") or "").strip():
            result.findings.append(
                AuditFinding("WARNING", "PC_NO_CUSTODIAN", "ยังไม่ได้ระบุชื่อผู้รักษาเงินสดย่อย (สามารถเพิ่มรายชื่อภายหลังได้เมื่อได้บัตร ปชช. ครบ)")
            )

    # --- 4. ใบสำคัญจ่าย (Payment Voucher: PV) ---
    elif doc_type == "PV":
        if not (doc.get("counterparty_name") or "").strip():
            result.findings.append(AuditFinding("ERROR", "PV_NO_VENDOR", "ต้องระบุชื่อผู้ขาย/เจ้าหนี้"))
        has_any_evidence = any(
            bool(evidence.get(k))
            for k in ("tax_invoice", "receipt_voucher", "substitute_receipt", "transfer_slip", "wht_50_tawi")
        )
        if not has_any_evidence:
            result.findings.append(
                AuditFinding("ERROR", "PV_NO_EVIDENCE", "กรุณาติ๊กเลือกหลักฐานประกอบแนบอย่างน้อย 1 ประเภท (เช่น ใบกำกับภาษี / สลิปโอน)")
            )
        if evidence.get("tax_invoice"):
            result.findings.append(
                AuditFinding("PASS", "PV_TAX_INV_ORIG", "โปรดเก็บ 'ต้นฉบับใบกำกับภาษีซื้อตัวจริง' แม็กแนบหลังใบสำคัญจ่ายเพื่อเคลมภาษีซื้อ ภ.พ.30")
            )
        if pay_method == "TRANSFER" and not (doc.get("slip_ref_no") or "").strip() and not attachments:
            result.findings.append(
                AuditFinding("WARNING", "PV_NO_SLIP", "จ่ายโอนบัญชีบริษัท ควรกรอกเลขอ้างอิงสลิปหรือแนบรูปสลิป")
            )

    if not result.errors and not result.warnings:
        result.findings.append(AuditFinding("PASS", "ERIC_OK", "คุณแอริคตรวจแล้ว: เอกสารครบถ้วนถูกต้องตามเกณฑ์บัญชีและภาษี"))
    return result


def audit_reconciliation(rec: dict[str, Any]) -> AuditResult:
    """Run Eric's reconciliation checks on POS vs Bank Statement vs PP30."""
    result = AuditResult()
    cash_diff = float(rec.get("bank_cash_deposited") or 0) - float(rec.get("pos_cash_total") or 0)
    qr_diff = float(rec.get("bank_qr_statement") or 0) - float(rec.get("pos_qr_total") or 0)
    tr_diff = float(rec.get("bank_transfer_statement") or 0) - float(rec.get("pos_transfer_total") or 0)
    pp30_diff = float(rec.get("pp30_total_sales") or 0) - float(rec.get("pos_total_sales") or 0)

    if abs(cash_diff) > 0.01 and not (rec.get("cash_note") or "").strip():
        result.findings.append(
            AuditFinding("WARNING", "REC_CASH_DIFF", f"เงินสดหน้าร้านมีผลต่าง {cash_diff:+,.2f} บ. กรุณาระบุสาเหตุ (เช่น เงินสดรอฝาก / เงินทอน)")
        )
    if abs(qr_diff) > 0.01 and not (rec.get("qr_note") or "").strip():
        result.findings.append(
            AuditFinding("WARNING", "REC_QR_DIFF", f"QR PromptPay มีผลต่าง {qr_diff:+,.2f} บ. กรุณาตรวจสอบรายการตัดรอบหลังเที่ยงคืนหรือระบุหมายเหตุ")
        )
    if abs(tr_diff) > 0.01 and not (rec.get("transfer_note") or "").strip():
        result.findings.append(
            AuditFinding("WARNING", "REC_TR_DIFF", f"ยอดโอน/รับชำระหนี้มีผลต่าง {tr_diff:+,.2f} บ. กรุณาระบุสาเหตุ")
        )
    if abs(pp30_diff) > 0.01 and not (rec.get("pp30_note") or "").strip():
        result.findings.append(
            AuditFinding("WARNING", "REC_PP30_DIFF", f"ยอดขาย POS กับแบบ ภ.พ.30 ต่างกัน {pp30_diff:+,.2f} บ. กรุณาอธิบายความต่างก่อนส่ง สนง.บัญชี")
        )

    if not result.findings:
        result.findings.append(AuditFinding("PASS", "REC_MATCHED", "คุณแอริคตรวจแล้ว: ยอด POS ตรงกับ Statement ธนาคารและ ภ.พ.30 ครบถ้วน"))
    return result
