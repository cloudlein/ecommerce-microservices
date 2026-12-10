# Complete REST API Specification

All public endpoints are routed through **API Gateway** (`http://localhost:8080`).

> [!NOTE]
> **Security Trust Model:**
> - **Gateway** strips any client-supplied `X-User-Id`, `X-User-Roles`, and `X-Internal-Token` headers before routing, and blocks all `/internal/**` routes (`403 INTERNAL_ROUTE_BLOCKED`).
> - **Internal endpoints (`/internal/**`)** require `X-Internal-Token` (validated by `InternalTokenFilter` in `common-lib`) so direct calls bypassing the Gateway are rejected.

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

### Error Response — RFC 9457 / RFC 7807 (`ProblemDetail` in Spring Boot 4)
Spring Boot 4 natively supports **RFC 9457 Problem Details** (`application/problem+json`). Every `4xx` and `5xx` error returns a consistent, machine-readable structure without leaking stack traces:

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
| `POST` | `/internal/inventory/reserve` | Internal (Feign + `X-Internal-Token`) | Validate and reserve stock atomically during checkout (idempotent by `orderNumber`) |
| `POST` | `/internal/inventory/release` | Internal (Feign + `X-Internal-Token`) | Release reserved stock on order cancellation or payment expiry (called only by `order-checkout-service`, idempotent by `orderNumber`) |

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
| `POST` | `/internal/payments` | Internal (Feign + `X-Internal-Token`) | Create Midtrans Snap transaction and persist payment record (idempotent by `orderNumber`) |
| `POST` | `/internal/payments/{orderNumber}/cancel` | Internal (Feign + `X-Internal-Token`) | Cancel a `PENDING` payment in DB and Midtrans (best-effort on order cancel) |
| `POST` | `/api/v1/payments/webhook` | Public (Midtrans Signature) | Receive Midtrans webhook, verify SHA-512 `signature_key`, publish event to RabbitMQ |
| `GET` | `/api/v1/payments/order/{orderNumber}` | Authenticated | Retrieve payment status for an order |

---

## 3. Error Codes Catalog

Daftar error code referensi untuk pembuatan custom exception (`BusinessException`) mengikuti format **RFC 9457 (`ProblemDetail`)**:

