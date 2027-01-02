CREATE OR REPLACE PACKAGE ledger_pkg AS
  e_insufficient_funds EXCEPTION;
  e_already_reversed   EXCEPTION;
  e_missing_snapshot   EXCEPTION;
  e_same_account       EXCEPTION;
  e_account_closed     EXCEPTION;

  FUNCTION post_entry (
    p_account_id  IN NUMBER,
    p_amount      IN NUMBER,
    p_description IN VARCHAR2 DEFAULT NULL
  ) RETURN NUMBER;

  PROCEDURE reverse_entry (p_entry_id IN NUMBER);

  -- Moves money between two accounts in one transaction: an outgoing entry
  -- on the source and an incoming one on the target. Both account rows are
  -- locked in account_id order so two transfers in opposite directions
  -- cannot deadlock.
  PROCEDURE transfer_funds (
    p_from_account IN NUMBER,
    p_to_account   IN NUMBER,
    p_amount       IN NUMBER,
    p_description  IN VARCHAR2 DEFAULT NULL
  );

  -- Closes an account. Any balance left is transferred to p_to_account
  -- first, then the status is set to CLOSED and further entries are refused
  PROCEDURE close_account (
    p_account_id IN NUMBER,
    p_to_account IN NUMBER DEFAULT NULL
  );

  PROCEDURE snapshot_balances (p_date IN DATE DEFAULT TRUNC(SYSDATE));

  -- Prints an account statement for the given date range (inclusive)
  PROCEDURE print_statement (
    p_account_id IN NUMBER,
    p_from       IN DATE,
    p_to         IN DATE
  );

  -- Largest single movement on the account in the date range (inclusive),
  -- by size, as a positive amount. Zero when the range holds no entry
  FUNCTION largest_entry (
    p_account_id IN NUMBER,
    p_from       IN DATE,
    p_to         IN DATE
  ) RETURN NUMBER;

  -- Average daily closing balance over the range, from the stored snapshots.
  -- Every day in the range needs a snapshot, otherwise e_missing_snapshot is
  -- raised
  FUNCTION average_balance (
    p_account_id IN NUMBER,
    p_from       IN DATE,
    p_to         IN DATE
  ) RETURN NUMBER;

  -- Number of ledger entries for the account in the date range (inclusive)
  FUNCTION entry_count (
    p_account_id IN NUMBER,
    p_from       IN DATE,
    p_to         IN DATE
  ) RETURN NUMBER;

  -- Balance of the account at the end of p_date, from the ledger entries
  FUNCTION balance_on (
    p_account_id IN NUMBER,
    p_date       IN DATE
  ) RETURN NUMBER;

  -- Prints every account with the date of its last entry and how many days
  -- before p_as_of that was, oldest first, then a count line. It is the
  -- dormancy page: which accounts have gone quiet, and for how long, which is
  -- what a branch review asks for before it closes anything
  PROCEDURE print_aged_balances (
    p_as_of IN DATE DEFAULT TRUNC(SYSDATE)
  );

  -- Prints every account whose stored balance differs from the sum of its
  -- ledger entries, with both figures and the difference, then a count line.
  -- reconcile returns the same count without the detail; this is the page to
  -- hand to whoever has to fix it
  PROCEDURE print_reconciliation;

  -- Prints the closing balance of the account for every day in the range that
  -- carries an entry, oldest first, with the movement of that day and the
  -- running balance. Quiet days are left out rather than printed as repeats
  PROCEDURE print_balance_history (
    p_account_id IN NUMBER,
    p_from       IN DATE,
    p_to         IN DATE
  );

  -- Prints the largest entries of one account, biggest first, up to p_count
  -- rows, with the date, the amount and the description, then the total of the
  -- rows printed. This is the page a reviewer reads first: the few entries
  -- that moved the account most
  PROCEDURE print_top_entries (
    p_account_id IN NUMBER,
    p_count      IN NUMBER DEFAULT 5
  );

  -- Lowest running balance of the account over the date range (inclusive),
  -- carried from the entries before the range. Returns NULL when the range
  -- holds no entry, so a quiet period is not read as a zero balance
  FUNCTION lowest_balance (
    p_account_id IN NUMBER,
    p_from       IN DATE,
    p_to         IN DATE
  ) RETURN NUMBER;

  -- The day the account carries the most ledger entries, counting every
  -- entry it has. Ties go to the earlier day. Returns NULL when the account
  -- has no entry at all, so an idle account can be told from one that was
  -- busy on a single day
  FUNCTION busiest_day (
    p_account_id IN NUMBER
  ) RETURN DATE;

  -- Net movement of the account over the date range (inclusive): credits
  -- less debits, so a positive figure means the account grew and a negative
  -- one means it shrank. Reads the entries, not the stored balance
  FUNCTION net_flow (
    p_account_id IN NUMBER,
    p_from       IN DATE,
    p_to         IN DATE
  ) RETURN NUMBER;

  -- Prints the movement of every account over the date range (inclusive):
  -- number of entries, money in, money out and the net change, with a total
  -- line at the end
  PROCEDURE period_summary (
    p_from IN DATE,
    p_to   IN DATE
  );

  -- Number of accounts with at least one entry in the date range (inclusive)
  FUNCTION active_accounts (
    p_from IN DATE,
    p_to   IN DATE
  ) RETURN NUMBER;

  -- Prints a trial balance for the range: money in, money out and the net
  -- movement per account, then the totals. Money that leaves one account
  -- arrives in another, so the returned net over every account is the amount
  -- the ledger is out by and should be zero
  FUNCTION print_trial_balance (
    p_from IN DATE,
    p_to   IN DATE
  ) RETURN NUMBER;

  -- Prints every account with its holder, its status, its stored balance and
  -- how many entries it carries, with a total line. The first page of any
  -- review: what the bank holds and where the movement is
  PROCEDURE print_account_list;

  -- Prints the accounts with the most money moving through them in a period,
  -- turnover first: money in plus money out, which is the branch's busiest
  -- accounts rather than its largest balances
  PROCEDURE print_top_accounts_by_turnover (
    p_from  IN DATE,
    p_to    IN DATE,
    p_limit IN NUMBER DEFAULT 10
  );

  -- Prints the accounts standing in the red on a date, with their balance,
  -- smallest first. It is a position, not a charge: nothing here accrues
  PROCEDURE print_negative_balances (
    p_date IN DATE
  );

  -- Prints the entries of a period whose amount is at or above a threshold,
  -- biggest first, which is how a reviewer picks the few entries worth reading
  PROCEDURE print_entries_above (
    p_amount IN NUMBER,
    p_from   IN DATE,
    p_to     IN DATE
  );

  -- Prints the entries of a period grouped by channel: how many, money in,
  -- money out and the net, biggest net first, which is how the branch reads
  -- where its business came through
  PROCEDURE print_entries_by_channel (
    p_from IN DATE,
    p_to   IN DATE
  );

  -- Prints one account's movement between two dates: every entry in date
  -- order with its description and amount, then how many entries and the net
  -- movement, which is what a customer query is answered with
  PROCEDURE print_account_movement (
    p_account IN NUMBER,
    p_from    IN DATE,
    p_to      IN DATE
  );

  -- Prints the cash position of one day: the money in and out through each
  -- channel, and the total, which is what the cash office checks the drawers
  -- against at the close
  PROCEDURE print_cash_position (
    p_date IN DATE
  );

  -- Prints one line per day of a month: how many entries, money in, money out
  -- and the net movement, in date order, then the month's totals. The day by
  -- day shape is what a cash office reads against the drawer counts
  PROCEDURE print_daily_totals (
    p_month IN VARCHAR2
  );

  -- Prints one line per month of a year: how many entries, money in, money out
  -- and the net movement, in date order, then the year's totals. The month by
  -- month shape of a year is what a branch review opens with
  PROCEDURE print_monthly_summary (
    p_year IN NUMBER
  );

  -- Prints the accounts holding the most, biggest first, with the holder, the
  -- stored balance and the status, then a count. The page a branch manager
  -- reads when the question is where the money sits
  PROCEDURE print_top_holders (
    p_limit IN NUMBER DEFAULT 10
  );

  -- Prints the trial balance as CSV lines for a spreadsheet: the header, one
  -- line per account with money in, money out and the net, then a total line.
  -- The same figures print_trial_balance lays out for reading
  PROCEDURE print_trial_balance_csv (
    p_from IN DATE,
    p_to   IN DATE
  );

  -- Prints the entries posted to accounts that are CLOSED. post_entry refuses
  -- them, so any row here came from before the closure, a re-opened account or
  -- a fix made straight to the table; either way it is a posting nobody is
  -- watching. Pass an account to look at one account only
  PROCEDURE print_entries_on_closed_accounts (
    p_account_id IN NUMBER DEFAULT NULL
  );

  -- Prints the entries that carry no description, oldest first, with the
  -- account, the date and the amount, then a count. Every posting needs a
  -- narration for the customer to read and for an auditor to follow, so an
  -- entry without one is a defect to correct rather than a blank to fill in
  -- later. Pass an account to look at one account only
  PROCEDURE print_entries_without_description (
    p_account_id IN NUMBER DEFAULT NULL
  );

  -- Prints the entries that reverse another entry where the reversal does not
  -- hold together: the entry reversed is not in the ledger, it belongs to
  -- another account, or it was reversed more than once. The count is the last
  -- line. Pass an account to look at one account only
  PROCEDURE print_reversal_issues (
    p_account_id IN NUMBER DEFAULT NULL
  );

  -- Returns the number of accounts whose stored balance differs from the ledger
  FUNCTION reconcile RETURN NUMBER;
