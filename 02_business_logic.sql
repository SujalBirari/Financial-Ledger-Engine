-- 02_business_logic.sql
-- Run this in your pgAdmin Query Tool.

-- ==============================================================================
-- PART 1: AUDIT TRAIL (TRIGGERS)
-- ==============================================================================

-- 1. Create the Audit Log Table
-- This table acts as a tamper-evident log for critical account changes.
CREATE TABLE accounts_audit_log (
    log_id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    account_id UUID NOT NULL,
    action VARCHAR(10) NOT NULL CHECK (action IN ('UPDATE', 'DELETE')),
    old_status account_status,
    new_status account_status,
    changed_at TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP,
    db_user VARCHAR(100) DEFAULT current_user
);

-- 2. Create the Trigger Function
CREATE OR REPLACE FUNCTION log_account_changes()
RETURNS TRIGGER AS $$
BEGIN
    IF TG_OP = 'DELETE' THEN
        -- Log the deletion
        INSERT INTO accounts_audit_log (account_id, action, old_status)
        VALUES (OLD.account_id, 'DELETE', OLD.status);
        RETURN OLD;
        
    ELSIF TG_OP = 'UPDATE' THEN
        -- Only log if the status was actually modified
        IF OLD.status IS DISTINCT FROM NEW.status THEN
            INSERT INTO accounts_audit_log (account_id, action, old_status, new_status)
            VALUES (NEW.account_id, 'UPDATE', OLD.status, NEW.status);
        END IF;
        RETURN NEW;
    END IF;
    
    RETURN NULL;
END;
$$ LANGUAGE plpgsql;

-- 3. Attach the Trigger to the Accounts Table
CREATE TRIGGER trg_audit_accounts
    AFTER UPDATE OR DELETE ON accounts
    FOR EACH ROW
    EXECUTE FUNCTION log_account_changes();


-- ==============================================================================
-- PART 2: ATOMIC TRANSACTIONS (STORED PROCEDURE)
-- ==============================================================================

-- The Flex: In PostgreSQL 11+, PROCEDURES (unlike FUNCTIONS) can manage their 
-- own transactions. If a RAISE EXCEPTION is hit, the entire block automatically 
-- rolls back, ensuring no partial data is ever committed.

CREATE OR REPLACE PROCEDURE process_transfer(
    p_from_account UUID,
    p_to_account UUID,
    p_amount NUMERIC,
    p_currency VARCHAR(3),
    p_description TEXT
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_from_balance NUMERIC(19, 4);
    v_tx_id UUID;
    v_from_status account_status;
    v_to_status account_status;
    v_from_currency VARCHAR(3);
BEGIN
    -- 1. Preliminary Validation
    IF p_amount <= 0 THEN
        RAISE EXCEPTION 'Transfer amount must be greater than zero.';
    END IF;

    IF p_from_account = p_to_account THEN
        RAISE EXCEPTION 'Cannot transfer funds to the same account.';
    END IF;

    -- 2. Validate Account Status and Currency
    SELECT status, currency_code INTO v_from_status, v_from_currency 
    FROM accounts WHERE account_id = p_from_account;
    
    IF v_from_status != 'ACTIVE' THEN 
        RAISE EXCEPTION 'Sender account % is not active.', p_from_account; 
    END IF;
    
    IF v_from_currency != p_currency THEN
        RAISE EXCEPTION 'Sender account currency (%) does not match transfer currency (%).', v_from_currency, p_currency;
    END IF;

    SELECT status INTO v_to_status 
    FROM accounts WHERE account_id = p_to_account;
    
    IF v_to_status != 'ACTIVE' THEN 
        RAISE EXCEPTION 'Receiver account % is not active.', p_to_account; 
    END IF;

    -- 3. Check Sufficient Funds
    -- Calculate current balance by summing all previous ledger entries
    SELECT COALESCE(SUM(amount), 0) INTO v_from_balance
    FROM ledger_entries
    WHERE account_id = p_from_account;

    IF v_from_balance < p_amount THEN
        RAISE EXCEPTION 'Insufficient funds. Current balance: % %, Attempted transfer: % %', 
                         v_from_balance, p_currency, p_amount, p_currency;
    END IF;

    -- 4. Create the Transaction Header
    INSERT INTO transactions (description)
    VALUES (p_description)
    RETURNING transaction_id INTO v_tx_id;

    -- 5. Execute Double-Entry Math
    -- Sender gets a CREDIT (Negative Amount)
    INSERT INTO ledger_entries (transaction_id, account_id, amount)
    VALUES (v_tx_id, p_from_account, -p_amount);

    -- Receiver gets a DEBIT (Positive Amount)
    INSERT INTO ledger_entries (transaction_id, account_id, amount)
    VALUES (v_tx_id, p_to_account, p_amount);

    -- Note: We do not need an explicit COMMIT here. If the code reaches this 
    -- point without raising an exception, PostgreSQL will automatically commit.
    -- Furthermore, the deferred trigger from Script 1 will run right here to 
    -- guarantee that (-p_amount) + (p_amount) = 0 before saving.

END;
$$;