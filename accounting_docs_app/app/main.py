"""Main FastAPI Web Application for Standalone Accounting Docs & AI Assistant."""
from __future__ import annotations

import os
import urllib.parse
import uuid
from datetime import date, timedelta
from typing import Any

from fastapi import Depends, FastAPI, File, Form, HTTPException, Request, UploadFile
from fastapi.responses import HTMLResponse, JSONResponse, RedirectResponse, Response
from fastapi.templating import Jinja2Templates

from .ai_extractor import extract_expense_with_ai
from .auth import (
    SESSION_COOKIE_NAME,
    SESSION_MAX_AGE_SECONDS,
    create_session_token,
    get_session_user_id,
    hash_password,
    verify_password,
)
from .config import settings
from .db import (
    add_attachment,
    approve_document,
    create_or_update_document,
    create_petty_cash_replenishment_batch,
    docs_cursor,
    generate_pair_code_for_user,
    get_all_settings,
    get_document_bundle,
    get_petty_cash_status,
    init_schema,
    log_audit,
    next_reconciliation_no,
    set_admin_hub_chat,
    sync_slink_user_to_docs,
    update_settings,
    void_document,
)
from .eric_auditor import audit_document, audit_reconciliation
from .pdf_generator import render_document_pdf, render_reconciliation_pdf
from .pos_connector import (
    authenticate_slink_user,
    fetch_pos_reconciliation_stats,
    get_pos_purchase_order,
    get_shop_info,
    is_slink_user_active,
    list_pos_employees,
    list_pos_purchase_orders,
    list_pos_suppliers,
)

app = FastAPI(
    title="ระบบจ่าย-รับ & เอกสารบัญชี ส.บริการ ท่าข้าม",
    docs_url=None,
    redoc_url=None,
    openapi_url=None,
)
templates = Jinja2Templates(directory=os.path.join(os.path.dirname(__file__), "templates"))


@app.on_event("startup")
def on_startup() -> None:
    os.makedirs(settings.upload_dir, exist_ok=True)
    init_schema()


def _current_user(request: Request) -> dict[str, Any] | None:
    uid = get_session_user_id(request)
    if not uid:
        return None
    with docs_cursor() as cur:
        cur.execute("SELECT * FROM docs_users WHERE id=%s AND is_active=1 LIMIT 1", (uid,))
        user = cur.fetchone()
    if not user:
        return None
    if user.get("password_hash") == "slink_managed" and not is_slink_user_active(user["username"]):
        return None
    return user


def require_user(request: Request) -> dict[str, Any]:
    user = _current_user(request)
    if not user:
        raise HTTPException(status_code=303, headers={"Location": "/login"})
    return user


def _fmt_money(v: Any) -> str:
    return f"{float(v or 0):,.2f}"


templates.env.filters["money"] = _fmt_money


@app.get("/health")
def health() -> dict[str, str]:
    return {"status": "ok", "service": "accounting-docs"}


@app.get("/login", response_class=HTMLResponse)
def login_page(request: Request) -> HTMLResponse:
    if _current_user(request):
        return RedirectResponse("/", status_code=303)
    return templates.TemplateResponse("login.html", {"request": request, "error": ""})


@app.post("/login")
def login_submit(request: Request, username: str = Form(...), password: str = Form(...)) -> Response:
    uname = username.strip()
    slink_status, slink_info = authenticate_slink_user(uname, password)
    user: dict[str, Any] | None = None

    if slink_status == "OK" and slink_info:
        user = sync_slink_user_to_docs(slink_info)
    elif slink_status == "DISABLED":
        return templates.TemplateResponse(
            "login.html",
            {"request": request, "error": "บัญชี S-Link นี้ถูกปิดใช้งานแล้ว"},
            status_code=403,
        )
    elif slink_status == "WRONG_PASSWORD":
        return templates.TemplateResponse(
            "login.html",
            {"request": request, "error": "ชื่อผู้ใช้หรือรหัสผ่าน S-Link ไม่ถูกต้อง"},
            status_code=401,
        )
    else:
        # Local non-S-Link account fallback (e.g. external accountant added manually)
        with docs_cursor() as cur:
            cur.execute("SELECT * FROM docs_users WHERE username=%s AND is_active=1 LIMIT 1", (uname,))
            cand = cur.fetchone()
        if cand and cand.get("password_hash") != "slink_managed" and verify_password(password, cand["password_hash"]):
            user = cand

    if not user:
        return templates.TemplateResponse(
            "login.html",
            {"request": request, "error": "ชื่อผู้ใช้หรือรหัสผ่าน S-Link ไม่ถูกต้อง"},
            status_code=401,
        )

    token = create_session_token(user["id"], user["role"])
    resp = RedirectResponse("/", status_code=303)
    resp.set_cookie(
        SESSION_COOKIE_NAME,
        token,
        max_age=SESSION_MAX_AGE_SECONDS,
        httponly=True,
        samesite="lax",
    )
    return resp


