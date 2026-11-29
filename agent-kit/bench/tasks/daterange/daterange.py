from datetime import date


def overlaps(a_start, a_end, b_start, b_end):
    """Return True if the inclusive ranges [a_start, a_end] and
    [b_start, b_end] (date objects) share at least one day."""
    return a_start <= b_end and b_start < a_end
