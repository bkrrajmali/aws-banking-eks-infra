-- Step 4: the four example customers, products, stock rows and orders the page opens with.
-- Run as bankadmin. Safe to run again: issued orders and reservations are kept.

INSERT INTO customers.account_holders VALUES
  ('CUST-001','Aarav Sharma','aarav.sharma@example.com','Private Banking','VERIFIED','Mumbai','2016-04-11',812),
  ('CUST-002','Diya Iyer','diya.iyer@example.com','Salaried Premium','VERIFIED','Bengaluru','2019-09-02',774),
  ('CUST-003','Kabir Mehta','kabir.mehta@example.com','Business','VERIFIED','Pune','2021-01-19',741),
  ('CUST-004','Ananya Rao','ananya.rao@example.com','Young Professional','VERIFIED','Hyderabad','2023-06-30',705)
ON CONFLICT (customer_id) DO UPDATE SET full_name = EXCLUDED.full_name, email = EXCLUDED.email, segment = EXCLUDED.segment,
  kyc_status = EXCLUDED.kyc_status, city = EXCLUDED.city, relationship_since = EXCLUDED.relationship_since, credit_score = EXCLUDED.credit_score;

INSERT INTO catalog.card_products VALUES
  ('CARD-PLAT-RWD','Platinum Rewards Credit Card','Visa','Platinum',2999.00,'INR',2.50,'["5x points on travel","Airport lounge 8/yr","Fuel surcharge waiver"]'),
  ('CARD-SIG-TRV','Signature Travel Card','Mastercard','Signature',4999.00,'INR',3.00,'["Zero forex markup","Unlimited lounge","Travel insurance"]'),
  ('CARD-BIZ-DBT','Business Debit Card','RuPay','Business',499.00,'INR',1.00,'["GST invoices","Bulk payouts","Expense tags"]'),
  ('CARD-METAL-ELT','Metal Elite Card','Visa','Infinite',12500.00,'INR',4.00,'["Concierge 24x7","Golf access","Metal card"]')
ON CONFLICT (sku) DO UPDATE SET name = EXCLUDED.name, network = EXCLUDED.network, tier = EXCLUDED.tier, annual_fee = EXCLUDED.annual_fee,
  currency = EXCLUDED.currency, reward_rate = EXCLUDED.reward_rate, features = EXCLUDED.features;

INSERT INTO inventory.card_stock (sku, issuance_center, available_units, reserved_units) VALUES
  ('CARD-PLAT-RWD','Mumbai BKC Issuance Hub',1240,40),
  ('CARD-SIG-TRV','Mumbai BKC Issuance Hub',380,12),
  ('CARD-BIZ-DBT','Pune Card Vault',2100,75),
  ('CARD-METAL-ELT','Mumbai BKC Issuance Hub',0,0)
ON CONFLICT (sku) DO NOTHING; -- keep reservations made by card issuance

INSERT INTO orders.card_orders (order_id, customer_id, sku, quantity, channel, status) VALUES
  ('ORD-1001','CUST-001','CARD-PLAT-RWD',1,'mobile-app','AWAITING_CHECKOUT'),
  ('ORD-1002','CUST-002','CARD-SIG-TRV',1,'net-banking','AWAITING_CHECKOUT'),
  ('ORD-1003','CUST-003','CARD-BIZ-DBT',3,'relationship-manager','AWAITING_CHECKOUT'),
  ('ORD-1004','CUST-004','CARD-METAL-ELT',1,'mobile-app','AWAITING_CHECKOUT')
ON CONFLICT (order_id) DO NOTHING; -- keep the status of orders you have issued

SELECT (SELECT count(*) FROM customers.account_holders) AS customers,
       (SELECT count(*) FROM catalog.card_products)     AS products,
       (SELECT count(*) FROM inventory.card_stock)      AS stock_rows,
       (SELECT count(*) FROM orders.card_orders)        AS orders;
