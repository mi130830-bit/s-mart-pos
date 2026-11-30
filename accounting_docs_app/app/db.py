"""Database layer for sorborikan_docs (RW) and POS databases (Read-Only)."""
from __future__ import annotations

import json
import re
import secrets
from contextlib import contextmanager
from datetime import date, datetime
from decimal import Decimal
from typing import Any, Generator

import pymysql
from pymysql.cursors import DictCursor

from .auth import hash_password
from .config import settings


def _json_default(obj: Any) -> Any:
    if isinstance(obj, Decimal):
        return float(obj)
    if isinstance(obj, (datetime, date)):
        return obj.isoformat()
    raise TypeError(f"Unsupported type: {type(obj)}")


def get_docs_conn() -> pymysql.connections.Connection:
    return pymysql.connect(
        host=settings.db_host,
        port=settings.db_port,
        user=settings.db_user,
        password=settings.db_password,
        database=settings.docs_db_name,
        charset="utf8mb4",
        cursorclass=DictCursor,
        autocommit=False,
    )


def get_pos_conn(db_name: str | None = None) -> pymysql.connections.Connection:
    target = db_name if db_name in (settings.pos_company_db, settings.pos_shop_db) else settings.pos_company_db
    return pymysql.connect(
        host=settings.db_host,
        port=settings.db_port,
        user=settings.db_user,
        password=settings.db_password,
        database=target,
        charset="utf8mb4",
        cursorclass=DictCursor,
        autocommit=True,
    )


@contextmanager
def docs_cursor(commit: bool = False) -> Generator[DictCursor, None, None]:
    conn = get_docs_conn()
    try:
        with conn.cursor() as cur:
            yield cur
        if commit:
            conn.commit()
    except Exception:
        conn.rollback()
        raise
    finally:
        conn.close()