@app.get("/logout")
def logout() -> RedirectResponse:
    resp = RedirectResponse("/login", status_code=303)
    resp.delete_cookie(SESSION_COOKIE_NAME)
    return resp


@app.get("/", response_class=HTMLResponse)
def dashboard(request: Request, user: dict[str, Any] = Depends(require_user)) -> HTMLResponse:
    cfg = get_all_settings()
    shop = get_shop_info(cfg.get("default_source_db"))
    pc_status = get_petty_cash_status()
    with docs_cursor() as cur:
        cur.execute(
            """
            SELECT doc_type, status, COUNT(*) AS cnt, COALESCE(SUM(net_amount),0) AS total
            FROM accounting_documents
            WHERE status != 'VOID'
            GROUP BY doc_type, status
            """
        )
        summary_rows = cur.fetchall()
        cur.execute(
            """
            SELECT d.*, cu.display_name AS created_by_name
            FROM accounting_documents d
            LEFT JOIN docs_users cu ON cu.id = d.created_by_user_id
            ORDER BY d.id DESC
            LIMIT 12
            """
        )
        recent_docs = cur.fetchall()
        cur.execute("SELECT * FROM collection_reconciliations ORDER BY id DESC LIMIT 5")
        recent_recs = cur.fetchall()

    return templates.TemplateResponse(
        "dashboard.html",
        {
            "request": request,
            "user": user,
            "shop": shop,
            "pc": pc_status,
            "summary_rows": summary_rows,
            "recent_docs": recent_docs,
            "recent_recs": recent_recs,
            "telegram_ready": bool(settings.telegram_bot_token.strip()),
        },
    )


@app.get("/documents", response_class=HTMLResponse)
def documents_list(
    request: Request,
    doc_type: str = "",
    status: str = "",
    user: dict[str, Any] = Depends(require_user),
) -> HTMLResponse:
    where = ["1=1"]
    params: list[Any] = []
    if doc_type in ("RV", "PV", "SR", "PC"):
        where.append("d.doc_type = %s")
        params.append(doc_type)
    if status in ("DRAFT", "PENDING_APPROVAL", "APPROVED", "VOID"):
        where.append("d.status = %s")
        params.append(status)

    with docs_cursor() as cur:
        cur.execute(
            f"""
            SELECT d.*, cu.display_name AS created_by_name,
                   (SELECT COUNT(*) FROM document_attachments a WHERE a.document_id = d.id) AS att_count
            FROM accounting_documents d
            LEFT JOIN docs_users cu ON cu.id = d.created_by_user_id
            WHERE {' AND '.join(where)}
            ORDER BY d.doc_date DESC, d.id DESC
            LIMIT 100
            """,
            tuple(params),
        )
        docs = cur.fetchall()

    return templates.TemplateResponse(
        "documents_list.html",
        {
            "request": request,
            "user": user,
            "docs": docs,
            "filter_type": doc_type,
            "filter_status": status,
        },
    )


