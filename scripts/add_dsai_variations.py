import sys
sys.path.append('/opt/smartpos_ai')
from invoice_engine.pos_matcher import save_supplier_learned_mapping

SUPPLIER_ID = 26

mappings = [
    ('1/2" à¸‚à¹‰à¸­à¸­à¸­à¸ˆà¸²à¸à¸«à¸™à¸² *DSAI* (220à¸•/à¸)', 5517, 1, 'à¸•à¸±à¸§'),
    ('1" à¸‚à¹‰à¸­à¸­à¸­à¸ˆà¸²à¸à¸«à¸™à¸² *DSAI* (70à¸•/à¸)', 5518, 1, 'à¸•à¸±à¸§'),
    ('1.1/2" à¸‚à¹‰à¸­à¸­à¸­à¸ˆà¸²à¸à¸«à¸™à¸² *DSAI* (60à¸•/à¸)', 5587, 1, 'à¸•à¸±à¸§'),
    ('3" à¸à¸²à¸„à¸£à¸­à¸š*DSAI*(18à¸•/à¸)', 2914, 1, 'à¸•à¸±à¸§'),
    ('1/2" à¸‚à¹‰à¸­à¸‡à¸­à¸‰à¸²à¸à¸«à¸™à¸² *DSAI* (220à¸•/à¸)', 5517, 1, 'à¸•à¸±à¸§'),
    ('1" à¸‚à¹‰à¸­à¸•à¹ˆà¸­à¸•à¸£à¸‡à¸«à¸™à¸² *DSAI* (120à¸•/à¸)', 2760, 1, 'à¸•à¸±à¸§'),
    ('1" à¸‚à¹‰à¸­à¸‡à¸­à¸‰à¸²à¸à¸«à¸™à¸² *DSAI* (70à¸•/à¸)', 5518, 1, 'à¸•à¸±à¸§'),
    ('1.1/2" à¸‚à¹‰à¸­à¸‡à¸­à¸‰à¸²à¸à¸«à¸™à¸² *DSAI* (60à¸•/à¸)', 5587, 1, 'à¸•à¸±à¸§'),
]

for name, pid, factor, unit in mappings:
    save_supplier_learned_mapping(SUPPLIER_ID, name, pid, quantity_factor=factor, invoice_unit=unit)

print("âœ… Additional OCR variations saved to supplier_synonyms.json!")

