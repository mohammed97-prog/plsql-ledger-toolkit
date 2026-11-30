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
- `snapshot_balances` stores closing balances per day (MERGE, so it can be
  re-run safely).
- `print_statement` prints an account statement for a date range with opening
  balance, a running balance per entry and totals, via DBMS_OUTPUT.
- `reconcile` lists accounts where the stored balance differs from the sum of
  their ledger entries and returns the count.

## Usage

```
@schema.sql
@ledger_pkg.sql
@test_ledger.sql
```

The test script rolls back at the end, so it leaves no data behind.