| HTTP Status | Error Code (`errorCode`) | Error Name (`title`) | Feature | Description |
| :--- | :--- | :--- | :--- | :--- |
| `400` | `VALIDATION_ERROR` | Validation Failed | General | Request body, query parameters, or path variables failed Bean Validation |
| `400` | `MALFORMED_REQUEST` | Malformed Request Body | General | Invalid JSON syntax or unreadable request payload |
| `400` | `INVALID_CAPTCHA` | Invalid CAPTCHA Token | Auth / Turnstile | Cloudflare Turnstile token is missing, invalid, or expired |
| `400` | `TOTP_NOT_ENABLED` | TOTP Not Enabled | Auth / TOTP 2FA | Attempted to verify or disable 2FA when TOTP is not enabled |
| `400` | `TOTP_SETUP_REQUIRED` | TOTP Setup Required | Auth / TOTP 2FA | Attempted to enable 2FA before generating a TOTP secret via `/totp/setup` |
| `400` | `INVALID_STOCK_ADJUSTMENT` | Invalid Stock Adjustment | Inventory | Stock adjustment would result in a negative `stock_qty` |
| `400` | `MISSING_IDEMPOTENCY_KEY` | Missing Idempotency Key | Checkout | `X-Idempotency-Key` header is missing or blank on checkout |
| `400` | `EMPTY_ORDER_ITEMS` | Empty Order Items | Checkout | Checkout request contains no items or invalid item quantities |
| `400` | `INVALID_WEBHOOK_PAYLOAD` | Invalid Webhook Payload | Payment Webhook | Midtrans webhook payload is missing required fields (`order_id`, `status_code`, `gross_amount`, etc.) |
| `401` | `UNAUTHORIZED` | Unauthorized | Gateway / Auth | Missing or malformed `Authorization: Bearer <token>` header |
| `401` | `TOKEN_EXPIRED` | Access Token Expired | Gateway / Auth | JWT Access Token has expired |
| `401` | `TOKEN_REVOKED` | Token Revoked | Gateway / Auth | JWT Access Token has been blacklisted in Redis (e.g. after logout) |
| `401` | `INVALID_CREDENTIALS` | Invalid Credentials | Auth | Incorrect email or password during login or TOTP disable |
| `401` | `INVALID_REFRESH_TOKEN` | Invalid Refresh Token | Auth / JWT | Refresh token is missing, expired, or not found in Redis |
| `401` | `INVALID_MFA_TEMP_TOKEN` | Invalid MFA Temp Token | Auth / TOTP 2FA | `tempToken` is invalid, expired, or not of type `MFA_TEMP` |
| `401` | `TOTP_INVALID_CODE` | Invalid TOTP Code | Auth / TOTP 2FA | Provided 6-digit TOTP authenticator code is incorrect or expired |
| `401` | `INVALID_WEBHOOK_SIGNATURE` | Invalid Webhook Signature | Payment Webhook | Midtrans SHA-512 `signature_key` verification failed |
| `403` | `FORBIDDEN` | Forbidden | Gateway / RBAC | Authenticated user lacks the required role (e.g. `ROLE_ADMIN`) or resource ownership |
| `403` | `MFA_TOKEN_NOT_ALLOWED` | MFA Temp Token Not Allowed | Gateway / Auth | An ephemeral `MFA_TEMP` token was used on a protected endpoint instead of a full `ACCESS` token |
| `403` | `INTERNAL_ROUTE_BLOCKED` | Internal Route Blocked | Gateway | External client attempted to access `/internal/**` via API Gateway |
| `403` | `ACCOUNT_DISABLED` | Account Disabled | Auth | User account is inactive (`is_active = false`) |
| `404` | `USER_NOT_FOUND` | User Not Found | User Management | Requested user ID does not exist or has been soft-deleted |
| `404` | `ROLE_NOT_FOUND` | Role Not Found | User Management | One or more specified roles (e.g. `ROLE_ADMIN`, `ROLE_CUSTOMER`) do not exist |
| `404` | `CATEGORY_NOT_FOUND` | Category Not Found | Category | Requested category ID does not exist |
| `404` | `PRODUCT_NOT_FOUND` | Product Not Found | Product | Requested product ID does not exist or has been soft-deleted (`deleted_at IS NOT NULL`) |
| `404` | `ORDER_NOT_FOUND` | Order Not Found | Order | Requested `orderNumber` does not exist or does not belong to the current user |
| `404` | `PAYMENT_NOT_FOUND` | Payment Not Found | Payment | Payment record for the given `orderNumber` does not exist |
| `409` | `EMAIL_ALREADY_EXISTS` | Email Already Exists | Auth | Registration attempted with an already registered active email |
| `409` | `TOTP_ALREADY_ENABLED` | TOTP Already Enabled | Auth / TOTP 2FA | User attempted to setup/enable 2FA when TOTP is already active |
| `409` | `CATEGORY_ALREADY_EXISTS` | Category Already Exists | Category | Category `name` or `slug` already exists |
| `409` | `PRODUCT_SKU_ALREADY_EXISTS` | Product SKU Already Exists | Product | Active product with the same `sku` already exists |
| `409` | `INSUFFICIENT_STOCK` | Insufficient Stock | Inventory | Available `stock_qty` is less than the requested reservation quantity |
| `409` | `STOCK_CONCURRENCY_CONFLICT` | Stock Concurrency Conflict | Inventory | Optimistic locking (`@Version`) conflict during concurrent admin product/stock updates |
| `409` | `IDEMPOTENCY_CONFLICT` | Idempotency Key Conflict | Checkout | Concurrent checkout with the same `X-Idempotency-Key` is still in progress or request payload differs |
| `409` | `ORDER_CANNOT_BE_CANCELLED` | Order Cannot Be Cancelled | Order | Only orders in `PENDING_PAYMENT` status can be cancelled |
| `409` | `PAYMENT_ALREADY_EXISTS` | Payment Already Exists | Payment | A payment transaction has already been created for the given `orderNumber` |
| `413` | `IMAGE_SIZE_EXCEEDED` | Image Size Exceeded | Product Image | Uploaded product image exceeds the 2 MB maximum file size limit |
| `415` | `INVALID_IMAGE_FORMAT` | Unsupported Image Format | Product Image | Uploaded file MIME type is not `image/jpeg`, `image/png`, or `image/webp` |
| `429` | `RATE_LIMIT_EXCEEDED` | Too Many Requests | Gateway | Redis `RequestRateLimiter` threshold exceeded |
| `500` | `INTERNAL_SERVER_ERROR` | Internal Server Error | General | Unexpected unhandled server error |
| `502` | `CAPTCHA_VERIFICATION_FAILED` | CAPTCHA Verification Failed | Auth / Turnstile | Failed to communicate with Cloudflare Turnstile `siteverify` API |
| `502` | `PAYMENT_PROVIDER_ERROR` | Payment Provider Error | Payment | Failed to create or cancel transaction with Midtrans Snap API |
| `503` | `SERVICE_UNAVAILABLE` | Service Unavailable | Gateway / Feign | Downstream microservice or Redis blacklist check is temporarily unavailable |
| `502` | `IMAGE_UPLOAD_FAILED` | Image Upload Failed | Product Image | Failed to upload or replace product image in Cloudflare R2 (S3) |
| `502` | `INVENTORY_RESERVATION_FAILED` | Inventory Reservation Failed | Checkout | Failed to reserve stock via `product-inventory-service` |
| `502` | `PAYMENT_GATEWAY_ERROR` | Payment Gateway Error | Payment | Midtrans Snap API returned an error or failed to create a transaction |
| `503` | `SERVICE_UNAVAILABLE` | Service Unavailable | Gateway / Resilience4j | Downstream microservice is unreachable or Resilience4j circuit breaker is open |
