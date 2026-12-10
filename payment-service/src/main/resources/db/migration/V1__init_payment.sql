CREATE TABLE payments (
    id                  BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    order_number        TEXT NOT NULL UNIQUE, -- Logical reference to order_db.orders.order_number
    user_id             BIGINT NOT NULL,
    amount              NUMERIC(15,2) NOT NULL CHECK (amount > 0),
    provider            TEXT NOT NULL DEFAULT 'MIDTRANS_SNAP',
    external_tx_id      TEXT,
    snap_token          TEXT,
    payment_url         TEXT,
    status              TEXT NOT NULL CHECK (status IN ('PENDING', 'PAID', 'FAILED', 'EXPIRED')),
    event_published     BOOLEAN NOT NULL DEFAULT FALSE, -- PaymentResultEvent sent to RabbitMQ? (retry job re-sends if false)
    raw_webhook_payload JSONB CHECK (raw_webhook_payload IS NULL OR jsonb_typeof(raw_webhook_payload) = 'object'),
    paid_at             TIMESTAMPTZ,
    created_at          TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at          TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_payments_status ON payments (status, created_at);
CREATE INDEX idx_payments_user_id ON payments (user_id);
CREATE INDEX idx_payments_unpublished ON payments (created_at) WHERE event_published = FALSE AND status <> 'PENDING';
