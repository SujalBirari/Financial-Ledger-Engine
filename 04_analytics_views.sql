-- 04_analytics_views.sql
-- Run this in your pgAdmin Query Tool.

-- ==============================================================================
-- 1. RUNNING BALANCES (WINDOW FUNCTIONS)
-- ==============================================================================
-- The Flex: Calculating a running total requires a Window Function. This proves 
-- you know how to perform calculations across a set of table rows that are 
-- somehow related to the current row, without grouping them into a single output row.

CREATE OR REPLACE VIEW vw_daily_running_balances AS
SELECT 
    a.account_name,
    a.category,
    t.transaction_date::date AS date,
    le.amount AS daily_movement,
    -- Window Function calculating the cumulative sum
    SUM(le.amount) OVER (
        PARTITION BY a.account_id 
        ORDER BY t.transaction_date 
        ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
    ) AS running_balance
FROM 
    ledger_entries le
JOIN 
    transactions t ON le.transaction_id = t.transaction_id
JOIN 
    accounts a ON le.account_id = a.account_id
ORDER BY 
    a.account_name, t.transaction_date;


-- ==============================================================================
-- 2. MONTH-OVER-MONTH REVENUE GROWTH (CTEs & LAG FUNCTION)
-- ==============================================================================
-- The Flex: Business stakeholders love MoM growth. Using a CTE cleans up the 
-- logic, and the LAG() function prevents you from having to do messy self-joins 
-- just to look at the previous month's data.

CREATE OR REPLACE VIEW vw_mom_revenue_growth AS
WITH monthly_revenue AS (
    -- CTE 1: Aggregate revenue by month
    -- Note: Revenue is credited (negative), so we multiply by -1 for reporting
    SELECT 
        DATE_TRUNC('month', t.transaction_date)::date AS report_month,
        SUM(le.amount * -1) AS total_revenue
    FROM 
        ledger_entries le
    JOIN 
        transactions t ON le.transaction_id = t.transaction_id
    JOIN 
        accounts a ON le.account_id = a.account_id
    WHERE 
        a.category = 'REVENUE'
    GROUP BY 
        DATE_TRUNC('month', t.transaction_date)
)
SELECT 
    report_month,
    total_revenue,
    -- Get the previous month's revenue
    LAG(total_revenue, 1) OVER (ORDER BY report_month) AS previous_month_revenue,
    -- Calculate the percentage growth safely (avoid division by zero)
    CASE 
        WHEN LAG(total_revenue, 1) OVER (ORDER BY report_month) = 0 THEN NULL
        ELSE ROUND(
            ((total_revenue - LAG(total_revenue, 1) OVER (ORDER BY report_month)) / 
            LAG(total_revenue, 1) OVER (ORDER BY report_month) * 100)::numeric, 
        2)
    END AS growth_percentage
FROM 
    monthly_revenue;


-- ==============================================================================
-- 3. MONTHLY ACCOUNT SUMMARIES (MATERIALIZED VIEW)
-- ==============================================================================
-- The Flex: Standard views calculate on the fly. Materialized views store the 
-- result on disk. By using a Materialized View for a hypothetical dashboard, 
-- you prove you understand caching and performance optimization for heavy analytics.

CREATE MATERIALIZED VIEW mv_monthly_account_summaries AS
SELECT 
    a.account_id,
    a.account_name,
    a.category,
    DATE_TRUNC('month', t.transaction_date)::date AS summary_month,
    -- Separate Debits and Credits for the dashboard
    SUM(CASE WHEN le.amount > 0 THEN le.amount ELSE 0 END) AS total_debits,
    SUM(CASE WHEN le.amount < 0 THEN le.amount ELSE 0 END) AS total_credits,
    SUM(le.amount) AS net_movement
FROM 
    ledger_entries le
JOIN 
    transactions t ON le.transaction_id = t.transaction_id
JOIN 
    accounts a ON le.account_id = a.account_id
GROUP BY 
    a.account_id, a.account_name, a.category, DATE_TRUNC('month', t.transaction_date);

-- Create a Unique Index on the Materialized View
-- The Flex: Without a unique index, you cannot refresh the view CONCURRENTLY. 
-- Refreshing concurrently means the dashboard won't lock up or go down while 
-- the database recalculates the new data.
CREATE UNIQUE INDEX idx_mv_monthly_summaries 
ON mv_monthly_account_summaries (account_id, summary_month);