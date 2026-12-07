# Complete REST API Specification

All public endpoints are routed through **API Gateway** (`http://localhost:8080`).

---

## 1. Standard Response Formats (Industry Standard)

### Success Response (`ApiResponse<T>`)
Used for all `2xx` responses (`200 OK`, `201 Created`). Includes `traceId` for instant correlation with Grafana Loki logs.
```json
{
  "success": true,
  "message": "Order created successfully",
  "data": {
    "orderNumber": "ORD-20261207-0001",
    "status": "PENDING_PAYMENT",
    "totalAmount": 250000.00,
    "paymentUrl": "https://app.sandbox.midtrans.com/snap/v2/vtweb/..."
  },
  "timestamp": "2026-12-07T05:40:00Z",
  "traceId": "65f1a2b3c4d5e6f7"
}
```

### Paginated List Response (`ApiResponse<List<T>>` with `meta`)
```json
{
  "success": true,
  "message": "Products retrieved",
  "data": [
    { "id": 1, "sku": "SKU-001", "name": "Mechanical Keyboard", "price": 750000.00, "stockQty": 12 }
  ],
  "meta": {
    "page": 0,
    "size": 20,
    "totalElements": 45,
    "totalPages": 3,
    "hasNext": true
  },
  "timestamp": "2026-12-07T05:40:00Z",
  "traceId": "65f1a2b3c4d5e6f7"
}
```

### Error Response — RFC 9457 / RFC 7807 (`ProblemDetail` in Spring Boot 3)
Spring Boot 3 natively supports **RFC 9457 Problem Details** (`application/problem+json`). Every `4xx` and `5xx` error returns a consistent, machine-readable structure without leaking stack traces:

- **Validation Error (`400 Bad Request`)**:
```json
{
  "type": "https://api.example.com/errors/validation-failed",
  "title": "Validation Failed",
  "status": 400,
  "detail": "One or more request fields are invalid",
  "instance": "/api/v1/auth/register",
  "errorCode": "VALIDATION_ERROR",
  "timestamp": "2026-12-07T05:40:00Z",
  "traceId": "65f1a2b3c4d5e6f7",
  "errors": [
    { "field": "email", "message": "must be a well-formed email address" },
    { "field": "password", "message": "size must be between 8 and 100" }
  ]
}
```

- **Business / Conflict Error (`409 Conflict` e.g. Insufficient Stock)**:
```json
{
  "type": "https://api.example.com/errors/insufficient-stock",
  "title": "Insufficient Stock",
  "status": 409,
  "detail": "Product SKU-001 only has 2 units remaining",
  "instance": "/api/v1/orders/checkout",
  "errorCode": "INSUFFICIENT_STOCK",
  "timestamp": "2026-12-07T05:40:00Z",
  "traceId": "65f1a2b3c4d5e6f7"
}
```

---

## 2. Endpoints per Microservice

### A. `auth-user-service` (`/api/v1/auth/**` & `/api/v1/users/**`)

| Method | Endpoint | Auth / Role | Description |
| :--- | :--- | :--- | :--- |
| `POST` | `/api/v1/auth/register` | Public (+ Turnstile) | Register a new user (default `ROLE_CUSTOMER`) |
| `POST` | `/api/v1/auth/login` | Public (+ Turnstile) | Authenticate credentials; returns JWT or `{ mfaRequired: true, tempToken }` |
| `POST` | `/api/v1/auth/totp/verify` | Public (`tempToken`) | Verify 6-digit TOTP code during login to issue full JWT |
| `POST` | `/api/v1/auth/refresh` | Public (`refreshToken`) | Issue a new Access Token from a valid Refresh Token |
| `POST` | `/api/v1/auth/logout` | Authenticated | Blacklist current Access Token in Redis |
| `POST` | `/api/v1/auth/totp/setup` | Authenticated | Generate Base32 secret & QR Code Data URI |
| `POST` | `/api/v1/auth/totp/enable` | Authenticated | Verify initial 6-digit code and enable 2FA |
| `POST` | `/api/v1/auth/totp/disable` | Authenticated | Disable 2FA (requires password + valid TOTP code) |
| `GET` | `/api/v1/users/me` | Authenticated | Get current authenticated user's profile |
| `GET` | `/api/v1/users` | `ADMIN` | List all users (paginated) |
| `PATCH` | `/api/v1/users/{id}/roles` | `ADMIN` | Assign or update user roles (`ADMIN` / `CUSTOMER`) |

### B. `product-inventory-service` (`/api/v1/products/**` & `/internal/inventory/**`)

| Method | Endpoint | Auth / Role | Description |
| :--- | :--- | :--- | :--- |
| `GET` | `/api/v1/categories` | Public | List product categories |
| `POST` | `/api/v1/categories` | `ADMIN` | Create a new category |
| `GET` | `/api/v1/products` | Public | List products (paginated, filterable by `categoryId`, `search`) |
| `GET` | `/api/v1/products/{id}` | Public | Get product details and available stock |
| `POST` | `/api/v1/products` | `ADMIN` | Create a new product with initial stock |
| `PUT` | `/api/v1/products/{id}` | `ADMIN` | Update product metadata |
| `POST` | `/api/v1/products/{id}/image` | `ADMIN` | Upload/replace product image (`multipart/form-data`) to Cloudflare R2 (S3) |
| `PATCH` | `/api/v1/products/{id}/stock` | `ADMIN` | Adjust stock (restock or manual correction) |
| `DELETE` | `/api/v1/products/{id}` | `ADMIN` | Soft delete product (`deleted_at = NOW()`) |
| `POST` | `/internal/inventory/reserve` | Internal (Feign) | Validate and reserve stock during checkout (`@Version`) |
| `POST` | `/internal/inventory/release` | Internal (Feign/MQ) | Release reserved stock on order cancellation or payment expiry |

### C. `order-checkout-service` (`/api/v1/orders/**`)

| Method | Endpoint | Auth / Role | Description |
| :--- | :--- | :--- | :--- |
| `POST` | `/api/v1/orders/checkout` | `CUSTOMER` / `ADMIN` | Checkout items (requires `X-Idempotency-Key`), reserve stock, create payment, return `paymentUrl` |
| `GET` | `/api/v1/orders` | Authenticated | List orders belonging to the current user (paginated) |
| `GET` | `/api/v1/orders/{orderNumber}` | Authenticated | Get order details and payment status |
| `POST` | `/api/v1/orders/{orderNumber}/cancel` | Authenticated | Cancel a `PENDING_PAYMENT` order and trigger stock release |

### D. `payment-service` (`/api/v1/payments/**` & `/internal/payments/**`)

| Method | Endpoint | Auth / Role | Description |
| :--- | :--- | :--- | :--- |
| `POST` | `/internal/payments` | Internal (Feign) | Create Midtrans Snap transaction and persist payment record |
| `POST` | `/api/v1/payments/webhook` | Public (Midtrans Signature) | Receive Midtrans webhook, verify SHA-512 `signature_key`, publish event to RabbitMQ |
| `GET` | `/api/v1/payments/order/{orderNumber}` | Authenticated | Retrieve payment status for an order |