def init_schema() -> None:
    """Create all tables in sorborikan_docs if missing and seed initial settings."""
    statements = [
        """
        CREATE TABLE IF NOT EXISTS app_settings (
            setting_key VARCHAR(100) PRIMARY KEY,
            setting_value TEXT NOT NULL,
            updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci
        """,
        """
        CREATE TABLE IF NOT EXISTS docs_users (
            id INT AUTO_INCREMENT PRIMARY KEY,
            username VARCHAR(80) NOT NULL UNIQUE,
            password_hash VARCHAR(255) NOT NULL,
            display_name VARCHAR(150) NOT NULL,
            position VARCHAR(120) DEFAULT '',
            id_card VARCHAR(20) DEFAULT '',
            address TEXT,
            phone VARCHAR(30) DEFAULT '',
            role ENUM('ADMIN','APPROVER','ACCOUNTANT','STAFF') NOT NULL DEFAULT 'STAFF',
            telegram_user_id BIGINT NULL UNIQUE,
            telegram_username VARCHAR(100) DEFAULT '',
            telegram_pair_code VARCHAR(16) NULL,
            pos_employee_id INT NULL,
            is_active TINYINT(1) NOT NULL DEFAULT 1,
            created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
            updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci
        """,
        """
        CREATE TABLE IF NOT EXISTS accounting_documents (
            id INT AUTO_INCREMENT PRIMARY KEY,
            doc_type ENUM('RV','PV','SR','PC') NOT NULL,
            doc_no VARCHAR(50) NOT NULL UNIQUE,
            doc_date DATE NOT NULL,
            status ENUM('DRAFT','PENDING_APPROVAL','APPROVED','VOID') NOT NULL DEFAULT 'DRAFT',
            source_db VARCHAR(64) NOT NULL DEFAULT 'sorborikan_company',
            pos_po_id INT NULL,
            pos_po_no VARCHAR(80) DEFAULT '',
            pos_supplier_id INT NULL,
            counterparty_name VARCHAR(255) NOT NULL DEFAULT '',
            counterparty_id_card VARCHAR(30) DEFAULT '',
            counterparty_address TEXT,
            counterparty_phone VARCHAR(50) DEFAULT '',
            counterparty_position VARCHAR(120) DEFAULT '',
            payment_method ENUM('CASH','TRANSFER','CHEQUE','PETTY_CASH') NOT NULL DEFAULT 'TRANSFER',
            bank_name VARCHAR(120) DEFAULT '',
            bank_account_no VARCHAR(80) DEFAULT '',
            slip_ref_no VARCHAR(120) DEFAULT '',
            gross_amount DECIMAL(12,2) NOT NULL DEFAULT 0.00,
            wht_total DECIMAL(12,2) NOT NULL DEFAULT 0.00,
            net_amount DECIMAL(12,2) NOT NULL DEFAULT 0.00,
            evidence_flags JSON NULL,
            petty_cash_batch_id INT NULL,
            period_start DATE NULL,
            period_end DATE NULL,
            cash_counted_in_box DECIMAL(12,2) NULL,
            include_attachments_pdf TINYINT(1) NOT NULL DEFAULT 1,
            note TEXT,
            ai_raw_json JSON NULL,
            telegram_chat_id BIGINT NULL,
            telegram_message_id BIGINT NULL,
            created_by_user_id INT NULL,
            approved_by_user_id INT NULL,
            approved_at DATETIME NULL,
            void_reason TEXT,
            created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
            updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
            INDEX idx_doc_type_date (doc_type, doc_date),
            INDEX idx_status (status),
            INDEX idx_pc_batch (petty_cash_batch_id)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci
        """,
        """
        CREATE TABLE IF NOT EXISTS accounting_document_items (
            id INT AUTO_INCREMENT PRIMARY KEY,
            document_id INT NOT NULL,
            line_no INT NOT NULL DEFAULT 1,
            item_date DATE NULL,
            description VARCHAR(500) NOT NULL,
            location_vendor VARCHAR(255) DEFAULT '',
            reason_no_receipt VARCHAR(255) DEFAULT '',
            amount DECIMAL(12,2) NOT NULL DEFAULT 0.00,
            wht_rate DECIMAL(5,2) NOT NULL DEFAULT 0.00,
            wht_amount DECIMAL(12,2) NOT NULL DEFAULT 0.00,
            net_amount DECIMAL(12,2) NOT NULL DEFAULT 0.00,
            note VARCHAR(255) DEFAULT '',
            CONSTRAINT fk_item_doc FOREIGN KEY (document_id) REFERENCES accounting_documents(id) ON DELETE CASCADE
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci
        """,
        """
        CREATE TABLE IF NOT EXISTS document_attachments (
            id INT AUTO_INCREMENT PRIMARY KEY,
            document_id INT NOT NULL,
            file_path VARCHAR(500) NOT NULL,
            original_filename VARCHAR(255) NOT NULL,
            mime_type VARCHAR(100) NOT NULL DEFAULT 'image/jpeg',
            attachment_label VARCHAR(150) NOT NULL DEFAULT 'หลักฐานแนบ',
            include_in_pdf TINYINT(1) NOT NULL DEFAULT 1,
            sort_order INT NOT NULL DEFAULT 1,
            created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
            CONSTRAINT fk_att_doc FOREIGN KEY (document_id) REFERENCES accounting_documents(id) ON DELETE CASCADE
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci
        """,
        """
        CREATE TABLE IF NOT EXISTS collection_reconciliations (
            id INT AUTO_INCREMENT PRIMARY KEY,
            report_no VARCHAR(50) NOT NULL UNIQUE,
            period_type ENUM('DAILY','MONTHLY') NOT NULL DEFAULT 'MONTHLY',
            start_date DATE NOT NULL,
            end_date DATE NOT NULL,
            source_db VARCHAR(64) NOT NULL DEFAULT 'sorborikan_company',
            pos_cash_total DECIMAL(14,2) NOT NULL DEFAULT 0.00,
            pos_qr_total DECIMAL(14,2) NOT NULL DEFAULT 0.00,
            pos_transfer_total DECIMAL(14,2) NOT NULL DEFAULT 0.00,
            pos_credit_sale_total DECIMAL(14,2) NOT NULL DEFAULT 0.00,
            pos_debt_cash_total DECIMAL(14,2) NOT NULL DEFAULT 0.00,
            pos_debt_transfer_total DECIMAL(14,2) NOT NULL DEFAULT 0.00,
            pos_grand_total DECIMAL(14,2) NOT NULL DEFAULT 0.00,
            bank_cash_deposited DECIMAL(14,2) NOT NULL DEFAULT 0.00,
            bank_qr_statement DECIMAL(14,2) NOT NULL DEFAULT 0.00,
            bank_transfer_statement DECIMAL(14,2) NOT NULL DEFAULT 0.00,
            cash_note VARCHAR(300) DEFAULT '',
            qr_note VARCHAR(300) DEFAULT '',
            transfer_note VARCHAR(300) DEFAULT '',
            pos_before_vat DECIMAL(14,2) NOT NULL DEFAULT 0.00,
            pos_vat_amount DECIMAL(14,2) NOT NULL DEFAULT 0.00,
            pos_total_sales DECIMAL(14,2) NOT NULL DEFAULT 0.00,
            pp30_before_vat DECIMAL(14,2) NOT NULL DEFAULT 0.00,
            pp30_vat_amount DECIMAL(14,2) NOT NULL DEFAULT 0.00,
            pp30_total_sales DECIMAL(14,2) NOT NULL DEFAULT 0.00,
            pp30_note VARCHAR(300) DEFAULT '',
            status ENUM('DRAFT','APPROVED') NOT NULL DEFAULT 'DRAFT',
            created_by_user_id INT NULL,
            approved_by_user_id INT NULL,
            approved_at DATETIME NULL,
            created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
            updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci
        """,
        """
        CREATE TABLE IF NOT EXISTS audit_logs (
            id BIGINT AUTO_INCREMENT PRIMARY KEY,
            actor_user_id INT NULL,
            actor_name VARCHAR(150) DEFAULT '',
            action VARCHAR(80) NOT NULL,
            entity_type VARCHAR(60) NOT NULL,
            entity_id INT NULL,
            detail_json JSON NULL,
            created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
            INDEX idx_audit_entity (entity_type, entity_id)
        ) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci
        """,
    ]

    with docs_cursor(commit=True) as cur:
        for sql in statements:
            cur.execute(sql)

        defaults = {
            "petty_cash_limit": "1000.00",
            "petty_cash_max_per_tx": "1000.00",
            "petty_cash_custodian_name": "",
            "default_approver_name": "",
            "default_source_db": settings.pos_company_db,
            "admin_hub_chat_id": "",
            "admin_hub_title": "",
        }
        for k, v in defaults.items():
            cur.execute(
                "INSERT IGNORE INTO app_settings (setting_key, setting_value) VALUES (%s, %s)",
                (k, v),
            )

        # MySQL 8.0-safe column check for Admin Hub Group message references
        for col_name in ("hub_chat_id", "hub_message_id"):
            cur.execute(
                """
                SELECT COUNT(*) AS cnt
                FROM information_schema.COLUMNS
                WHERE TABLE_SCHEMA = DATABASE()
                  AND TABLE_NAME = 'accounting_documents'
                  AND COLUMN_NAME = %s
                """,
                (col_name,),
            )
            if int((cur.fetchone() or {}).get("cnt") or 0) == 0:
                cur.execute(f"ALTER TABLE accounting_documents ADD COLUMN {col_name} BIGINT NULL")

        # Ensure any legacy seeded 'admin' placeholder password cannot bypass S-Link bcrypt auth
        cur.execute(
            "UPDATE docs_users SET password_hash = 'slink_managed' WHERE username = 'admin' AND password_hash LIKE 'pbkdf2_sha256$%'"
        )


