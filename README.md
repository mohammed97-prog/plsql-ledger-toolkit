# plsql-ledger-toolkit

A small Oracle PL/SQL package for posting ledger entries, reversing them and
checking that account balances match the ledger.

## Files

- `schema.sql` tables and sequence
- `ledger_pkg.sql` package spec and body
- `test_ledger.sql` quick manual test, run in SQL*Plus or SQL Developer

## What the package does

- `post_entry` locks the account row, rejects overdrafts, inserts the entry and
  updates the balance in the same transaction.
- `reverse_entry` posts the opposite amount and links it to the original
  entry. An entry can only be reversed once.
- `transfer_funds` moves money between two accounts in one transaction, with an
  outgoing and an incoming entry. Both account rows are locked in account_id
  order so transfers in opposite directions cannot deadlock.
- `close_account` moves any balance left to another account and marks the
  account CLOSED. `post_entry` then refuses further entries on it with
  `e_account_closed`.
- `snapshot_balances` stores closing balances per day (MERGE, so it can be
  re-run safely).
- `print_statement` prints an account statement for a date range with opening
  balance, a running balance per entry and totals, via DBMS_OUTPUT.
- `accrue_interest` posts simple interest for a date range from the closing
  balance stored for each day, using a 365 day year. Every day in the range
  needs a snapshot, otherwise `e_missing_snapshot` is raised.
- `interest_preview` returns the interest a date range would earn without
  posting it, worked out on the same daily closing balances and 365 day year,
  so a figure quoted to a customer matches what `accrue_interest` posts.
- `largest_entry` returns the biggest single movement on an account in a date
  range by size, which is where a review starts when an account looks out of
  line; a range with no entry gives zero.
- `average_balance` returns the average daily closing balance over a date
  range from the stored snapshots, which is the balance a rate tier or a
  pricing review is worked out on. Every day in the range needs a snapshot,
  otherwise `e_missing_snapshot` is raised, the same as `accrue_interest`.
- `days_in_overdraft` counts the days in a date range that ended with the
  account below zero, from the stored daily snapshots, which is the count an
  overdraft charge is worked out on. Like `average_balance` it needs a snapshot
  for every day in the range and raises `e_missing_snapshot` when one is
  missing.
- `entry_count` counts the entries of an account in a date range.
- `balance_on` returns the balance of an account at the end of a given day,
  summed from the ledger entries.
- `period_summary` prints the movement of every account over a date range:
  number of entries, money in, money out and the net change per account, with
  a total line at the end.
- `active_accounts` returns the number of accounts with at least one entry in
  a date range.
- `print_trial_balance` prints a trial balance for a date range: money in,
  money out and the net movement per account, then the totals. Money that
  leaves one account arrives in another, so the net over every account is what
  the ledger is out by; it returns that figure and it should be zero.
- `reconcile` lists accounts where the stored balance differs from the sum of
  their ledger entries and returns the count.

## Usage

```
@schema.sql
@ledger_pkg.sql
@test_ledger.sql
```

The test script rolls back at the end, so it leaves no data behind.

Written for Oracle 11g. There is no database instance on the machine this was
built on, so the scripts have not been run yet; they are checked by reading
only.
