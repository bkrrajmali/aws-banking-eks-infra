-- Step 2: the tables. Run as bankadmin. Safe to run again (IF NOT EXISTS).

\echo '== customers.account_holders'
CREATE TABLE IF NOT EXISTS customers.account_holders (
  customer_id        text PRIMARY KEY,
  full_name          text NOT NULL,
  email              text NOT NULL,
  segment            text NOT NULL,
  kyc_status         text NOT NULL,          -- VERIFIED, PENDING or REVIEW: only VERIFIED customers get a card
  city               text NOT NULL,
  relationship_since date NOT NULL,
  credit_score       integer NOT NULL
);

\echo '== catalog.card_products'
CREATE TABLE IF NOT EXISTS catalog.card_products (
  sku         text PRIMARY KEY,
  name        text NOT NULL,
  network     text NOT NULL,
  tier        text NOT NULL,
  annual_fee  numeric(10,2) NOT NULL,       -- money is numeric, never floating point
  currency    char(3) NOT NULL DEFAULT 'INR',
  reward_rate numeric(4,2) NOT NULL,
  features    jsonb NOT NULL DEFAULT '[]'
);

\echo '== inventory.card_stock and inventory.reservations'
CREATE TABLE IF NOT EXISTS inventory.card_stock (
  sku             text PRIMARY KEY,
  issuance_center text NOT NULL,
  available_units integer NOT NULL CHECK (available_units >= 0),
  reserved_units  integer NOT NULL DEFAULT 0,
  updated_at      timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS inventory.reservations (
  order_id    text PRIMARY KEY,               -- one reservation per order: a retry can't reserve twice
  sku         text NOT NULL REFERENCES inventory.card_stock (sku),
  quantity    integer NOT NULL CHECK (quantity > 0),
  created_at  timestamptz NOT NULL DEFAULT now()
);

\echo '== orders.card_orders and orders.payments'
CREATE TABLE IF NOT EXISTS orders.card_orders (
  order_id    text PRIMARY KEY,
  customer_id text NOT NULL,
  sku         text NOT NULL,
  quantity    integer NOT NULL DEFAULT 1,
  channel     text NOT NULL,
  status      text NOT NULL,                  -- AWAITING_CHECKOUT, then ISSUED
  created_at  timestamptz NOT NULL DEFAULT now(),
  issued_at   timestamptz
);

CREATE TABLE IF NOT EXISTS orders.payments (
  payment_id  bigserial PRIMARY KEY,
  order_id    text NOT NULL UNIQUE REFERENCES orders.card_orders (order_id),   -- one payment per order
  customer_id text NOT NULL,
  sku         text NOT NULL,
  annual_fee  numeric(12,2) NOT NULL,
  gst         numeric(12,2) NOT NULL,
  total_due   numeric(12,2) NOT NULL,
  currency    char(3) NOT NULL DEFAULT 'INR',
  request_id  text,                           -- the request that took the payment: links it to the logs
  created_at  timestamptz NOT NULL DEFAULT now()
);
-- Payment numbers start at 700000 (only on an empty table)
SELECT setval('orders.payments_payment_id_seq', 700000, false) WHERE NOT EXISTS (SELECT 1 FROM orders.payments);

\dt orders.*
\dt customers.*
\dt catalog.*
\dt inventory.*