def sync_slink_user_to_docs(slink_info: dict[str, Any]) -> dict[str, Any]:
    """Upsert a verified S-Link user into docs_users while preserving custom role/ID/Telegram binding."""
    with docs_cursor(commit=True) as cur:
        cur.execute("SELECT * FROM docs_users WHERE username = %s LIMIT 1", (slink_info["username"],))
        existing = cur.fetchone()
        if existing:
            cur.execute(
                """
                UPDATE docs_users
                SET password_hash = 'slink_managed',
                    display_name = IF(display_name = '' OR display_name = 'ผู้ดูแลระบบ / กรรมการ', %s, display_name),
                    position = IF(position = '', %s, position),
                    id_card = IF(id_card = '', %s, id_card),
                    phone = IF(phone = '', %s, phone),
                    pos_employee_id = COALESCE(pos_employee_id, %s),
                    is_active = 1
                WHERE id = %s
                """,
                (
                    slink_info["display_name"],
                    slink_info.get("position") or "",
                    slink_info.get("id_card") or "",
                    slink_info.get("phone") or "",
                    slink_info.get("pos_employee_id"),
                    existing["id"],
                ),
            )
            cur.execute("SELECT * FROM docs_users WHERE id = %s", (existing["id"],))
            return cur.fetchone()

        cur.execute(
            """
            INSERT INTO docs_users (
                username, password_hash, display_name, position, id_card, phone,
                role, pos_employee_id, is_active
            ) VALUES (%s, 'slink_managed', %s, %s, %s, %s, %s, %s, 1)
            """,
            (
                slink_info["username"],
                slink_info["display_name"],
                slink_info.get("position") or "",
                slink_info.get("id_card") or "",
                slink_info.get("phone") or "",
                slink_info.get("mapped_docs_role") or "STAFF",
                slink_info.get("pos_employee_id"),
            ),
        )
        new_id = cur.lastrowid
        cur.execute("SELECT * FROM docs_users WHERE id = %s", (new_id,))
        return cur.fetchone()


