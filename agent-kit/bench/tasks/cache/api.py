def fetch(cache, key, loader):
    """Return the cached value for `key`.

    On a miss (absent or expired entry) run `loader()` and cache its
    result in `cache`. On a hit return the cached value without calling
    `loader`. If `loader` raises, the exception must propagate to the
    caller and nothing may be cached for `key`.
    """
    raise NotImplementedError("stub: complete fetch")
