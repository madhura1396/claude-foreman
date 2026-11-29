"""Pricing tables and helpers for the shop."""

# (minimum total quantity in the cart, percent off the subtotal)
BULK_TIERS = [
    (10, 20),
    (5, 10),
    (3, 5),
]

# Coupons: code -> amount off in currency units.
COUPONS = {}


def bulk_percent(quantity):
    for min_qty, percent in BULK_TIERS:
        if quantity >= min_qty:
            return percent
    return 0


def bulk_discount(subtotal, quantity):
    """Amount off for a cart with the given subtotal and total quantity."""
    return round(subtotal * bulk_percent(quantity) / 100, 2)