def get_approver_telegram_ids() -> list[int]:
    """Return all linked Telegram user IDs of active ADMIN/APPROVER users."""
    with docs_cursor() as cur:
        cur.execute(
            """
            SELECT telegram_user_id FROM docs_users
            WHERE is_active = 1
              AND role IN ('ADMIN', 'APPROVER')
              AND telegram_user_id IS NOT NULL
            """
        )
        return [int(r["telegram_user_id"]) for r in cur.fetchall()]


def get_admin_hub_chat() -> tuple[int | None, str]:
    """Return configured Telegram Admin Hub Group (chat_id, title), supporting negative IDs."""
    cfg = get_all_settings()
    raw_id = (cfg.get("admin_hub_chat_id") or "").strip()
    title = (cfg.get("admin_hub_title") or "").strip()
    if re.match(r"^-?\d+$", raw_id):
        return int(raw_id), title
    return None, title


def set_admin_hub_chat(chat_id: int | None, title: str = "") -> None:
    """Bind or unbind the Telegram Admin Hub Group in app_settings."""
    if chat_id is None:
        update_settings({"admin_hub_chat_id": "", "admin_hub_title": ""})
    else:
        update_settings({"admin_hub_chat_id": str(chat_id), "admin_hub_title": (title or "").strip()})


def save_hub_message_ref(doc_id: int, hub_chat_id: int, hub_message_id: int) -> None:
    """Record the Telegram message reference posted in the Admin Hub Group."""
    with docs_cursor(commit=True) as cur:
        cur.execute(
            "UPDATE accounting_documents SET hub_chat_id=%s, hub_message_id=%s WHERE id=%s",
            (hub_chat_id, hub_message_id, doc_id),
        )


def get_all_settings() -> dict[str, str]:
    with docs_cursor() as cur:
        cur.execute("SELECT setting_key, setting_value FROM app_settings")
        return {row["setting_key"]: row["setting_value"] for row in cur.fetchall()}


def update_settings(updates: dict[str, str]) -> None:
    with docs_cursor(commit=True) as cur:
        for k, v in updates.items():
            cur.execute(
                """
                INSERT INTO app_settings (setting_key, setting_value) VALUES (%s, %s)
                ON DUPLICATE KEY UPDATE setting_value = VALUES(setting_value)
                """,
                (k, str(v)),
            )


def next_doc_no(doc_type: str, doc_date: date | str) -> str:
    """Generate sequential document number e.g. RV-2569-11-001 (Thai Buddhist Year)."""
    if isinstance(doc_date, str):
        dt = date.fromisoformat(doc_date[:10])
    else:
        dt = doc_date
    be_year = dt.year + 543
    prefix = f"{doc_type.upper()}-{be_year}-{dt.month:02d}-"
    with docs_cursor() as cur:
        cur.execute(
            "SELECT doc_no FROM accounting_documents WHERE doc_no LIKE %s ORDER BY doc_no DESC LIMIT 1",
            (prefix + "%",),
        )
        row = cur.fetchone()
    seq = 1
    if row and row.get("doc_no"):
        tail = row["doc_no"].split("-")[-1]
        if tail.isdigit():
            seq = int(tail) + 1
    return f"{prefix}{seq:03d}"