@app.get("/documents/new", response_class=HTMLResponse)
def document_new_page(
    request: Request,
    doc_type: str = "RV",
    pos_po_id: int | None = None,
    source_db: str = "",
    user: dict[str, Any] = Depends(require_user),
) -> HTMLResponse:
    if doc_type not in ("RV", "PV", "SR"):
        doc_type = "RV"
    cfg = get_all_settings()
    db_src = source_db or cfg.get("default_source_db", settings.pos_company_db)
    suppliers = list_pos_suppliers(db_src)

    prefill_doc: dict[str, Any] = {
        "id": None,
        "doc_type": doc_type,
        "doc_date": date.today().isoformat(),
        "status": "DRAFT",
        "source_db": db_src,
        "counterparty_name": user["display_name"] if doc_type == "SR" else "",
        "counterparty_id_card": user.get("id_card") or "" if doc_type == "SR" else "",
        "counterparty_address": "",
        "counterparty_phone": "",
        "counterparty_position": user.get("position") or "พนักงาน" if doc_type == "SR" else "",
        "payment_method": "PETTY_CASH" if doc_type == "SR" else "TRANSFER",
        "bank_name": "",
        "bank_account_no": "",
        "slip_ref_no": "",
        "pos_po_id": None,
        "pos_po_no": "",
        "pos_supplier_id": None,
        "evidence_flags": {"tax_invoice": doc_type == "PV", "substitute_receipt": doc_type == "SR"},
        "include_attachments_pdf": 1,
        "note": "",
    }
    prefill_items: list[dict[str, Any]] = [
        {"item_date": date.today().isoformat(), "description": "", "location_vendor": "", "reason_no_receipt": "", "amount": "", "wht_rate": 0}
    ]

    if pos_po_id and doc_type == "PV":
        po = get_pos_purchase_order(pos_po_id, db_src)
        if po:
            prefill_doc["pos_po_id"] = po["id"]
            prefill_doc["pos_po_no"] = po.get("documentNo") or f"PO-{po['id']}"
            prefill_doc["pos_supplier_id"] = po.get("supplierId")
            prefill_doc["counterparty_name"] = po.get("supplierName") or ""
            prefill_doc["counterparty_id_card"] = po.get("supplierTaxId") or ""
            prefill_doc["counterparty_address"] = po.get("supplierAddress") or ""
            prefill_doc["counterparty_phone"] = po.get("supplierPhone") or ""
            prefill_doc["bank_name"] = po.get("paymentBank") or ""
            prefill_doc["payment_method"] = "CASH" if (po.get("paymentMethod") or "").upper() == "CASH" else "TRANSFER"
            prefill_doc["evidence_flags"] = {
                "tax_invoice": int(po.get("vatType") or 0) > 0,
                "transfer_slip": bool(po.get("slipImageUrl")),
            }
            if po.get("paidAt"):
                prefill_doc["doc_date"] = str(po["paidAt"])[:10]
            prefill_items = [
                {
                    "item_date": prefill_doc["doc_date"],
                    "description": f"ชำระค่าสินค้าตามใบสั่งซื้อ {prefill_doc['pos_po_no']}",
                    "location_vendor": po.get("supplierName") or "",
                    "reason_no_receipt": "",
                    "amount": float(po.get("totalAmount") or 0),
                    "wht_rate": 0,
                }
            ]

    return templates.TemplateResponse(
        "document_form.html",
        {
            "request": request,
            "user": user,
            "doc": prefill_doc,
            "items": prefill_items,
            "suppliers": suppliers,
            "is_edit": False,
        },
    )


@app.post("/documents/ai-parse")
async def ai_parse_endpoint(
    text_prompt: str = Form(""),
    image: UploadFile | None = File(None),
    user: dict[str, Any] = Depends(require_user),
) -> JSONResponse:
    img_bytes = await image.read() if image and image.filename else None
    mime_type = image.content_type if image and image.content_type else "image/jpeg"
    data = extract_expense_with_ai(text_prompt=text_prompt, image_bytes=img_bytes, mime_type=mime_type)
    return JSONResponse(data)


