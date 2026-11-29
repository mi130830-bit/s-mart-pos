"""Read-Only Connector to POS MySQL Databases (sorborikan_company & sorborikan).

Pulls shop info, suppliers, purchase orders (with payment slips), employees,
POS collections by payment method, and PP30 tax invoice totals.
"""
from __future__ import annotations

import json
from datetime import date
from typing import Any

import bcrypt

from .config import settings
from .db import get_pos_conn


def _map_slink_role(slink_role: str | None) -> str:
    r = (slink_role or "").upper().strip()
    if r == "ADMIN":
        return "ADMIN"
    if r == "HR":
        return "APPROVER"
    return "STAFF"


def _verify_bcrypt(password: str, db_hash: str) -> bool:
    if not db_hash:
        return False
    raw = db_hash.strip()
    if raw.startswith(("$2a$", "$2b$", "$2y$")):
        # Python bcrypt accepts $2b$ and $2a$; normalize $2y$ -> $2b$
        if raw.startswith("$2y$"):
            raw = "$2b$" + raw[4:]
        try:
            return bcrypt.checkpw(password.encode("utf-8"), raw.encode("utf-8"))
        except Exception:
            return False
    return False


def authenticate_slink_user(username: str, password: str) -> tuple[str, dict[str, Any] | None]:
    """Authenticate username/password directly against S-Link/POS user table (bcrypt).

    Checks sorborikan.user first, then sorborikan_company.user.
    Returns (status, user_info) where status is 'OK' | 'DISABLED' | 'WRONG_PASSWORD' | 'NOT_FOUND'.
    """
    uname = (username or "").strip()
    if not uname:
        return "NOT_FOUND", None

    found_row: dict[str, Any] | None = None
    found_db: str | None = None
    for db_name in (settings.pos_shop_db, settings.pos_company_db):
        conn = get_pos_conn(db_name)
        try:
            with conn.cursor() as cur:
                cur.execute(
                    "SELECT id, username, passwordHash, displayName, role, isActive FROM `user` WHERE username=%s LIMIT 1",
                    (uname,),
                )
                row = cur.fetchone()
                if row:
                    found_row = row
                    found_db = db_name
                    break
        finally:
            conn.close()

    if not found_row or not found_db:
        return "NOT_FOUND", None
    if int(found_row.get("isActive") or 0) != 1:
        return "DISABLED", None
    if not _verify_bcrypt(password or "", found_row.get("passwordHash") or ""):
        return "WRONG_PASSWORD", None

    emp: dict[str, Any] = {}
    conn = get_pos_conn(found_db)
    try:
        with conn.cursor() as cur:
            cur.execute(
                """
                SELECT id, display_name, position, id_card, phone, role_type
                FROM employee_profile
                WHERE user_id = %s AND is_active = 1
                LIMIT 1
                """,
                (found_row["id"],),
            )
            emp = cur.fetchone() or {}
    finally:
        conn.close()

    return "OK", {
        "pos_user_id": int(found_row["id"]),
        "username": found_row["username"],
        "display_name": emp.get("display_name") or found_row.get("displayName") or found_row["username"],
        "slink_role": found_row.get("role") or "CASHIER",
        "mapped_docs_role": _map_slink_role(found_row.get("role")),
        "pos_employee_id": int(emp["id"]) if emp.get("id") else None,
        "position": emp.get("position") or found_row.get("role") or "",
        "id_card": emp.get("id_card") or "",
        "phone": emp.get("phone") or "",
    }


def is_slink_user_active(username: str) -> bool:
    """Return False if a S-Link user exists in POS DB and has been deactivated (isActive=0)."""
    uname = (username or "").strip()
    if not uname:
        return False
    for db_name in (settings.pos_shop_db, settings.pos_company_db):
        conn = get_pos_conn(db_name)
        try:
            with conn.cursor() as cur:
                cur.execute("SELECT isActive FROM `user` WHERE username=%s LIMIT 1", (uname,))
                row = cur.fetchone()
                if row is not None:
                    return int(row.get("isActive") or 0) == 1
        finally:
            conn.close()
    # Non-S-Link local account (e.g. external accountant) -> rely on docs_users.is_active
    return True


def get_shop_info(db_name: str | None = None) -> dict[str, str]:
    target = db_name or settings.pos_company_db
    conn = get_pos_conn(target)
    try:
        with conn.cursor() as cur:
            cur.execute(
                """
                SELECT setting_key, setting_value
                FROM system_settings
                WHERE setting_key IN ('shop_name','shop_address','shop_phone','shop_tax_id','shop_short_name','shop_short_address')
                """
            )
            rows = {r["setting_key"]: r["setting_value"] for r in cur.fetchall()}
    finally:
        conn.close()

    return {
        "name": rows.get("shop_name") or "บริษัท ส.บริการ ท่าข้าม จำกัด",
        "address": rows.get("shop_address") or "923/1 ม.1 ต.ท่าข้าม อ.ชนแดน จ.เพชรบูรณ์ 67150",
        "phone": rows.get("shop_phone") or "085-1377402, 086-1991923",
        "tax_id": rows.get("shop_tax_id") or "0675569002388",
    }


