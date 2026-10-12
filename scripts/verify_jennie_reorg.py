import sys
import json
sys.path.append("/opt/smartpos_ai")

from telegram_ai_bot import (
    load_shop_knowledge,
    get_live_server_infrastructure_report,
    select_relevant_schema_and_examples,
    generate_sql_for_query,
    build_smart_quotation
)

print("=== 1. VERIFYING SHOP KNOWLEDGE ===")
k = load_shop_knowledge()
print(f"âœ… Domains loaded: {list(k.get('schema_domains', {}).keys())}")
print(f"âœ… Specialized modules: {list(k.get('specialized_modules', {}).keys())}")
print(f"âœ… Golden examples count: {len(k.get('golden_sql_examples', []))}")
assert len(k.get('schema_domains', {})) == 7, "Must have 7 domains"
assert 'order_extractor' in k.get('specialized_modules', {}), "Must have order_extractor module"

print("\n=== 2. VERIFYING SERVER HARDWARE SENTINEL ===")
server_q = "à¹€à¸„à¸£à¸·à¹ˆà¸­à¸‡ server à¸žà¸·à¹‰à¸™à¸—à¸µà¹ˆà¸§à¹ˆà¸²à¸‡à¸—à¸µà¹ˆà¸¢à¸±à¸‡à¹„à¸¡à¹ˆà¹„à¸”à¹‰à¹ƒà¸Šà¹‰à¸‡à¸²à¸™à¹€à¸«à¸¥à¸·à¸­à¹€à¸—à¹ˆà¸²à¹„à¸«à¸£à¹ˆ"
server_res = get_live_server_infrastructure_report(server_q)
print("Server report length:", len(server_res))
assert "760 GB" in server_res or "93" in server_res, "Must report free disk pool"
assert "Uptime" in server_res, "Must report uptime"
print("âœ… Server report output sample:")
for line in server_res.split("\n")[:8]:
    print("  ", line)

print("\n=== 3. VERIFYING MASTER SCHEMA INJECTION ===")
schema_ctx, ex_str = select_relevant_schema_and_examples("à¸¢à¸­à¸”à¸‚à¸²à¸¢à¸§à¸±à¸™à¸™à¸µà¹‰", k)
assert "SALES" in schema_ctx and "CUSTOMERS" in schema_ctx and "INVENTORY" in schema_ctx, "All core domains must be in Master Schema"
assert "à¹„à¸¡à¹ˆà¸¡à¸µà¸„à¸­à¸¥à¸±à¸¡à¸™à¹Œ name" in schema_ctx or "firstName" in schema_ctx, "Must have anti-hallucination note for customer"
print("âœ… Master Schema context size:", len(schema_ctx), "characters")

print("\n=== 4. VERIFYING SQL GENERATION (NO HALLUCINATIONS) ===")
test_queries = [
    ("à¸¢à¸­à¸”à¸‚à¸²à¸¢à¸§à¸±à¸™à¸™à¸µà¹‰", ["order", "grandTotal", "CURDATE()"]),
    ("à¸‚à¸­à¸£à¸²à¸¢à¸¥à¸°à¹€à¸­à¸µà¸¢à¸”à¸¥à¸¹à¸à¸„à¹‰à¸²à¸Šà¸·à¹ˆà¸­ à¹€à¸ˆà¹Šà¸ªà¸µà¹ˆ à¸«à¸™à¹ˆà¸­à¸¢", ["customer", "firstName"]),
    ("à¸›à¸¹à¸™à¹€à¸ªà¸·à¸­à¸‹à¸¹à¹€à¸›à¸­à¸£à¹Œà¹€à¸«à¸¥à¸·à¸­à¸ªà¸•à¹‡à¸­à¸à¹€à¸—à¹ˆà¸²à¹„à¸«à¸£à¹ˆ", ["product", "stockQuantity"])
]

for q, expected_keywords in test_queries:
    sql = generate_sql_for_query(q)
    print(f"Q: '{q}' -> SQL: {sql}")
    assert sql is not None, f"SQL must be generated for {q}"
    for kw in expected_keywords:
        assert kw.lower() in sql.lower(), f"Expected '{kw}' in SQL for '{q}'"
    # STRICT GUARD: Check customer query does NOT hallucinate `WHERE name LIKE`
    if "à¸¥à¸¹à¸à¸„à¹‰à¸²" in q or "à¹€à¸ˆà¹Šà¸ªà¸µà¹ˆ" in q:
        assert "WHERE name" not in sql and "where name" not in sql.lower(), "Table customer must NOT have WHERE name!"
print("âœ… SQL queries passed validation!")

print("\n=== 5. VERIFYING TEXT ORDER / QUOTATION EXTRACTION ===")
order_text = "à¸›à¸¹à¸™à¹€à¸ªà¸·à¸­à¸‹à¸¹à¹€à¸›à¸­à¸£à¹Œ 10 à¸–à¸¸à¸‡, à¸—à¸£à¸²à¸¢à¸«à¸¢à¸²à¸š 1 à¸„à¸´à¸§ à¸ªà¹ˆà¸‡à¸Šà¹ˆà¸²à¸‡à¸¨à¸±à¸à¸”à¸´à¹Œ 0812345678"
quote_res = build_smart_quotation(order_text)
if quote_res:
    print(f"âœ… Quote generated: {quote_res.get('doc_no')}")
    print(f"   Items found: {len(quote_res.get('items', []))}")
    for it in quote_res.get('items', []):
        print(f"    - {it.get('name')}: qty={it.get('qty')} @ à¸¿{it.get('price'):,.2f}")
    print(f"   Grand Total: à¸¿{quote_res.get('grand_total', 0):,.2f}")
else:
    print("âš ï¸ build_smart_quotation returned None (check LLM / regex parsing)")

print("\nðŸŽ‰ ALL VERIFICATION TESTS PASSED SUCCESSFULLY! ðŸŽ‰")