@app.post("/documents/save")
async def document_save(request: Request, user: dict[str, Any] = Depends(require_user)) -> RedirectResponse:
    form = await request.form()
    doc_id_raw = form.get("doc_id")
    doc_id = int(doc_id_raw) if doc_id_raw and str(doc_id_raw).isdigit() else None

    doc_type = str(form.get("doc_type") or "RV").upper()
    doc_date = str(form.get("doc_date") or date.today().isoformat())[:10]
    ev_flags = {
        "tax_invoice": form.get("ev_tax_invoice") == "1",
        "receipt_voucher": form.get("ev_receipt_voucher") == "1",
        "substitute_receipt": form.get("ev_substitute_receipt") == "1",
        "transfer_slip": form.get("ev_transfer_slip") == "1",
        "wht_50_tawi": form.get("ev_wht_50_tawi") == "1",
        "id_card_copy": form.get("ev_id_card_copy") == "1",
        "job_photo": form.get("ev_job_photo") == "1",
    }

    descs = form.getlist("item_description")
    locs = form.getlist("item_location")
    reasons = form.getlist("item_reason")
    amounts = form.getlist("item_amount")
    wht_rates = form.getlist("item_wht_rate")
    item_dates = form.getlist("item_date")

    items: list[dict[str, Any]] = []
    for i, desc in enumerate(descs):
        if not str(desc).strip():
            continue
        amt = float(amounts[i] or 0) if i < len(amounts) and amounts[i] else 0.0
        rate = float(wht_rates[i] or 0) if i < len(wht_rates) and wht_rates[i] else 0.0
        items.append(
            {
                "item_date": item_dates[i] if i < len(item_dates) and item_dates[i] else doc_date,
                "description": str(desc).strip(),
                "location_vendor": str(locs[i]).strip() if i < len(locs) else "",
                "reason_no_receipt": str(reasons[i]).strip() if i < len(reasons) else "",
                "amount": amt,
                "wht_rate": rate,
            }
        )

    payload = {
        "doc_type": doc_type,
        "doc_date": doc_date,
        "source_db": str(form.get("source_db") or settings.pos_company_db),
        "pos_po_id": int(form["pos_po_id"]) if form.get("pos_po_id") and str(form["pos_po_id"]).isdigit() else None,
        "pos_po_no": str(form.get("pos_po_no") or ""),
        "pos_supplier_id": int(form["pos_supplier_id"]) if form.get("pos_supplier_id") and str(form["pos_supplier_id"]).isdigit() else None,
        "counterparty_name": str(form.get("counterparty_name") or ""),
        "counterparty_id_card": str(form.get("counterparty_id_card") or ""),
        "counterparty_address": str(form.get("counterparty_address") or ""),
        "counterparty_phone": str(form.get("counterparty_phone") or ""),
        "counterparty_position": str(form.get("counterparty_position") or ""),
        "payment_method": str(form.get("payment_method") or "TRANSFER"),
        "bank_name": str(form.get("bank_name") or ""),
        "bank_account_no": str(form.get("bank_account_no") or ""),
        "slip_ref_no": str(form.get("slip_ref_no") or ""),
        "evidence_flags": ev_flags,
        "include_attachments_pdf": form.get("include_attachments_pdf") == "1",
        "note": str(form.get("note") or ""),
    }

    saved_id = create_or_update_document(payload, items, actor_user_id=user["id"], actor_name=user["display_name"], doc_id=doc_id)

    # Save any uploaded attachment files
    files = form.getlist("attachment_files")
    att_label = str(form.get("attachment_label") or "หลักฐานแนบ").strip() or "หลักฐานแนบ"
    os.makedirs(settings.upload_dir, exist_ok=True)
    for f in files:
        if hasattr(f, "filename") and f.filename:
            content = await f.read()
            if content:
                ext = os.path.splitext(f.filename)[1] or ".jpg"
                fname = f"doc_{saved_id}_{uuid.uuid4().hex[:8]}{ext}"
                fpath = os.path.join(settings.upload_dir, fname)
                with open(fpath, "wb") as out:
                    out.write(content)
                add_attachment(saved_id, fpath, f.filename, mime_type=getattr(f, "content_type", "image/jpeg") or "image/jpeg", label=att_label)

    return RedirectResponse(f"/documents/{saved_id}", status_code=303)


@app.get("/documents/{doc_id}", response_class=HTMLResponse)
def document_view(request: Request, doc_id: int, error: str = "", user: dict[str, Any] = Depends(require_user)) -> HTMLResponse:
    doc, items, atts = get_document_bundle(doc_id)
    if not doc:
        raise HTTPException(status_code=404, detail="ไม่พบเอกสาร")
    pc_status = get_petty_cash_status()
    audit_res = audit_document(
        doc,
        items,
        atts,
        petty_cash_limit=pc_status["limit"],
        petty_cash_max_per_tx=pc_status["max_per_tx"],
        petty_cash_remaining=pc_status["remaining"],
    )
    return templates.TemplateResponse(
        "document_view.html",
        {
            "request": request,
            "user": user,
            "doc": doc,
            "items": items,
            "attachments": atts,
            "audit": audit_res,
            "error": error,
        },
    )


@app.get("/documents/{doc_id}/edit", response_class=HTMLResponse)
def document_edit_page(request: Request, doc_id: int, user: dict[str, Any] = Depends(require_user)) -> HTMLResponse:
    doc, items, _ = get_document_bundle(doc_id)
    if not doc:
        raise HTTPException(status_code=404, detail="ไม่พบเอกสาร")
    suppliers = list_pos_suppliers(doc.get("source_db"))
    return templates.TemplateResponse(
        "document_form.html",
        {
            "request": request,
            "user": user,
            "doc": doc,
            "items": items or [{"item_date": str(doc["doc_date"])[:10], "description": "", "location_vendor": "", "reason_no_receipt": "", "amount": "", "wht_rate": 0}],
            "suppliers": suppliers,
            "is_edit": True,
        },
    )