def list_pos_suppliers(db_name: str | None = None, query: str = "") -> list[dict[str, Any]]:
    conn = get_pos_conn(db_name)
    try:
        with conn.cursor() as cur:
            if query.strip():
                like = f"%{query.strip()}%"
                cur.execute(
                    """
                    SELECT id, code, name, taxId, taxBranch, phone, address
                    FROM supplier
                    WHERE name LIKE %s OR taxId LIKE %s OR code LIKE %s
                    ORDER BY name ASC
                    LIMIT 50
                    """,
                    (like, like, like),
                )
            else:
                cur.execute(
                    "SELECT id, code, name, taxId, taxBranch, phone, address FROM supplier ORDER BY name ASC LIMIT 100"
                )
            return cur.fetchall()
    finally:
        conn.close()


def list_pos_purchase_orders(db_name: str | None = None, limit: int = 40) -> list[dict[str, Any]]:
    conn = get_pos_conn(db_name)
    try:
        with conn.cursor() as cur:
            cur.execute(
                """
                SELECT po.id, po.documentNo, po.supplierId, po.totalAmount, po.status,
                       po.isPaid, po.paidAt, po.paymentMethod, po.paymentBank,
                       po.slipImageUrl, po.paymentNote, po.createdAt, po.owner_type,
                       s.name AS supplierName, s.taxId AS supplierTaxId,
                       s.address AS supplierAddress, s.phone AS supplierPhone
                FROM purchase_order po
                LEFT JOIN supplier s ON s.id = po.supplierId
                WHERE po.status != 'CANCELLED'
                ORDER BY po.createdAt DESC
                LIMIT %s
                """,
                (limit,),
            )
            return cur.fetchall()
    finally:
        conn.close()


def get_pos_purchase_order(po_id: int, db_name: str | None = None) -> dict[str, Any] | None:
    conn = get_pos_conn(db_name)
    try:
        with conn.cursor() as cur:
            cur.execute(
                """
                SELECT po.*, s.name AS supplierName, s.taxId AS supplierTaxId,
                       s.address AS supplierAddress, s.phone AS supplierPhone
                FROM purchase_order po
                LEFT JOIN supplier s ON s.id = po.supplierId
                WHERE po.id = %s
                """,
                (po_id,),
            )
            return cur.fetchone()
    finally:
        conn.close()


def list_pos_employees(db_name: str | None = None) -> list[dict[str, Any]]:
    conn = get_pos_conn(db_name)
    try:
        with conn.cursor() as cur:
            cur.execute(
                """
                SELECT ep.id AS employee_id, ep.user_id, ep.display_name, ep.display_name_en,
                       ep.id_card, ep.phone, ep.position, ep.role_type, ep.is_active,
                       u.username
                FROM employee_profile ep
                LEFT JOIN user u ON u.id = ep.user_id
                WHERE ep.is_active = 1
                ORDER BY ep.sort_order ASC, ep.id ASC
                """
            )
            return cur.fetchall()
    finally:
        conn.close()


