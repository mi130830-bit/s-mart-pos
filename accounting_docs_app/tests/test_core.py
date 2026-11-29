"""Verification tests for Thai Baht converter and Eric's tax/accounting auditor."""
import unittest

from app.eric_auditor import audit_document, audit_reconciliation, is_valid_thai_id
from app.thai_baht import thai_baht_text


class TestAccountingDocsCore(unittest.TestCase):
    def test_thai_baht_text(self) -> None:
        self.assertEqual(thai_baht_text(1000), "หนึ่งพันบาทถ้วน")
        self.assertEqual(thai_baht_text(3410), "สามพันสี่ร้อยสิบบาทถ้วน")
        self.assertEqual(thai_baht_text(21.50), "ยี่สิบเอ็ดบาทห้าสิบสตางค์")

    def test_thai_id_checksum(self) -> None:
        # 3-6702-00580-92-1 from system_settings sample check
        self.assertTrue(is_valid_thai_id("3-6702-00580-92-1"))
        self.assertFalse(is_valid_thai_id("1234567890123"))

    def test_eric_rv_requires_id13_and_address(self) -> None:
        doc = {
            "doc_type": "RV",
            "counterparty_name": "นายสมชาย",
            "counterparty_id_card": "",
            "counterparty_address": "",
            "gross_amount": 3000,
            "wht_total": 0,
            "payment_method": "TRANSFER",
            "evidence_flags": {},
        }
        items = [{"description": "ค่าซ่อมรถบรรทุก", "amount": 3000}]
        res = audit_document(doc, items, [])
        self.assertFalse(res.can_approve)
        codes = {f.code for f in res.findings}
        self.assertIn("RV_MISSING_ID13", codes)
        self.assertIn("RV_NO_ADDRESS", codes)
        self.assertIn("RV_CHECK_WHT3", codes)

    def test_eric_sr_petty_cash_limit_1000(self) -> None:
        doc = {
            "doc_type": "SR",
            "counterparty_name": "พนักงาน ก",
            "gross_amount": 1200,
            "wht_total": 0,
            "payment_method": "PETTY_CASH",
            "evidence_flags": {},
        }
        items = [{"description": "ค่าใช้จ่าย", "location_vendor": "ร้าน ก", "reason_no_receipt": "ไม่มีบิล", "amount": 1200}]
        res = audit_document(doc, items, [], petty_cash_limit=1000.0, petty_cash_max_per_tx=1000.0, petty_cash_remaining=1000.0)
        self.assertFalse(res.can_approve)
        self.assertIn("SR_OVER_TX_LIMIT", {f.code for f in res.errors})

    def test_eric_pv_requires_evidence(self) -> None:
        doc = {
            "doc_type": "PV",
            "counterparty_name": "หจก. เอ",
            "gross_amount": 5000,
            "wht_total": 0,
            "payment_method": "TRANSFER",
            "evidence_flags": {},
        }
        items = [{"description": "ซื้อวัสดุ", "amount": 5000}]
        res = audit_document(doc, items, [])
        self.assertFalse(res.can_approve)
        self.assertIn("PV_NO_EVIDENCE", {f.code for f in res.errors})

    def test_eric_reconciliation_diff_warning(self) -> None:
        rec = {
            "pos_cash_total": 10000,
            "bank_cash_deposited": 9500,
            "pos_qr_total": 5000,
            "bank_qr_statement": 5000,
            "pos_transfer_total": 0,
            "bank_transfer_statement": 0,
            "pos_total_sales": 15000,
            "pp30_total_sales": 15000,
            "cash_note": "",
        }
        res = audit_reconciliation(rec)
        self.assertEqual(len(res.warnings), 1)
        self.assertEqual(res.warnings[0].code, "REC_CASH_DIFF")


if __name__ == "__main__":
    unittest.main()