@app.post("/documents/{doc_id}/attachments")
async def upload_attachment(
    doc_id: int,
    label: str = Form("หลักฐานแนบ"),
    file: UploadFile = File(...),
    user: dict[str, Any] = Depends(require_user),
) -> RedirectResponse:
    content = await file.read()
    if content:
        os.makedirs(settings.upload_dir, exist_ok=True)
        ext = os.path.splitext(file.filename or "")[1] or ".jpg"
        fname = f"doc_{doc_id}_{uuid.uuid4().hex[:8]}{ext}"
        fpath = os.path.join(settings.upload_dir, fname)
        with open(fpath, "wb") as out:
            out.write(content)
        add_attachment(doc_id, fpath, file.filename or fname, mime_type=file.content_type or "image/jpeg", label=label)
    return RedirectResponse(f"/documents/{doc_id}", status_code=303)


@app.post("/documents/{doc_id}/attachments/{att_id}/toggle-pdf")
def toggle_attachment_pdf(doc_id: int, att_id: int, user: dict[str, Any] = Depends(require_user)) -> RedirectResponse:
    with docs_cursor(commit=True) as cur:
        cur.execute("UPDATE document_attachments SET include_in_pdf = 1 - include_in_pdf WHERE id=%s AND document_id=%s", (att_id, doc_id))
    return RedirectResponse(f"/documents/{doc_id}", status_code=303)


@app.post("/documents/{doc_id}/toggle-attachments-mode")
def toggle_doc_attachments_mode(doc_id: int, user: dict[str, Any] = Depends(require_user)) -> RedirectResponse:
    with docs_cursor(commit=True) as cur:
        cur.execute("UPDATE accounting_documents SET include_attachments_pdf = 1 - include_attachments_pdf WHERE id=%s", (doc_id,))
    return RedirectResponse(f"/documents/{doc_id}", status_code=303)


@app.post("/documents/{doc_id}/submit")
def submit_document(doc_id: int, user: dict[str, Any] = Depends(require_user)) -> RedirectResponse:
    with docs_cursor(commit=True) as cur:
        cur.execute("UPDATE accounting_documents SET status='PENDING_APPROVAL' WHERE id=%s AND status='DRAFT'", (doc_id,))
    return RedirectResponse(f"/documents/{doc_id}", status_code=303)


@app.post("/documents/{doc_id}/approve")
def approve_doc_route(doc_id: int, user: dict[str, Any] = Depends(require_user)) -> RedirectResponse:
    if user["role"] not in ("ADMIN", "APPROVER"):
        return RedirectResponse(f"/documents/{doc_id}?error=" + urllib.parse.quote("บัญชีของคุณไม่มีสิทธิ์อนุมัติเอกสาร"), status_code=303)
    doc, items, atts = get_document_bundle(doc_id)
    if not doc:
        raise HTTPException(status_code=404)
    pc_status = get_petty_cash_status()
    audit_res = audit_document(doc, items, atts, petty_cash_limit=pc_status["limit"], petty_cash_max_per_tx=pc_status["max_per_tx"], petty_cash_remaining=pc_status["remaining"])
    if not audit_res.can_approve:
        msg = "ยังไม่สามารถอนุมัติได้: " + " | ".join(e.message for e in audit_res.errors)
        return RedirectResponse(f"/documents/{doc_id}?error=" + urllib.parse.quote(msg), status_code=303)
    approve_document(doc_id, user["id"], user["display_name"])
    return RedirectResponse(f"/documents/{doc_id}", status_code=303)


@app.post("/documents/{doc_id}/void")
def void_doc_route(doc_id: int, reason: str = Form("ยกเลิกเอกสาร"), user: dict[str, Any] = Depends(require_user)) -> RedirectResponse:
    if user["role"] not in ("ADMIN", "APPROVER"):
        return RedirectResponse(f"/documents/{doc_id}?error=" + urllib.parse.quote("เฉพาะผู้ดูแลหรือผู้อนุมัติเท่านั้นที่ยกเลิกเอกสารได้"), status_code=303)
    void_document(doc_id, reason, user["id"], user["display_name"])
    return RedirectResponse(f"/documents/{doc_id}", status_code=303)


