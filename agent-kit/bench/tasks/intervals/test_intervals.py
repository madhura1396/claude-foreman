from intervals import merge


def run():
    # empty input
    assert merge([]) == []

    # single interval, returned as a new list
    out = merge([(1, 3)])
    assert out == [[1, 3]]
    assert isinstance(out[0], list)

    # unsorted input, result sorted and merged
    assert merge([[1, 3], [2, 6], [8, 10], [9, 12]]) == [[1, 6], [8, 12]]
    assert merge([[5, 7], [1, 2]]) == [[1, 2], [5, 7]]

    # touching intervals merge
    assert merge([[1, 3], [3, 5]]) == [[1, 5]]
    assert merge([[3, 5], [1, 3]]) == [[1, 5]]

    # containment collapses
    assert merge([[1, 10], [2, 3], [4, 5]]) == [[1, 10]]
    assert merge([[2, 3], [1, 10], [2, 3]]) == [[1, 10]]

    # negative numbers
    assert merge([[-5, -1], [-3, 2]]) == [[-5, 2]]
    assert merge([[-1, 0], [-5, -3]]) == [[-5, -3], [-1, 0]]

    # fully disjoint input stays disjoint and sorted
    assert merge([[10, 11], [0, 1], [5, 6]]) == [[0, 1], [5, 6], [10, 11]]

    # no aliasing: mutating the input afterwards must not change the result
    src = [[1, 3], [2, 4]]
    out = merge(src)
    src[0][0] = 99
    assert out == [[1, 4]], "result must not alias the input lists"

    # no aliasing: the result objects are not the input objects
    src = [[1, 3], [4, 6]]
    out = merge(src)
    assert out[0] is not src[0]
    out[0][0] = 500
    assert src[0] == [1, 3], "mutating the result must not change the input"

    print("ok")


if __name__ == "__main__":
    run()
