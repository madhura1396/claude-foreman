from tokenize import tokens


def expect_value_error(fn, arg):
    try:
        fn(arg)
    except ValueError:
        return
    except Exception as exc:
        raise AssertionError(
            f"expected ValueError, got {type(exc).__name__}: {exc}"
        )
    raise AssertionError("expected ValueError, but no exception was raised")


def run():
    # plain splitting
    assert tokens("") == []
    assert tokens("   ") == []
    assert tokens("a b c") == ["a", "b", "c"]
    assert tokens("  a\tb \n c  ") == ["a", "b", "c"]
    assert tokens("one") == ["one"]

    # quoted whitespace does not split; quotes are stripped
    assert tokens('a "b c" d') == ["a", "b c", "d"]
    assert tokens('"hello world"') == ["hello world"]
    assert tokens('"a  b"') == ["a  b"]

    # quotes in the middle of a token
    assert tokens('ab"cd ef"gh ij') == ["abcd efgh", "ij"]

    # escaped quote inside quotes
    assert tokens(r'"say \"hi\" now"') == ['say "hi" now']
    assert tokens(r'"a\"b" c') == ['a"b', "c"]

    # escaped backslash inside quotes
    assert tokens(r'"back\\slash"') == ["back\\slash"]
    assert tokens(r'"C:\\path"') == ["C:\\path"]

    # backslash before a non-escapable character stays literal
    assert tokens(r'"keep \n literal"') == ["keep \\n literal"]

    # backslash outside quotes is an ordinary character
    assert tokens(r"a\b c\d") == ["a\\b", "c\\d"]

    # a quoted section can appear directly after a non-quoted character
    assert tokens('x"y z"w') == ["xy zw"]

    # empty quoted string produces no token
    assert tokens('a "" b') == ["a", "b"]

    # unterminated quotes raise ValueError
    expect_value_error(tokens, 'abc "def')
    expect_value_error(tokens, '"')
    expect_value_error(tokens, 'a "b\\"')  # the escaped quote does not close it
    expect_value_error(tokens, '"a" "b')

    print("ok")


if __name__ == "__main__":
    run()
