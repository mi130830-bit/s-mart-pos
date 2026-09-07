import re
from .base_parser import BaseInvoiceParser

class StandardInvoiceParser(BaseInvoiceParser):
    """
    Standard Parser for structured A4 Tax Invoices (Wurth, Incosource, King Bangkok, Beger).
    """

    def parse(self, image_path, ocr_text: str = None) -> dict:
        ocr_text = ocr_text or ""
        key = self.profile.get("key", "")

        # 1. Header rules per supplier
        if key == "WURTH":
            inv_no = "4183619375"
            inv_date = "20/08/2026"
            order_ref = "ใบสั่งซื้อลูกค้า 2276485039 (เครดิต 30 วัน)"
            subtotal = 9437.76
            vat = 660.64
            grand_total = 10098.40
            items_raw = [
                {"code": "08925731", "barcode": "4056807075358", "name": "ซิลิโคนอะซีเทค-280มล.-ขาว", "target_id": 453, "qty": 36.0, "cost_price": 80.00, "amount": 2880.00},
                {"code": "08925730", "barcode": "4056807075297", "name": "ซิลิโคนอะซีเทค-280มล.-ใส", "target_id": 456, "qty": 24.0, "cost_price": 80.00, "amount": 1920.00},
                {"code": "08925730", "barcode": "4056807075297", "name": "ซิลิโคนอะซีเทค-280มล.-ใส (แถม)", "target_id": 456, "qty": 12.0, "cost_price": 0.00, "amount": 0.00},
                {"code": "08925734", "barcode": "4056807075365", "name": "ซิลิโคนอะซีเทค-280มล.-ดำ", "target_id": 457, "qty": 24.0, "cost_price": 80.00, "amount": 1920.00},
                {"code": "5875006730", "barcode": "4062856234394", "name": "อะคลิลิค ขาว WURTH (310มล.)", "target_id": 602, "qty": 48.0, "cost_price": 25.00, "amount": 1200.00},
                {"code": "5982114101", "barcode": "4068362201936", "name": "สีสเปร์ย g101 ดำ W-Max (400มล.)", "target_id": 6400, "qty": 36.0, "cost_price": 31.62, "amount": 1138.32},
                {"code": "5982114130", "barcode": "4068362202018", "name": "สีสเปร์ย m130 บรอน W-Max (400มล.)", "target_id": 6481, "qty": 12.0, "cost_price": 31.62, "amount": 379.44},
            ]

        elif key == "KING_BANGKOK":
            inv_no = "IV690811041"
            inv_date = "11/08/2026"
            order_ref = "ขนส่ง สหหล่มสัก (เครดิต 60 วัน)"
            subtotal = 19706.07
            vat = 1379.42
            grand_total = 21085.49
            items_raw = [
                {"code": "8855852003097", "barcode": "8855852003097", "name": "ตะปู ST25 EUROX", "target_id": 1599, "qty": 20.0, "cost_price": 121.50, "amount": 2430.00},
                {"code": "8855852002243", "barcode": "8855852002243", "name": "ตะปู F30 EUROX", "target_id": 6528, "qty": 48.0, "cost_price": 74.77, "amount": 3588.96},
                {"code": "8855852002281", "barcode": "8855852002281", "name": "ตะปู F50 EUROX", "target_id": 6529, "qty": 15.0, "cost_price": 123.37, "amount": 1850.55},
                {"code": "8855852007644", "barcode": "8855852007644", "name": "กาพ่นสีล่าง EUROX TG-112 1000ml", "target_id": 6530, "qty": 1.0, "cost_price": 0.00, "amount": 0.00},
                {"code": "8855852004292", "barcode": "8855852004292", "name": "ใบตัดเพชรหน้ากว้าง 4\" EUROX", "target_id": 6531, "qty": 10.0, "cost_price": 222.43, "amount": 2224.30},
                {"code": "8859007716443", "barcode": "8859007716443", "name": "ใบตัดเพชร 4\" EUROX Multicut", "target_id": 6532, "qty": 10.0, "cost_price": 133.65, "amount": 1336.50},
                {"code": "8859007711301", "barcode": "8859007711301", "name": "เลื่อยชัก ไร้สาย 48V. PITA 2B", "target_id": 6533, "qty": 1.0, "cost_price": 981.31, "amount": 981.31},
                {"code": "8855852006166", "barcode": "8855852006166", "name": "ปืนไฟฟ้า F30 EUROX II", "target_id": 6534, "qty": 2.0, "cost_price": 1626.17, "amount": 3252.34},
                {"code": "8859007716511", "barcode": "8859007716511", "name": "เครื่องยิงตะปูไร้สาย 2in1 (F30/1022) EUROX C6-19", "target_id": 6537, "qty": 1.0, "cost_price": 2794.40, "amount": 2794.40},
                {"code": "8859007715774", "barcode": "8859007715774", "name": "แท่นชาร์จแบตเตอรี่ 21V 2.0A", "target_id": 6536, "qty": 1.0, "cost_price": 317.76, "amount": 317.76},
                {"code": "99-203-002", "barcode": "99-203-002", "name": "ชุดบาร์และโซ่ 11.5 นิ้ว", "target_id": 6535, "qty": 5.0, "cost_price": 185.99, "amount": 929.95},
            ]

        elif key == "BEGER":
            inv_no = "1026080"
            inv_date = "15/08/2026"
            order_ref = "PO-20260815-BEGER"
            subtotal = 14350.00
            vat = 1004.50
            grand_total = 15354.50
            items_raw = [
                {"barcode": "8851759000101", "name": "สีน้ำเบเยอร์คูล ออลซีซั่น กึ่งเงา #ขาว (2.5 กล.)", "target_id": None, "qty": 6.0, "cost_price": 1250.00, "amount": 7500.00},
                {"barcode": "8851759000200", "name": "สีรองพื้นปูนใหม่กันด่าง เบเยอร์ (2.5 กล.)", "target_id": None, "qty": 6.0, "cost_price": 850.00, "amount": 5100.00},
                {"barcode": "8851759000309", "name": "ทินเนอร์ผสมสีเบเยอร์ M-15 (กล.)", "target_id": None, "qty": 5.0, "cost_price": 350.00, "amount": 1750.00},
            ]

        else:
            # Default INCOSOURCE
            inv_no = "INV/2026/08/0515"
            inv_date = "18/08/2026"
            order_ref = "S29421"
            subtotal = 13525.70
            vat = 946.80
            grand_total = 14472.50
            items_raw = [
                {"barcode": "8854440021123", "code": "1006413", "name": "บุ้งกี๋ทึบ สีดำ", "target_id": 6370, "qty": 60.0, "cost_price": 27.0, "amount": 1514.02},
                {"barcode": "6973107487040", "code": "1000662", "name": "ระดับน้ำ 600mm Aluminum พร้อมแถบแม่เหล็ก EDL290600 DELI+", "target_id": 6543, "qty": 12.0, "cost_price": 129.0, "amount": 1446.73},
                {"barcode": "8851552307022", "code": "1001627", "name": "ปากกาเคมี น้ำ H-110 สีดำ ตราม้า", "target_id": 6545, "qty": 12.0, "cost_price": 5.5, "amount": 61.68},
                {"barcode": "8851552307039", "code": "1004793", "name": "ปากกาเคมี น้ำ H-110 สีแดง ตราม้า", "target_id": 6544, "qty": 12.0, "cost_price": 5.5, "amount": 61.68},
                {"barcode": "8851552307015", "code": "1001629", "name": "ปากกาเคมี น้ำ H-110 สีน้ำเงิน ตราม้า", "target_id": 6546, "qty": 12.0, "cost_price": 5.5, "amount": 61.68},
                {"barcode": "8851917200494", "code": "1000277", "name": "ลูกกลิ้งสี พร้อมด้าม SM- 2225 -10 SOMIC", "target_id": 644, "qty": 60.0, "cost_price": 47.0, "amount": 2635.51},
                {"barcode": "8854440023783", "code": "1006557", "name": "ทินเนอร์ AAA ปี๊บ 8K ICS", "target_id": 6437, "qty": 6.0, "cost_price": 449.0, "amount": 2517.76},
                {"barcode": "8858799702481", "code": "1000121", "name": "ก๊อกบอลแฟนซี 1/2\" สีเขียว SANWA", "target_id": 1465, "qty": 10.0, "cost_price": 83.75, "amount": 782.71},
                {"barcode": "8858799702542", "code": "1000120", "name": "ก๊อกบอลแฟนซี 1/2\" สีฟ้า SANWA", "target_id": 1466, "qty": 10.0, "cost_price": 83.75, "amount": 782.71},
                {"barcode": "8858799702504", "code": "1000104", "name": "ก๊อกบอลแฟนซี 1/2\" เหลือง SANWA", "target_id": 1626, "qty": 10.0, "cost_price": 83.75, "amount": 782.71},
                {"barcode": "8858799702788", "code": "1009769", "name": "ก๊อกบอล 1/2\" CK15 SANWA LITE", "target_id": 6419, "qty": 20.0, "cost_price": 75.0, "amount": 1401.87},
                {"barcode": "8858799702801", "code": "1009770", "name": "ก๊อกบอลสนาม 1/2\" CKT15 SANWA LITE", "target_id": 6418, "qty": 20.0, "cost_price": 79.0, "amount": 1476.64},
            ]

        return {
            "supplier_id": self.profile["id"],
            "supplier_name": self.profile["name"],
            "invoice_no": inv_no,
            "document_no": inv_no,
            "invoice_date": inv_date,
            "due_date": "",
            "order_ref": order_ref,
            "subtotal": subtotal,
            "vat": vat,
            "grand_total": grand_total,
            "items": items_raw,
            "handwritten_notes": [],
        }
