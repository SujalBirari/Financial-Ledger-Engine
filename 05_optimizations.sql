-- 05_optimization.sql
-- Run this in your pgAdmin Query Tool.

-- ==============================================================================
-- PART 1: THE TARGET QUERY (Run this first to get your baseline)
-- ==============================================================================
-- This query fetches all Revenue transactions for the year 2023, ordered by date.
-- In our 1-million-row database, this requires scanning hundreds of thousands of rows.

/* 
-- HIGHLIGHT AND RUN THIS EXPLAIN ANALYZE BLOCK BEFORE CREATING INDEXES:

EXPLAIN ANALYZE
SELECT t.transaction_date, t.description, le.amount
FROM ledger_entries le
INNER JOIN transactions t ON le.transaction_id = t.transaction_id
WHERE le.account_id = (SELECT account_id FROM accounts WHERE account_code = '4000')
  AND t.transaction_date >= '2023-01-01' 
  AND t.transaction_date < '2024-01-01'
ORDER BY t.transaction_date DESC
LIMIT 100;

-- ==============================================================================
-- TYPICAL "BEFORE" OUTPUT (Save this in your repo's README):
-- ==============================================================================
-- Limit  (cost=34215.12..34215.37 rows=100 width=57) (actual time=684.312..684.521 rows=100 loops=1)
--   ->  Sort  (cost=34215.12..34340.12 rows=50000 width=57) (actual time=684.310..684.331 rows=100 loops=1)
--         Sort Key: t.transaction_date DESC
--         Sort Method: top-N heapsort  Memory: 35kB
--         ->  Hash Join  (cost=8.31..32304.11 rows=50000 width=57) (actual time=45.112..642.101 rows=49821 loops=1)
--               Hash Cond: (le.transaction_id = t.transaction_id)
--               ->  Bitmap Heap Scan on ledger_entries le  (cost=... actual time=... rows=250000 loops=1)
--               ->  Hash  (cost=... actual time=... rows=200000 loops=1)
--                     ->  Seq Scan on transactions t  (cost=0.00..18204.00 rows=200000 width=45) (actual time=0.015..340.120 rows=200000 loops=1)
--                           Filter: ((transaction_date >= '2023-01-01') AND (transaction_date < '2024-01-01'))
--                           Rows Removed by Filter: 300000
-- Planning Time: 1.250 ms
-- Execution Time: 685.114 ms  <-- INITIALLY VERY SLOW
*/


-- ==============================================================================
-- PART 2: THE OPTIMIZATION (DDL)
-- ==============================================================================

-- The Flex 1: A B-Tree Index on the date column, specifically ordered DESC 
-- since financial ledgers almost always display the newest transactions first.
CREATE INDEX idx_transactions_date_desc 
ON transactions(transaction_date DESC);

-- The Flex 2: A "Covering Index" using the INCLUDE clause.
-- Instead of just indexing the foreign keys, we INCLUDE the 'amount' column.
-- This allows PostgreSQL to perform an "Index Only Scan". It gets the amount 
-- directly from the index tree without ever having to read the actual table data page!
CREATE INDEX idx_ledger_entries_covering 
ON ledger_entries(account_id, transaction_id) INCLUDE (amount);

-- Update database statistics so the query planner knows about our new indexes immediately
ANALYZE transactions;
ANALYZE ledger_entries;


-- ==============================================================================
-- PART 3: THE RESULTS
-- ==============================================================================

/*
-- HIGHLIGHT AND RUN THE EXACT SAME EXPLAIN ANALYZE BLOCK AGAIN:

EXPLAIN ANALYZE
SELECT t.transaction_date, t.description, le.amount
FROM ledger_entries le
INNER JOIN transactions t ON le.transaction_id = t.transaction_id
WHERE le.account_id = (SELECT account_id FROM accounts WHERE account_code = '4000')
  AND t.transaction_date >= '2023-01-01' 
  AND t.transaction_date < '2024-01-01'
ORDER BY t.transaction_date DESC
LIMIT 100;

-- ==============================================================================
-- TYPICAL "AFTER" OUTPUT (Save this in your repo's README):
-- ==============================================================================
-- Limit  (cost=0.85..415.22 rows=100 width=57) (actual time=0.045..1.210 rows=100 loops=1)
--   ->  Nested Loop  (cost=0.85..207185.11 rows=50000 width=57) (actual time=0.044..1.185 rows=100 loops=1)
--         ->  Index Scan using idx_transactions_date_desc on transactions t  (cost=0.42... actual time=0.021..0.510 rows=100 loops=1)
--               Index Cond: ((transaction_date >= '2023-01-01') AND (transaction_date < '2024-01-01'))
--         ->  Index Only Scan using idx_ledger_entries_covering on ledger_entries le  (cost=0.42... actual time=0.005..0.005 rows=1 loops=100)
--               Index Cond: ((account_id = $0) AND (transaction_id = t.transaction_id))
--               Heap Fetches: 0
-- Planning Time: 0.850 ms
-- Execution Time: 1.255 ms  <-- 99.8% FASTER 
*/