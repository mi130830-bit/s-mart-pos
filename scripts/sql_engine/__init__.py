# sql_engine/__init__.py
from .heuristic_sql import (
    VEHICLE_NAME_MAP, ROLE_NAME_MAP, HARDWARE_SYNONYM_MAP,
    parse_smart_product_query, try_fast_heuristic_sql
)
from .sql_formatter import (
    auto_detect_expense_category, record_expense_to_db,
    clean_sql_string, execute_safe_select_query,
    create_auto_po_draft, try_fast_format_answer,
    select_relevant_schema_and_examples, generate_sql_for_query,
    format_data_with_jennie
)
