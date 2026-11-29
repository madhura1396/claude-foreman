from pricing import bulk_discount


class Product:
    def __init__(self, name, price):
        self.name = name
        self.price = price


class Cart:
    def __init__(self):
        self.items = []  # list of (Product, quantity)

    def add_product(self, product, quantity=1):
        if quantity < 1:
            raise ValueError("quantity must be at least 1")
        self.items.append((product, quantity))

    def quantity(self):
        return sum(q for _, q in self.items)

    def subtotal(self):
        return sum(p.price * q for p, q in self.items)

    def bulk_discount_amount(self):
        return bulk_discount(self.subtotal(), self.quantity())

    def total(self):
        return self.subtotal() - self.bulk_discount_amount()
