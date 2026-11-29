from cart import total


def expect_value_error(fn, *args):
    try:
        fn(*args)
    except ValueError:
        return
    except Exception as exc:  # wrong exception type
        raise AssertionError(
            f"expected ValueError, got {type(exc).__name__}: {exc}"
        )
    raise AssertionError("expected ValueError, but no exception was raised")


def run():
    # empty list gives 0
    assert total([]) == 0, "empty cart should total 0"

    # no discount: original behaviour preserved
    assert total([{"price": 10, "qty": 2}]) == 20
    assert total([{"price": 3.0, "qty": 2}]) == 6.0
    assert total([{"price": 2, "qty": 3}, {"price": 5, "qty": 1}]) == 11

    # optional discount fraction applies to the whole total
    assert total([{"price": 10, "qty": 2}], 0.25) == 15.0
    assert total([{"price": 2, "qty": 3}, {"price": 5, "qty": 1}], 0.5) == 5.5
    assert total([{"price": 10, "qty": 1}], 0) == 10

    # negative qty raises ValueError (with and without a discount)
    expect_value_error(total, [{"price": 1, "qty": -1}])
    expect_value_error(total, [{"price": 1, "qty": 1}, {"price": 1, "qty": -2}])
    expect_value_error(total, [{"price": 1, "qty": -2}], 0.1)

    print("ok")


if __name__ == "__main__":
    run()
