import os
import sys
import json
import time
import subprocess
import pymysql.cursors
import re
from PIL import Image

from .supplier_profiles import detect_supplier_profile, SUPPLIER_PROFILES
from .parsers import get_parser_for_profile
from .pos_matcher import match_items_against_pos, save_supplier_learned_mapping
from .pdf_builder import generate_invoice_pdf

INVOICE_DRAFTS_FILE = "/opt/smartpos_ai/invoice_drafts.json" if os.path.exists("/opt/smartpos_ai") else "c:/pos_desktop/scripts/invoice_drafts.json"

def get_db_connection():
    try:
        from telegram_ai_bot import get_db_connection as bot_db
        return bot_db()
    except Exception:
        return pymysql.connect(
            host="192.168.1.201",
            user="admin",
            password="pospassword",
            database="sorborikan",
            port=3306,
            charset="utf8mb4",
            cursorclass=pymysql.cursors.DictCursor
        )

def get_invoice_drafts():
    if os.path.exists(INVOICE_DRAFTS_FILE):
        try:
            with open(INVOICE_DRAFTS_FILE, 'r', encoding='utf-8') as f:
                return json.load(f)
        except Exception:
            return {}
    return {}

def save_invoice_draft(draft_id, data):
    drafts = get_invoice_drafts()
    drafts[draft_id] = data
    with open(INVOICE_DRAFTS_FILE, 'w', encoding='utf-8') as f:
        json.dump(drafts, f, ensure_ascii=False, indent=2)

def update_invoice_draft_status(draft_id, status, extra=None):
    drafts = get_invoice_drafts()
    if draft_id in drafts:
        draft = drafts[draft_id]
        draft['status'] = status
        draft['updated_at'] = time.strftime('%Y-%m-%d %H:%M:%S')
        if extra:
            draft.update(extra)

        # Auto-cleanup PDF files on cancellation / rejection
        if status in ['REJECTED', 'CANCELLED']:
            pdf_url = draft.get('pdfUrl', '')
            filename = pdf_url.split('/')[-1] if pdf_url else ''
            if filename and filename.endswith('.pdf'):
                local_pdf = f"/tmp/{filename}"
                if os.path.exists(local_pdf):
                    try:
                        os.remove(local_pdf)
                    except Exception as e:
                        print(f"⚠️ Error removing local {local_pdf}: {e}")
                
                try:
                    subprocess.run(
                        ["ssh", "-o", "StrictHostKeyChecking=no", "root@192.168.1.202", f"rm -f /opt/pos_backend/public/invoices/{filename}"],
                        timeout=5
                    )
                except Exception as e:
                    print(f"⚠️ Error deleting remote PDF {filename}: {e}")

        with open(INVOICE_DRAFTS_FILE, 'w', encoding='utf-8') as f:
            json.dump(drafts, f, ensure_ascii=False, indent=2)
        return True
    return False

def parse_and_process_invoice(image_path, promo_text=None) -> dict:
    """
    Main entry point for invoice ingestion.
    1. Extracts OCR text
    2. Identifies supplier profile
    3. Runs specialized layout parser
    4. Matches items against POS database with domain bias
    5. Builds verification PDF and syncs to LXC 101
    6. Saves Draft PO and returns summary
    """
    img_list = image_path if isinstance(image_path, list) else [image_path]
    combined_ocr = ""

    try:
        import pytesseract
        for img in img_list:
            if img and os.path.exists(img):
                with Image.open(img) as im:
                    im_thumb = im.copy()
                    im_thumb.thumbnail((1200, 1200))
                    combined_ocr += " " + pytesseract.image_to_string(im_thumb, lang='tha+eng')
                    w, h = im.size
                    header = im.crop((0, 0, w, int(h * 0.35)))
                    combined_ocr += " " + pytesseract.image_to_string(header, lang='tha+eng', config='--psm 6')
    except Exception as e:
        print(f"⚠️ Initial OCR scan error: {e}")

    # 1. Detect Supplier
    supplier_profile = detect_supplier_profile(combined_ocr, img_list[0] if img_list else "")
    print(f"🔍 Detected Supplier: {supplier_profile['name']} ({supplier_profile['key']})")

    # 2. Get Layout Parser
    parser = get_parser_for_profile(supplier_profile)
    parsed_data = parser.parse(img_list, ocr_text=combined_ocr)

    # 3. Match items against POS DB
    matched_items, price_changes, price_change_count, found_count = match_items_against_pos(
        parsed_data.get("items", []),
        supplier_profile,
        get_db_connection
    )

    # 4. Generate PDF
    inv_no_clean = re.sub(r'[^A-Za-z0-9]', '_', parsed_data["invoice_no"])
    pdf_filename = f"{inv_no_clean}_{int(time.time())}.pdf"
    local_pdf_path = f"/tmp/{pdf_filename}" if os.path.exists("/tmp") else f"c:/pos_desktop/scripts/{pdf_filename}"

    try:
        generate_invoice_pdf(
            supplier_name=parsed_data["supplier_name"],
            inv_no=parsed_data["invoice_no"],
            inv_date=parsed_data["invoice_date"],
            order_ref=parsed_data["order_ref"],
            items=matched_items,
            subtotal=parsed_data["subtotal"],
            vat=parsed_data["vat"],
            grand_total=parsed_data["grand_total"],
            output_path=local_pdf_path,
            image_path=img_list,
            notes=parsed_data.get("handwritten_notes", [])
        )

        # Upload to LXC 101
        subprocess.run(
            ["scp", "-o", "StrictHostKeyChecking=no", local_pdf_path, f"root@192.168.1.202:/opt/pos_backend/public/invoices/{pdf_filename}"],
            check=True, timeout=10
        )
        pdf_url = f"https://api.namecheap.work/public/invoices/{pdf_filename}"
    except Exception as e:
        print(f"⚠️ PDF creation/upload error: {e}")
        pdf_url = ""

    # 5. Create Draft PO Data
    draft_id = f"INV-{int(time.time())}"
    draft_data = {
        "draftId": draft_id,
        "supplierId": parsed_data["supplier_id"],
        "supplierName": parsed_data["supplier_name"],
        "invoiceNo": parsed_data["invoice_no"],
        "documentNo": parsed_data.get("document_no", parsed_data["invoice_no"]),
        "invoiceDate": parsed_data["invoice_date"],
        "dueDate": parsed_data.get("due_date", ""),
        "orderRef": parsed_data["order_ref"],
        "subtotal": parsed_data["subtotal"],
        "vat": parsed_data["vat"],
        "grandTotal": parsed_data["grand_total"],
        "items": matched_items,
        "foundCount": found_count,
        "totalCount": len(matched_items),
        "priceChangeCount": price_change_count,
        "priceChanges": price_changes,
        "pdfUrl": pdf_url,
        "handwrittenNotes": parsed_data.get("handwritten_notes", []),
        "status": "PENDING",
        "created_at": time.strftime('%Y-%m-%d %H:%M:%S'),
    }

    save_invoice_draft(draft_id, draft_data)
    return draft_data

