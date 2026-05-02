-- 01_schema.sql
-- Run this in your pgAdmin Query Tool targeting your new database.

-- 1. ENUM Types
-- Enums enforce strict categorization at the database level.
CREATE TYPE account_status AS ENUM ('ACTIVE', 'CLOSED', 'FROZEN');
CREATE TYPE account_category AS ENUM ('ASSET', 'LIABILITY', 'EQUITY', 'REVENUE', 'EXPENSE');

-- 2. Tables

-- Accounts Table
CREATE TABLE accounts (
    -- gen_random_uuid() is native in PostgreSQL 13+
    account_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    account_code VARCHAR(50) UNIQUE NOT NULL,
    account_name VARCHAR(255) NOT NULL,
    category account_category NOT NULL,
    status account_status NOT NULL DEFAULT 'ACTIVE',
    -- Regex check to ensure valid 3-letter currency codes (e.g., USD, EUR)
    currency_code VARCHAR(3) NOT NULL CHECK (currency_code ~ '^[A-Z]{3}$'),
    created_at TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP
);

-- Exchange Rates Table
CREATE TABLE exchange_rates (
    rate_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    base_currency VARCHAR(3) NOT NULL CHECK (base_currency ~ '^[A-Z]{3}$'),
    target_currency VARCHAR(3) NOT NULL CHECK (target_currency ~ '^[A-Z]{3}$'),
    exchange_rate NUMERIC(15, 6) NOT NULL CHECK (exchange_rate > 0),
    effective_date DATE NOT NULL,
    created_at TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP,
    -- Prevent duplicate rates for the same pair on the same day
    CONSTRAINT unique_currency_pair_per_date UNIQUE (base_currency, target_currency, effective_date),
    -- Prevent mapping a currency to itself
    CONSTRAINT check_different_currencies CHECK (base_currency != target_currency)
);

-- Transactions Table (The Header)
CREATE TABLE transactions (
    transaction_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    transaction_date TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    description TEXT NOT NULL,
    reference_number VARCHAR(100) UNIQUE, -- e.g., Invoice ID, Receipt Number
    created_at TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP
);

-- Ledger Entries Table (The Line Items)
CREATE TABLE ledger_entries (
    entry_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    transaction_id UUID NOT NULL REFERENCES transactions(transaction_id) ON DELETE CASCADE,
    account_id UUID NOT NULL REFERENCES accounts(account_id),
    -- We use a signed amount: Positive (+) for DEBIT, Negative (-) for CREDIT.
    -- Precision is 19, Scale is 4 (Standard for financial data).
    amount NUMERIC(19, 4) NOT NULL CHECK (amount != 0),
    created_at TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP
);

-- 3. Indexes
-- Foreign keys do not get indexed automatically in PostgreSQL. 
-- These are critical to prevent table scans when joining or cascading deletes.
CREATE INDEX idx_ledger_entries_transaction_id ON ledger_entries(transaction_id);
CREATE INDEX idx_ledger_entries_account_id ON ledger_entries(account_id);

-- 4. The Flex: Enforcing Zero-Balance Transactions
-- We use a DEFERRED CONSTRAINT TRIGGER. This allows the database to wait
-- until the end of the transaction block (COMMIT) before checking the balance.

CREATE OR REPLACE FUNCTION verify_transaction_balance()
RETURNS TRIGGER AS $$
DECLARE
    balance NUMERIC(19, 4);
BEGIN
    -- Calculate the sum of all entries for the affected transaction
    SELECT COALESCE(SUM(amount), 0) INTO balance
    FROM ledger_entries
    WHERE transaction_id = COALESCE(NEW.transaction_id, OLD.transaction_id);

    -- If it doesn't balance to exactly zero, abort the entire transaction
    IF balance != 0 THEN
        RAISE EXCEPTION 'Transaction % violates double-entry constraint. Imbalance: %',
            COALESCE(NEW.transaction_id, OLD.transaction_id), balance
            USING HINT = 'Total debits must equal total credits (SUM(amount) = 0).';
    END IF;

    RETURN NULL; -- AFTER trigger functions return NULL
END;
$$ LANGUAGE plpgsql;

-- The trigger definition
CREATE CONSTRAINT TRIGGER ensure_transaction_balance
    AFTER INSERT OR UPDATE OR DELETE ON ledger_entries
    DEFERRABLE INITIALLY DEFERRED
    FOR EACH ROW
    EXECUTE FUNCTION verify_transaction_balance();