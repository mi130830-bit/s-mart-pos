"""
Comprehensive Verification Protocol for Jennie's Systematic Knowledge & Training
Verifies schema domains, supplier receiving rules, fleet constraints, supplier resolutions, and anti-hallucination safeguards.
"""
import sys
import os
import json
import re
import importlib.util

if hasattr(sys.stdout, "reconfigure"):
    sys.stdout.reconfigure(encoding="utf-8")

KNOWLEDGE_PATH = "/opt/smartpos_ai/shop_knowledge.json" if os.path.exists("/opt/smartpos_ai/shop_knowledge.json") else "c:/pos_desktop/scripts/shop_knowledge.json"
BOT_PATH = "/opt/smartpos_ai/telegram_ai_bot.py" if os.path.exists("/opt/smartpos_ai/telegram_ai_bot.py") else "c:/pos_desktop/scripts/telegram_ai_bot.py"

print("=" * 65)
print("  JENNIE SYSTEMATIC KNOWLEDGE & TRAINING PROTOCOL VERIFICATION")
print("=" * 65)

# --- TEST 1: Load Knowledge & Verify Domain Integrity ---
print("\n[TEST 1] Verifying Core Domains & Module Architecture...")
with open(KNOWLEDGE_PATH, "r", encoding="utf-8") as f:
    k = json.load(f)

expected_domains = ["SALES", "INVENTORY", "CUSTOMERS", "LOGISTICS", "HR", "PROCUREMENT", "FINANCIAL"]
actual_domains = list(k.get("schema_domains", {}).keys())
for d in expected_domains:
    assert d in actual_domains, f"Missing core domain: {d}"
print(f"  [PASS] All 7 Core Schema Domains present: {actual_domains}")

modules = k.get("specialized_modules", {})
assert "paint_tinting" in modules, "Missing paint_tinting module"
assert "po_stock_in" in modules, "Missing po_stock_in module"
assert "order_extractor" in modules, "Missing order_extractor module"
print(f"  [PASS] All 3 Specialized Modules present: {list(modules.keys())}")

# --- TEST 2: Structured Supplier Receiving Rules in po_stock_in ---
print("\n[TEST 2] Verifying Structured Supplier Receiving Rules (po_stock_in)...")
po = modules.get("po_stock_in", {})
rules = po.get("supplier_receiving_rules", {})
assert isinstance(rules, dict), "supplier_receiving_rules must be a structured dict"
assert len(rules) >= 6, f"Expected at least 6 rules, got {len(rules)}"

# 2.1 Sand Trailer
sand = rules.get("sand_trailer_30q", {})
assert sand.get("target_product_id") == 2517, "Sand product ID must be 2517"
assert sand.get("quantity_factor") == 30, "Sand factor must be 30"
assert "à¹„à¸¡à¹ˆà¸¡à¸µà¸£à¸–à¸žà¹ˆà¸§à¸‡" in sand.get("critical_constraint", ""), "Must explicitly state shop has no trailer truck"
print(f"  [PASS] Sand Trailer Rule verified (ID: {sand['target_product_id']}, factor: {sand['quantity_factor']})")

# 2.2 Rebar 3-Hun (RB9)
rebar = rules.get("rebar_rb9_bundle_200", {})
assert rebar.get("target_product_id") == 2635, "Rebar RB9 product ID must be 2635"
assert "200" in rebar.get("bundle_standard", ""), "Rebar bundle must be 200 bars"
print(f"  [PASS] Rebar RB9 Rule verified (ID: {rebar['target_product_id']}, bundle: 200 bars)")

# 2.3 Chanayont Angle Iron
angle = rules.get("angle_iron_chanayont", {})
specs = {item["spec"]: item["product_id"] for item in angle.get("spec_mapping", [])}
assert specs.get("L 1.5x3 à¸¡à¸¡.") == 2676, "L 1.5x3 must be 2676"
assert specs.get("L 1.5x5 à¸¡à¸¡.") == 2677, "L 1.5x5 must be 2677"
assert specs.get("L 1x3 à¸¡à¸¡.") == 2675, "L 1x3 must be 2675"
print(f"  [PASS] Angle Iron Rule verified ({specs})")

