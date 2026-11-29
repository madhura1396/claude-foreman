from datetime import date
from daterange import overlaps

D1 = date(2026, 1, 1)
D2 = date(2026, 1, 2)
D3 = date(2026, 1, 3)
D4 = date(2026, 1, 4)
D5 = date(2026, 1, 5)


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
    # a range ending on the day another starts counts as overlapping
    assert overlaps(D1, D3, D3, D5), "inclusive ranges sharing an end/start day overlap"
    assert overlaps(D3, D5, D1, D3), "overlap must be symmetric"

    # overlapping in the usual way
    assert overlaps(D1, D5, D2, D3)
    assert overlaps(D2, D3, D1, D5)
    assert overlaps(D1, D5, D1, D5)

    # single-day ranges
    assert overlaps(D1, D1, D1, D1), "a day overlaps itself"
    assert overlaps(D2, D2, D1, D5)

    # truly disjoint ranges do not overlap
    assert not overlaps(D1, D3, D4, D5)
    assert not overlaps(D4, D5, D1, D3)
    # a range ending the day before another starts: no shared day
    assert not overlaps(D1, D2, D3, D4)
    assert not overlaps(D3, D4, D1, D2)

    # invalid argument order raises ValueError
    expect_value_error(overlaps, D3, D1, D2, D4)
    # ...even when the ranges could not overlap anyway
    expect_value_error(overlaps, D3, D1, D4, D5)
    # start == end stays valid
    assert overlaps(D1, D1, D1, D1)

    print("ok")


if __name__ == "__main__":
    run()
