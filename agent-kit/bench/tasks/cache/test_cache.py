"""Tests for the TTL cache task. Run: python3 test_cache.py"""
from store import TTLCache
from api import fetch


class FakeClock:
    def __init__(self):
        self.t = 0.0

    def __call__(self):
        return self.t

    def advance(self, seconds):
        self.t += seconds


def run():
    # --- fetch: loader runs only on a miss ---
    clock = FakeClock()
    cache = TTLCache(clock)
    calls = []

    def loader():
        calls.append(1)
        return f"v{len(calls)}"

    assert fetch(cache, "k", loader) == "v1", "a miss must run the loader"
    assert len(calls) == 1
    assert fetch(cache, "k", loader) == "v1", "a hit must reuse the cached value"
    assert fetch(cache, "k", loader) == "v1"
    assert len(calls) == 1, "loader must run only on a miss"

    # --- expiry: at/after expires_at the entry is gone immediately ---
    clock.advance(10)  # DEFAULT_TTL elapsed; now == expires_at => expired
    assert cache.get("k") is None, "an expired entry must not be returned"
    assert cache.get("k") is None, "an expired entry must stay gone on repeat calls"
    assert fetch(cache, "k", loader) == "v2", "post-expiry miss must run the loader again"
    assert len(calls) == 2
    assert fetch(cache, "k", loader) == "v2", "the fresh value must now be cached"
    assert len(calls) == 2

    # --- explicit ttl via set(): expiry boundary is inclusive ---
    cache.set("k2", "v2", ttl=5)
    assert cache.get("k2") == "v2"
    clock.advance(4)
    assert cache.get("k2") == "v2", "still valid one second before expiry"
    clock.advance(1)
    assert cache.get("k2") is None, "expired exactly at expires_at"
    assert cache.get("k2") is None

    # --- unknown key ---
    assert cache.get("nope") is None

    # --- loader exceptions propagate and are never cached ---
    boom = []

    def bad_loader():
        boom.append(1)
        raise RuntimeError("boom")

    for _ in range(2):
        try:
            fetch(cache, "bad", bad_loader)
        except RuntimeError:
            pass
        else:
            raise AssertionError("loader exception must propagate")
    assert len(boom) == 2, "the exception path must never be cached"

    # --- the cache still works normally afterwards ---
    assert fetch(cache, "good", loader) == "v3"
    assert len(calls) == 3

    print("ok")


if __name__ == "__main__":
    run()
