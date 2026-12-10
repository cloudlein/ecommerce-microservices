# Database-per-Service Design (PostgreSQL + Flyway)

Following **Database-per-Service**, **no cross-database foreign keys** exist. Cross-service references store logical IDs only (e.g., `user_id`, `product_id`, `order_number`).

PostgreSQL conventions applied:
- Primary Keys use `BIGINT GENERATED ALWAYS AS IDENTITY`.
- Strings use `TEXT` (avoiding arbitrary `VARCHAR(255)`).
- Timestamps use `TIMESTAMPTZ` (UTC).
- Monetary amounts use `NUMERIC(15,2)` (never `FLOAT`/`DOUBLE`).

---

## 1. `auth_db` (`auth-user-service`) + Redis Token Store

```text
+------------------+       +------------------+       +------------------+
|      users       |       |    user_roles    |       |      roles       |
+------------------+       +------------------+       +------------------+
| id (PK, bigint)  |<------| user_id (FK)     |   +-->| id (PK, bigint)  |
| email (unique)   |       | role_id (FK)     |---+   | name (unique)    |
| password_hash    |       +------------------+       +------------------+
| full_name        |
| is_totp_enabled  |
| totp_secret      |
| is_active        |
| created_at       |
+------------------+
```

**Redis Key Design (instead of a PostgreSQL `refresh_tokens` table):**
- `refresh_token:{tokenHash}` → `userId` (String, TTL = 7 days; auto-expires in Redis, rotated on use)
- `user_refresh:{userId}` → Set of active `tokenHash` values (for revoking all sessions on password change/disable/role change)
- `jwt_blacklist:{jti}` → `"revoked"` (String, TTL = remaining access token lifetime on logout)
- `mfa_used:{jti}` → `"1"` (String, TTL = 5 min; makes `MFA_TEMP` token one-time-use)
- `totp_fail:{userId}` → failure count (String, TTL = 5 min; brute-force lockout)
- `totp_used:{userId}:{code}` → `"1"` (String, TTL = 90s; TOTP replay protection)

```sql
-- auth-user-service/src/main/resources/db/migration/V1__init_auth.sql
CREATE TABLE roles (
    id          BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name        TEXT NOT NULL UNIQUE, -- 'ROLE_CUSTOMER', 'ROLE_ADMIN'
    created_at  TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE users (
    id              BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    email           TEXT NOT NULL,
    password_hash   TEXT NOT NULL,
    full_name       TEXT NOT NULL,
    is_totp_enabled BOOLEAN NOT NULL DEFAULT FALSE,
    totp_secret     TEXT,
    is_active       BOOLEAN NOT NULL DEFAULT TRUE,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    deleted_at      TIMESTAMPTZ
);

CREATE UNIQUE INDEX uq_users_email_active ON users (LOWER(email)) WHERE deleted_at IS NULL;

CREATE TABLE user_roles (
    user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    role_id BIGINT NOT NULL REFERENCES roles(id) ON DELETE CASCADE,
    PRIMARY KEY (user_id, role_id)
);

CREATE INDEX idx_user_roles_role_id ON user_roles (role_id);

INSERT INTO roles (name) VALUES ('ROLE_CUSTOMER'), ('ROLE_ADMIN');
```

---

## 2. `product_db` (`product-inventory-service`)

```text
+--------------------+       +--------------------+       +-------------------------+
|     categories     |       |      products      |       |     stock_movements     |
+--------------------+       +--------------------+       +-------------------------+
| id (PK, bigint)    |<------| category_id (FK)   |   +-->| id (PK, bigint)         |
| name (unique)      |       | id (PK, bigint)    |<--+   | product_id (FK)         |
| slug (unique)      |       | sku (unique)       |       | change_qty (int)        |
+--------------------+       | name               |       | movement_type (text)    |
                             | price numeric(15,2)|       | reference_id (text)     |
                             | stock_qty (int)    |       | created_at              |
                             | image_url (text)   |       +-------------------------+
                             | image_key (text)   |
                             | version (bigint)   |
                             | deleted_at         |
                             +--------------------+
```

```sql
-- product-inventory-service/src/main/resources/db/migration/V1__init_product.sql
CREATE TABLE categories (
    id          BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name        TEXT NOT NULL UNIQUE,
    slug        TEXT NOT NULL UNIQUE,
    created_at  TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE products (
    id          BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    category_id BIGINT NOT NULL REFERENCES categories(id) ON DELETE RESTRICT,
    sku         TEXT NOT NULL,
    name        TEXT NOT NULL,
    description TEXT,
    price       NUMERIC(15,2) NOT NULL CHECK (price >= 0),
    stock_qty   INTEGER NOT NULL DEFAULT 0 CHECK (stock_qty >= 0),
    image_url   TEXT,           -- Public CDN/R2 URL for product image
    image_key   TEXT,           -- S3/R2 object key for replacing/deleting old image
    version     BIGINT NOT NULL DEFAULT 0, -- Optimistic locking (@Version) for admin updates
    created_at  TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at  TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    deleted_at  TIMESTAMPTZ
);

CREATE UNIQUE INDEX uq_products_sku_active ON products (sku) WHERE deleted_at IS NULL;
CREATE INDEX idx_products_category_active ON products (category_id) WHERE deleted_at IS NULL;

CREATE TABLE stock_movements (
    id            BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    product_id    BIGINT NOT NULL REFERENCES products(id) ON DELETE RESTRICT,
    change_qty    INTEGER NOT NULL CHECK (change_qty <> 0), -- negative for reserve, positive for restock/release
    movement_type TEXT NOT NULL CHECK (movement_type IN ('RESTOCK', 'RESERVE', 'RELEASE', 'ADJUSTMENT')),
    reference_id  TEXT,             -- orderNumber when linked to checkout
    created_at    TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX idx_stock_movements_product_id ON stock_movements (product_id, created_at DESC);

-- Idempotency: one RESERVE and one RELEASE per (order, product). RESTOCK/ADJUSTMENT have no reference_id.
CREATE UNIQUE INDEX uq_stock_movements_ref ON stock_movements (reference_id, product_id, movement_type)
    WHERE reference_id IS NOT NULL;
```

---

## 3. `order_db` (`order-checkout-service`)

```text
+-------------------------+       +-------------------------+
|         orders          |       |       order_items       |
+-------------------------+       +-------------------------+
| id (PK, bigint)         |<------| order_id (FK)           |
| order_number (unique)   |       | id (PK, bigint)         |
| user_id (bigint)        |       | product_id (bigint)     |
| idempotency_key (uniq)  |       | product_name (snapshot) |
| total_amount numeric    |       | unit_price numeric      |
| status (text)           |       | quantity (int)          |
| payment_url (text)      |       | subtotal numeric        |
+-------------------------+       +-------------------------+
```

```sql
-- order-checkout-service/src/main/resources/db/migration/V1__init_order.sql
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
```

---

## 4. `payment_db` (`payment-service`)

```sql
-- payment-service/src/main/resources/db/migration/V1__init_payment.sql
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
```
