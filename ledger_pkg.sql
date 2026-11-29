CREATE OR REPLACE PACKAGE ledger_pkg AS
  e_insufficient_funds EXCEPTION;
  e_already_reversed   EXCEPTION;

  FUNCTION post_entry (
    p_account_id  IN NUMBER,
    p_amount      IN NUMBER,
    p_description IN VARCHAR2 DEFAULT NULL
  ) RETURN NUMBER;

  PROCEDURE reverse_entry (p_entry_id IN NUMBER);

  PROCEDURE snapshot_balances (p_date IN DATE DEFAULT TRUNC(SYSDATE));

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
    v_id      ledger_entries.entry_id%TYPE;
  BEGIN
    -- Lock the row so concurrent postings are applied one at a time
    SELECT balance INTO v_balance
      FROM accounts
     WHERE account_id = p_account_id
       FOR UPDATE;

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
