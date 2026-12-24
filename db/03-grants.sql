-- Step 3: what each service's login may do. Run as bankadmin, after 02-tables.sql.
-- orders and inventory write; customers and catalog only read. No service can see another service's schema.

\echo '== orders: read and write orders.*'
REVOKE ALL ON SCHEMA orders FROM PUBLIC;
GRANT USAGE ON SCHEMA orders TO svc_orders;
GRANT SELECT, INSERT, UPDATE ON ALL TABLES IN SCHEMA orders TO svc_orders;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA orders TO svc_orders;
ALTER DEFAULT PRIVILEGES IN SCHEMA orders GRANT SELECT, INSERT, UPDATE ON TABLES TO svc_orders;

\echo '== inventory: read and write inventory.*'
REVOKE ALL ON SCHEMA inventory FROM PUBLIC;
GRANT USAGE ON SCHEMA inventory TO svc_inventory;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA inventory TO svc_inventory;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA inventory TO svc_inventory;
ALTER DEFAULT PRIVILEGES IN SCHEMA inventory GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO svc_inventory;

\echo '== customers: read customers.*'
REVOKE ALL ON SCHEMA customers FROM PUBLIC;
GRANT USAGE ON SCHEMA customers TO svc_customers;
GRANT SELECT ON ALL TABLES IN SCHEMA customers TO svc_customers;
ALTER DEFAULT PRIVILEGES IN SCHEMA customers GRANT SELECT ON TABLES TO svc_customers;

\echo '== catalog: read catalog.*'
REVOKE ALL ON SCHEMA catalog FROM PUBLIC;
GRANT USAGE ON SCHEMA catalog TO svc_catalog;
GRANT SELECT ON ALL TABLES IN SCHEMA catalog TO svc_catalog;
ALTER DEFAULT PRIVILEGES IN SCHEMA catalog GRANT SELECT ON TABLES TO svc_catalog;

\dp orders.*
