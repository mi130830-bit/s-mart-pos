"""
SmartPOS Invoice Engine - Backward Compatibility Layer
Delegates to the modular invoice_engine package.
"""
from invoice_engine import (
    parse_and_process_invoice,
    create_purchase_order_from_invoice,
    execute_invoice_stock_in,
    get_invoice_drafts,
    save_invoice_draft,
    update_invoice_draft_status,
    SUPPLIER_PROFILES,
    detect_supplier_profile
)