def next_reconciliation_no(start_date: date | str) -> str:
    dt = date.fromisoformat(start_date[:10]) if isinstance(start_date, str) else start_date
    be_year = dt.year + 543
    prefix = f"REC-{be_year}-{dt.month:02d}-"
    with docs_cursor() as cur:
        cur.execute(
            "SELECT report_no FROM collection_reconciliations WHERE report_no LIKE %s ORDER BY report_no DESC LIMIT 1",
            (prefix + "%",),
        )
        row = cur.fetchone()
    seq = 1
    if row and row.get("report_no"):
        tail = row["report_no"].split("-")[-1]
        if tail.isdigit():
            seq = int(tail) + 1
    return f"{prefix}{seq:03d}"


def get_petty_cash_status() -> dict[str, Any]:
    """Compute current open petty cash spend against the configured fund limit."""
    cfg = get_all_settings()
    limit = float(cfg.get("petty_cash_limit") or 1000.0)
    max_per_tx = float(cfg.get("petty_cash_max_per_tx") or 1000.0)
    with docs_cursor() as cur:
        cur.execute(
            """
            SELECT COALESCE(SUM(net_amount), 0) AS spent, COUNT(*) AS doc_count
            FROM accounting_documents
            WHERE doc_type = 'SR'
              AND payment_method = 'PETTY_CASH'
              AND status IN ('DRAFT', 'PENDING_APPROVAL', 'APPROVED')
              AND petty_cash_batch_id IS NULL
            """
        )
        row = cur.fetchone() or {}
        spent = float(row.get("spent") or 0)
        count = int(row.get("doc_count") or 0)

        cur.execute(
            """
            SELECT * FROM accounting_documents
            WHERE doc_type = 'SR'
              AND payment_method = 'PETTY_CASH'
              AND status IN ('DRAFT', 'PENDING_APPROVAL', 'APPROVED')
              AND petty_cash_batch_id IS NULL
            ORDER BY doc_date ASC, id ASC
            """
        )
        open_docs = cur.fetchall()
    remaining = max(0.0, limit - spent)
    return {
        "limit": limit,
        "max_per_tx": max_per_tx,
        "spent": spent,
        "remaining": remaining,
        "replenish_needed": spent,
        "open_count": count,
        "open_docs": open_docs,
        "custodian_name": cfg.get("petty_cash_custodian_name", ""),
    }


def log_audit(
    actor_user_id: int | None,
    actor_name: str,
    action: str,
    entity_type: str,
    entity_id: int | None = None,
    detail: dict[str, Any] | None = None,
) -> None:
    with docs_cursor(commit=True) as cur:
        cur.execute(
            """
            INSERT INTO audit_logs (actor_user_id, actor_name, action, entity_type, entity_id, detail_json)
            VALUES (%s, %s, %s, %s, %s, %s)
            """,
            (
                actor_user_id,
                actor_name,
                action,
                entity_type,
                entity_id,
                json.dumps(detail or {}, ensure_ascii=False, default=_json_default),
            ),
        )


def _decode_doc_row(row: dict[str, Any] | None) -> dict[str, Any] | None:
    if not row:
        return None
    for json_col in ("evidence_flags", "ai_raw_json"):
        val = row.get(json_col)
        if isinstance(val, str):
            try:
                row[json_col] = json.loads(val)
            except Exception:
                row[json_col] = {}
        elif val is None:
            row[json_col] = {}
    return row


