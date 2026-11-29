from query import get


def expect_key_error(path, *fragments):
    try:
        get(DATA, path)
    except KeyError as exc:
        text = str(exc)
        for frag in fragments:
            assert frag in text, (
                f"KeyError message {text!r} for path {path!r} must mention {frag!r}"
            )
        return
    except Exception as exc:
        raise AssertionError(
            f"path {path!r}: expected KeyError, got {type(exc).__name__}: {exc}"
        )
    raise AssertionError(f"path {path!r}: expected KeyError, but none was raised")


DATA = {
    "a": {"b": {"c": 1}},
    "nums": [10, 20, 30],
    "items": [
        {"name": "x", "tags": ["t1", "t2"], "k.j": "v1"},
        {"name": "y", "tags": ["t3"], "k.j": "v2"},
    ],
    "empty": [],
    "m": [{"v": [1]}, {"v": [2, 3]}],
    "x.y.z": 9,
    "a.b": {"deep": 2},
    "m.n": [5],
}


def run():
    # plain dotted paths
    assert get({"a": {"b": 1}}, "a.b") == 1
    assert get(DATA, "a.b.c") == 1
    assert get(DATA, "x\\.y\\.z") == 9, "escaped dots form one key"

    # integer indices
    assert get(DATA, "nums[1]") == 20
    assert get(DATA, "nums[0]") == 10
    assert get({"a": [{"c": 7}]}, "a[0].c") == 7
    assert get(DATA, "items[1].name") == "y"

    # negative indices
    assert get(DATA, "nums[-1]") == 30
    assert get(DATA, "nums[-3]") == 10
    assert get(DATA, "items[-1].name") == "y"
    assert get(DATA, "items[-2].tags[0]") == "t1"

    # wildcards return a list
    assert get(DATA, "items[*].name") == ["x", "y"]
    assert get(DATA, "nums[*]") == [10, 20, 30], "bare [*] lists the elements"
    assert get(DATA, "items[*].tags[0]") == ["t1", "t3"]
    assert get(DATA, "items[*].tags[-1]") == ["t2", "t3"]
    assert get(DATA, "items[*].k\\.j") == ["v1", "v2"], "dotted keys under [*]"
    assert get(DATA, "empty[*].name") == [], "[*] on an empty list yields []"
    assert get(DATA, "m[*].v[*]") == [1, 2, 3], "nested wildcards flatten"

    # keys containing dots, escaped with a backslash
    assert get({"m.n": [5]}, "m\\.n[0]") == 5
    assert get({"a": {"p.q": 3}}, "a.p\\.q") == 3
    assert get(DATA, "a\\.b.deep") == 2, "the escaped key is the dotted one"
    assert get({"b": 1, "a.b": 2}, "a\\.b") == 2, "escape wins over sibling key"

    # KeyError names the failing segment: missing keys
    expect_key_error("zzz", "zzz")
    expect_key_error("a.zzz", "zzz")
    expect_key_error("a.b.c.zzz", "zzz")
    expect_key_error("no.such.key", "no")
    expect_key_error("a.b.no", "no")

    # KeyError names the failing segment: descending into a scalar
    expect_key_error("x\\.y\\.z.deep", "deep")
    expect_key_error("nums[0].child", "child")

    # KeyError names the failing segment: bad or out-of-range subscripts
    expect_key_error("nums[3]", "[3]")
    expect_key_error("nums[-4]", "[-4]")
    expect_key_error("nums[0][1]", "[1]")
    expect_key_error("items[*].zzz", "zzz")
    expect_key_error("a.b.c[*]", "[*]")

    # nothing was mutated
    assert get(DATA, "a.b.c") == 1 and DATA["nums"] == [10, 20, 30]

    print("ok")


if __name__ == "__main__":
    run()