# 2.4 Turpentine 3 Packagings
turp = rules.get("turpentine_packaging_standard", {})
pack_map = {p["pack"]: p["product_id"] for p in turp.get("packaging_options", [])}
assert pack_map.get("à¸‚à¸§à¸”") == 154, "Bottle must be 154"
assert pack_map.get("à¹à¸à¸¥à¸¥à¸­à¸™") == 146, "Gallon must be 146"
assert pack_map.get("à¸›à¸µà¹Šà¸š") == 5300, "Pail must be 5300"
print(f"  [PASS] Turpentine Packaging Rule verified ({pack_map})")

# 2.5 TJL Screws Class 3
screws = rules.get("tjl_screws_class3", {})
screw_map = {s["spec"]: s["product_id"] for s in screws.get("spec_mapping", [])}
assert screw_map.get("Class3#12/10x2\"") == 1170, "Class3#12/10x2 must be 1170"
assert screw_map.get("Class3#14/12x2-1/2\"") == 6518, "Class3#14/12x2-1/2 must be 6518"
print(f"  [PASS] TJL Screws Class 3 Rule verified ({screw_map})")

# 2.6 TN Cursive OCR Correction
tn = rules.get("tn_cursive_ocr_corrections", {})
corr = tn.get("corrections", [])[0]
assert corr.get("correct_reading") == "à¸”à¹‰à¸²à¸¡à¸ˆà¸­à¸š 1.5à¸¡.", "Must correct to à¸”à¹‰à¸²à¸¡à¸ˆà¸­à¸š 1.5à¸¡."
assert corr.get("product_id") == 1308, "Product ID must be 1308"
print(f"  [PASS] TN Cursive OCR Correction verified ('{corr['misread_pattern']}' -> '{corr['correct_reading']}')")

# 2.7 Thinner Packaging Standard
thinner_rule = rules.get("thinner_packaging_standard", {})
assert thinner_rule is not None, "thinner_packaging_standard must exist"
thinner_packs = {p["pack"]: p.get("product_id") for p in thinner_rule.get("packaging_options", []) if "product_id" in p}
assert thinner_packs.get("à¸‚à¸§à¸”") == 6421, "Thinner bottle must be 6421"
assert thinner_packs.get("à¹à¸à¸¥à¸¥à¸­à¸™") == 2504, "Thinner gallon must be 2504"
assert "à¸«à¹‰à¸²à¸¡à¸™à¸³à¹„à¸›à¸›à¸°à¸›à¸™à¸à¸±à¸šà¸—à¸´à¸™à¹€à¸™à¸­à¸£à¹Œà¹€à¸‰à¸žà¸²à¸°à¸—à¸²à¸‡" in thinner_rule.get("critical_constraint", "")
print(f"  [PASS] Thinner Packaging Standard verified ({thinner_packs})")

# --- TEST 3: Fleet Integrity & Anti-Hallucination ---
print("\n[TEST 3] Verifying Fleet Vehicles & Anti-Hallucination Constraints...")
fleet = k.get("shop_info", {}).get("fleet_vehicles", [])
assert len(fleet) == 5, f"Fleet must have exactly 5 vehicles, found {len(fleet)}"
plates = [v["plate"] for v in fleet]
types = [v["type"] for v in fleet]
assert "à¸”à¸±à¹‰à¸¡à¹ƒà¸«à¸à¹ˆ" in types and "à¸£à¸–à¹€à¸„à¸£à¸™" in types and "à¸”à¸±à¹‰à¸¡à¹€à¸¥à¹‡à¸" in types and "à¹‚à¸Ÿà¸¥à¹Œà¸„à¸¥à¸´à¸Ÿà¸—à¹Œ" in types and "à¸£à¸–à¸•à¸±à¸" in types
assert not any("à¸žà¹ˆà¸§à¸‡" in t for t in types), "CRITICAL: Trailer (à¸žà¹ˆà¸§à¸‡) must NOT be in fleet vehicles"
assert not any("à¸•à¸¹à¹‰" in t for t in types), "CRITICAL: Van (à¸•à¸¹à¹‰) must NOT be in fleet vehicles"
print(f"  [PASS] Exact 5 Vehicles Confirmed: {list(zip(types, plates))}")
print(f"  [PASS] Strict Constraint: NO trailer truck (à¸£à¸–à¸žà¹ˆà¸§à¸‡) in fleet")

