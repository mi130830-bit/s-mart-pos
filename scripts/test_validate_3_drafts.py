import sys
from decimal import Decimal

sys.path.append('/opt/smartpos_ai')
from invoice_engine.receiving import validate_draft

# Test Bill 1 Draft Structure
draft1 = {
    'status': 'PENDING',
    'invoiceNo': 'IV3-6909/0809',
    'supplierId': 26,
    'subtotal': 4657.15,
    'vat': 326.00,
    'grandTotal': 4983.15,
    'items': [
        {
            'product_id': 5517,
            'name': '1/2" à¸‚à¹‰à¸­à¸‡à¸­à¸‰à¸²à¸à¸«à¸™à¸² *DSAI* (220à¸•/à¸) @ 4.20',
            'pos_name': 'à¸‚à¹‰à¸­à¸‡à¸­1/2" DSAI',
            'qty': 440.0,
            'unit': 'à¸•à¸±à¸§',
            'cost_price': 2.1926,
            'amount': 964.74
        },
        {
            'product_id': 2760,
            'name': '1" à¸‚à¹‰à¸­à¸•à¹ˆà¸­à¸•à¸£à¸‡à¸«à¸™à¸² *DSAI* (120à¸•/à¸) @ 7.30',
            'pos_name': 'à¸•à¹ˆà¸­à¸•à¸£à¸‡1"DSAi',
            'qty': 240.0,
            'unit': 'à¸•à¸±à¸§',
            'cost_price': 3.8111,
            'amount': 914.66
        },
        {
            'product_id': 5518,
            'name': '1" à¸‚à¹‰à¸­à¸‡à¸­à¸‰à¸²à¸à¸«à¸™à¸² *DSAI* (70à¸•/à¸) @ 10.20',
            'pos_name': 'à¸‚à¹‰à¸­à¸‡à¸­1" DSAI',
            'qty': 140.0,
            'unit': 'à¸•à¸±à¸§',
            'cost_price': 5.3250,
            'amount': 745.50
        },
        {
            'product_id': 5587,
            'name': '1.1/2" à¸‚à¹‰à¸­à¸‡à¸­à¸‰à¸²à¸à¸«à¸™à¸² *DSAI* (60à¸•/à¸) @ 22',
            'pos_name': 'à¸‚à¹‰à¸­à¸‡à¸­1.5" DSAI',
            'qty': 120.0,
            'unit': 'à¸•à¸±à¸§',
            'cost_price': 11.4852,
            'amount': 1378.22
        },
        {
            'product_id': 2914,
            'name': '3" à¸à¸²à¸„à¸£à¸­à¸š *DSAI* (18à¸•/à¸) @ 69.60',
            'pos_name': 'à¸à¸²à¸„à¸£à¸­à¸š3"',
            'qty': 18.0,
            'unit': 'à¸•à¸±à¸§',
            'cost_price': 36.3350,
            'amount': 654.03
        }
    ]
}

# Test Bill 2 Draft Structure
draft2 = {
    'status': 'PENDING',
    'invoiceNo': 'IV2-6909/1053',
    'supplierId': 26,
    'subtotal': 1551.50,
    'vat': 108.61,
    'grandTotal': 1660.11,
    'items': [
        {
            'product_id': 513,
            'name': '2" LUCKY à¸šà¸­à¸¥à¸§à¸²à¸¥à¹Œà¸§PVC à¸ªà¸§à¸¡(24à¸•/à¸¥)@170',
            'pos_name': 'à¸šà¸­à¸¥à¸§à¸²à¸¥à¹Œà¸§2 Lucky',
            'qty': 24.0,
            'unit': 'à¸•à¸±à¸§',
            'cost_price': 64.6458,
            'amount': 1551.50
        }
    ]
}

# Test Bill 3 Draft Structure
draft3 = {
    'status': 'PENDING',
    'invoiceNo': 'IV2-6909/1089',
    'supplierId': 26,
    'subtotal': 2552.03,
    'vat': 178.64,
    'grandTotal': 2730.67,
    'items': [
        {
            'product_id': 4635,
            'name': '4" à¸à¸´à¹Šà¸›à¸£à¸±à¸”à¸—à¹ˆà¸­à¸žà¸µà¸§à¸µà¸‹à¸µà¸ªà¸µà¸Ÿà¹‰à¸² à¸™à¸—* (25à¸•à¸±à¸§/à¸) @ 43.20',
            'pos_name': 'à¹à¸„à¹‰à¸¡à¸›à¹Œà¸£à¸±à¸”à¸—à¹ˆà¸­PVC4',
            'qty': 75.0,
            'unit': 'à¸•à¸±à¸§',
            'cost_price': 34.0271,
            'amount': 2552.03
        }
    ]
}

for i, d in enumerate([draft1, draft2, draft3], 1):
    try:
        validate_draft(d)
        print(f"âœ… Draft {i} validated successfully!")
    except Exception as e:
        print(f"âŒ Draft {i} failed: {e}")

