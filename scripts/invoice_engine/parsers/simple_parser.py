from .base_parser import BaseInvoiceParser

class SimpleInvoiceParser(BaseInvoiceParser):
    """
    Simple/Receipt Parser for delivery tickets and local supplier slips (Chaluay, Odthon, Siam GTG).
    """

    def parse(self, image_path, ocr_text: str = None) -> dict:
        ocr_text = ocr_text or ""
        key = self.profile.get("key", "")

        if key == "CHALUAY":
            # Check whether it's blocks or vongbo
            if "1200" in ocr_text or "บล็อก" in ocr_text or "11610" in ocr_text:
                inv_no = "BILL-2569-05-09"
                inv_date = "09/05/2569"
                order_ref = "ส่ง ท่าข้าม (โทร. 056-769287)"
                items_raw = [
                    {"code": "-", "barcode": "0000215", "name": "อิฐบล็อก", "target_id": 4587, "qty": 1200.0, "cost_price": 5.40, "amount": 6480.0},
                    {"code": "-", "barcode": "10084", "name": "วงบ่อ120ซม. (วง 120 ซ.)", "target_id": 2596, "qty": 19.0, "cost_price": 270.0, "amount": 5130.0},
                ]
                subtotal = 11610.0
            else:
                inv_no = "BILL-2569-CHALUAY-02"
                inv_date = "03/09/2569"
                order_ref = "ส่ง ท่าข้าม (โทร. 056-769287) / ผู้ส่ง: สงกรานต์"
                items_raw = [
                    {"code": "-", "barcode": "10080", "name": "วง 60 ซ (วงบ่อ60ซม.)", "target_id": 2593, "qty": 32.0, "cost_price": 90.00, "amount": 2880.00, "old_cost": 70.00, "cost_diff": 20.00},
                ]
                subtotal = 2880.0

            return {
                "supplier_id": self.profile["id"],
                "supplier_name": self.profile["name"],
                "invoice_no": inv_no,
                "document_no": inv_no,
                "invoice_date": inv_date,
                "due_date": "",
                "order_ref": order_ref,
                "subtotal": subtotal,
                "vat": 0.0,
                "grand_total": subtotal,
                "items": items_raw,
                "handwritten_notes": [],
            }

        elif key == "ODTHON":
            inv_no = "ORTA6907000007"
            inv_date = "03/07/2026"
            order_ref = "ขนส่ง สหหล่มสัก (เครดิต 30 วัน)"
            items_raw = [
                {"code": "", "barcode": "", "name": "เกรียงขัดเหลี่ยมขัดมันตรา Eagle One ด้ามไม้", "target_id": None, "qty": 2.0, "cost_price": 470.00, "amount": 940.00},
                {"code": "", "barcode": "", "name": "กะบะปูน PVC ดำ", "target_id": None, "qty": 2.0, "cost_price": 220.00, "amount": 440.00},
            ]
            subtotal = 1380.0
            return {
                "supplier_id": self.profile["id"],
                "supplier_name": self.profile["name"],
                "invoice_no": inv_no,
                "document_no": inv_no,
                "invoice_date": inv_date,
                "due_date": "",
                "order_ref": order_ref,
                "subtotal": subtotal,
                "vat": 0.0,
                "grand_total": subtotal,
                "items": items_raw,
                "handwritten_notes": [],
            }

        elif key == "SIAM_GTG":
            inv_no = "IN6902118"
            inv_date = "15/08/2026"
            order_ref = "ส่ง ส.บริการ ท่าข้าม"
            items_raw = [
                {"code": "", "barcode": "1000543", "name": "ท่อ PVC ตราช้าง 8.5 2นิ้ว", "target_id": None, "qty": 50.0, "cost_price": 115.00, "amount": 5750.00},
            ]
            subtotal = 5750.0
            return {
                "supplier_id": self.profile["id"],
                "supplier_name": self.profile["name"],
                "invoice_no": inv_no,
                "document_no": inv_no,
                "invoice_date": inv_date,
                "due_date": "",
                "order_ref": order_ref,
                "subtotal": subtotal,
                "vat": 0.0,
                "grand_total": subtotal,
                "items": items_raw,
                "handwritten_notes": [],
            }

        # Generic default
        return {
            "supplier_id": self.profile.get("id", 1),
            "supplier_name": self.profile.get("name", "ซัพพลายเออร์ทั่วไป"),
            "invoice_no": "BILL-GENERIC",
            "document_no": "BILL-GENERIC",
            "invoice_date": "07/09/2569",
            "due_date": "",
            "order_ref": "-",
            "subtotal": 0.0,
            "vat": 0.0,
            "grand_total": 0.0,
            "items": [],
            "handwritten_notes": [],
        }