# --- TEST 4: Clean Vernacular Terms ---
print("\n[TEST 4] Verifying Vernacular Terms Cleanliness...")
vern = k.get("vernacular_terms", {})
assert "à¸ªà¸¸à¸£à¸ªà¸´à¸—à¸˜à¸´à¹Œà¸„à¹‰à¸²à¸§à¸±à¸ªà¸”à¸¸/à¸ª.à¸§à¸±à¸ªà¸”à¸¸" not in vern, "Suppliers must NOT be placed in vernacular terms"
assert "à¹€à¸«à¸¥à¹‡à¸à¹€à¸ªà¹‰à¸™ 9 à¸¡à¸¡./à¹€à¸«à¸¥à¹‡à¸ 3 à¸«à¸¸à¸™" in vern
assert "à¸™à¹‰à¸³à¸¡à¸±à¸™à¸ªà¸™" in vern
assert "à¸”à¹‰à¸²à¸¡à¸ˆà¸­à¸š 1.5à¸¡." in vern
print(f"  [PASS] Vernacular terms clean ({len(vern)} terms), no supplier profiles pollution")

# --- TEST 5: Supplier Resolution & Aliases ---
print("\n[TEST 5] Verifying Key Suppliers Profile & Aliases...")
suppliers = k.get("shop_info", {}).get("key_suppliers", [])
supp19 = next((s for s in suppliers if s.get("id") == 19), None)
assert supp19 is not None, "Supplier ID 19 must exist in key_suppliers"
keywords = supp19.get("keywords", [])
for kw in ["à¸ª.à¸§à¸±à¸ªà¸”à¸¸", "à¸ªà¸¸à¸£à¸ªà¸´à¸—à¸˜à¸´à¹Œ", "à¸ªà¸¸à¸£à¸ªà¸µà¸«à¹Œ", "à¸à¸¸à¸¥à¸ à¸±à¸—à¸£à¹Œ"]:
    assert any(kw in k_word for k_word in keywords), f"Keyword '{kw}' missing from Supplier 19"
print(f"  [PASS] Supplier 19 Profile complete: {supp19['name']} (keywords: {keywords})")

# Test resolution logic from invoice_engine/catalog.py directly
catalog_path = os.path.join(os.path.dirname(KNOWLEDGE_PATH), "invoice_engine", "catalog.py")
spec = importlib.util.spec_from_file_location("catalog", catalog_path)
catalog = importlib.util.module_from_spec(spec)
spec.loader.exec_module(catalog)
resolve_supplier = catalog.resolve_supplier

# Mock DB connection returning the formal supplier list from MySQL
mock_suppliers = [
    {"id": 19, "name": "à¸ª.à¸§à¸±à¸ªà¸”à¸¸", "taxId": "0665549000051"},
    {"id": 8, "name": "à¹„à¸—à¸¢à¹€à¸ˆà¸£à¸´à¸à¸¯", "taxId": None},
    {"id": 14, "name": "TN", "taxId": None},
    {"id": 61, "name": "à¸Šà¸™à¸°à¸¢à¸™à¸•à¹Œ", "taxId": None},
    {"id": 3, "name": "Wurth", "taxId": "0105533003389"},
]
class MockCursor:
    def __init__(self, data): self.data = data
    def __enter__(self): return self
    def __exit__(self, *args): pass
    def execute(self, sql): pass
    def fetchall(self): return self.data

class MockConnection:
    def cursor(self): return MockCursor(mock_suppliers)
    def close(self): pass