def create_or_update_document(
    payload: dict[str, Any],
    items: list[dict[str, Any]],
    *,
    actor_user_id: int | None = None,
    actor_name: str = "",
    doc_id: int | None = None,
) -> int:
    """Create or update a document and recalculate totals atomically."""
    gross_total = 0.0
    wht_total = 0.0
    net_total = 0.0
    norm_items: list[dict[str, Any]] = []
    for idx, it in enumerate(items, start=1):
        amt = round(float(it.get("amount") or 0), 2)
        rate = round(float(it.get("wht_rate") or 0), 2)
        wht = round(amt * (rate / 100.0), 2)
        net = round(amt - wht, 2)
        gross_total += amt
        wht_total += wht
        net_total += net
        norm_items.append(
            {
                "line_no": idx,
                "item_date": it.get("item_date") or payload.get("doc_date"),
                "description": (it.get("description") or "").strip(),
                "location_vendor": (it.get("location_vendor") or "").strip(),
                "reason_no_receipt": (it.get("reason_no_receipt") or "").strip(),
                "amount": amt,
                "wht_rate": rate,
                "wht_amount": wht,
                "net_amount": net,
                "note": (it.get("note") or "").strip(),
            }
        )

    doc_type = payload["doc_type"].upper()
    doc_date = payload["doc_date"]
    evidence_json = json.dumps(payload.get("evidence_flags") or {}, ensure_ascii=False)
    ai_json = json.dumps(payload.get("ai_raw_json"), ensure_ascii=False, default=_json_default) if payload.get("ai_raw_json") else None

    with docs_cursor(commit=True) as cur:
        if doc_id is None:
            doc_no = payload.get("doc_no") or next_doc_no(doc_type, doc_date)
            cur.execute(
                """
                INSERT INTO accounting_documents (
                    doc_type, doc_no, doc_date, status, source_db,
                    pos_po_id, pos_po_no, pos_supplier_id,
                    counterparty_name, counterparty_id_card, counterparty_address,
                    counterparty_phone, counterparty_position,
                    payment_method, bank_name, bank_account_no, slip_ref_no,
                    gross_amount, wht_total, net_amount, evidence_flags,
                    period_start, period_end, cash_counted_in_box,
                    include_attachments_pdf, note, ai_raw_json,
                    telegram_chat_id, telegram_message_id, created_by_user_id
                ) VALUES (
                    %s, %s, %s, %s, %s,
                    %s, %s, %s,
                    %s, %s, %s,
                    %s, %s,
                    %s, %s, %s, %s,
                    %s, %s, %s, %s,
                    %s, %s, %s,
                    %s, %s, %s,
                    %s, %s, %s
                )
                """,
                (
                    doc_type,
                    doc_no,
                    doc_date,
                    payload.get("status", "DRAFT"),
                    payload.get("source_db", settings.pos_company_db),
                    payload.get("pos_po_id"),
                    payload.get("pos_po_no", ""),
                    payload.get("pos_supplier_id"),
                    payload.get("counterparty_name", ""),
                    payload.get("counterparty_id_card", ""),
                    payload.get("counterparty_address", ""),
                    payload.get("counterparty_phone", ""),
                    payload.get("counterparty_position", ""),
                    payload.get("payment_method", "TRANSFER"),
                    payload.get("bank_name", ""),
                    payload.get("bank_account_no", ""),
                    payload.get("slip_ref_no", ""),
                    round(gross_total, 2),
                    round(wht_total, 2),
                    round(net_total, 2),
                    evidence_json,
                    payload.get("period_start"),
                    payload.get("period_end"),
                    payload.get("cash_counted_in_box"),
                    1 if payload.get("include_attachments_pdf", True) else 0,
                    payload.get("note", ""),
                    ai_json,
                    payload.get("telegram_chat_id"),
                    payload.get("telegram_message_id"),
                    actor_user_id,
                ),
            )
            doc_id = cur.lastrowid
        else:
            cur.execute(
                """
                UPDATE accounting_documents SET
                    doc_date=%s,
                    counterparty_name=%s,
                    counterparty_id_card=%s,
                    counterparty_address=%s,
                    counterparty_phone=%s,
                    counterparty_position=%s,
                    payment_method=%s,
                    bank_name=%s,
                    bank_account_no=%s,
                    slip_ref_no=%s,
                    gross_amount=%s,
                    wht_total=%s,
                    net_amount=%s,
                    evidence_flags=%s,
                    period_start=%s,
                    period_end=%s,
                    cash_counted_in_box=%s,
                    include_attachments_pdf=%s,
                    note=%s
                WHERE id=%s
                """,
                (
                    doc_date,
                    payload.get("counterparty_name", ""),
                    payload.get("counterparty_id_card", ""),
                    payload.get("counterparty_address", ""),
                    payload.get("counterparty_phone", ""),
                    payload.get("counterparty_position", ""),
                    payload.get("payment_method", "TRANSFER"),
                    payload.get("bank_name", ""),
                    payload.get("bank_account_no", ""),
                    payload.get("slip_ref_no", ""),
                    round(gross_total, 2),
                    round(wht_total, 2),
                    round(net_total, 2),
                    evidence_json,
                    payload.get("period_start"),
                    payload.get("period_end"),
                    payload.get("cash_counted_in_box"),
                    1 if payload.get("include_attachments_pdf", True) else 0,
                    payload.get("note", ""),
                    doc_id,
                ),
            )
            cur.execute("DELETE FROM accounting_document_items WHERE document_id=%s", (doc_id,))

        for item in norm_items:
            cur.execute(
                """
                INSERT INTO accounting_document_items
                (document_id, line_no, item_date, description, location_vendor, reason_no_receipt, amount, wht_rate, wht_amount, net_amount, note)
                VALUES (%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s)
                """,
                (
                    doc_id,
                    item["line_no"],
                    item["item_date"],
                    item["description"],
                    item["location_vendor"],
                    item["reason_no_receipt"],
                    item["amount"],
                    item["wht_rate"],
                    item["wht_amount"],
                    item["net_amount"],
                    item["note"],
                ),
            )

    log_audit(actor_user_id, actor_name, "SAVE_DOCUMENT", "accounting_documents", doc_id, {"doc_type": doc_type, "net": net_total})
    return int(doc_id)