@app.get("/documents/{doc_id}/pdf")
def document_pdf(doc_id: int, user: dict[str, Any] = Depends(require_user)) -> Response:
    doc, items, atts = get_document_bundle(doc_id)
    if not doc:
        raise HTTPException(status_code=404, detail="ไม่พบเอกสาร")
    cfg = get_all_settings()
    shop = get_shop_info(doc.get("source_db"))
    pdf_bytes = render_document_pdf(doc, items, atts, shop, cfg)
    return Response(
        content=pdf_bytes,
        media_type="application/pdf",
        headers={"Content-Disposition": f'inline; filename="{doc["doc_no"]}.pdf"'},
    )


@app.get("/petty-cash", response_class=HTMLResponse)
def petty_cash_page(request: Request, error: str = "", user: dict[str, Any] = Depends(require_user)) -> HTMLResponse:
    pc = get_petty_cash_status()
    with docs_cursor() as cur:
        cur.execute("SELECT * FROM accounting_documents WHERE doc_type='PC' ORDER BY id DESC LIMIT 20")
        batches = cur.fetchall()
    return templates.TemplateResponse(
        "petty_cash.html",
        {"request": request, "user": user, "pc": pc, "batches": batches, "error": error},
    )


@app.post("/petty-cash/replenish")
async def petty_cash_replenish(request: Request, user: dict[str, Any] = Depends(require_user)) -> RedirectResponse:
    form = await request.form()
    raw_ids = form.getlist("sr_ids")
    sr_ids = [int(x) for x in raw_ids if str(x).isdigit()]
    custodian_name = str(form.get("custodian_name") or "").strip()
    cash_counted_raw = form.get("cash_counted_in_box")
    cash_counted = float(cash_counted_raw) if cash_counted_raw not in (None, "") else None
    try:
        batch_id = create_petty_cash_replenishment_batch(
            sr_ids,
            custodian_name,
            cash_counted,
            actor_user_id=user["id"],
            actor_name=user["display_name"],
        )
        return RedirectResponse(f"/documents/{batch_id}", status_code=303)
    except ValueError as exc:
        return RedirectResponse("/petty-cash?error=" + urllib.parse.quote(str(exc)), status_code=303)


@app.get("/pos-import", response_class=HTMLResponse)
def pos_import_page(request: Request, source_db: str = "", user: dict[str, Any] = Depends(require_user)) -> HTMLResponse:
    cfg = get_all_settings()
    db_src = source_db or cfg.get("default_source_db", settings.pos_company_db)
    pos_list = list_pos_purchase_orders(db_src, limit=40)
    return templates.TemplateResponse(
        "pos_import.html",
        {"request": request, "user": user, "source_db": db_src, "pos_list": pos_list},
    )


@app.get("/reconciliation", response_class=HTMLResponse)
def reconciliation_page(
    request: Request,
    period_type: str = "MONTHLY",
    start_date: str = "",
    end_date: str = "",
    source_db: str = "",
    user: dict[str, Any] = Depends(require_user),
) -> HTMLResponse:
    cfg = get_all_settings()
    db_src = source_db or cfg.get("default_source_db", settings.pos_company_db)
    today = date.today()
    if not start_date or not end_date:
        if period_type == "DAILY":
            start_date = today.isoformat()
            end_date = today.isoformat()
        else:
            start_date = today.replace(day=1).isoformat()
            end_date = today.isoformat()

    stats = fetch_pos_reconciliation_stats(start_date, end_date, db_src)
    with docs_cursor() as cur:
        cur.execute("SELECT * FROM collection_reconciliations ORDER BY id DESC LIMIT 20")
        history = cur.fetchall()

    return templates.TemplateResponse(
        "reconciliation.html",
        {
            "request": request,
            "user": user,
            "period_type": period_type,
            "start_date": start_date,
            "end_date": end_date,
            "source_db": db_src,
            "stats": stats,
            "history": history,
        },
    )