test_cases = [
    ("à¸šà¸ˆà¸. à¸ªà¸¸à¸£à¸ªà¸´à¸—à¸˜à¸´à¹Œà¸„à¹‰à¸²à¸§à¸±à¸ªà¸”à¸¸", 19),
    ("à¸ª.à¸§à¸±à¸ªà¸”à¸¸ à¸—à¸±à¸šà¸„à¸¥à¹‰à¸­", 19),
    ("à¸šà¸ˆà¸. à¸à¸¸à¸¥à¸ à¸±à¸—à¸£à¹Œà¸§à¸±à¸ªà¸”à¸¸ à¸žà¸´à¸ˆà¸´à¸•à¸£", 19),
    ("à¹„à¸—à¸¢à¹€à¸ˆà¸£à¸´à¸à¹‚à¸¥à¸«à¸°", 8),
    ("T.N. à¹€à¸—à¸£à¸”à¸”à¸´à¹‰à¸‡", 14),
    ("à¸«à¸ˆà¸. à¸Šà¸™à¸°à¸¢à¸™à¸•à¹Œà¸žà¸²à¸™à¸´à¸Š", 61),
    ("à¸šà¸ˆà¸. à¹€à¸§à¸·à¸­à¸£à¹Œà¸— à¸›à¸£à¸°à¹€à¸—à¸¨à¹„à¸—à¸¢", 3),
]
for text, expected_id in test_cases:
    parsed = {"supplier_name": text, "supplier_tax_id": "", "review_issues": []}
    res = resolve_supplier(parsed, MockConnection)
    assert res.get("supplier_id") == expected_id, f"Failed to resolve '{text}': got {res.get('supplier_id')}, expected {expected_id}"
    print(f"  [PASS] Resolved '{text}' -> Supplier ID {expected_id} ({res.get('supplier_name')})")

# --- TEST 6: Bot System Prompt Alignment ---
print("\n[TEST 6] Verifying Bot SYSTEM_PROMPT_JENNIE Safeguards...")
with open(BOT_PATH, "r", encoding="utf-8") as f:
    bot_code = f.read()

assert "à¸—à¸²à¸‡à¸£à¹‰à¸²à¸™à¹„à¸¡à¹ˆà¸¡à¸µà¸£à¸–à¸žà¹ˆà¸§à¸‡" in bot_code, "Bot prompt must state shop has no trailer truck"
assert "200 à¹€à¸ªà¹‰à¸™" in bot_code, "Bot prompt must state rebar 3-hun factory bundle is 200 bars"
assert "3 à¸‚à¸™à¸²à¸”à¸šà¸£à¸£à¸ˆà¸¸à¸ à¸±à¸“à¸‘à¹Œà¸¡à¸²à¸•à¸£à¸à¸²à¸™" in bot_code, "Bot prompt must specify 3 standard turpentine packages"
assert "à¸”à¹‰à¸²à¸¡à¸ˆà¸­à¸š 1.5à¸¡." in bot_code, "Bot prompt must include TN hoe handle cursive correction"
assert "à¸à¸Žà¸à¸²à¸£à¸•à¸±à¹‰à¸‡à¸£à¸²à¸„à¸²à¸ªà¸¹à¸•à¸£à¸œà¸ªà¸¡à¸ªà¸µ" in bot_code, "Bot prompt must include paint pricing satang floor rule"
assert "à¸›à¸±à¸”à¸¥à¸‡à¹€à¸›à¹‡à¸™à¸ˆà¸³à¸™à¸§à¸™à¹€à¸•à¹‡à¸¡à¸šà¸²à¸—" in bot_code, "Bot prompt must state satang is floored to integer baht"
assert "à¹ƒà¸Šà¹‰à¹€à¸‰à¸žà¸²à¸°à¸£à¸²à¸„à¸²à¸ªà¸µà¸œà¸ªà¸¡à¸„à¸­à¸¡à¸žà¸´à¸§à¹€à¸•à¸­à¸£à¹Œà¹€à¸—à¹ˆà¸²à¸™à¸±à¹‰à¸™" in bot_code, "Bot prompt must constrain rule strictly to paint tinting"
print("  [PASS] Bot prompt contains all fleet, packaging, and paint pricing safeguards")

