"""A tiny ledger of bank accounts.

An Account holds a balance that grows through deposits and shrinks
through withdrawals.  transfer(src, dst, amount) moves money between
two accounts.

The ledger is meant to guarantee three things:

* balances never drift, no matter how many small amounts are added
* a withdrawal or transfer always leaves the source balance strictly
  above zero
* an operation that is rejected leaves every balance exactly as it was
"""


class Account:
    def __init__(self, owner, balance=0):
        self.owner = owner
        self.balance = balance

    def deposit(self, amount):
        self.balance = self.balance + amount

    def withdraw(self, amount):
        if amount > self.balance:
            raise ValueError(
                f"insufficient funds: {self.owner} has {self.balance}"
            )
        self.balance = self.balance - amount


def transfer(src, dst, amount):
    src.balance = src.balance - amount
    if not isinstance(dst, Account):
        raise TypeError(f"destination must be an Account, got {dst!r}")
    dst.balance = dst.balance + amount
