/* =====================================================================================
   05  DATA QUALITY SCORECARD  (SSMS lab)
   -------------------------------------------------------------------------------------
   THE PROJECT
   Hearthline's raw files (simulated, calibrated to ONS statistics) land unchanged in the stg schema.
   Before they feed the star schema and Power BI, every table is checked against named data-quality
   rules, and the results go into one scorecard table that a manager can read.
   Results on this dataset (run against stg.*):
     order lines        827,926   duplicates 2,476 (0.30%), zero-price test lines 25
     orders             341,966   guest checkouts (no customer) 44,720 (13.08%)
     customers          70,000   non-standard city text 4,277 (6.11%) in 61 spellings;
                                  0 left unmatched after TRIM, LOWER and the 'Mcr' rule
     referential integrity       100%: every line has an order and product, every order a store, every return a line
     returns            45,902   none above quantity sold, none dated before the order
   WHY IT MATTERS FOR THE JOB
   Data office and operations teams own data quality: define rules, measure them every load, report a
   scorecard, and fix issues at the source. Reports are only as trusted as the checks behind them.
   DATA
   Run sql/01 and sql/02 first (database HearthlineRetail, schema stg). This lab only reads stg and
   writes one table, dq.scorecard.
   HOW TO USE
   Run PART A, try each question in PART B, compare with PART C, then practise PART D out loud.
   ===================================================================================== */
USE HearthlineRetail;
GO
IF SCHEMA_ID('dq') IS NULL EXEC('CREATE SCHEMA dq');
GO
/* =========================== PART A  Set up =========================== */
DROP TABLE IF EXISTS dq.scorecard;
CREATE TABLE dq.scorecard (
    rule_id      INT IDENTITY(1,1) PRIMARY KEY,
    run_at       DATETIME2(0) NOT NULL DEFAULT (SYSDATETIME()),
    table_name   VARCHAR(40)  NOT NULL,
    dimension    VARCHAR(25)  NOT NULL,   -- uniqueness, validity, completeness, consistency, integrity
    rule_name    VARCHAR(120) NOT NULL,
    rows_checked INT NOT NULL,
    rows_failed  INT NOT NULL,
    pass_pct     AS CAST(100.0 * (rows_checked - rows_failed) / NULLIF(rows_checked, 0) AS DECIMAL(6,2)),
    action       VARCHAR(160) NULL
);
GO

/* =========================== PART B  Questions =========================== */
-- Q1  Uniqueness: how many order_line_id values appear more than once in stg.order_lines? How many extra rows?
-- Q2  Validity: lines with unit_price = 0 (staff test orders), quantity <= 0, or discount outside [0, 1).
-- Q3  Completeness: orders with no customer_id (guest checkouts). Is that an error or a business fact?
-- Q4  Consistency: list every spelling of home_city in stg.customers that is not an official city name,
--     with counts. Then show that TRIM + LOWER + the 'Mcr' rule leaves none unmatched.
-- Q5  Referential integrity: order lines with no order, orders with no store, returns with no order line.
-- Q6  Business rule: returns where quantity_returned exceeds the quantity sold, or the return date is before the order.
-- Q7  Write every rule into dq.scorecard with one INSERT ... SELECT per rule, then show the scorecard
--     sorted by pass_pct, with an action for each failing rule.

/* =========================== PART C  Answers =========================== */
-- A1
SELECT COUNT(*) AS ids_repeated, SUM(n - 1) AS extra_rows
FROM (SELECT order_line_id, COUNT(*) AS n FROM stg.order_lines GROUP BY order_line_id HAVING COUNT(*) > 1) d;
-- A2
SELECT SUM(CASE WHEN unit_price = 0 THEN 1 ELSE 0 END) AS zero_price,
       SUM(CASE WHEN quantity <= 0 THEN 1 ELSE 0 END) AS bad_qty,
       SUM(CASE WHEN discount_pct < 0 OR discount_pct >= 1 THEN 1 ELSE 0 END) AS bad_discount
FROM stg.order_lines;
-- A3  A business fact (guest checkout), not an error: keep the rows and map them to a 'GUEST' customer.
SELECT COUNT(*) AS guest_orders, CAST(100.0 * COUNT(*) / (SELECT COUNT(*) FROM stg.orders) AS DECIMAL(5,2)) AS pct
FROM stg.orders WHERE customer_id IS NULL OR customer_id = '';
-- A4
SELECT c.home_city, COUNT(*) AS n
FROM stg.customers c
WHERE c.home_city NOT IN (SELECT city FROM stg.stores)
GROUP BY c.home_city ORDER BY n DESC;
SELECT COUNT(*) AS unmatched_after_fix
FROM stg.customers c
WHERE CASE WHEN LOWER(TRIM(c.home_city)) = 'mcr' THEN 'manchester' ELSE LOWER(TRIM(c.home_city)) END
      NOT IN (SELECT LOWER(city) FROM stg.stores);