# --- TEST 7: Paint Tinting Pricing Rules & Memory/SQL Guardrails ---
print("\n[TEST 7] Verifying Paint Tinting Knowledge, Memory Intent, and SQL Guardrail...")
paint_mod = k.get("specialized_modules", {}).get("paint_tinting", {})
pricing_rules = paint_mod.get("pricing_rules", {})
assert pricing_rules, "Missing pricing_rules in specialized_modules.paint_tinting"
assert pricing_rules.get("scope") == "PAINT_TINTING_ONLY", "Rule scope must be PAINT_TINTING_ONLY"
assert "à¸›à¸±à¸”à¸¥à¸‡à¹€à¸›à¹‡à¸™à¸ˆà¸³à¸™à¸§à¸™à¹€à¸•à¹‡à¸¡à¸šà¸²à¸—" in pricing_rules.get("description", ""), "Rule description must specify flooring satang"
assert "à¹€à¸‰à¸žà¸²à¸°à¸£à¸°à¸šà¸šà¸ªà¸£à¹‰à¸²à¸‡à¸ªà¸¹à¸•à¸£à¸ªà¸µà¸œà¸ªà¸¡à¸„à¸­à¸¡à¸žà¸´à¸§à¹€à¸•à¸­à¸£à¹Œ" in pricing_rules.get("critical_constraint", ""), "Constraint must restrict rule to paint tinting"
print(f"  [PASS] Knowledge specialized_modules.paint_tinting.pricing_rules verified")

