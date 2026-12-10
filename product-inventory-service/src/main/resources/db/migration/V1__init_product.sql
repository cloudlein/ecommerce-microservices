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