def get_document_bundle(doc_id: int) -> tuple[dict[str, Any] | None, list[dict[str, Any]], list[dict[str, Any]]]:
    with docs_cursor() as cur:
        cur.execute(
            """
            SELECT d.*,
                   cu.display_name AS created_by_name,
                   au.display_name AS approved_by_name,
                   b.doc_no AS petty_cash_batch_no
            FROM accounting_documents d
            LEFT JOIN docs_users cu ON cu.id = d.created_by_user_id
            LEFT JOIN docs_users au ON au.id = d.approved_by_user_id
            LEFT JOIN accounting_documents b ON b.id = d.petty_cash_batch_id
            WHERE d.id = %s
            """,
            (doc_id,),
        )
        doc = _decode_doc_row(cur.fetchone())
        if not doc:
            return None, [], []
        cur.execute("SELECT * FROM accounting_document_items WHERE document_id=%s ORDER BY line_no ASC", (doc_id,))
        items = cur.fetchall()
        cur.execute("SELECT * FROM document_attachments WHERE document_id=%s ORDER BY sort_order ASC, id ASC", (doc_id,))
        attachments = cur.fetchall()
        return doc, items, attachments


def add_attachment(
    doc_id: int,
    file_path: str,
    original_filename: str,
    mime_type: str = "image/jpeg",
    label: str = "หลักฐานแนบ",
) -> int:
    with docs_cursor(commit=True) as cur:
        cur.execute("SELECT COALESCE(MAX(sort_order), 0) + 1 AS next_ord FROM document_attachments WHERE document_id=%s", (doc_id,))
        next_ord = int((cur.fetchone() or {}).get("next_ord") or 1)
        cur.execute(
            """
            INSERT INTO document_attachments (document_id, file_path, original_filename, mime_type, attachment_label, include_in_pdf, sort_order)
            VALUES (%s, %s, %s, %s, %s, 1, %s)
            """,
            (doc_id, file_path, original_filename, mime_type, label, next_ord),
        )
        return int(cur.lastrowid)


