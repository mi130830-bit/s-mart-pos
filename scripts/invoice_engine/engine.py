import os
import sys
import json
import time
import subprocess
import pymysql.cursors
import re
import threading
import uuid
import tempfile
from functools import wraps

DRAFT_LOCK = threading.RLock()

def write_drafts_atomic(drafts):
    directory = os.path.dirname(INVOICE_DRAFTS_FILE)
    fd, temporary = tempfile.mkstemp(dir=directory, suffix='.tmp')
    try:
        with os.fdopen(fd, 'w', encoding='utf-8') as handle:
            json.dump(drafts, handle, ensure_ascii=False, indent=2)
        os.replace(temporary, INVOICE_DRAFTS_FILE)
    finally:
        if os.path.exists(temporary):
            os.remove(temporary)

def serialized(fn):
    @wraps(fn)
    def wrapped(*args, **kwargs):
        with DRAFT_LOCK:
            return fn(*args, **kwargs)
    return wrapped

from PIL import Image

from .supplier_profiles import detect_supplier_profile, SUPPLIER_PROFILES
from .parsers import get_parser_for_profile
from .pos_matcher import match_items_against_pos, save_supplier_learned_mapping
from .pdf_builder import generate_invoice_pdf
from .catalog import resolve_supplier

INVOICE_DRAFTS_FILE = "/opt/smartpos_ai/invoice_drafts.json" if os.path.exists("/opt/smartpos_ai") else "c:/pos_desktop/scripts/invoice_drafts.json"

def get_db_connection():
    try:
        from core import get_db_connection as bot_db
        return bot_db()
    except Exception:
        return pymysql.connect(
            host="192.168.1.201",
            user="admin",
            password="1234",
            database="sorborikan",
            port=3306,
            charset="utf8mb4",
            cursorclass=pymysql.cursors.DictCursor
        )


@serialized
def get_invoice_drafts():
    if os.path.exists(INVOICE_DRAFTS_FILE):
        try:
            with open(INVOICE_DRAFTS_FILE, 'r', encoding='utf-8') as f:
                return json.load(f)
        except (OSError, ValueError) as exc:
            raise ValueError('อ่านไฟล์บิลรอตรวจสอบไม่ได้ กรุณาตรวจไฟล์ก่อนบันทึก') from exc
    return {}

@serialized
def save_invoice_draft(draft_id, data):
    drafts = get_invoice_drafts()
    drafts[draft_id] = data
    write_drafts_atomic(drafts)

@serialized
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

        write_drafts_atomic(drafts)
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
    # Image facts first. A seller profile must never supply transaction facts.
    parser = get_parser_for_profile({})
    parsed_data = resolve_supplier(parser.parse(img_list, ocr_text=promo_text), get_db_connection, promo_text=promo_text)
    supplier_profile = {'id': parsed_data['supplier_id']}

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
    draft_id = "INV-" + uuid.uuid4().hex[:20]
    draft_data = {
        "draftId": draft_id,
        "supplierId": parsed_data["supplier_id"],
        "supplierName": parsed_data["supplier_name"],
        "invoiceNo": parsed_data["invoice_no"],
        "documentNo": parsed_data.get("document_no", parsed_data["invoice_no"]),
        "invoiceDate": parsed_data["invoice_date"],
        "dueDate": parsed_data.get("due_date", ""),
        "creditDays": parsed_data.get("credit_days", 0),
        "paymentTerms": parsed_data.get("payment_terms", ""),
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
        "imagePaths": img_list,
        "userNotes": promo_text or '',
        "handwrittenNotes": parsed_data.get("handwritten_notes", []),
        "status": "PENDING",
        "reviewIssues": parsed_data.get('review_issues', []),
        "sourceHash": parsed_data.get('source_hash'),
        "generatedReference": parsed_data.get('generated_reference', False),
        "extraction": parsed_data.get('extraction'),
        "parserVersion": "vision-v1",
        "created_at": time.strftime('%Y-%m-%d %H:%M:%S'),
    }

    save_invoice_draft(draft_id, draft_data)
    return draft_data

def save_approved_invoice_knowledge(draft):
    """Save approved invoice original image and verified JSON to supplier knowledge folder."""
    try:
        import shutil
        supplier_name = re.sub(r'[\s/\\:*?"<>|]', '_', str(draft.get('supplierName') or 'unknown'))
        inv_no = re.sub(r'[\s/\\:*?"<>|]', '_', str(draft.get('invoiceNo') or 'unknown'))
        ts = time.strftime('%Y%m%d_%H%M%S')
        base_dir = "/opt/smartpos_ai/knowledge/invoices" if os.path.exists("/opt/smartpos_ai") else "c:/pos_desktop/knowledge/invoices"
        target_dir = os.path.join(base_dir, supplier_name, f"{inv_no}_{ts}")
        os.makedirs(target_dir, exist_ok=True)

        json_path = os.path.join(target_dir, "verified_invoice.json")
        with open(json_path, 'w', encoding='utf-8') as f:
            json.dump(draft, f, ensure_ascii=False, indent=2)

        for idx, img_p in enumerate(draft.get('imagePaths', [])):
            if img_p and os.path.exists(img_p):
                ext = os.path.splitext(img_p)[1] or '.jpg'
                dest = os.path.join(target_dir, f"bill_page_{idx+1}{ext}")
                shutil.copy2(img_p, dest)
        print(f"✅ Saved approved invoice knowledge to {target_dir}")
    except Exception as err:
        print(f"⚠️ Warning saving approved invoice knowledge: {err}")

def create_purchase_order_from_invoice(draft_id):
    from .receiving import create_receiving
    with DRAFT_LOCK:
        draft = get_invoice_drafts().get(draft_id)
        if not draft:
            return {'success': False, 'error': 'ไม่พบข้อมูลบิลนี้'}
        try:
            result = create_receiving(draft, get_db_connection)
        except Exception as exc:
            return {'success': False, 'error': str(exc)}
        # The SQL transaction has committed. A metadata error must not report
        # that the PO failed (a retry is still blocked by supplier+invoice).
        try:
            update_invoice_draft_status(draft_id, 'PO_CREATED',
                {'poId': result['po_id'], 'created_items': result['created_items']})
            received_items = [item for item in draft['items'] if not item.get('skipped')]
            for item, product_id in zip(received_items, result['item_product_ids']):
                if item.get('name'):
                    save_supplier_learned_mapping(draft['supplierId'], item['name'], product_id,
                        item.get('quantity_factor', 1),item.get('invoice_unit',item.get('unit','')),item.get('code',''))
            # Save original bill image and verified data to supplier knowledge folder
            save_approved_invoice_knowledge(draft)
        except Exception as exc:
            result['warning'] = 'สร้างใบใน POS แล้ว แต่บันทึกความจำไม่สำเร็จ: ' + str(exc)
        return result


execute_invoice_stock_in = create_purchase_order_from_invoice

