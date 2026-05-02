-- 03_mock_data.sql
-- Run this in your pgAdmin Query Tool. 
-- Note: Depending on your computer's speed, this might take 5 to 15 seconds to execute.

DO $$
DECLARE
    v_cash_id UUID;
    v_sales_id UUID;
    v_expense_id UUID;
BEGIN
    -- ==============================================================================
    -- 1. SEED BASIC ACCOUNTS
    -- ==============================================================================
    -- We need actual accounts to attach these transactions to.
    
    INSERT INTO accounts (account_code, account_name, category, currency_code)
    VALUES 
        ('1000', 'Operating Cash', 'ASSET', 'USD'),
        ('4000', 'Product Sales', 'REVENUE', 'USD'),
        ('5000', 'Operating Expenses', 'EXPENSE', 'USD')
    ON CONFLICT (account_code) DO NOTHING;

    -- Fetch the generated UUIDs into our variables
    SELECT account_id INTO v_cash_id FROM accounts WHERE account_code = '1000';
    SELECT account_id INTO v_sales_id FROM accounts WHERE account_code = '4000';
    SELECT account_id INTO v_expense_id FROM accounts WHERE account_code = '5000';

    -- ==============================================================================
    -- 2. MASS GENERATE SALES (250,000 Transactions = 500,000 Ledger Entries)
    -- ==============================================================================
    
    WITH tx_data AS (
        -- Generate the raw data in memory first
        SELECT 
            gen_random_uuid() AS tx_id,
            -- Random date spread across the last 5 years
            CURRENT_TIMESTAMP - (random() * interval '5 years') AS tx_date,
            'Automated Sale Record ' || i AS description,
            -- Random amount between $10.00 and $1010.00
            ROUND((random() * 1000 + 10)::numeric, 4) AS amount
        FROM generate_series(1, 250000) AS i
    ),
    insert_tx AS (
        -- Insert the Headers
        INSERT INTO transactions (transaction_id, transaction_date, description)
        SELECT tx_id, tx_date, description FROM tx_data
    )
    -- Insert the matching Double-Entry Line Items
    INSERT INTO ledger_entries (transaction_id, account_id, amount)
    SELECT tx_id, v_cash_id, amount FROM tx_data       -- Debit Cash (Asset increases)
    UNION ALL
    SELECT tx_id, v_sales_id, -amount FROM tx_data;    -- Credit Revenue (Revenue increases)


    -- ==============================================================================
    -- 3. MASS GENERATE EXPENSES (250,000 Transactions = 500,000 Ledger Entries)
    -- ==============================================================================
    
    WITH tx_data AS (
        SELECT 
            gen_random_uuid() AS tx_id,
            CURRENT_TIMESTAMP - (random() * interval '5 years') AS tx_date,
            'Automated Expense Record ' || i AS description,
            ROUND((random() * 500 + 10)::numeric, 4) AS amount
        FROM generate_series(1, 250000) AS i
    ),
    insert_tx AS (
        INSERT INTO transactions (transaction_id, transaction_date, description)
        SELECT tx_id, tx_date, description FROM tx_data
    )
    INSERT INTO ledger_entries (transaction_id, account_id, amount)
    SELECT tx_id, v_expense_id, amount FROM tx_data    -- Debit Expense (Expense increases)
    UNION ALL
    SELECT tx_id, v_cash_id, -amount FROM tx_data;     -- Credit Cash (Asset decreases)

END $$;