with open('/opt/smartpos_ai/invoice_engine/parsers/vision_parser.py', 'r', encoding='utf-8') as f:
    content = f.read()

target = """- à¸•à¸£à¸²à¸ªà¸±à¸à¸¥à¸±à¸à¸©à¸“à¹Œ Incosource / INCOSOURCE CO., LTD. (à¹€à¸¥à¸‚à¸œà¸¹à¹‰à¹€à¸ªà¸µà¸¢à¸ à¸²à¸©à¸µ 0115564025074) à¹ƒà¸«à¹‰ supplier_name: 'à¸šà¸£à¸´à¸©à¸±à¸— à¸­à¸´à¸™à¹‚à¸„à¸‹à¸­à¸£à¹Œà¸ª à¸ˆà¸³à¸à¸±à¸”'"""
replacement = """- à¸•à¸£à¸²à¸ªà¸±à¸à¸¥à¸±à¸à¸©à¸“à¹Œ Incosource / INCOSOURCE CO., LTD. (à¹€à¸¥à¸‚à¸œà¸¹à¹‰à¹€à¸ªà¸µà¸¢à¸ à¸²à¸©à¸µ 0115564025074) à¹ƒà¸«à¹‰ supplier_name: 'à¸šà¸£à¸´à¸©à¸±à¸— à¸­à¸´à¸™à¹‚à¸„à¸‹à¸­à¸£à¹Œà¸ª à¸ˆà¸³à¸à¸±à¸”'
- à¸­à¸±à¸à¸©à¸£à¸žà¸´à¸¡à¸žà¹Œà¸«à¸±à¸§à¹€à¸‚à¹‡à¸¡à¸„à¸³à¸§à¹ˆà¸² 'à¸—à¸´à¸™à¹€à¸™à¸­à¸£à¹Œ' à¸«à¹‰à¸²à¸¡à¸­à¹ˆà¸²à¸™à¸œà¸´à¸”à¹€à¸›à¹‡à¸™ 'à¸«à¸´à¸™à¹€à¸™à¸­à¸£à¹Œ', à¸„à¸³à¸§à¹ˆà¸² 'à¸à¸¥.' (à¹à¸à¸¥à¸¥à¸­à¸™) à¸«à¹‰à¸²à¸¡à¸­à¹ˆà¸²à¸™à¹€à¸›à¹‡à¸™ 'à¸à¸.' à¹ƒà¸«à¹‰à¸ªà¸°à¸à¸”à¹€à¸›à¹‡à¸™ 'à¸—à¸´à¸™à¹€à¸™à¸­à¸£à¹Œ AAA à¸à¸¥. 2K ICS' à¹€à¸ªà¸¡à¸­"""

if target in content:
    content = content.replace(target, replacement, 1)
    with open('/opt/smartpos_ai/invoice_engine/parsers/vision_parser.py', 'w', encoding='utf-8') as f:
        f.write(content)
    print("SUCCESS: Added spelling rule for Incosource thinner")
else:
    print("Target not found")