END ledger_pkg;
/

CREATE OR REPLACE PACKAGE BODY ledger_pkg AS

  FUNCTION post_entry (
    p_account_id  IN NUMBER,
    p_amount      IN NUMBER,
    p_description IN VARCHAR2 DEFAULT NULL
  ) RETURN NUMBER IS
    v_balance accounts.balance%TYPE;
    v_status  accounts.status%TYPE;
    v_id      ledger_entries.entry_id%TYPE;
  BEGIN
    -- Lock the row so concurrent postings are applied one at a time
    SELECT balance, status INTO v_balance, v_status
      FROM accounts
     WHERE account_id = p_account_id
       FOR UPDATE;

    IF v_status <> 'ACTIVE' THEN
      RAISE e_account_closed;
    END IF;

    IF v_balance + p_amount < 0 THEN
      RAISE e_insufficient_funds;
    END IF;

    v_id := ledger_seq.NEXTVAL;
    INSERT INTO ledger_entries (entry_id, account_id, amount, description)
    VALUES (v_id, p_account_id, p_amount, p_description);

    UPDATE accounts
       SET balance = balance + p_amount
     WHERE account_id = p_account_id;

    RETURN v_id;
  END post_entry;

  PROCEDURE reverse_entry (p_entry_id IN NUMBER) IS
    v_entry   ledger_entries%ROWTYPE;
    v_exists  NUMBER;
    v_new_id  NUMBER;
  BEGIN
    SELECT * INTO v_entry FROM ledger_entries WHERE entry_id = p_entry_id;

    SELECT COUNT(*) INTO v_exists
      FROM ledger_entries
     WHERE reversal_of = p_entry_id;

    IF v_exists > 0 THEN
      RAISE e_already_reversed;
    END IF;

    v_new_id := post_entry(
      v_entry.account_id,
      -v_entry.amount,
      'Reversal of entry ' || p_entry_id
    );

    UPDATE ledger_entries
       SET reversal_of = p_entry_id
     WHERE entry_id = v_new_id;
  END reverse_entry;

  PROCEDURE transfer_funds (
    p_from_account IN NUMBER,
    p_to_account   IN NUMBER,
    p_amount       IN NUMBER,
    p_description  IN VARCHAR2 DEFAULT NULL
  ) IS
    v_balance accounts.balance%TYPE;
    v_note    VARCHAR2(200);
  BEGIN
    IF p_from_account = p_to_account THEN
      RAISE e_same_account;
    END IF;

    IF p_amount <= 0 THEN
      RAISE_APPLICATION_ERROR(-20002, 'Transfer amount must be positive');
    END IF;

    -- Fixed lock order: the lower account_id first, whichever side it is on
    SELECT balance INTO v_balance
      FROM accounts
     WHERE account_id = LEAST(p_from_account, p_to_account)
       FOR UPDATE;

    SELECT balance INTO v_balance
      FROM accounts
     WHERE account_id = GREATEST(p_from_account, p_to_account)
       FOR UPDATE;

    SELECT balance INTO v_balance
      FROM accounts
     WHERE account_id = p_from_account;

    IF v_balance < p_amount THEN
      RAISE e_insufficient_funds;
    END IF;

    v_note := NVL(p_description, 'Transfer');

    INSERT INTO ledger_entries (entry_id, account_id, amount, description)
    VALUES (ledger_seq.NEXTVAL, p_from_account, -p_amount,
            v_note || ' to ' || p_to_account);

    UPDATE accounts
       SET balance = balance - p_amount
     WHERE account_id = p_from_account;

    INSERT INTO ledger_entries (entry_id, account_id, amount, description)
    VALUES (ledger_seq.NEXTVAL, p_to_account, p_amount,
            v_note || ' from ' || p_from_account);

    UPDATE accounts
       SET balance = balance + p_amount
     WHERE account_id = p_to_account;
  END transfer_funds;

  PROCEDURE close_account (
    p_account_id IN NUMBER,
    p_to_account IN NUMBER DEFAULT NULL
  ) IS
    v_status  accounts.status%TYPE;
    v_balance accounts.balance%TYPE;
  BEGIN
    SELECT status, balance INTO v_status, v_balance
      FROM accounts
     WHERE account_id = p_account_id
       FOR UPDATE;

    IF v_status <> 'ACTIVE' THEN
      RAISE e_account_closed;
    END IF;

    IF p_to_account IS NOT NULL THEN
      IF p_to_account = p_account_id THEN
        RAISE e_same_account;
      END IF;
      IF v_balance > 0 THEN
        transfer_funds(p_account_id, p_to_account, v_balance,
                       'Closing transfer');
      END IF;
    ELSIF v_balance <> 0 THEN
      RAISE_APPLICATION_ERROR(-20003,
        'Account still holds a balance, name the account to move it to');
    END IF;

    UPDATE accounts
       SET balance = 0,
           status = 'CLOSED'
     WHERE account_id = p_account_id;
  END close_account;

  PROCEDURE snapshot_balances (p_date IN DATE DEFAULT TRUNC(SYSDATE)) IS
  BEGIN
    MERGE INTO daily_balances d
    USING (SELECT account_id, balance FROM accounts) a
       ON (d.account_id = a.account_id AND d.balance_date = p_date)
     WHEN MATCHED THEN UPDATE SET d.closing_bal = a.balance
     WHEN NOT MATCHED THEN
       INSERT (account_id, balance_date, closing_bal)
       VALUES (a.account_id, p_date, a.balance);
  END snapshot_balances;

  PROCEDURE print_statement (
    p_account_id IN NUMBER,
    p_from       IN DATE,
    p_to         IN DATE
  ) IS
    v_holder  accounts.holder_name%TYPE;
    v_running NUMBER(15,2);
    v_in      NUMBER(15,2) := 0;
    v_out     NUMBER(15,2) := 0;
  BEGIN
    SELECT holder_name INTO v_holder
      FROM accounts
     WHERE account_id = p_account_id;

    SELECT NVL(SUM(amount), 0) INTO v_running
      FROM ledger_entries
     WHERE account_id = p_account_id
       AND entry_date < p_from;

    DBMS_OUTPUT.PUT_LINE('Account statement: ' || p_account_id || ' - ' || v_holder);
    DBMS_OUTPUT.PUT_LINE(TO_CHAR(p_from, 'YYYY-MM-DD') || ' to ' ||
                         TO_CHAR(p_to, 'YYYY-MM-DD'));
    DBMS_OUTPUT.PUT_LINE('Opening balance: ' ||
                         TO_CHAR(v_running, 'FM999999990.00'));

    FOR e IN (
      SELECT entry_date, description, amount
        FROM ledger_entries
       WHERE account_id = p_account_id
         AND entry_date >= p_from
         AND entry_date < p_to + 1
       ORDER BY entry_date, entry_id
    ) LOOP
      v_running := v_running + e.amount;
      IF e.amount >= 0 THEN
        v_in := v_in + e.amount;
      ELSE
        v_out := v_out - e.amount;
      END IF;
      DBMS_OUTPUT.PUT_LINE(
        TO_CHAR(e.entry_date, 'YYYY-MM-DD') || '  ' ||
        RPAD(NVL(e.description, '-'), 30) || '  ' ||
        TO_CHAR(e.amount, 'FM999999990.00') || '  ' ||
        TO_CHAR(v_running, 'FM999999990.00'));
    END LOOP;

    DBMS_OUTPUT.PUT_LINE('Total in:  ' || TO_CHAR(v_in, 'FM999999990.00'));
    DBMS_OUTPUT.PUT_LINE('Total out: ' || TO_CHAR(v_out, 'FM999999990.00'));
    DBMS_OUTPUT.PUT_LINE('Closing balance: ' ||
                         TO_CHAR(v_running, 'FM999999990.00'));
  END print_statement;

  FUNCTION largest_entry (
    p_account_id IN NUMBER,
    p_from       IN DATE,
    p_to         IN DATE
  ) RETURN NUMBER IS
    v_amount NUMBER(15,2);
  BEGIN
    IF TRUNC(p_to) < TRUNC(p_from) THEN
      RAISE_APPLICATION_ERROR(-20001, 'End date is before start date');
    END IF;

    SELECT NVL(MAX(ABS(amount)), 0) INTO v_amount
      FROM ledger_entries
     WHERE account_id = p_account_id
       AND entry_date >= TRUNC(p_from)
       AND entry_date < TRUNC(p_to) + 1;
    RETURN v_amount;
  END largest_entry;

  FUNCTION average_balance (
    p_account_id IN NUMBER,
    p_from       IN DATE,
    p_to         IN DATE
  ) RETURN NUMBER IS
    v_start   DATE := TRUNC(p_from);
    v_end     DATE := TRUNC(p_to);
    v_balance daily_balances.closing_bal%TYPE;
    v_total   NUMBER(15,4) := 0;
    v_days    PLS_INTEGER := 0;
  BEGIN
    IF v_end < v_start THEN
      RAISE_APPLICATION_ERROR(-20001, 'End date is before start date');
    END IF;

    FOR i IN 0 .. (v_end - v_start) LOOP
      BEGIN
        SELECT closing_bal INTO v_balance
          FROM daily_balances
         WHERE account_id = p_account_id
           AND balance_date = v_start + i;
      EXCEPTION
        WHEN NO_DATA_FOUND THEN
          RAISE e_missing_snapshot;
      END;
      v_total := v_total + v_balance;
      v_days  := v_days + 1;
    END LOOP;

    RETURN ROUND(v_total / v_days, 2);
  END average_balance;

  FUNCTION entry_count (
    p_account_id IN NUMBER,
    p_from       IN DATE,
    p_to         IN DATE
  ) RETURN NUMBER IS
    v_count NUMBER;
  BEGIN
    SELECT COUNT(*) INTO v_count
      FROM ledger_entries
     WHERE account_id = p_account_id
       AND entry_date >= TRUNC(p_from)
       AND entry_date < TRUNC(p_to) + 1;
    RETURN v_count;
  END entry_count;

  FUNCTION balance_on (
    p_account_id IN NUMBER,
    p_date       IN DATE
  ) RETURN NUMBER IS
    v_balance NUMBER(15,2);
  BEGIN
    SELECT NVL(SUM(amount), 0) INTO v_balance
      FROM ledger_entries
     WHERE account_id = p_account_id
       AND entry_date < TRUNC(p_date) + 1;
    RETURN v_balance;
  END balance_on;

  PROCEDURE print_balance_history (
    p_account_id IN NUMBER,
    p_from       IN DATE,
    p_to         IN DATE
  ) IS
    v_running NUMBER(15,2) := 0;
    v_rows    NUMBER := 0;
  BEGIN
    IF TRUNC(p_to) < TRUNC(p_from) THEN
      RAISE_APPLICATION_ERROR(-20001, 'End date is before start date');
    END IF;

    -- Everything before the range sets the opening figure.
    SELECT NVL(SUM(amount), 0) INTO v_running
      FROM ledger_entries
     WHERE account_id = p_account_id
       AND entry_date < TRUNC(p_from);

    DBMS_OUTPUT.PUT_LINE('Balance history of account ' || p_account_id ||
                         ' from ' || TO_CHAR(TRUNC(p_from), 'YYYY-MM-DD') ||
                         ' to ' || TO_CHAR(TRUNC(p_to), 'YYYY-MM-DD'));
    DBMS_OUTPUT.PUT_LINE('Date              Movement         Balance');

    FOR r IN (
      SELECT TRUNC(entry_date) AS entry_day, SUM(amount) AS movement
        FROM ledger_entries
       WHERE account_id = p_account_id
         AND entry_date >= TRUNC(p_from)
         AND entry_date < TRUNC(p_to) + 1
       GROUP BY TRUNC(entry_date)
       ORDER BY TRUNC(entry_date)
    ) LOOP
      v_running := v_running + r.movement;
      DBMS_OUTPUT.PUT_LINE(
        TO_CHAR(r.entry_day, 'YYYY-MM-DD') || '  ' ||
        LPAD(TO_CHAR(r.movement, 'FM999999990.00'), 13) || '  ' ||
        LPAD(TO_CHAR(v_running, 'FM999999990.00'), 13));
      v_rows := v_rows + 1;
    END LOOP;

    IF v_rows = 0 THEN
      DBMS_OUTPUT.PUT_LINE('No entries in the range');
    END IF;
  END print_balance_history;

  PROCEDURE print_top_entries (
    p_account_id IN NUMBER,
    p_count      IN NUMBER DEFAULT 5
  ) IS
    v_total NUMBER(15,2) := 0;
    v_rows  NUMBER := 0;
  BEGIN
    IF p_count IS NULL OR p_count <= 0 THEN
      RAISE_APPLICATION_ERROR(-20002, 'The number of entries must be above zero');
    END IF;

    DBMS_OUTPUT.PUT_LINE('Largest entries of account ' || p_account_id);
    DBMS_OUTPUT.PUT_LINE('Date              Amount  Description');

    FOR r IN (
      SELECT entry_date, amount, description
        FROM ledger_entries
       WHERE account_id = p_account_id
       ORDER BY ABS(amount) DESC, entry_date
    ) LOOP
      EXIT WHEN v_rows >= p_count;
      DBMS_OUTPUT.PUT_LINE(
        TO_CHAR(r.entry_date, 'YYYY-MM-DD') || '  ' ||
        LPAD(TO_CHAR(r.amount, 'FM999999990.00'), 13) || '  ' ||
        SUBSTR(NVL(r.description, '-'), 1, 60));
      v_total := v_total + r.amount;
      v_rows := v_rows + 1;
    END LOOP;

    IF v_rows = 0 THEN
      DBMS_OUTPUT.PUT_LINE('No entries');
    ELSE
      DBMS_OUTPUT.PUT_LINE('Total of the ' || v_rows || ' entries: ' ||
                           TO_CHAR(v_total, 'FM999999990.00'));
    END IF;
  END print_top_entries;

  FUNCTION lowest_balance (
    p_account_id IN NUMBER,
    p_from       IN DATE,
    p_to         IN DATE
  ) RETURN NUMBER IS
    v_low NUMBER(15,2);
  BEGIN
    IF TRUNC(p_to) < TRUNC(p_from) THEN
      RAISE_APPLICATION_ERROR(-20001, 'End date is before start date');
    END IF;

    SELECT MIN(running) INTO v_low
      FROM (
        SELECT running
          FROM (
            SELECT entry_date,
                   SUM(amount) OVER (ORDER BY entry_date, entry_id
                                     ROWS BETWEEN UNBOUNDED PRECEDING
                                              AND CURRENT ROW) AS running
              FROM ledger_entries
             WHERE account_id = p_account_id
               AND entry_date < TRUNC(p_to) + 1
          )
         WHERE entry_date >= TRUNC(p_from)
      );

    RETURN v_low;
  END lowest_balance;

  FUNCTION busiest_day (
    p_account_id IN NUMBER
  ) RETURN DATE IS
    v_day DATE;
  BEGIN
    SELECT entry_day INTO v_day
      FROM (
        SELECT TRUNC(entry_date) AS entry_day,
               COUNT(*) AS entry_cnt
          FROM ledger_entries
         WHERE account_id = p_account_id
         GROUP BY TRUNC(entry_date)
         ORDER BY COUNT(*) DESC, TRUNC(entry_date)
      )
     WHERE ROWNUM = 1;

    RETURN v_day;
  EXCEPTION
    WHEN NO_DATA_FOUND THEN
      RETURN NULL;
  END busiest_day;

  FUNCTION net_flow (
    p_account_id IN NUMBER,
    p_from       IN DATE,
    p_to         IN DATE
  ) RETURN NUMBER IS
    v_net NUMBER(15,2);
  BEGIN
    IF TRUNC(p_to) < TRUNC(p_from) THEN
      RAISE_APPLICATION_ERROR(-20001, 'End date is before start date');
    END IF;

    SELECT NVL(SUM(amount), 0) INTO v_net
      FROM ledger_entries
     WHERE account_id = p_account_id
       AND entry_date >= TRUNC(p_from)
       AND entry_date < TRUNC(p_to) + 1;

    RETURN v_net;
  END net_flow;

  PROCEDURE period_summary (
    p_from IN DATE,
    p_to   IN DATE
  ) IS
    v_in      NUMBER(15,2) := 0;
    v_out     NUMBER(15,2) := 0;
    v_entries NUMBER := 0;
  BEGIN
    IF TRUNC(p_to) < TRUNC(p_from) THEN
      RAISE_APPLICATION_ERROR(-20001, 'End date is before start date');
    END IF;

    DBMS_OUTPUT.PUT_LINE('Movement summary ' ||
                         TO_CHAR(TRUNC(p_from), 'YYYY-MM-DD') || ' to ' ||
                         TO_CHAR(TRUNC(p_to), 'YYYY-MM-DD'));
    DBMS_OUTPUT.PUT_LINE('Account   Entries       Money in      Money out            Net');

    FOR r IN (
      SELECT a.account_id,
             COUNT(l.entry_id) AS entry_cnt,
             NVL(SUM(CASE WHEN l.amount > 0 THEN l.amount ELSE 0 END), 0) AS total_in,
             NVL(SUM(CASE WHEN l.amount < 0 THEN -l.amount ELSE 0 END), 0) AS total_out
        FROM accounts a
        LEFT JOIN ledger_entries l
          ON l.account_id = a.account_id
         AND l.entry_date >= TRUNC(p_from)
         AND l.entry_date < TRUNC(p_to) + 1
       GROUP BY a.account_id
       ORDER BY a.account_id
    ) LOOP
      DBMS_OUTPUT.PUT_LINE(
        RPAD(TO_CHAR(r.account_id), 9) ||
        LPAD(TO_CHAR(r.entry_cnt), 7) || '  ' ||
        LPAD(TO_CHAR(r.total_in, 'FM999999990.00'), 13) || '  ' ||
        LPAD(TO_CHAR(r.total_out, 'FM999999990.00'), 13) || '  ' ||
        LPAD(TO_CHAR(r.total_in - r.total_out, 'FM999999990.00'), 13));
      v_entries := v_entries + r.entry_cnt;
      v_in := v_in + r.total_in;
      v_out := v_out + r.total_out;
    END LOOP;

    DBMS_OUTPUT.PUT_LINE('Total: ' || v_entries || ' entries, in ' ||
                         TO_CHAR(v_in, 'FM999999990.00') || ', out ' ||
                         TO_CHAR(v_out, 'FM999999990.00') || ', net ' ||
                         TO_CHAR(v_in - v_out, 'FM999999990.00'));
  END period_summary;

  FUNCTION active_accounts (
    p_from IN DATE,
    p_to   IN DATE
  ) RETURN NUMBER IS
    v_count NUMBER;
  BEGIN
    SELECT COUNT(DISTINCT account_id) INTO v_count
      FROM ledger_entries
     WHERE entry_date >= TRUNC(p_from)
       AND entry_date < TRUNC(p_to) + 1;
    RETURN v_count;
  END active_accounts;

  FUNCTION print_trial_balance (
    p_from IN DATE,
    p_to   IN DATE
  ) RETURN NUMBER IS
    v_in       NUMBER := 0;
    v_out      NUMBER := 0;
    v_net      NUMBER := 0;
    v_accounts NUMBER := 0;
  BEGIN
    FOR r IN (
      SELECT a.account_id,
             a.holder_name,
             NVL(SUM(CASE WHEN l.amount > 0 THEN l.amount END), 0) AS money_in,
             NVL(SUM(CASE WHEN l.amount < 0 THEN -l.amount END), 0) AS money_out,
             NVL(SUM(l.amount), 0) AS net
        FROM accounts a
        LEFT JOIN ledger_entries l
          ON l.account_id = a.account_id
         AND l.entry_date >= TRUNC(p_from)
         AND l.entry_date < TRUNC(p_to) + 1
       GROUP BY a.account_id, a.holder_name
       ORDER BY a.account_id
    ) LOOP
      v_accounts := v_accounts + 1;
      v_in := v_in + r.money_in;
      v_out := v_out + r.money_out;
      v_net := v_net + r.net;
      DBMS_OUTPUT.PUT_LINE(
        r.account_id || ' ' || RPAD(SUBSTR(r.holder_name, 1, 24), 24) ||
        ' in ' || TO_CHAR(r.money_in, 'FM999999990.00') ||
        ' out ' || TO_CHAR(r.money_out, 'FM999999990.00') ||
        ' net ' || TO_CHAR(r.net, 'FM999999990.00'));
    END LOOP;
    DBMS_OUTPUT.PUT_LINE('Accounts: ' || v_accounts ||
                         ', in ' || TO_CHAR(v_in, 'FM999999990.00') ||
                         ', out ' || TO_CHAR(v_out, 'FM999999990.00') ||
                         ', out by ' || TO_CHAR(v_net, 'FM999999990.00'));
    RETURN v_net;
  END print_trial_balance;

  PROCEDURE print_account_list IS
    v_accounts NUMBER := 0;
    v_balance  NUMBER(15,2) := 0;
  BEGIN
    FOR r IN (
      SELECT a.account_id,
             a.holder_name,
             a.status,
             a.balance,
             COUNT(l.entry_id) AS entries
        FROM accounts a
        LEFT JOIN ledger_entries l ON l.account_id = a.account_id
       GROUP BY a.account_id, a.holder_name, a.status, a.balance
       ORDER BY a.account_id
    ) LOOP
      v_accounts := v_accounts + 1;
      v_balance := v_balance + r.balance;
      DBMS_OUTPUT.PUT_LINE(
        r.account_id || ' ' || RPAD(SUBSTR(r.holder_name, 1, 24), 24) ||
        ' ' || RPAD(r.status, 7) ||
        ' balance ' || TO_CHAR(r.balance, 'FM999999990.00') ||
        ' entries ' || r.entries);
    END LOOP;
    DBMS_OUTPUT.PUT_LINE('Accounts: ' || v_accounts ||
                         ', balance ' || TO_CHAR(v_balance, 'FM999999990.00'));
  END print_account_list;

  PROCEDURE print_aged_balances (
    p_as_of IN DATE DEFAULT TRUNC(SYSDATE)
  ) IS
    v_rows NUMBER := 0;
  BEGIN
    DBMS_OUTPUT.PUT_LINE('Dormancy at ' || TO_CHAR(TRUNC(p_as_of), 'YYYY-MM-DD'));
    DBMS_OUTPUT.PUT_LINE('Account  Last entry     Days  Status');

    FOR r IN (
      SELECT a.account_id,
             a.status,
             MAX(l.entry_date) AS last_entry,
             TRUNC(p_as_of) - TRUNC(MAX(l.entry_date)) AS days_quiet
        FROM accounts a
        LEFT JOIN ledger_entries l ON l.account_id = a.account_id
       GROUP BY a.account_id, a.status
       ORDER BY MAX(l.entry_date) NULLS FIRST, a.account_id
    ) LOOP
      DBMS_OUTPUT.PUT_LINE(
        RPAD(TO_CHAR(r.account_id), 7) || '  ' ||
        RPAD(NVL(TO_CHAR(r.last_entry, 'YYYY-MM-DD'), 'never'), 12) || '  ' ||
        LPAD(NVL(TO_CHAR(r.days_quiet), '-'), 5) || '  ' ||
        r.status);
      v_rows := v_rows + 1;
    END LOOP;

    DBMS_OUTPUT.PUT_LINE(v_rows || ' account(s)');
  END print_aged_balances;

  PROCEDURE print_reconciliation IS
    v_rows NUMBER := 0;
  BEGIN
    DBMS_OUTPUT.PUT_LINE('Account        Stored         Ledger     Difference');

    FOR r IN (
      SELECT a.account_id,
             a.balance AS stored,
             NVL(SUM(l.amount), 0) AS ledger
        FROM accounts a
        LEFT JOIN ledger_entries l ON l.account_id = a.account_id
       GROUP BY a.account_id, a.balance
      HAVING a.balance <> NVL(SUM(l.amount), 0)
       ORDER BY a.account_id
    ) LOOP
      DBMS_OUTPUT.PUT_LINE(
        RPAD(TO_CHAR(r.account_id), 9) || '  ' ||
        LPAD(TO_CHAR(r.stored, 'FM999999990.00'), 13) || '  ' ||
        LPAD(TO_CHAR(r.ledger, 'FM999999990.00'), 13) || '  ' ||
        LPAD(TO_CHAR(r.stored - r.ledger, 'FM999999990.00'), 13));
      v_rows := v_rows + 1;
    END LOOP;

    IF v_rows = 0 THEN
      DBMS_OUTPUT.PUT_LINE('Every account agrees with its ledger');
    ELSE
      DBMS_OUTPUT.PUT_LINE(v_rows || ' account(s) do not agree with the ledger');
    END IF;
  END print_reconciliation;

  FUNCTION reconcile RETURN NUMBER IS
    v_mismatches NUMBER := 0;
  BEGIN
    FOR r IN (
      SELECT a.account_id, a.balance, NVL(SUM(l.amount), 0) AS ledger_total
        FROM accounts a
        LEFT JOIN ledger_entries l ON l.account_id = a.account_id
       GROUP BY a.account_id, a.balance
      HAVING a.balance <> NVL(SUM(l.amount), 0)
    ) LOOP
      v_mismatches := v_mismatches + 1;
      DBMS_OUTPUT.PUT_LINE(
        'Account ' || r.account_id || ': stored ' || r.balance ||
        ', ledger ' || r.ledger_total);
    END LOOP;
    RETURN v_mismatches;
  END reconcile;

  PROCEDURE print_reversal_issues (p_account_id IN NUMBER DEFAULT NULL) IS
    v_parent_account ledger_entries.account_id%TYPE;
    v_reversals      NUMBER;
    v_first_reversal NUMBER;
    v_issues         NUMBER := 0;
  BEGIN
    DBMS_OUTPUT.PUT_LINE(
      'Reversal issues' ||
      CASE WHEN p_account_id IS NULL THEN ''
           ELSE ' for account ' || p_account_id
      END || ':');
    FOR r IN (
      SELECT e.entry_id, e.account_id, e.reversal_of
        FROM ledger_entries e
       WHERE e.reversal_of IS NOT NULL
         AND (p_account_id IS NULL OR e.account_id = p_account_id)
       ORDER BY e.entry_id
    ) LOOP
      v_parent_account := NULL;
      BEGIN
        SELECT account_id INTO v_parent_account
          FROM ledger_entries
         WHERE entry_id = r.reversal_of;
      EXCEPTION
        WHEN NO_DATA_FOUND THEN
          v_parent_account := NULL;
      END;
      IF v_parent_account IS NULL THEN
        DBMS_OUTPUT.PUT_LINE('  entry ' || r.entry_id ||
          ': reverses entry ' || r.reversal_of ||
          ', which is not in the ledger');
        v_issues := v_issues + 1;
      ELSIF v_parent_account <> r.account_id THEN
        DBMS_OUTPUT.PUT_LINE('  entry ' || r.entry_id ||
          ': reverses entry ' || r.reversal_of || ' on account ' ||
          v_parent_account || ', not on account ' || r.account_id);
        v_issues := v_issues + 1;
      ELSE
        SELECT COUNT(*), MIN(entry_id)
          INTO v_reversals, v_first_reversal
          FROM ledger_entries
         WHERE reversal_of = r.reversal_of;
        IF v_reversals > 1 AND r.entry_id = v_first_reversal THEN
          DBMS_OUTPUT.PUT_LINE('  entry ' || r.reversal_of || ': reversed ' ||
            v_reversals || ' times');
          v_issues := v_issues + 1;
        END IF;
      END IF;
    END LOOP;
    DBMS_OUTPUT.PUT_LINE('  ' || v_issues || ' reversal issue(s)');
  END print_reversal_issues;

  PROCEDURE print_entries_without_description (
    p_account_id IN NUMBER DEFAULT NULL
  ) IS
    v_issues NUMBER := 0;
  BEGIN
    DBMS_OUTPUT.PUT_LINE(
      'Entries without a description' ||
      CASE WHEN p_account_id IS NULL THEN ''
           ELSE ' for account ' || p_account_id
      END || ':');
    FOR r IN (
      SELECT entry_id, account_id, entry_date, amount
        FROM ledger_entries
       WHERE (description IS NULL OR TRIM(description) IS NULL)
         AND (p_account_id IS NULL OR account_id = p_account_id)
       ORDER BY entry_date, entry_id
    ) LOOP
      DBMS_OUTPUT.PUT_LINE('  entry ' || r.entry_id ||
        ' on account ' || r.account_id || ' on ' ||
        TO_CHAR(r.entry_date, 'YYYY-MM-DD') || ': ' || r.amount);
      v_issues := v_issues + 1;
    END LOOP;
    DBMS_OUTPUT.PUT_LINE('  ' || v_issues ||
      ' entry(ies) without a description');
  END print_entries_without_description;

  PROCEDURE print_entries_on_closed_accounts (
    p_account_id IN NUMBER DEFAULT NULL
  ) IS
    v_issues NUMBER := 0;
  BEGIN
    DBMS_OUTPUT.PUT_LINE(
      'Entries on closed accounts' ||
      CASE WHEN p_account_id IS NULL THEN ''
           ELSE ' for account ' || p_account_id
      END || ':');
    FOR r IN (
      SELECT l.entry_id, l.account_id, l.entry_date, l.amount,
             a.holder_name
        FROM ledger_entries l
        JOIN accounts a ON a.account_id = l.account_id
       WHERE a.status = 'CLOSED'
         AND (p_account_id IS NULL OR l.account_id = p_account_id)
       ORDER BY l.account_id, l.entry_date, l.entry_id
    ) LOOP
      DBMS_OUTPUT.PUT_LINE('  entry ' || r.entry_id ||
        ' on closed account ' || r.account_id || ' (' || r.holder_name ||
        ') on ' || TO_CHAR(r.entry_date, 'YYYY-MM-DD') || ': ' || r.amount);
      v_issues := v_issues + 1;
    END LOOP;
    DBMS_OUTPUT.PUT_LINE('  ' || v_issues ||
      ' entry(ies) on closed accounts');
  END print_entries_on_closed_accounts;

  PROCEDURE print_trial_balance_csv (
    p_from IN DATE,
    p_to   IN DATE
  ) IS
    v_in   NUMBER := 0;
    v_out  NUMBER := 0;
  BEGIN
    DBMS_OUTPUT.PUT_LINE('account_id,holder,money_in,money_out,net');
    FOR r IN (
      SELECT a.account_id,
             a.holder_name,
             NVL(SUM(CASE WHEN l.amount > 0 THEN l.amount END), 0)  AS money_in,
             NVL(SUM(CASE WHEN l.amount < 0 THEN -l.amount END), 0) AS money_out,
             NVL(SUM(l.amount), 0)                                  AS net
        FROM accounts a
        LEFT JOIN ledger_entries l
          ON l.account_id = a.account_id
         AND l.entry_date >= p_from
         AND l.entry_date < p_to + 1
       GROUP BY a.account_id, a.holder_name
       ORDER BY a.account_id
    ) LOOP
      DBMS_OUTPUT.PUT_LINE(r.account_id || ',"' || r.holder_name || '",' ||
        TO_CHAR(r.money_in, 'FM9999999990.00') || ',' ||
        TO_CHAR(r.money_out, 'FM9999999990.00') || ',' ||
        TO_CHAR(r.net, 'FM9999999990.00'));
      v_in := v_in + r.money_in;
      v_out := v_out + r.money_out;
    END LOOP;
    DBMS_OUTPUT.PUT_LINE('total,,' || TO_CHAR(v_in, 'FM9999999990.00') || ',' ||
      TO_CHAR(v_out, 'FM9999999990.00') || ',' ||
      TO_CHAR(v_in - v_out, 'FM9999999990.00'));
  END print_trial_balance_csv;

  PROCEDURE print_top_holders (
    p_limit IN NUMBER DEFAULT 10
  ) IS
    v_shown NUMBER := 0;
  BEGIN
    DBMS_OUTPUT.PUT_LINE('Top ' || p_limit || ' accounts by balance:');
    FOR r IN (
      SELECT account_id, holder_name, balance, status
        FROM accounts
       ORDER BY balance DESC, account_id
    ) LOOP
      EXIT WHEN v_shown >= p_limit;
      DBMS_OUTPUT.PUT_LINE('  ' || r.account_id || ' ' || r.holder_name ||
        ' (' || r.status || '): ' ||
        TO_CHAR(r.balance, 'FM9999999990.00'));
      v_shown := v_shown + 1;
    END LOOP;
    DBMS_OUTPUT.PUT_LINE('  ' || v_shown || ' account(s) listed');
  END print_top_holders;

  PROCEDURE print_monthly_summary (
    p_year IN NUMBER
  ) IS
    v_year_start DATE := TO_DATE(p_year || '-01-01', 'YYYY-MM-DD');
    v_in         NUMBER := 0;
    v_out        NUMBER := 0;
    v_entries    NUMBER := 0;
  BEGIN
    DBMS_OUTPUT.PUT_LINE('Month        entries      money in     money out           net');
    FOR r IN (
      SELECT TO_CHAR(entry_date, 'YYYY-MM') AS ym,
             COUNT(*) AS entries,
             NVL(SUM(CASE WHEN amount > 0 THEN amount END), 0)  AS money_in,
             NVL(SUM(CASE WHEN amount < 0 THEN -amount END), 0) AS money_out,
             NVL(SUM(amount), 0) AS net
        FROM ledger_entries
       WHERE entry_date >= v_year_start
         AND entry_date < ADD_MONTHS(v_year_start, 12)
       GROUP BY TO_CHAR(entry_date, 'YYYY-MM')
       ORDER BY 1
    ) LOOP
      DBMS_OUTPUT.PUT_LINE(RPAD(r.ym, 10) ||
        LPAD(TO_CHAR(r.entries), 9) ||
        LPAD(TO_CHAR(r.money_in, 'FM9999999990.00'), 14) ||
        LPAD(TO_CHAR(r.money_out, 'FM9999999990.00'), 14) ||
        LPAD(TO_CHAR(r.net, 'FM9999999990.00'), 14));
      v_entries := v_entries + r.entries;
      v_in := v_in + r.money_in;
      v_out := v_out + r.money_out;
    END LOOP;
    DBMS_OUTPUT.PUT_LINE(RPAD('year ' || p_year, 10) ||
      LPAD(TO_CHAR(v_entries), 9) ||
      LPAD(TO_CHAR(v_in, 'FM9999999990.00'), 14) ||
      LPAD(TO_CHAR(v_out, 'FM9999999990.00'), 14) ||
      LPAD(TO_CHAR(v_in - v_out, 'FM9999999990.00'), 14));
  END print_monthly_summary;

  PROCEDURE print_daily_totals (
    p_month IN VARCHAR2
  ) IS
    v_start   DATE := TO_DATE('01-' || p_month, 'DD-MM-YYYY');
    v_in      NUMBER := 0;
    v_out     NUMBER := 0;
    v_entries NUMBER := 0;
  BEGIN
    DBMS_OUTPUT.PUT_LINE('Day          entries      money in     money out           net');
    FOR r IN (
      SELECT TO_CHAR(entry_date, 'YYYY-MM-DD') AS day,
             COUNT(*) AS entries,
             NVL(SUM(CASE WHEN amount > 0 THEN amount END), 0)  AS money_in,
             NVL(SUM(CASE WHEN amount < 0 THEN -amount END), 0) AS money_out,
             NVL(SUM(amount), 0) AS net
        FROM ledger_entries
       WHERE entry_date >= v_start
         AND entry_date < ADD_MONTHS(v_start, 1)
       GROUP BY TO_CHAR(entry_date, 'YYYY-MM-DD')
       ORDER BY 1
    ) LOOP
      DBMS_OUTPUT.PUT_LINE(RPAD(r.day, 12) ||
        LPAD(TO_CHAR(r.entries), 9) ||
        LPAD(TO_CHAR(r.money_in, 'FM9999999990.00'), 14) ||
        LPAD(TO_CHAR(r.money_out, 'FM9999999990.00'), 14) ||
        LPAD(TO_CHAR(r.net, 'FM9999999990.00'), 14));
      v_entries := v_entries + r.entries;
      v_in := v_in + r.money_in;
      v_out := v_out + r.money_out;
    END LOOP;
    DBMS_OUTPUT.PUT_LINE(RPAD(p_month, 12) ||
      LPAD(TO_CHAR(v_entries), 9) ||
      LPAD(TO_CHAR(v_in, 'FM9999999990.00'), 14) ||
      LPAD(TO_CHAR(v_out, 'FM9999999990.00'), 14) ||
      LPAD(TO_CHAR(v_in - v_out, 'FM9999999990.00'), 14));
  END print_daily_totals;

  PROCEDURE print_cash_position (
    p_date IN DATE
  ) IS
    v_in  NUMBER := 0;
    v_out NUMBER := 0;
  BEGIN
    DBMS_OUTPUT.PUT_LINE('Channel           money in     money out           net');
    FOR r IN (
      SELECT channel,
             NVL(SUM(CASE WHEN amount > 0 THEN amount END), 0)  AS money_in,
             NVL(SUM(CASE WHEN amount < 0 THEN -amount END), 0) AS money_out,
             NVL(SUM(amount), 0) AS net
        FROM ledger_entries
       WHERE entry_date >= TRUNC(p_date)
         AND entry_date < TRUNC(p_date) + 1
       GROUP BY channel
       ORDER BY channel
    ) LOOP
      DBMS_OUTPUT.PUT_LINE(RPAD(r.channel, 16) ||
        LPAD(TO_CHAR(r.money_in, 'FM9999999990.00'), 14) ||
        LPAD(TO_CHAR(r.money_out, 'FM9999999990.00'), 14) ||
        LPAD(TO_CHAR(r.net, 'FM9999999990.00'), 14));
      v_in := v_in + r.money_in;
      v_out := v_out + r.money_out;
    END LOOP;
    DBMS_OUTPUT.PUT_LINE(RPAD('total', 16) ||
      LPAD(TO_CHAR(v_in, 'FM9999999990.00'), 14) ||
      LPAD(TO_CHAR(v_out, 'FM9999999990.00'), 14) ||
      LPAD(TO_CHAR(v_in - v_out, 'FM9999999990.00'), 14));
  END print_cash_position;

  PROCEDURE print_account_movement (
    p_account IN NUMBER,
    p_from    IN DATE,
    p_to      IN DATE
  ) IS
    v_entries NUMBER := 0;
    v_net     NUMBER := 0;
  BEGIN
    DBMS_OUTPUT.PUT_LINE('Date         Description                    Amount');
    FOR r IN (
      SELECT entry_date, description, amount
        FROM ledger_entries
       WHERE account_id = p_account
         AND entry_date >= TRUNC(p_from)
         AND entry_date < TRUNC(p_to) + 1
       ORDER BY entry_date, entry_id
    ) LOOP
      DBMS_OUTPUT.PUT_LINE(TO_CHAR(r.entry_date, 'YYYY-MM-DD') || '  ' ||
        RPAD(SUBSTR(NVL(r.description, '(no description)'), 1, 28), 28) ||
        LPAD(TO_CHAR(r.amount, 'FM9999999990.00'), 14));
      v_entries := v_entries + 1;
      v_net := v_net + r.amount;
    END LOOP;
    DBMS_OUTPUT.PUT_LINE(RPAD('account ' || p_account, 35) ||
      v_entries || ' entries' ||
      LPAD(TO_CHAR(v_net, 'FM9999999990.00'), 14));
  END print_account_movement;

  PROCEDURE print_entries_by_channel (
    p_from IN DATE,
    p_to   IN DATE
  ) IS
  BEGIN
    DBMS_OUTPUT.PUT_LINE('Channel           entries      money in     money out           net');
    FOR r IN (
      SELECT channel,
             COUNT(*) AS entries,
             NVL(SUM(CASE WHEN amount > 0 THEN amount END), 0)  AS money_in,
             NVL(SUM(CASE WHEN amount < 0 THEN -amount END), 0) AS money_out,
             NVL(SUM(amount), 0) AS net
        FROM ledger_entries
       WHERE entry_date >= TRUNC(p_from)
         AND entry_date < TRUNC(p_to) + 1
       GROUP BY channel
       ORDER BY net DESC
    ) LOOP
      DBMS_OUTPUT.PUT_LINE(RPAD(r.channel, 16) ||
        LPAD(TO_CHAR(r.entries), 9) ||
        LPAD(TO_CHAR(r.money_in, 'FM9999999990.00'), 14) ||
        LPAD(TO_CHAR(r.money_out, 'FM9999999990.00'), 14) ||
        LPAD(TO_CHAR(r.net, 'FM9999999990.00'), 14));
    END LOOP;
  END print_entries_by_channel;

  PROCEDURE print_entries_above (
    p_amount IN NUMBER,
    p_from   IN DATE,
    p_to     IN DATE
  ) IS
    v_shown NUMBER := 0;
  BEGIN
    DBMS_OUTPUT.PUT_LINE('Date         Account  Description                    Amount');
    FOR r IN (
      SELECT account_id, entry_date, description, amount
        FROM ledger_entries
       WHERE entry_date >= TRUNC(p_from)
         AND entry_date < TRUNC(p_to) + 1
         AND ABS(amount) >= p_amount
       ORDER BY ABS(amount) DESC, entry_id
    ) LOOP
      DBMS_OUTPUT.PUT_LINE(TO_CHAR(r.entry_date, 'YYYY-MM-DD') || '  ' ||
        LPAD(TO_CHAR(r.account_id), 7) || '  ' ||
        RPAD(SUBSTR(NVL(r.description, '(no description)'), 1, 28), 28) ||
        LPAD(TO_CHAR(r.amount, 'FM9999999990.00'), 14));
      v_shown := v_shown + 1;
    END LOOP;
    DBMS_OUTPUT.PUT_LINE(v_shown || ' entries at or above ' || p_amount);
  END print_entries_above;

  PROCEDURE print_negative_balances (
    p_date IN DATE
  ) IS
    v_count NUMBER := 0;
  BEGIN
    DBMS_OUTPUT.PUT_LINE('Account     Balance');
    FOR r IN (
      SELECT account_id, NVL(SUM(amount), 0) AS balance
        FROM ledger_entries
       WHERE entry_date < TRUNC(p_date) + 1
       GROUP BY account_id
      HAVING NVL(SUM(amount), 0) < 0
       ORDER BY 2
    ) LOOP
      DBMS_OUTPUT.PUT_LINE(LPAD(TO_CHAR(r.account_id), 7) ||
        LPAD(TO_CHAR(r.balance, 'FM9999999990.00'), 14));
      v_count := v_count + 1;
    END LOOP;
    DBMS_OUTPUT.PUT_LINE(v_count || ' accounts in the red on ' ||
      TO_CHAR(p_date, 'YYYY-MM-DD'));
  END print_negative_balances;

  PROCEDURE print_top_accounts_by_turnover (
    p_from  IN DATE,
    p_to    IN DATE,
    p_limit IN NUMBER DEFAULT 10
  ) IS
    v_rank NUMBER := 0;
  BEGIN
    DBMS_OUTPUT.PUT_LINE('Rank  Account      money in     money out      turnover');
    FOR r IN (
      SELECT account_id,
             NVL(SUM(CASE WHEN amount > 0 THEN amount END), 0)  AS money_in,
             NVL(SUM(CASE WHEN amount < 0 THEN -amount END), 0) AS money_out,
             NVL(SUM(ABS(amount)), 0) AS turnover
        FROM ledger_entries
       WHERE entry_date >= TRUNC(p_from)
         AND entry_date < TRUNC(p_to) + 1
       GROUP BY account_id
       ORDER BY turnover DESC
    ) LOOP
      EXIT WHEN v_rank >= p_limit;
      v_rank := v_rank + 1;
      DBMS_OUTPUT.PUT_LINE(LPAD(TO_CHAR(v_rank), 4) || '  ' ||
        LPAD(TO_CHAR(r.account_id), 7) ||
        LPAD(TO_CHAR(r.money_in, 'FM9999999990.00'), 14) ||
        LPAD(TO_CHAR(r.money_out, 'FM9999999990.00'), 14) ||
        LPAD(TO_CHAR(r.turnover, 'FM9999999990.00'), 14));
    END LOOP;
  END print_top_accounts_by_turnover;

END ledger_pkg;
/
