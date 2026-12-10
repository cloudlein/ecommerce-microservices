CREATE TABLE orders (
    id              BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    order_number    TEXT NOT NULL UNIQUE,
    user_id         BIGINT NOT NULL, -- Logical reference to auth_db.users.id
    idempotency_key TEXT NOT NULL UNIQUE,
    total_amount    NUMERIC(15,2) NOT NULL CHECK (total_amount >= 0),
    request_hash    TEXT NOT NULL,   -- SHA-256 of userId + items; detects same key with a different payload
    status          TEXT NOT NULL CHECK (status IN ('CREATING', 'PENDING_PAYMENT', 'PAID', 'CANCELLED', 'EXPIRED')),
    payment_url     TEXT,
    expires_at      TIMESTAMPTZ NOT NULL, -- unpaid orders are expired by OrderExpirationJob
    created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_orders_user_created ON orders (user_id, created_at DESC);
CREATE INDEX idx_orders_status ON orders (status, created_at);
CREATE INDEX idx_orders_expiry ON orders (expires_at) WHERE status IN ('CREATING', 'PENDING_PAYMENT');

CREATE TABLE order_items (
    id            BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    order_id      BIGINT NOT NULL REFERENCES orders(id) ON DELETE CASCADE,
    product_id    BIGINT NOT NULL, -- Logical reference to product_db.products.id
    product_name  TEXT NOT NULL,   -- Product name snapshot at checkout
    unit_price    NUMERIC(15,2) NOT NULL CHECK (unit_price >= 0),
    quantity      INTEGER NOT NULL CHECK (quantity > 0),
    subtotal      NUMERIC(15,2) NOT NULL CHECK (subtotal >= 0)
);

CREATE INDEX idx_order_items_order_id ON order_items (order_id);