def create_petty_cash_replenishment_batch(
    sr_ids: list[int],
    custodian_name: str,
    cash_counted: float | None,
    *,
    actor_user_id: int | None,
    actor_name: str,
) -> int:
    """Bundle unbatched SR documents into a new Petty Cash Replenishment Summary (PC)."""
    if not sr_ids:
        raise ValueError("กรุณาเลือกเอกสาร บช.111 อย่างน้อย 1 รายการเพื่อเบิกชดเชย")

    with docs_cursor(commit=True) as cur:
        placeholders = ",".join(["%s"] * len(sr_ids))
        cur.execute(
            f"""
            SELECT * FROM accounting_documents
            WHERE id IN ({placeholders})
              AND doc_type = 'SR'
              AND petty_cash_batch_id IS NULL
              AND status != 'VOID'
            ORDER BY doc_date ASC, id ASC
            FOR UPDATE
            """,
            tuple(sr_ids),
        )
        docs = cur.fetchall()
        if not docs:
            raise ValueError("ไม่พบรายการ บช.111 ที่รอเบิกชดเชย")

        total = sum(float(d["net_amount"]) for d in docs)
        min_date = min(d["doc_date"] for d in docs)
        max_date = max(d["doc_date"] for d in docs)
        today = date.today()
        doc_no = next_doc_no("PC", today)
        cur.execute(
            """
            INSERT INTO accounting_documents (
                doc_type, doc_no, doc_date, status, counterparty_name,
                payment_method, gross_amount, wht_total, net_amount,
                period_start, period_end, cash_counted_in_box,
                include_attachments_pdf, created_by_user_id
            ) VALUES ('PC', %s, %s, 'PENDING_APPROVAL', %s, 'TRANSFER', %s, 0.00, %s, %s, %s, %s, 1, %s)
            """,
            (doc_no, today, custodian_name, round(total, 2), round(total, 2), min_date, max_date, cash_counted, actor_user_id),
        )
        batch_id = int(cur.lastrowid)

        for idx, sr in enumerate(docs, start=1):
            cur.execute("SELECT description FROM accounting_document_items WHERE document_id=%s ORDER BY line_no ASC LIMIT 1", (sr["id"],))
            first_item = cur.fetchone()
            desc = (first_item or {}).get("description") or f"บช.111 {sr['doc_no']}"
            cur.execute(
                """
                INSERT INTO accounting_document_items
                (document_id, line_no, item_date, description, location_vendor, reason_no_receipt, amount, wht_rate, wht_amount, net_amount, note)
                VALUES (%s, %s, %s, %s, %s, %s, %s, 0.00, 0.00, %s, %s)
                """,
                (
                    batch_id,
                    idx,
                    sr["doc_date"],
                    desc,
                    sr.get("counterparty_name") or "-",
                    "บช.111",
                    sr["net_amount"],
                    sr["net_amount"],
                    sr["doc_no"],
                ),
            )
            cur.execute("UPDATE accounting_documents SET petty_cash_batch_id=%s WHERE id=%s", (batch_id, sr["id"]))

    log_audit(actor_user_id, actor_name, "CREATE_PC_BATCH", "accounting_documents", batch_id, {"sr_ids": sr_ids, "total": total})
    return batch_id


def approve_document(doc_id: int, actor_user_id: int | None, actor_name: str) -> None:
    with docs_cursor(commit=True) as cur:
        cur.execute(
            """
            UPDATE accounting_documents
            SET status='APPROVED', approved_by_user_id=%s, approved_at=NOW()
            WHERE id=%s AND status != 'VOID'
            """,
            (actor_user_id, doc_id),
        )
    log_audit(actor_user_id, actor_name, "APPROVE_DOCUMENT", "accounting_documents", doc_id)


def void_document(doc_id: int, reason: str, actor_user_id: int | None, actor_name: str) -> None:
    with docs_cursor(commit=True) as cur:
        cur.execute(
            """
            UPDATE accounting_documents
            SET status='VOID', void_reason=%s
            WHERE id=%s
            """,
            (reason, doc_id),
        )
        # Release any linked SR docs if voiding a PC batch
        cur.execute("UPDATE accounting_documents SET petty_cash_batch_id=NULL WHERE petty_cash_batch_id=%s", (doc_id,))
    log_audit(actor_user_id, actor_name, "VOID_DOCUMENT", "accounting_documents", doc_id, {"reason": reason})


def generate_pair_code_for_user(user_id: int) -> str:
    code = f"{secrets.randbelow(900000) + 100000}"
    with docs_cursor(commit=True) as cur:
        cur.execute("UPDATE docs_users SET telegram_pair_code=%s WHERE id=%s", (code, user_id))
    return code
