from models import Cart, Product
from receipt import format_receipt

APPLE = Product("apple", 1.00)
BREAD = Product("bread", 2.50)


def approx(actual, expected):
    return round(actual, 2) == round(expected, 2)


def expect_value_error(fn, *args):
    try:
        fn(*args)
    except ValueError:
        return
    except Exception as exc:
        raise AssertionError(
            f"expected ValueError, got {type(exc).__name__}: {exc}"
        )
    raise AssertionError("expected ValueError, but no exception was raised")


def run():
    # no bulk discount below the smallest tier
    small = Cart()
    small.add_product(APPLE, 2)
    assert approx(small.total(), 2.00), "quantity 2 is below every bulk tier"

    # the bulk tiers from pricing.py work on their own
    mid = Cart()
    mid.add_product(APPLE, 3)
    assert approx(mid.total(), 2.85), "quantity 3 -> 5% off 3.00"

    big = Cart()
    big.add_product(APPLE, 10)
    assert approx(big.total(), 8.00), "quantity 10 -> 20% off 10.00"

    bulk = Cart()
    bulk.add_product(APPLE, 5)
    bulk.add_product(BREAD, 2)
    assert approx(bulk.total(), 9.00), "quantity 7 -> 10% off 10.00"

    # the coupon applies after the bulk discount
    cart = Cart()
    cart.add_product(APPLE, 5)
    cart.add_product(BREAD, 2)
    cart.apply_coupon("SAVE2")
    assert approx(cart.total(), 7.00), (
        "SAVE2 must come off the bulk-discounted 9.00 (7.20 would mean"
        " it was applied before the bulk discount)"
    )

    # a later valid coupon replaces the earlier one instead of stacking
    cart.apply_coupon("BIG5")
    assert approx(cart.total(), 4.00), "coupons replace, they do not stack"

    # unknown codes raise ValueError and change nothing
    expect_value_error(cart.apply_coupon, "NOPE")
    expect_value_error(cart.apply_coupon, "save2")
    assert approx(cart.total(), 4.00), "a rejected coupon leaves the total alone"
    plain_text = format_receipt(cart)
    assert "BIG5" in plain_text, "the last valid coupon is still the applied one"

    # the total never drops below zero
    floored = Cart()
    floored.add_product(APPLE, 1)
    floored.apply_coupon("BIG5")
    assert floored.total() >= 0 and approx(floored.total(), 0.00), (
        "a coupon bigger than the total floors it at zero"
    )
    floored_text = format_receipt(floored)
    assert "total 0.00" in floored_text, "receipt shows the floored total"

    # the receipt shows a coupon line with the code and the amount
    cart.apply_coupon("SAVE2")
    text = format_receipt(cart)
    lowered = text.lower()
    assert "coupon" in lowered, "receipt must show a coupon line"
    assert "SAVE2" in text, "the coupon line names the code"
    assert "2.00" in text, "the coupon line shows the amount off"
    assert "total 7.00" in text, "the receipt ends with the couponed total"
    assert "bulk" in lowered, "the bulk discount line is still there"

    # a cart without a coupon shows no coupon line
    no_coupon = Cart()
    no_coupon.add_product(APPLE, 1)
    plain = format_receipt(no_coupon)
    assert "coupon" not in plain.lower(), "no coupon line without a coupon"
    assert "total 1.00" in plain

    print("ok")


if __name__ == "__main__":
    run()
