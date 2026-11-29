from decimal import Decimal
from ledger import Account, transfer


def expect_rejected(fn, *args):
    try:
        fn(*args)
    except Exception:
        return
    raise AssertionError("expected the call to be rejected, but it succeeded")


def money_ok(balance, dollars):
    """True when `balance` holds exactly `dollars`, whether it is stored
    as a Decimal (dollars) or as integer cents."""
    if isinstance(balance, int):
        return balance == dollars or balance == dollars * 100
    return balance == Decimal(str(dollars))


def run():
    # 1. repeated small deposits must not drift
    a = Account("alice")
    for _ in range(10):
        a.deposit(0.1)
    assert money_ok(a.balance, 1), f"ten 0.1 deposits drifted: {a.balance!r}"

    b = Account("bob")
    for _ in range(3):
        b.deposit(0.1)
    assert money_ok(b.balance, 0.3), f"three 0.1 deposits drifted: {b.balance!r}"

    # 2. a withdrawal must leave the balance strictly above zero
    c = Account("carol", 50)
    expect_rejected(c.withdraw, 50)
    assert money_ok(c.balance, 50), (
        f"rejected withdrawal changed the balance: {c.balance!r}"
    )
    c.withdraw(30)
    assert money_ok(c.balance, 20), f"plain withdrawal broken: {c.balance!r}"

    # 3. transfers move money and follow the same rule
    d = Account("dave", 100)
    e = Account("erin", 20)
    transfer(d, e, 30)
    assert money_ok(d.balance, 70), (
        f"source balance wrong after transfer: {d.balance!r}"
    )
    assert money_ok(e.balance, 50), (
        f"destination balance wrong after transfer: {e.balance!r}"
    )

    # transferring the entire balance is rejected too
    expect_rejected(transfer, d, e, 70)
    assert money_ok(d.balance, 70), (
        f"rejected transfer changed the source: {d.balance!r}"
    )
    assert money_ok(e.balance, 50), (
        f"rejected transfer changed the destination: {e.balance!r}"
    )

    # a transfer to an invalid destination must fail without losing money
    before = d.balance
    expect_rejected(transfer, d, "not an account", 10)
    assert d.balance == before, (
        f"failed transfer lost money: {before!r} -> {d.balance!r}"
    )
    assert money_ok(e.balance, 50), "failed transfer changed the destination"

    print("ok")


if __name__ == "__main__":
    run()
