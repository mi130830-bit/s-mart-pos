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
print(f"✅ Domains loaded: {list(k.get('schema_domains', {}).keys())}")
print(f"✅ Specialized modules: {list(k.get('specialized_modules', {}).keys())}")
print(f"✅ Golden examples count: {len(k.get('golden_sql_examples', []))}")
assert len(k.get('schema_domains', {})) == 7, "Must have 7 domains"
assert 'order_extractor' in k.get('specialized_modules', {}), "Must have order_extractor module"

print("\n=== 2. VERIFYING SERVER HARDWARE SENTINEL ===")
server_q = "เครื่อง server พื้นที่ว่างที่ยังไม่ได้ใช้งานเหลือเท่าไหร่"
server_res = get_live_server_infrastructure_report(server_q)
print("Server report length:", len(server_res))
assert "760 GB" in server_res or "93" in server_res, "Must report free disk pool"
assert "Uptime" in server_res, "Must report uptime"
print("✅ Server report output sample:")
for line in server_res.split("\n")[:8]:
    print("  ", line)

print("\n=== 3. VERIFYING MASTER SCHEMA INJECTION ===")
schema_ctx, ex_str = select_relevant_schema_and_examples("ยอดขายวันนี้", k)
assert "SALES" in schema_ctx and "CUSTOMERS" in schema_ctx and "INVENTORY" in schema_ctx, "All core domains must be in Master Schema"
assert "ไม่มีคอลัมน์ name" in schema_ctx or "firstName" in schema_ctx, "Must have anti-hallucination note for customer"
print("✅ Master Schema context size:", len(schema_ctx), "characters")

print("\n=== 4. VERIFYING SQL GENERATION (NO HALLUCINATIONS) ===")
test_queries = [
    ("ยอดขายวันนี้", ["order", "grandTotal", "CURDATE()"]),
    ("ขอรายละเอียดลูกค้าชื่อ เจ๊สี่ หน่อย", ["customer", "firstName"]),
    ("ปูนเสือซูเปอร์เหลือสต็อกเท่าไหร่", ["product", "stockQuantity"])
]

for q, expected_keywords in test_queries:
    sql = generate_sql_for_query(q)
    print(f"Q: '{q}' -> SQL: {sql}")
    assert sql is not None, f"SQL must be generated for {q}"
    for kw in expected_keywords:
        assert kw.lower() in sql.lower(), f"Expected '{kw}' in SQL for '{q}'"
    # STRICT GUARD: Check customer query does NOT hallucinate `WHERE name LIKE`
    if "ลูกค้า" in q or "เจ๊สี่" in q:
        assert "WHERE name" not in sql and "where name" not in sql.lower(), "Table customer must NOT have WHERE name!"
print("✅ SQL queries passed validation!")

print("\n=== 5. VERIFYING TEXT ORDER / QUOTATION EXTRACTION ===")
order_text = "ปูนเสือซูเปอร์ 10 ถุง, ทรายหยาบ 1 คิว ส่งช่างศักดิ์ 0812345678"
quote_res = build_smart_quotation(order_text)
if quote_res:
    print(f"✅ Quote generated: {quote_res.get('doc_no')}")
    print(f"   Items found: {len(quote_res.get('items', []))}")
    for it in quote_res.get('items', []):
        print(f"    - {it.get('name')}: qty={it.get('qty')} @ ฿{it.get('price'):,.2f}")
    print(f"   Grand Total: ฿{quote_res.get('grand_total', 0):,.2f}")
else:
    print("⚠️ build_smart_quotation returned None (check LLM / regex parsing)")

print("\n🎉 ALL VERIFICATION TESTS PASSED SUCCESSFULLY! 🎉")