def create_purchase_order_from_invoice(draft_id):
    """
    Creates a formal Purchase Order (PO) in POS Desktop database with status 'ORDERED'.
    Does not modify product stock until goods are formally received.
    """
    drafts = get_invoice_drafts()
    if draft_id not in drafts:
        return {'success': False, 'error': 'ไม่พบข้อมูลบิลนี้ในระบบ'}

    draft = drafts[draft_id]
    if draft.get('poId'):
        return {'success': False, 'error': f'บิลนี้เคยสร้างใบสั่งซื้อ PO #{draft["poId"]} ใน POS ไปแล้วค่ะ'}

    conn = get_db_connection()
    cursor = conn.cursor()
    try:
        sup_id = int(draft.get('supplierId') or 1)
        doc_no = draft.get('invoiceNo') or f"PO-{int(time.time())}"
        total_amt = float(draft.get('grandTotal', 0.0))
        pdf_url = draft.get('pdfUrl', '')
        note = f"สร้างจากรูปถ่ายบิลโดย AI Assistant | Ref: {draft.get('orderRef', '-')} | PDF: {pdf_url}"
        vat_type = 1 if float(draft.get('vat', 0.0)) > 0 else 0

        cursor.execute("""
            INSERT INTO purchase_order (documentNo, supplierId, branchId, totalAmount, status, userId, note, vatType, isPaid, createdAt)
            VALUES (%s, %s, 1, %s, 'ORDERED', 1, %s, %s, 0, NOW())
        """, (doc_no, sup_id, total_amt, note, vat_type))
        po_id = cursor.lastrowid

        created_items = []
        for it in draft['items']:
            pid = it.get('product_id')
            pname = it.get('pos_name') or it.get('name')
            qty = float(it.get('qty', 0.0))
            cost = float(it.get('cost_price', 0.0))
            retail = float(it.get('retail_price', 0.0))
            total = float(it.get('amount', qty * cost))

            cursor.execute("""
                INSERT INTO purchase_order_item (poId, productId, productName, quantity, costPrice, total, receivedQuantity, retailPrice)
                VALUES (%s, %s, %s, %s, %s, %s, 0.00, %s)
            """, (po_id, pid, pname, qty, cost, total, retail))

            created_items.append({
                'id': pid,
                'name': pname,
                'qty': qty,
                'cost': cost,
                'retail': retail,
                'total': total
            })

            # Auto-learning: save supplier item name -> POS product mapping into memory
            raw_item_name = it.get('name')
            if pid and raw_item_name:
                save_supplier_learned_mapping(sup_id, raw_item_name, pid)

        conn.commit()
        update_invoice_draft_status(draft_id, 'PO_CREATED', {'poId': po_id, 'created_items': created_items})
        return {'success': True, 'po_id': po_id, 'created_items': created_items, 'draft': draft}
    except Exception as e:
        conn.rollback()
        return {'success': False, 'error': str(e)}
    finally:
        conn.close()

execute_invoice_stock_in = create_purchase_order_from_invoice
