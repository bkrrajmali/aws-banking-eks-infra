-- Step 1: one schema per service, and one database login per service.
--
-- Run as the admin user (bankadmin), passing each service's password as a psql variable:
--   psql -v ON_ERROR_STOP=1 -v orders_pw=... -v customers_pw=... -v catalog_pw=... -v inventory_pw=... -f 01-schemas-and-users.sql
-- Safe to run again: it creates what is missing and resets the passwords.

-- Stop at once if a password variable is missing.
\if :{?orders_pw}
\else
  \echo 'ERROR: pass -v orders_pw=... -v customers_pw=... -v catalog_pw=... -v inventory_pw=...'
  \quit
\endif
\if :{?customers_pw} \else \echo 'ERROR: customers_pw is missing' \quit \endif
\if :{?catalog_pw}   \else \echo 'ERROR: catalog_pw is missing'   \quit \endif
\if :{?inventory_pw} \else \echo 'ERROR: inventory_pw is missing' \quit \endif

\echo '== schemas'
CREATE SCHEMA IF NOT EXISTS orders;
CREATE SCHEMA IF NOT EXISTS customers;
CREATE SCHEMA IF NOT EXISTS catalog;
CREATE SCHEMA IF NOT EXISTS inventory;
REVOKE ALL ON SCHEMA public FROM PUBLIC;   -- nobody puts tables in "public" by accident

\echo '== logins: svc_orders, svc_customers, svc_catalog, svc_inventory'
-- "\gexec" runs the text the SELECT returns, so each role is only created when it doesn't exist yet.
SELECT 'CREATE ROLE svc_orders LOGIN CONNECTION LIMIT 30'    WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'svc_orders') \gexec
SELECT 'CREATE ROLE svc_customers LOGIN CONNECTION LIMIT 30' WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'svc_customers') \gexec
SELECT 'CREATE ROLE svc_catalog LOGIN CONNECTION LIMIT 30'   WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'svc_catalog') \gexec
SELECT 'CREATE ROLE svc_inventory LOGIN CONNECTION LIMIT 30' WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'svc_inventory') \gexec

-- Passwords come from the psql variables, never from this file.
ALTER ROLE svc_orders    PASSWORD :'orders_pw';
ALTER ROLE svc_customers PASSWORD :'customers_pw';
ALTER ROLE svc_catalog   PASSWORD :'catalog_pw';
ALTER ROLE svc_inventory PASSWORD :'inventory_pw';

-- Each login lands in its own schema, and no single query may run longer than 5 seconds.
ALTER ROLE svc_orders    SET search_path = orders;
ALTER ROLE svc_customers SET search_path = customers;
ALTER ROLE svc_catalog   SET search_path = catalog;
ALTER ROLE svc_inventory SET search_path = inventory;
ALTER ROLE svc_orders    SET statement_timeout = '5s';
ALTER ROLE svc_customers SET statement_timeout = '5s';
ALTER ROLE svc_catalog   SET statement_timeout = '5s';
ALTER ROLE svc_inventory SET statement_timeout = '5s';

\du svc_*
\dn
