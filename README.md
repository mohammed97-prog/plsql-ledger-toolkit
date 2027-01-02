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
- `largest_entry` returns the biggest single movement on an account in a date
  range by size, which is where a review starts when an account looks out of
  line; a range with no entry gives zero.
- `average_balance` returns the average daily closing balance over a date
  range from the stored snapshots, which is the balance a pricing review is
  worked out on. Every day in the range needs a snapshot, otherwise
  `e_missing_snapshot` is raised.
- `entry_count` counts the entries of an account in a date range.
- `balance_on` returns the balance of an account at the end of a given day,
  summed from the ledger entries.
- `print_balance_history` prints the closing balance of an account for every
  day in a range that carries an entry, oldest first, with that day's movement
  and the running balance, starting from the balance before the range. Quiet
  days are left out rather than printed as repeats.
- `print_top_entries` prints the largest entries of one account, biggest
  first, up to the number asked for, with the date, the amount and the
  description, then the total of the rows printed. It is the page a reviewer
  reads first on a flagged account.
- `lowest_balance` returns the lowest running balance an account reached over
  a date range, carried from the entries before it, and null when the range
  holds no entry. It answers what a statement leaves open: did this account
  ever go below zero, and by how much.
- `busiest_day` returns the day an account carries the most ledger entries,
  with ties going to the earlier day, and null when the account has no entry.
  It says where to look first when an account is flagged: one busy day reads
  very differently from a steady month.
- `net_flow` returns the net movement of one account over a date range:
  credits less debits, read from the ledger entries. A positive figure means
  the account grew, a negative one means it shrank, and a range with no entry
  gives zero.
- `period_summary` prints the movement of every account over a date range:
  number of entries, money in, money out and the net change per account, with
  a total line at the end.
- `active_accounts` returns the number of accounts with at least one entry in
  a date range.
- `print_trial_balance` prints a trial balance for a date range: money in,
  money out and the net movement per account, then the totals. Money that
  leaves one account arrives in another, so the net over every account is what
  the ledger is out by; it returns that figure and it should be zero.
- `print_account_list` prints every account with its holder, status, stored
  balance and entry count, then the number of accounts and the total balance:
  the first page of any review.
- `print_aged_balances` prints every account with the date of its last entry
  and how many days before the date asked for that was, oldest first, then a
  count: the dormancy page a branch review asks for before it closes anything.
  An account with no entry at all shows never.
- `print_top_accounts_by_turnover` prints the accounts with the most money
  moving through them in a period, money in plus money out, which is the
  branch's busiest accounts rather than its largest balances.
- `print_negative_balances` prints the accounts standing in the red on a date
  with their balance, smallest first. A position, not a charge: nothing accrues.
- `print_entries_above` prints the entries of a period at or above a threshold,
  biggest first, which is how a reviewer picks the few worth reading.
- `print_entries_by_channel` prints a period's entries grouped by channel with
  the count, money in, money out and the net, biggest net first.
- `print_account_movement` prints one account's entries between two dates with
  their descriptions and amounts, then the entry count and the net movement,
  which is what a customer query is answered with.
- `print_cash_position` prints one day's money in, money out and net for each
  channel, with the total, which is what the cash office checks the drawers
  against at the close.
- `print_daily_totals` prints one line per day of a month (entries, money in,
  money out, net) then the month's totals, for a cash office to read against
  the drawer counts.
- `print_monthly_summary` prints one line per month of a year with the entry
  count, money in, money out and the net movement, in date order, then the
  year's totals: the month by month shape a branch review opens with.
- `print_top_holders` prints the accounts holding the most, biggest first,
  with the holder, the stored balance and the status, then a count line. It is
  the page a branch manager reads when the question is where the money sits.
- `print_trial_balance_csv` prints the trial balance as CSV lines for a
  spreadsheet: a header, one line per account with money in, money out and the
  net, then a total line. The same figures `print_trial_balance` lays out for
  reading.
- `print_entries_on_closed_accounts` prints the entries sitting on accounts
  marked CLOSED, with the holder, the date and the amount, then a count line.
  post_entry refuses them, so a row here came from before the closure, from a
  re-opened account or from a fix made straight to the table.
- `print_entries_without_description` prints the entries that carry no
  description, oldest first, with the account, the date and the amount, then a
  count line. Every posting needs a narration for the customer to read and for
  an auditor to follow. Pass an account to look at one account only.
- `print_reversal_issues` prints the reversals that do not hold together: an
  entry reversing one that is not in the ledger, one reversing an entry on
  another account, and an entry reversed more than once, each with the reason,
  then a count line. Pass an account to look at one account only. The ledger
  keeps the link itself, so the ledger is where the check belongs.
- `print_reconciliation` prints the same disagreement with the figures: the
  account, its stored balance, the ledger total and the difference, then a
  count line, which is the page to hand to whoever fixes it.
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
