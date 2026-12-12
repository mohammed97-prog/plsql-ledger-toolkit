SET SERVEROUTPUT ON

INSERT INTO accounts (account_id, holder_name) VALUES (1, 'Test Account');
INSERT INTO accounts (account_id, holder_name) VALUES (2, 'Savings Account');

DECLARE
  v_id NUMBER;
  v_preview NUMBER;
  v_balance_before NUMBER;
BEGIN
  v_id := ledger_pkg.post_entry(1, 500, 'Opening deposit');
  v_id := ledger_pkg.post_entry(1, -120, 'Withdrawal');
  DBMS_OUTPUT.PUT_LINE('Mismatches after postings: ' || ledger_pkg.reconcile);
  DBMS_OUTPUT.PUT_LINE('Entries today: ' ||
                       ledger_pkg.entry_count(1, SYSDATE, SYSDATE));
  DBMS_OUTPUT.PUT_LINE('Balance today: ' || ledger_pkg.balance_on(1, SYSDATE));
  DBMS_OUTPUT.PUT_LINE('Largest movement today: ' ||
                       TO_CHAR(ledger_pkg.largest_entry(1, SYSDATE, SYSDATE),
                               'FM999999990.00'));

  ledger_pkg.reverse_entry(v_id);
  DBMS_OUTPUT.PUT_LINE('Mismatches after reversal: ' || ledger_pkg.reconcile);

  ledger_pkg.transfer_funds(1, 2, 100, 'Move to savings');
  DBMS_OUTPUT.PUT_LINE('Days in overdraft today: ' ||
                       ledger_pkg.days_in_overdraft(1, SYSDATE, SYSDATE));
  DBMS_OUTPUT.PUT_LINE('Trial balance for today, out by: ' ||
                       TO_CHAR(ledger_pkg.print_trial_balance(SYSDATE, SYSDATE),
                               'FM999999990.00'));
  DBMS_OUTPUT.PUT_LINE('Balance 1 after transfer: ' ||
                       ledger_pkg.balance_on(1, SYSDATE));
  DBMS_OUTPUT.PUT_LINE('Balance 2 after transfer: ' ||
                       ledger_pkg.balance_on(2, SYSDATE));

  BEGIN
    ledger_pkg.transfer_funds(1, 1, 10, 'To the same account');
  EXCEPTION
    WHEN ledger_pkg.e_same_account THEN
      DBMS_OUTPUT.PUT_LINE('Same account transfer rejected as expected');
  END;

  BEGIN
    ledger_pkg.transfer_funds(2, 1, 10000, 'More than the balance');
  EXCEPTION
    WHEN ledger_pkg.e_insufficient_funds THEN
      DBMS_OUTPUT.PUT_LINE('Transfer overdraft rejected as expected');
  END;

  BEGIN
    v_id := ledger_pkg.post_entry(1, -10000, 'Too large');
  EXCEPTION
    WHEN ledger_pkg.e_insufficient_funds THEN
      DBMS_OUTPUT.PUT_LINE('Overdraft rejected as expected');
  END;

  ledger_pkg.print_statement(1, TRUNC(SYSDATE) - 1, TRUNC(SYSDATE) + 1);

  -- Closing account 2 moves its balance to account 1, then refuses entries
  ledger_pkg.close_account(2, 1);
  DBMS_OUTPUT.PUT_LINE('Balance 1 after closing account 2: ' ||
                       ledger_pkg.balance_on(1, SYSDATE));
  BEGIN
    v_id := ledger_pkg.post_entry(2, 50, 'Into a closed account');
  EXCEPTION
    WHEN ledger_pkg.e_account_closed THEN
      DBMS_OUTPUT.PUT_LINE('Posting to a closed account rejected as expected');
  END;
  ledger_pkg.period_summary(TRUNC(SYSDATE) - 1, TRUNC(SYSDATE) + 1);
  DBMS_OUTPUT.PUT_LINE('Active accounts: ' ||
                       ledger_pkg.active_accounts(TRUNC(SYSDATE) - 1,
                                                  TRUNC(SYSDATE) + 1));

  -- Interest reads the closing balance of each day, so snapshot it first
  ledger_pkg.snapshot_balances(TRUNC(SYSDATE));
  v_preview := ledger_pkg.interest_preview(1, 12, TRUNC(SYSDATE), TRUNC(SYSDATE));
  DBMS_OUTPUT.PUT_LINE('Interest preview: ' ||
                       TO_CHAR(v_preview, 'FM999999990.00'));
  v_balance_before := ledger_pkg.balance_on(1, SYSDATE);
  ledger_pkg.accrue_interest(1, 12, TRUNC(SYSDATE), TRUNC(SYSDATE));
  DBMS_OUTPUT.PUT_LINE('Interest posted: ' ||
                       TO_CHAR(ledger_pkg.balance_on(1, SYSDATE) - v_balance_before,
                               'FM999999990.00'));
  DBMS_OUTPUT.PUT_LINE('Mismatches after interest: ' || ledger_pkg.reconcile);

  -- The average daily balance is priced off the same snapshots
  DBMS_OUTPUT.PUT_LINE('Average balance today: ' ||
                       TO_CHAR(ledger_pkg.average_balance(1, TRUNC(SYSDATE),
                                                          TRUNC(SYSDATE)),
                               'FM999999990.00'));
  BEGIN
    DBMS_OUTPUT.PUT_LINE('Average over yesterday and today: ' ||
                         ledger_pkg.average_balance(1, TRUNC(SYSDATE) - 1,
                                                    TRUNC(SYSDATE)));
  EXCEPTION
    WHEN ledger_pkg.e_missing_snapshot THEN
      DBMS_OUTPUT.PUT_LINE('Missing snapshot rejected as expected');
  END;
END;
/

ROLLBACK;