def fetch_pos_reconciliation_stats(
    start_date: date | str,
    end_date: date | str,
    db_name: str | None = None,
) -> dict[str, Any]:
    """Aggregate POS sales & debt repayments by payment channel + tax_invoices PP30 totals."""
    target = db_name or settings.pos_company_db
    s_str = f"{str(start_date)[:10]} 00:00:00"
    e_str = f"{str(end_date)[:10]} 23:59:59"

    conn = get_pos_conn(target)
    try:
        with conn.cursor() as cur:
            # 1) Orders by paymentMethod (single & split)
            cur.execute(
                """
                SELECT o.id, o.grandTotal, o.received, o.paymentMethod, o.status,
                       o.total, o.discount
                FROM `order` o
                WHERE o.createdAt BETWEEN %s AND %s
                  AND o.status = 'COMPLETED'
                """,
                (s_str, e_str),
            )
            orders = cur.fetchall()

            # Check order_payment breakdown where present
            cur.execute(
                """
                SELECT op.orderId, op.paymentMethod, op.method, op.amount
                FROM order_payment op
                INNER JOIN `order` o ON o.id = op.orderId
                WHERE o.createdAt BETWEEN %s AND %s
                  AND o.status = 'COMPLETED'
                """,
                (s_str, e_str),
            )
            op_map: dict[int, list[dict[str, Any]]] = {}
            for op in cur.fetchall():
                op_map.setdefault(int(op["orderId"]), []).append(op)

            cash_sales = 0.0
            qr_sales = 0.0
            transfer_sales = 0.0
            credit_sales = 0.0
            total_completed_sales = 0.0

            for o in orders:
                gt = float(o.get("grandTotal") or 0)
                total_completed_sales += gt
                oid = int(o["id"])
                if oid in op_map:
                    mapped_sum = 0.0
                    for op in op_map[oid]:
                        amt = float(op.get("amount") or 0)
                        m = (op.get("paymentMethod") or op.get("method") or "").upper()
                        mapped_sum += amt
                        if "QR" in m or "PROMPT" in m:
                            qr_sales += amt
                        elif "TRANSFER" in m:
                            transfer_sales += amt
                        elif "CREDIT" in m:
                            credit_sales += amt
                        else:
                            cash_sales += amt
                    if abs(gt - mapped_sum) > 0.01 and mapped_sum == 0:
                        cash_sales += gt
                else:
                    pm = (o.get("paymentMethod") or "CASH").upper()
                    parts = [p.strip() for p in pm.split(",") if p.strip()]
                    if len(parts) == 1:
                        p = parts[0]
                        if "QR" in p or "PROMPT" in p:
                            qr_sales += gt
                        elif "TRANSFER" in p:
                            transfer_sales += gt
                        elif "CREDIT" in p:
                            credit_sales += gt
                        else:
                            cash_sales += gt
                    else:
                        # Fallback when split order lacks order_payment rows: attribute cash first if received > 0
                        if "CREDIT" in parts and len(parts) == 2:
                            recv = min(gt, float(o.get("received") or 0))
                            rem = max(0.0, gt - recv)
                            if "QR" in parts or "PROMPTPAY" in parts:
                                qr_sales += recv
                            else:
                                cash_sales += recv
                            credit_sales += rem
                        elif "QR" in parts or "PROMPTPAY" in parts:
                            qr_sales += gt
                        else:
                            cash_sales += gt

            # 2) Debt repayments received in cash / transfer
            cur.execute(
                """
                SELECT COALESCE(SUM(netCash), 0) AS debt_cash,
                       COALESCE(SUM(transferAmount), 0) AS debt_transfer
                FROM debt_payment_receipt
                WHERE createdAt BETWEEN %s AND %s
                  AND status = 'COMPLETED'
                """,
                (s_str, e_str),
            )
            debt_row = cur.fetchone() or {}
            debt_cash = float(debt_row.get("debt_cash") or 0)
            debt_transfer = float(debt_row.get("debt_transfer") or 0)

            # 3) Full tax invoices issued (for reference alongside POS total)
            cur.execute(
                """
                SELECT COUNT(*) AS inv_count,
                       COALESCE(SUM(total_before_vat), 0) AS full_before_vat,
                       COALESCE(SUM(vat_amount), 0) AS full_vat,
                       COALESCE(SUM(grand_total), 0) AS full_grand
                FROM tax_invoices
                WHERE created_at BETWEEN %s AND %s
                  AND is_cancelled = 0
                  AND status = 'COMPLETED'
                """,
                (s_str, e_str),
            )
            tax_row = cur.fetchone() or {}
    finally:
        conn.close()

    # POS VAT-inclusive extraction (7/107)
    pos_before_vat = round(total_completed_sales / 1.07, 2)
    pos_vat = round(total_completed_sales - pos_before_vat, 2)
    total_cash_in = round(cash_sales + debt_cash, 2)
    total_qr_in = round(qr_sales, 2)
    total_transfer_in = round(transfer_sales + debt_transfer, 2)
    grand_collected = round(total_cash_in + total_qr_in + total_transfer_in, 2)

    return {
        "source_db": target,
        "order_count": len(orders),
        "pos_cash_sales": round(cash_sales, 2),
        "pos_debt_cash_total": round(debt_cash, 2),
        "pos_cash_total": total_cash_in,
        "pos_qr_total": total_qr_in,
        "pos_transfer_sales": round(transfer_sales, 2),
        "pos_debt_transfer_total": round(debt_transfer, 2),
        "pos_transfer_total": total_transfer_in,
        "pos_credit_sale_total": round(credit_sales, 2),
        "pos_grand_total": grand_collected,
        "pos_before_vat": pos_before_vat,
        "pos_vat_amount": pos_vat,
        "pos_total_sales": round(total_completed_sales, 2),
        "full_tax_inv_count": int(tax_row.get("inv_count") or 0),
        "full_tax_inv_total": round(float(tax_row.get("full_grand") or 0), 2),
    }
