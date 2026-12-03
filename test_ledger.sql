SET SERVEROUTPUT ON

INSERT INTO accounts (account_id, holder_name) VALUES (1, 'Test Account');

DECLARE
  v_id NUMBER;
BEGIN
  v_id := ledger_pkg.post_entry(1, 500, 'Opening deposit');
  v_id := ledger_pkg.post_entry(1, -120, 'Withdrawal');
  DBMS_OUTPUT.PUT_LINE('Mismatches after postings: ' || ledger_pkg.reconcile);
  DBMS_OUTPUT.PUT_LINE('Entries today: ' ||
                       ledger_pkg.entry_count(1, SYSDATE, SYSDATE));
  DBMS_OUTPUT.PUT_LINE('Balance today: ' || ledger_pkg.balance_on(1, SYSDATE));

  ledger_pkg.reverse_entry(v_id);
  DBMS_OUTPUT.PUT_LINE('Mismatches after reversal: ' || ledger_pkg.reconcile);

  BEGIN
    v_id := ledger_pkg.post_entry(1, -10000, 'Too large');
  EXCEPTION
    WHEN ledger_pkg.e_insufficient_funds THEN
      DBMS_OUTPUT.PUT_LINE('Overdraft rejected as expected');
  END;

  ledger_pkg.print_statement(1, TRUNC(SYSDATE) - 1, TRUNC(SYSDATE) + 1);

  -- Interest reads the closing balance of each day, so snapshot it first
  ledger_pkg.snapshot_balances(TRUNC(SYSDATE));
  ledger_pkg.accrue_interest(1, 12, TRUNC(SYSDATE), TRUNC(SYSDATE));
  DBMS_OUTPUT.PUT_LINE('Mismatches after interest: ' || ledger_pkg.reconcile);
END;
/

ROLLBACK;