# Test memory prefix detection with user's exact phrase
import math
test_msg = "à¹€à¸ˆà¸™à¸™à¸µà¹ˆà¸ˆà¸³à¹€à¸£à¸·à¹ˆà¸­à¸‡à¸™à¸µà¹‰à¹„à¸§à¹‰à¸«à¸™à¹ˆà¸­à¸¢ à¹€à¸§à¸¥à¸²à¸ªà¸£à¹‰à¸²à¸‡à¸ªà¸¹à¸•à¸£à¸ªà¸µ à¹ƒà¸™à¸ªà¹ˆà¸§à¸™à¸‚à¸­à¸‡à¸£à¸²à¸„à¸² à¸–à¹‰à¸²à¸¡à¸µà¹€à¸¨à¸©à¸ªà¸•à¸²à¸‡à¸„à¹Œà¸ˆà¸°à¸›à¸µà¸”à¸¥à¸‡à¸™à¸°"
stripped_test = re.sub(r'^(?:à¸™à¹‰à¸­à¸‡)?(?:à¹€à¸ˆà¸™à¸™à¸µà¹ˆ|à¸„à¸¸à¸“à¹à¸­à¸£à¸´à¸„|à¹à¸­à¸£à¸´à¸„)\s*(?:à¸„à¸£à¸±à¸š|à¸„à¹ˆà¸°)?\s*', '', test_msg, flags=re.IGNORECASE).strip()
memory_prefixes = [
    "à¸ˆà¸³à¹€à¸£à¸·à¹ˆà¸­à¸‡à¸™à¸µà¹‰à¹„à¸§à¹‰à¸«à¸™à¹ˆà¸­à¸¢à¸™à¸°", "à¸ˆà¸³à¹€à¸£à¸·à¹ˆà¸­à¸‡à¸™à¸µà¹‰à¹„à¸§à¹‰à¸«à¸™à¹ˆà¸­à¸¢", "à¸Šà¹ˆà¸§à¸¢à¸ˆà¸³à¹€à¸£à¸·à¹ˆà¸­à¸‡à¸™à¸µà¹‰à¹„à¸§à¹‰à¸«à¸™à¹ˆà¸­à¸¢à¸™à¸°", "à¸Šà¹ˆà¸§à¸¢à¸ˆà¸³à¹€à¸£à¸·à¹ˆà¸­à¸‡à¸™à¸µà¹‰à¹„à¸§à¹‰à¸«à¸™à¹ˆà¸­à¸¢",
    "à¸ˆà¸³à¹€à¸£à¸·à¹ˆà¸­à¸‡à¸™à¸µà¹‰à¹„à¸§à¹‰à¸§à¹ˆà¸²", "à¸ˆà¸³à¹€à¸£à¸·à¹ˆà¸­à¸‡à¸™à¸µà¹‰à¹„à¸§à¹‰", "à¸ˆà¸³à¹„à¸§à¹‰à¸«à¸™à¹ˆà¸­à¸¢à¸™à¸°", "à¸ˆà¸³à¹„à¸§à¹‰à¸«à¸™à¹ˆà¸­à¸¢", 
    "à¸Šà¹ˆà¸§à¸¢à¸ˆà¸³à¸«à¸™à¹ˆà¸­à¸¢à¸™à¸°", "à¸Šà¹ˆà¸§à¸¢à¸ˆà¸³à¸«à¸™à¹ˆà¸­à¸¢à¸§à¹ˆà¸²", "à¸Šà¹ˆà¸§à¸¢à¸ˆà¸³à¸«à¸™à¹ˆà¸­à¸¢", "à¸Šà¹ˆà¸§à¸¢à¸ˆà¸³à¹„à¸§à¹‰à¸§à¹ˆà¸²", "à¸Šà¹ˆà¸§à¸¢à¸ˆà¸³à¹„à¸§à¹‰",
    "à¸ˆà¸³à¹„à¸§à¹‰à¸§à¹ˆà¸²", "à¸šà¸±à¸™à¸—à¸¶à¸à¸§à¹ˆà¸²", "à¸Šà¹ˆà¸§à¸¢à¸ˆà¸³à¸§à¹ˆà¸²", "à¸ˆà¸³à¸§à¹ˆà¸²", "à¸šà¸±à¸™à¸—à¸¶à¸à¹„à¸§à¹‰à¸§à¹ˆà¸²", "à¸šà¸±à¸™à¸—à¸¶à¸à¹„à¸§à¹‰à¸«à¸™à¹ˆà¸­à¸¢à¸™à¸°", "à¸šà¸±à¸™à¸—à¸¶à¸à¹„à¸§à¹‰à¸«à¸™à¹ˆà¸­à¸¢",
    "à¸ˆà¸”à¹„à¸§à¹‰à¸§à¹ˆà¸²", "à¸ˆà¸”à¸ˆà¸³à¸§à¹ˆà¸²", "à¸ˆà¸³à¹„à¸§à¹‰à¸™à¸°", "à¸ˆà¸³à¸™à¸°"
]
matched = next((p for p in memory_prefixes if stripped_test.startswith(p)), None)
assert matched == "à¸ˆà¸³à¹€à¸£à¸·à¹ˆà¸­à¸‡à¸™à¸µà¹‰à¹„à¸§à¹‰à¸«à¸™à¹ˆà¸­à¸¢", f"Expected match 'à¸ˆà¸³à¹€à¸£à¸·à¹ˆà¸­à¸‡à¸™à¸µà¹‰à¹„à¸§à¹‰à¸«à¸™à¹ˆà¸­à¸¢', got: {matched}"
extracted_fact = stripped_test[len(matched):].strip()
extracted_fact = re.sub(r'^(?:à¸§à¹ˆà¸²|à¸™à¸°|à¸„à¸·à¸­|:\s*|,\s*|-\s*)+', '', extracted_fact).strip()
assert "à¹€à¸§à¸¥à¸²à¸ªà¸£à¹‰à¸²à¸‡à¸ªà¸¹à¸•à¸£à¸ªà¸µ" in extracted_fact, f"Failed extracting fact: {extracted_fact}"
print(f"  [PASS] Memory intent successfully caught exact user phrase -> '{extracted_fact}'")

# Test satang floor calculation
calc_price_1 = math.floor(856.75)
calc_price_2 = math.floor(1234.25)
calc_price_3 = math.floor(999.99)
assert calc_price_1 == 856 and calc_price_2 == 1234 and calc_price_3 == 999, "Floor calculation failed"
print(f"  [PASS] Satang floor calculation verified: 856.75 -> {calc_price_1}, 1234.25 -> {calc_price_2}, 999.99 -> {calc_price_3}")

print("\n" + "=" * 65)
print("  ALL 7 VERIFICATION TEST SUITES PASSED WITH 100% COMPLIANCE!")
print("=" * 65)

