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

  -- Posts simple interest for the days in the range, using the closing
  -- balance stored for each day (365 day year)
  PROCEDURE accrue_interest (
    p_account_id  IN NUMBER,
    p_annual_rate IN NUMBER,
    p_from        IN DATE,
    p_to          IN DATE
  );

  -- Interest the range would earn, without posting it. Uses the same daily
  -- closing balances and 365 day year as accrue_interest, so the figure it
  -- returns is what accrue_interest would post
  FUNCTION interest_preview (
    p_account_id  IN NUMBER,
    p_annual_rate IN NUMBER,
    p_from        IN DATE,
    p_to          IN DATE
  ) RETURN NUMBER;

  -- Largest single movement on the account in the date range (inclusive),
  -- by size, as a positive amount. Zero when the range holds no entry
  FUNCTION largest_entry (
    p_account_id IN NUMBER,
    p_from       IN DATE,
    p_to         IN DATE
  ) RETURN NUMBER;

  -- Average daily closing balance over the range, from the stored snapshots.
  -- Every day in the range needs a snapshot, otherwise e_missing_snapshot is
  -- raised, the same as accrue_interest
  FUNCTION average_balance (
    p_account_id IN NUMBER,
    p_from       IN DATE,
    p_to         IN DATE
  ) RETURN NUMBER;

  -- Number of days in the range that ended with the account below zero, from
  -- the stored daily snapshots, which is what an overdraft is charged on
  FUNCTION days_in_overdraft (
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

  PROCEDURE accrue_interest (
    p_account_id  IN NUMBER,
    p_annual_rate IN NUMBER,
    p_from        IN DATE,
    p_to          IN DATE
  ) IS
    v_start    DATE := TRUNC(p_from);
    v_end      DATE := TRUNC(p_to);
    v_balance  daily_balances.closing_bal%TYPE;
    v_interest NUMBER(15,4) := 0;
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
      v_interest := v_interest + v_balance * p_annual_rate / 100 / 365;
    END LOOP;

    IF ROUND(v_interest, 2) <> 0 THEN
      post_entry(
        p_account_id,
        ROUND(v_interest, 2),
        'Interest ' || TO_CHAR(v_start, 'YYYY-MM-DD') || ' to ' ||
        TO_CHAR(v_end, 'YYYY-MM-DD') || ' at ' || p_annual_rate || '%'
      );
    END IF;
  END accrue_interest;

  FUNCTION interest_preview (
    p_account_id  IN NUMBER,
    p_annual_rate IN NUMBER,
    p_from        IN DATE,
    p_to          IN DATE
  ) RETURN NUMBER IS
    v_start    DATE := TRUNC(p_from);
    v_end      DATE := TRUNC(p_to);
    v_balance  daily_balances.closing_bal%TYPE;
    v_interest NUMBER(15,4) := 0;
  BEGIN
    IF v_end < v_start THEN
      RAISE_APPLICATION_ERROR(-20001, 'End date is before start date');
    END IF;
    IF p_annual_rate < 0 THEN
      RAISE_APPLICATION_ERROR(-20002, 'Rate cannot be negative');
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
      v_interest := v_interest + v_balance * p_annual_rate / 100 / 365;
    END LOOP;

    RETURN ROUND(v_interest, 2);
  END interest_preview;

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

  FUNCTION days_in_overdraft (
    p_account_id IN NUMBER,
    p_from       IN DATE,
    p_to         IN DATE
  ) RETURN NUMBER IS
    v_start  DATE := TRUNC(p_from);
    v_end    DATE := TRUNC(p_to);
    v_balance daily_balances.closing_bal%TYPE;
    v_days   PLS_INTEGER := 0;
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
      IF v_balance < 0 THEN
        v_days := v_days + 1;
      END IF;
    END LOOP;

    RETURN v_days;
  END days_in_overdraft;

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

END ledger_pkg;
/