-- A5
SELECT (SELECT COUNT(*) FROM stg.order_lines ol WHERE NOT EXISTS (SELECT 1 FROM stg.orders o WHERE o.order_id = ol.order_id)) AS lines_without_order,
       (SELECT COUNT(*) FROM stg.order_lines ol WHERE NOT EXISTS (SELECT 1 FROM stg.products p WHERE p.product_id = ol.product_id)) AS lines_without_product,
       (SELECT COUNT(*) FROM stg.orders o WHERE NOT EXISTS (SELECT 1 FROM stg.stores s WHERE s.store_id = o.store_id)) AS orders_without_store,
       (SELECT COUNT(*) FROM stg.returns r WHERE NOT EXISTS (SELECT 1 FROM stg.order_lines ol WHERE ol.order_line_id = r.order_line_id)) AS returns_without_line;
-- A6
WITH ol AS (SELECT order_line_id, MAX(order_id) AS order_id, MAX(quantity) AS quantity FROM stg.order_lines GROUP BY order_line_id)
SELECT SUM(CASE WHEN r.quantity_returned > ol.quantity THEN 1 ELSE 0 END) AS returned_more_than_sold,
       SUM(CASE WHEN r.return_date < CAST(o.order_datetime AS DATE) THEN 1 ELSE 0 END) AS returned_before_order
FROM stg.returns r JOIN ol ON ol.order_line_id = r.order_line_id JOIN stg.orders o ON o.order_id = ol.order_id;
-- A7
INSERT INTO dq.scorecard (table_name, dimension, rule_name, rows_checked, rows_failed, action)
SELECT 'stg.order_lines', 'uniqueness', 'order_line_id is unique', COUNT(*), COUNT(*) - COUNT(DISTINCT order_line_id),
       'Keep one row per id (ROW_NUMBER) in sql/03; ask the source system why lines are re-sent' FROM stg.order_lines
UNION ALL SELECT 'stg.order_lines', 'validity', 'unit_price > 0', COUNT(*), SUM(CASE WHEN unit_price = 0 THEN 1 ELSE 0 END),
       'Exclude staff test orders; flag test orders at source' FROM stg.order_lines
UNION ALL SELECT 'stg.orders', 'completeness', 'customer_id present', COUNT(*), SUM(CASE WHEN customer_id IS NULL OR customer_id = '' THEN 1 ELSE 0 END),
       'Guest checkout is valid: map to GUEST; track the share over time' FROM stg.orders
UNION ALL SELECT 'stg.customers', 'consistency', 'home_city matches an official city name', COUNT(*),
       SUM(CASE WHEN home_city NOT IN (SELECT city FROM stg.stores) THEN 1 ELSE 0 END),
       'Standardise with TRIM, LOWER and an alias list; use a drop-down at sign-up' FROM stg.customers
UNION ALL SELECT 'stg.order_lines', 'integrity', 'order line has an order', COUNT(*),
       SUM(CASE WHEN NOT EXISTS (SELECT 1 FROM stg.orders o WHERE o.order_id = ol.order_id) THEN 1 ELSE 0 END), NULL FROM stg.order_lines ol
UNION ALL SELECT 'stg.returns', 'integrity', 'return has an order line', COUNT(*),
       SUM(CASE WHEN NOT EXISTS (SELECT 1 FROM stg.order_lines ol WHERE ol.order_line_id = r.order_line_id) THEN 1 ELSE 0 END), NULL FROM stg.returns r;
SELECT table_name, dimension, rule_name, rows_checked, rows_failed, pass_pct, action
FROM dq.scorecard ORDER BY pass_pct, table_name;
/* Expected on this dataset: order_line_id unique 99.70%, unit_price > 0 100.00%,
   customer_id present 86.92%, home_city consistent 93.89%, integrity rules 100%. */

/* =========================== PART D  Interview practice ===========================
   Q1. Which data-quality dimensions do you check, and give an example of each from this project?
   Model answer: Uniqueness: 2,476 duplicated order lines. Validity: 25 zero-price test lines. Completeness: 44,720 orders with no customer, which is a valid guest checkout rather than an error. Consistency: 4,277 city names written 61 different ways. Integrity: every line links to an order and product, every return to a line.

   Q2. Why keep the raw staging data unchanged?
   Model answer: So every number can be traced back to what the source sent, the cleaning can be rerun or changed, and a mistake in a rule never destroys data. Cleaning happens in a separate step that builds the star schema.

   Q3. A rule fails every day. What do you do?
   Model answer: Size it and decide if it is material. Fix it at the source if possible, for example a drop-down for city at sign-up instead of free text. Agree an owner, add the rule to the daily scorecard with a threshold, and alert when it is breached, so it is monitored rather than cleaned by hand forever.

   ================================================================================== */
