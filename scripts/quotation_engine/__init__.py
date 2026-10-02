# quotation_engine/__init__.py
from .quotation_builder import (
    find_customer_candidates, find_customer_by_name, render_quotation_html,
    make_quotation_markup, find_product_by_keyword, extract_order_items_llm,
    smart_find_product, build_smart_quotation, create_online_order_from_quote,
    push_quotation_to_line, process_order_photo
)
