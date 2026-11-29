def money(amount):
    return f"{amount:.2f}"


def format_receipt(cart):
    lines = ["Receipt"]
    for product, quantity in cart.items:
        lines.append(
            f"{product.name} x{quantity} @ {money(product.price)}"
            f" -> {money(product.price * quantity)}"
        )
    lines.append(f"subtotal {money(cart.subtotal())}")
    discount = cart.bulk_discount_amount()
    if discount:
        lines.append(f"bulk discount -{money(discount)}")
    lines.append(f"total {money(cart.total())}")
    return "\n".join(lines)
