BEGIN;

-- Insert a transaction header
INSERT INTO transactions (transaction_id, description) 
VALUES ('11111111-1111-1111-1111-111111111111', 'Buying office supplies');

-- Insert a Debit without a matching Credit
-- (Assuming you have an account with ID '22222222-2222-2222-2222-222222222222')
INSERT INTO ledger_entries (transaction_id, account_id, amount) 
VALUES ('11111111-1111-1111-1111-111111111111', '22222222-2222-2222-2222-222222222222', 150.00);

-- When you try to commit, it will throw the exact error we defined and roll back.
COMMIT;