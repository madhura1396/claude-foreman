def total(items):
    """Return the sum of price * qty for every item in items.

    Each item is a dict with "price" and "qty" keys.
    """
    return sum(item["price"] * item["qty"] for item in items)
