# Data dictionary: Hearthline star schema (dw)

| Table | Column | Type | Meaning | Source | Rule |
|---|---|---|---|---|---|
| fact_sales | order_line_id | varchar(10) | One product on one order (primary key) | stg.order_lines | unique; duplicates removed with ROW_NUMBER |
| fact_sales | order_id | varchar(10) | Order the line belongs to | stg.order_lines | must exist in stg.orders |
| fact_sales | date_key | int | Order date as yyyymmdd | stg.orders.order_datetime | joins dim_date |
| fact_sales | store_id | varchar(10) | Store or online channel | stg.orders | must exist in dim_store |
| fact_sales | customer_id | varchar(10) | Customer, or GUEST | stg.orders | blank mapped to GUEST |
| fact_sales | product_id | varchar(10) | Product | stg.order_lines | must exist in dim_product |
| fact_sales | quantity | int | Units sold | stg.order_lines | > 0 |
| fact_sales | unit_price | decimal(10,2) | List price per unit | stg.order_lines | > 0 (zero = staff test order, excluded) |
| fact_sales | discount_pct | decimal(4,2) | Discount as a fraction | stg.order_lines | 0 ≤ x < 1 |
| fact_sales | net_sales | decimal(12,2) | quantity × unit_price × (1 − discount) | derived | |
| fact_sales | cost_of_goods | decimal(12,2) | quantity × unit_cost | derived from dim_product | |
| fact_returns | refund_amount | decimal(12,2) | Refund at the price actually paid | derived | quantity_returned ≤ quantity sold |
| dim_customer | home_city | varchar(50) | Official city name, or Unknown | stg.customers | TRIM, LOWER, alias 'Mcr' → Manchester |
| dim_customer | is_loyalty_member | int | 1 = member | stg.customers | True/False → 1/0 |
| dim_store | manager_email | varchar(100) | Used for Power BI row-level security | stg.stores | |
| dim_city | spending_power_gbp_m | decimal | Population × GDHI per head, £m (official) | ONS | |
| dim_city | retail_gva_is_estimate | int | 1 = ONS figure suppressed, estimated | ONS / own estimate | flagged |
| dim_date | date_key | int | yyyymmdd (primary key) | recursive CTE | 2024-01-01 to 2026-12-31 |

Data-quality rules are measured in `sql/05_data_quality_scorecard.sql` and stored in `dq.scorecard`.
