from lru import LRU


def run():
    # basic put/get
    cache = LRU(2)
    cache.put("a", 1)
    cache.put("b", 2)
    assert cache.get("a") == 1
    assert cache.get("b") == 2

    # miss returns None
    assert LRU(2).get("nope") is None
    assert cache.get("missing") is None

    # get counts as use: touching only "a" makes "b" the least recently used
    cache = LRU(2)
    cache.put("a", 1)
    cache.put("b", 2)
    cache.get("a")
    cache.put("c", 3)
    assert cache.get("b") is None, "least recently used entry should be evicted"
    assert cache.get("a") == 1
    assert cache.get("c") == 3

    # now "a" is the least recently used again
    cache.put("d", 4)
    assert cache.get("a") is None
    assert cache.get("d") == 4
    assert cache.get("c") == 3

    # put on an existing key refreshes recency and replaces the value
    cache2 = LRU(2)
    cache2.put("a", 1)
    cache2.put("b", 2)
    cache2.put("a", 9)
    cache2.put("c", 3)
    assert cache2.get("b") is None
    assert cache2.get("a") == 9
    assert cache2.get("c") == 3

    # capacity 1
    one = LRU(1)
    one.put("a", 1)
    one.put("b", 2)
    assert one.get("a") is None
    assert one.get("b") == 2

    # capacity 0 stores nothing
    zero = LRU(0)
    zero.put("x", 1)
    assert zero.get("x") is None
    zero.put("y", 2)
    assert zero.get("y") is None

    # values of any type
    box = LRU(3)
    box.put(1, "one")
    box.put((2, 3), [4, 5])
    box.put(None, {"k": 0})
    assert box.get(1) == "one"
    assert box.get((2, 3)) == [4, 5]
    assert box.get(None) == {"k": 0}

    print("ok")


if __name__ == "__main__":
    run()
