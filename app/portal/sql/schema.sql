-- The portal's database (PostgreSQL 16). Load it with:
--   psql -h localhost -U portal -d portal -f sql/schema.sql
-- Safe to run again: it drops and recreates the portal's tables with the same demo data.
-- Demo users and their passwords are for the lab only (M05 signs in with them).

DROP TABLE IF EXISTS transactions, accounts, messages, user_roles, users CASCADE;

-- Customers and staff, for Tomcat's DataSourceRealm (M05). Passwords are stored as SHA-256 hex digests:
-- the realm's CredentialHandler hashes what the user types and compares.
CREATE TABLE users (
  user_name  varchar(40) PRIMARY KEY,
  user_pass  varchar(128) NOT NULL,
  full_name  varchar(80) NOT NULL
);
CREATE TABLE user_roles (
  user_name  varchar(40) REFERENCES users ON DELETE CASCADE,
  role_name  varchar(40) NOT NULL,
  PRIMARY KEY (user_name, role_name)
);

CREATE TABLE accounts (
  id       bigserial PRIMARY KEY,
  owner    varchar(40) NOT NULL REFERENCES users,
  number   varchar(20) NOT NULL UNIQUE,
  kind     varchar(20) NOT NULL,
  balance  numeric(14,2) NOT NULL
);
CREATE TABLE transactions (
  id          bigserial PRIMARY KEY,
  account_id  bigint NOT NULL REFERENCES accounts,
  booked      date NOT NULL,
  description varchar(120) NOT NULL,
  amount      numeric(14,2) NOT NULL
);
CREATE INDEX transactions_account_booked ON transactions (account_id, booked DESC);

CREATE TABLE messages (
  id       bigserial PRIMARY KEY,
  name     varchar(80) NOT NULL,
  message  varchar(1000) NOT NULL,
  received timestamptz NOT NULL DEFAULT now()
);

-- Demo users: password is the user name followed by "-2027" (asha / asha-2027), hashed with SHA-256
INSERT INTO users VALUES
  ('asha',  encode(sha256(convert_to('asha-2027',  'UTF8')), 'hex'), 'Asha Kulkarni'),
  ('rahul', encode(sha256(convert_to('rahul-2027', 'UTF8')), 'hex'), 'Rahul Menon'),
  ('teller',encode(sha256(convert_to('teller-2027','UTF8')), 'hex'), 'Branch teller');
INSERT INTO user_roles VALUES ('asha', 'customer'), ('rahul', 'customer'), ('teller', 'staff');

INSERT INTO accounts (owner, number, kind, balance) VALUES
  ('asha',  'LCB-0001', 'Savings', 125000.00),
  ('asha',  'LCB-0002', 'Fixed deposit', 300000.00),
  ('rahul', 'LCB-0101', 'Savings', 48250.50);

-- 60 transactions per account, so statements and load tests read real rows
INSERT INTO transactions (account_id, booked, description, amount)
SELECT a.id,
       date '2027-01-01' - (g * 3),
       (ARRAY['Salary credit','UPI payment','ATM withdrawal','Electricity bill','Interest credit','Card payment'])[1 + g % 6],
       CASE WHEN g % 6 IN (0, 4) THEN 1000 + g * 37.5 ELSE -(200 + g * 11.25) END
FROM accounts a CROSS JOIN generate_series(1, 60) AS g;