@app.post("/reconciliation/save")
def reconciliation_save(
    period_type: str = Form("MONTHLY"),
    start_date: str = Form(...),
    end_date: str = Form(...),
    source_db: str = Form("sorborikan_company"),
    bank_cash_deposited: float = Form(0.0),
    bank_qr_statement: float = Form(0.0),
    bank_transfer_statement: float = Form(0.0),
    cash_note: str = Form(""),
    qr_note: str = Form(""),
    transfer_note: str = Form(""),
    pp30_before_vat: float = Form(0.0),
    pp30_vat_amount: float = Form(0.0),
    pp30_total_sales: float = Form(0.0),
    pp30_note: str = Form(""),
    user: dict[str, Any] = Depends(require_user),
) -> RedirectResponse:
    stats = fetch_pos_reconciliation_stats(start_date, end_date, source_db)
    report_no = next_reconciliation_no(start_date)
    with docs_cursor(commit=True) as cur:
        cur.execute(
            """
            INSERT INTO collection_reconciliations (
                report_no, period_type, start_date, end_date, source_db,
                pos_cash_total, pos_qr_total, pos_transfer_total, pos_credit_sale_total,
                pos_debt_cash_total, pos_debt_transfer_total, pos_grand_total,
                bank_cash_deposited, bank_qr_statement, bank_transfer_statement,
                cash_note, qr_note, transfer_note,
                pos_before_vat, pos_vat_amount, pos_total_sales,
                pp30_before_vat, pp30_vat_amount, pp30_total_sales, pp30_note,
                status, created_by_user_id
            ) VALUES (
                %s,%s,%s,%s,%s,
                %s,%s,%s,%s,
                %s,%s,%s,
                %s,%s,%s,
                %s,%s,%s,
                %s,%s,%s,
                %s,%s,%s,%s,
                'DRAFT', %s
            )
            """,
            (
                report_no,
                period_type,
                start_date,
                end_date,
                source_db,
                stats["pos_cash_total"],
                stats["pos_qr_total"],
                stats["pos_transfer_total"],
                stats["pos_credit_sale_total"],
                stats["pos_debt_cash_total"],
                stats["pos_debt_transfer_total"],
                stats["pos_grand_total"],
                bank_cash_deposited,
                bank_qr_statement,
                bank_transfer_statement,
                cash_note,
                qr_note,
                transfer_note,
                stats["pos_before_vat"],
                stats["pos_vat_amount"],
                stats["pos_total_sales"],
                pp30_before_vat,
                pp30_vat_amount,
                pp30_total_sales,
                pp30_note,
                user["id"],
            ),
        )
        rec_id = cur.lastrowid
    log_audit(user["id"], user["display_name"], "SAVE_RECONCILIATION", "collection_reconciliations", rec_id)
    return RedirectResponse(f"/reconciliation/{rec_id}/pdf", status_code=303)


@app.get("/reconciliation/{rec_id}/pdf")
def reconciliation_pdf(rec_id: int, user: dict[str, Any] = Depends(require_user)) -> Response:
    with docs_cursor() as cur:
        cur.execute("SELECT * FROM collection_reconciliations WHERE id=%s", (rec_id,))
        rec = cur.fetchone()
    if not rec:
        raise HTTPException(status_code=404, detail="ไม่พบรายงานกระทบยอด")
    cfg = get_all_settings()
    shop = get_shop_info(rec.get("source_db"))
    pdf_bytes = render_reconciliation_pdf(rec, shop, cfg)
    return Response(
        content=pdf_bytes,
        media_type="application/pdf",
        headers={"Content-Disposition": f'inline; filename="{rec["report_no"]}.pdf"'},
    )


@app.get("/settings", response_class=HTMLResponse)
def settings_page(request: Request, msg: str = "", user: dict[str, Any] = Depends(require_user)) -> HTMLResponse:
    cfg = get_all_settings()
    with docs_cursor() as cur:
        cur.execute("SELECT * FROM docs_users ORDER BY id ASC")
        users = cur.fetchall()
    pos_employees = list_pos_employees(cfg.get("default_source_db"))
    return templates.TemplateResponse(
        "settings.html",
        {
            "request": request,
            "user": user,
            "cfg": cfg,
            "users": users,
            "pos_employees": pos_employees,
            "msg": msg,
            "telegram_ready": bool(settings.telegram_bot_token.strip()),
        },
    )


