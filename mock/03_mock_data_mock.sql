-- SELECT count(*) FROM ledger_entries; 
-- Should return exactly 1,000,000

SELECT SUM(amount) FROM ledger_entries;
-- Should return exactly 0.0000. 
-- If it does, your schema constraints and data generation were flawless.