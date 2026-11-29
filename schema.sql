CREATE TABLE accounts (
  account_id   NUMBER PRIMARY KEY,
  holder_name  VARCHAR2(100) NOT NULL,
  balance      NUMBER(15,2) DEFAULT 0 NOT NULL,
  status       VARCHAR2(10) DEFAULT 'ACTIVE' NOT NULL
);

CREATE TABLE ledger_entries (
  entry_id     NUMBER PRIMARY KEY,
  account_id   NUMBER NOT NULL REFERENCES accounts (account_id),
  entry_date   DATE DEFAULT SYSDATE NOT NULL,
  amount       NUMBER(15,2) NOT NULL,
  description  VARCHAR2(200),
  reversal_of  NUMBER REFERENCES ledger_entries (entry_id)
);

CREATE SEQUENCE ledger_seq START WITH 1 INCREMENT BY 1;

CREATE TABLE daily_balances (
  account_id    NUMBER NOT NULL,
  balance_date  DATE NOT NULL,
  closing_bal   NUMBER(15,2) NOT NULL,
  CONSTRAINT pk_daily_balances PRIMARY KEY (account_id, balance_date)
);