@app.post("/settings/policy")
def settings_policy_save(
    petty_cash_limit: float = Form(1000.0),
    petty_cash_max_per_tx: float = Form(1000.0),
    petty_cash_custodian_name: str = Form(""),
    default_approver_name: str = Form(""),
    default_source_db: str = Form("sorborikan_company"),
    user: dict[str, Any] = Depends(require_user),
) -> RedirectResponse:
    if user["role"] not in ("ADMIN", "APPROVER"):
        return RedirectResponse("/settings?msg=" + urllib.parse.quote("ไม่มีสิทธิ์แก้ไขนโยบาย"), status_code=303)
    update_settings(
        {
            "petty_cash_limit": f"{petty_cash_limit:.2f}",
            "petty_cash_max_per_tx": f"{petty_cash_max_per_tx:.2f}",
            "petty_cash_custodian_name": petty_cash_custodian_name.strip(),
            "default_approver_name": default_approver_name.strip(),
            "default_source_db": default_source_db,
        }
    )
    return RedirectResponse("/settings?msg=" + urllib.parse.quote("บันทึกการตั้งค่าเรียบร้อย"), status_code=303)


@app.post("/settings/users/add")
def settings_add_user(
    username: str = Form(...),
    password: str = Form("123456"),
    display_name: str = Form(...),
    position: str = Form(""),
    id_card: str = Form(""),
    address: str = Form(""),
    phone: str = Form(""),
    role: str = Form("STAFF"),
    pos_employee_id: str = Form(""),
    user: dict[str, Any] = Depends(require_user),
) -> RedirectResponse:
    if user["role"] != "ADMIN":
        return RedirectResponse("/settings?msg=" + urllib.parse.quote("เฉพาะผู้ดูแลระบบเท่านั้น"), status_code=303)
    if role not in ("ADMIN", "APPROVER", "ACCOUNTANT", "STAFF"):
        role = "STAFF"
    pos_emp = int(pos_employee_id) if pos_employee_id.isdigit() else None
    with docs_cursor(commit=True) as cur:
        cur.execute(
            """
            INSERT INTO docs_users (username, password_hash, display_name, position, id_card, address, phone, role, pos_employee_id)
            VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s)
            ON DUPLICATE KEY UPDATE
              display_name = VALUES(display_name),
              position = VALUES(position),
              id_card = VALUES(id_card),
              address = VALUES(address),
              phone = VALUES(phone),
              role = VALUES(role),
              pos_employee_id = VALUES(pos_employee_id)
            """,
            (username.strip(), hash_password(password), display_name.strip(), position.strip(), id_card.strip(), address.strip(), phone.strip(), role, pos_emp),
        )
    return RedirectResponse("/settings?msg=" + urllib.parse.quote("บันทึกข้อมูลพนักงานเรียบร้อย"), status_code=303)


@app.post("/settings/users/{target_uid}/pair-code")
def settings_gen_pair_code(target_uid: int, user: dict[str, Any] = Depends(require_user)) -> RedirectResponse:
    if user["role"] != "ADMIN" and user["id"] != target_uid:
        return RedirectResponse("/settings?msg=" + urllib.parse.quote("ไม่มีสิทธิ์สร้างรหัสจับคู่"), status_code=303)
    code = generate_pair_code_for_user(target_uid)
    return RedirectResponse("/settings?msg=" + urllib.parse.quote(f"รหัสจับคู่ Telegram ใหม่: {code} (พิมพ์ /link {code} ในแชทบอท)"), status_code=303)


@app.post("/settings/users/{target_uid}/unlink-telegram")
def settings_unlink_telegram(target_uid: int, user: dict[str, Any] = Depends(require_user)) -> RedirectResponse:
    if user["role"] != "ADMIN" and user["id"] != target_uid:
        return RedirectResponse("/settings?msg=" + urllib.parse.quote("ไม่มีสิทธิ์ปลดการเชื่อม Telegram"), status_code=303)
    with docs_cursor(commit=True) as cur:
        cur.execute("UPDATE docs_users SET telegram_user_id=NULL, telegram_username='', telegram_pair_code=NULL WHERE id=%s", (target_uid,))
    return RedirectResponse("/settings?msg=" + urllib.parse.quote("ปลดการเชื่อม Telegram เรียบร้อย"), status_code=303)


@app.post("/settings/unbind-hub-group")
def settings_unbind_hub_group(user: dict[str, Any] = Depends(require_user)) -> RedirectResponse:
    if user["role"] != "ADMIN":
        return RedirectResponse("/settings?msg=" + urllib.parse.quote("เฉพาะผู้ดูแลระบบเท่านั้น"), status_code=303)
    set_admin_hub_chat(None)
    return RedirectResponse("/settings?msg=" + urllib.parse.quote("ยกเลิกการผูกห้องกลุ่มรวมบิลคนดูแลเรียบร้อย"), status_code=303)
