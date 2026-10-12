from decimal import Decimal, ROUND_HALF_UP

def money(val):
    return val.quantize(Decimal('0.01'), rounding=ROUND_HALF_UP)

# List of items: (name, qty, gross_amount)
items = [
    ('1/2" à¸‚à¹‰à¸­à¸‡à¸­à¸‰à¸²à¸à¸«à¸™à¸² *DSAI* (220à¸•/à¸) @ 4.20', 440, Decimal('1032.29')),
    ('1" à¸‚à¹‰à¸­à¸•à¹ˆà¸­à¸•à¸£à¸‡à¸«à¸™à¸² *DSAI* (120à¸•/à¸) @ 7.30', 240, Decimal('978.67')),
    ('1" à¸‚à¹‰à¸­à¸‡à¸­à¸‰à¸²à¸à¸«à¸™à¸² *DSAI* (70à¸•/à¸) @ 10.20', 140, Decimal('797.68')),
    ('1.1/2" à¸‚à¹‰à¸­à¸‡à¸­à¸‰à¸²à¸à¸«à¸™à¸² *DSAI* (60à¸•/à¸) @ 22', 120, Decimal('1474.70')),
    ('3" à¸à¸²à¸„à¸£à¸­à¸š *DSAI* (18à¸•/à¸) @ 69.60', 18, Decimal('699.81'))
]

target_subtotal = Decimal('4657.15')

# We want cost (4 decimal places) and amount = money(qty * cost)
# such that sum(amount) == target_subtotal
# First calculate base costs:
base_costs = []
for name, qty, gross in items:
    # gross / 1.07 / qty
    c = (gross / Decimal('1.07') / Decimal(qty)).quantize(Decimal('0.0001'), rounding=ROUND_HALF_UP)
    base_costs.append(c)

print("Base costs:", base_costs)
amounts = [money(Decimal(qty) * c) for (_, qty, _), c in zip(items, base_costs)]
print("Amounts:", amounts)
print("Sum amounts:", sum(amounts), "Target:", target_subtotal, "Diff:", sum(amounts) - target_subtotal)

# If diff != 0, adjust the costs by 0.0001 on items where possible
diff = target_subtotal - sum(amounts)
print(f"Need to adjust: {diff}")

# Let's adjust
adjusted_costs = list(base_costs)
# Item 0: qty 440 * 0.0001 = 0.044
# Item 1: qty 240 * 0.0001 = 0.024
# Item 2: qty 140 * 0.0001 = 0.014
# Item 3: qty 120 * 0.0001 = 0.012
# Item 4: qty 18 * 0.0001 = 0.0018

# Let's find exact combination
found = False
for d0 in [-2, -1, 0, 1, 2]:
    for d1 in [-2, -1, 0, 1, 2]:
        for d2 in [-2, -1, 0, 1, 2]:
            for d3 in [-2, -1, 0, 1, 2]:
                for d4 in [-2, -1, 0, 1, 2]:
                    c0 = base_costs[0] + Decimal(str(d0 * 0.0001))
                    c1 = base_costs[1] + Decimal(str(d1 * 0.0001))
                    c2 = base_costs[2] + Decimal(str(d2 * 0.0001))
                    c3 = base_costs[3] + Decimal(str(d3 * 0.0001))
                    c4 = base_costs[4] + Decimal(str(d4 * 0.0001))
                    a0 = money(Decimal(items[0][1]) * c0)
                    a1 = money(Decimal(items[1][1]) * c1)
                    a2 = money(Decimal(items[2][1]) * c2)
                    a3 = money(Decimal(items[3][1]) * c3)
                    a4 = money(Decimal(items[4][1]) * c4)
                    if a0 + a1 + a2 + a3 + a4 == target_subtotal:
                        print(f"MATCH FOUND!")
                        print(f"Cost 0: {c0} -> {a0}")
                        print(f"Cost 1: {c1} -> {a1}")
                        print(f"Cost 2: {c2} -> {a2}")
                        print(f"Cost 3: {c3} -> {a3}")
                        print(f"Cost 4: {c4} -> {a4}")
                        print(f"Sum: {a0+a1+a2+a3+a4}")
                        found = True
                        break
                if found: break
            if found: break
        if found: break
    if found: break

