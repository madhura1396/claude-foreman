import re
from loglevels import count


def run():
    # basic counting
    lines = [
        "2026-01-01 ERROR x",
        "2026-01-02 INFO y",
        "2026-01-03 ERROR z",
        "2026-01-04 DEBUG boot",
    ]
    assert count(lines) == {"ERROR": 2, "INFO": 1, "DEBUG": 1}

    # empty input
    assert count([]) == {}

    # WARN is the same key as WARNING
    assert count(["2026-01-01 warn w", "2026-01-01 WARNING v"]) == {"WARNING": 2}

    # levels are case-insensitive
    assert count(
        [
            "2026-01-01 error x",
            "2026-01-01 Error y",
            "2026-01-01 ERROR z",
        ]
    ) == {"ERROR": 3}
    assert count(["2026-01-01 critical c"]) == {"CRITICAL": 1}

    # extra whitespace between fields is tolerated
    assert count(["2026-01-01    ERROR     boom"]) == {"ERROR": 1}

    # a message is optional
    assert count(["2026-01-01 ERROR"]) == {"ERROR": 1}

    # malformed lines are ignored
    assert count(
        [
            "notadate ERROR x",
            "2026-01-01",
            "2026-01-01 VERBOSE x",
            "",
            "2026-13-99 ERROR x",
            "01/01/2026 ERROR x",
        ]
    ) == {}

    # mixed well-formed and malformed
    assert count(
        [
            "garbage",
            "2026-01-01 INFO ok",
            "2026-02-30 BAD x",
            "2026-01-02 error also ok",
        ]
    ) == {"INFO": 1, "ERROR": 1}

    # the date shape must be digits only
    assert not re.match(r"\d{4}-\d{2}-\d{2}", "abcd-ef-gh")
    assert count(["abcd-ef-gh INFO x"]) == {}

    print("ok")


if __name__ == "__main__":
    run()
