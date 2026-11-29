DEFAULT_TTL = 10.0


class TTLCache:
    """A tiny TTL cache.

    `now` is a callable (e.g. time.monotonic or a fake clock in tests)
    returning the current time. Entries live for `ttl` seconds from the
    moment they are set; once `now() >= expires_at` the entry is expired
    and must behave exactly as if it were absent.
    """

    def __init__(self, now):
        self._now = now
        self._entries = {}
        self._returned_expired = set()

    def set(self, key, value, ttl=None):
        if ttl is None:
            ttl = DEFAULT_TTL
        self._entries[key] = (self._now() + ttl, value)

    def get(self, key):
        """Return the cached value for key, or None if it is absent or
        expired. An expired entry must never be returned, not even once."""
        entry = self._entries.get(key)
        if entry is None:
            return None
        expires_at, value = entry
        if self._now() < expires_at:
            return value
        # BUG: an expired entry is handed back once before it is evicted.
        if key not in self._returned_expired:
            self._returned_expired.add(key)
            return value
        self._returned_expired.discard(key)
        del self._entries[key]
        return None
