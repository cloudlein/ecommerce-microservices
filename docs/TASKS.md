# Implementation Task Checklist (Phase 1 – Phase 5)

Follow these tasks **in order from Phase 1 to Phase 5**. Each task includes the exact files to create, step-by-step requirements, and how to verify it works before moving on.

---

## Phase 1: Monorepo, Infrastructure, Registry & Gateway

- [x] **Task 1.1: Initialize Gradle Multi-Project Root (Groovy DSL)**
  - **Target Files**: `settings.gradle`, `build.gradle`, `gradle.properties`, `gradlew`, module `build.gradle` files
  - **Step-by-Step Requirements**:
    1. Initialize Gradle wrapper (Gradle 9.9.3) with Java 21 toolchain.
    2. In `settings.gradle`, set `rootProject.name = 'ecommerce-microservices'` and `include(...)` all 7 modules (`common-lib`, `service-registry`, `api-gateway`, `auth-user-service`, `product-inventory-service`, `order-checkout-service`, `payment-service`).
    3. In root `build.gradle`, configure `subprojects` with Java 21 toolchain, Spring Boot (`4.2.0`) + Spring Cloud (`2026.0.0`) BOMs, and JUnit Platform; configure `gradle.properties` for parallel/cached builds.
    4. Configure module `build.gradle` dependencies (`jjwt` `0.13.0`, `java-otp` `1.0.0`, `QRGen` `3.0.1`, `awsSdkS3` `2.60.0`, `mapstruct` `1.6.3`, `feign-micrometer` `13.19`).
  - **Verify**: Run `./gradlew projects` and confirm all 7 subprojects are listed with zero errors.

- [x] **Task 1.2: Setup Docker Compose Infrastructure (Postgres, Redis, RabbitMQ, Grafana Loki)**
  - **Target Files**: `docker-compose.yaml`, `infra/postgres/init-databases.sql`, `infra/loki/loki-config.yaml`, `infra/loki/promtail-config.yaml`, `infra/grafana/provisioning/datasources/loki.yaml`, `infra/grafana/provisioning/dashboards/dashboards.yaml`, `env.example`
  - **Step-by-Step Requirements**:
    1. `infra/postgres/init-databases.sql`: `CREATE DATABASE auth_db;`, `CREATE DATABASE product_db;`, `CREATE DATABASE order_db;`, `CREATE DATABASE payment_db;`.
    2. `docker-compose.yaml`: Defined `postgres` (`postgres:17-alpine`, `:5432`, mounts `init-databases.sql`), `redis` (`:6379`), `rabbitmq` (`:5672` & `:15672`), `loki` (`:3100`), `promtail` (mounts `/var/run/docker.sock`), and `grafana` (`:3000`, mounts `./infra/grafana/provisioning`), with `healthcheck` on `postgres`/`redis`/`rabbitmq` and a `/actuator/health` `healthcheck` template for Spring Boot services when containerized.
    3. `infra/loki/loki-config.yaml`: Configured schema `v13` (`tsdb` store) with `allow_structured_metadata: true`.
    4. `infra/loki/promtail-config.yaml`: Configured `docker_sd_configs` to scrape container logs and `json` pipeline stage to parse Spring Boot `logstash` fields (`level`, `logger_name`, `traceId`, `spanId`, `userId`).
    5. `infra/grafana/provisioning/datasources/loki.yaml` & `dashboards/dashboards.yaml`: Auto-provisioned Loki datasource (`http://loki:3100`) as default and dashboard file provider.
    6. `env.example`: Documented required env vars (`DB_USER`, `DB_PASSWORD`, `JWT_SECRET`, `CF_TURNSTILE_SECRET`, `MIDTRANS_SERVER_KEY`, `R2_ENDPOINT`, `R2_ACCESS_KEY`, `R2_SECRET_KEY`).
  - **Verify**: Run `docker compose up -d postgres redis rabbitmq loki promtail grafana` and check `docker compose ps` shows all healthy/up, plus Grafana (`http://localhost:3000`) shows the Loki datasource pre-configured.

- [ ] **Task 1.3: Build Shared Library (`common-lib`)**
  - **Target Files**: `common-lib/build.gradle`, `ApiResponse.java`, `ApiError.java`, `PageResponse.java`, `BusinessException.java`, `GlobalExceptionHandler.java`, `JwtConstants.java`, `PaymentResultEvent.java`
  - **Step-by-Step Requirements**:
    1. Use `id 'java-library'` in `common-lib/build.gradle` (do **not** apply `org.springframework.boot` plugin).
    2. Create `ApiResponse<T>` record and RFC 9457 `ProblemDetail` error handling in `@RestControllerAdvice GlobalExceptionHandler`.
    3. Create `BusinessException extends RuntimeException` holding `HttpStatus status` and `String errorCode`.
    4. Create `public record PaymentResultEvent(String orderNumber, String status, String externalTxId, Instant paidAt)` for RabbitMQ messaging.
  - **Verify**: Run `./gradlew :common-lib:build`.

- [ ] **Task 1.4: Setup Service Discovery (`service-registry`) & API Gateway (`api-gateway`)**
  - **Target Files**: `service-registry/build.gradle`, `ServiceRegistryApplication.java`, `service-registry/src/main/resources/application.yaml`, `api-gateway/build.gradle`, `ApiGatewayApplication.java`, `api-gateway/src/main/resources/application.yaml`
  - **Step-by-Step Requirements**:
    1. In `service-registry`: `spring-cloud-starter-netflix-eureka-server` is configured; annotate `ServiceRegistryApplication` with `@EnableEurekaServer` and set `server.port: 8761` in `application.yaml`.
    2. In `api-gateway`: `spring-cloud-starter-gateway-server-webflux`, `spring-cloud-starter-netflix-eureka-client`, and `spring-boot-starter-data-redis-reactive` are configured.
    3. Configure gateway routes using `lb://<service-name>` and Redis `RequestRateLimiter` in `api-gateway/src/main/resources/application.yaml`.
  - **Verify**: Start `service-registry` and `api-gateway` and confirm `API-GATEWAY` appears at `http://localhost:8761`.

---

## Phase 2: Auth, Role, JWT, TOTP & Cloudflare Turnstile (`auth-user-service`)

- [ ] **Task 2.1: Flyway Migration, Entities & Repositories**
  - **Target Files**: `auth-user-service/src/main/resources/db/migration/V1__init_auth.sql`, `UserEntity.java`, `RoleEntity.java`, `UserRepository.java`, `RoleRepository.java`
  - **Step-by-Step Requirements**:
    1. Copy `V1__init_auth.sql` from `DATABASE_DESIGN.md` (refresh tokens live in Redis, not Postgres).
    2. Map `UserEntity` (`@ManyToMany` with `RoleEntity` via `user_roles` join table).
  - **Verify**: Run `./gradlew :auth-user-service:bootRun` and confirm Flyway creates `roles`, `users`, `user_roles` in `auth_db`.

- [ ] **Task 2.2: Cloudflare Turnstile Verification**
  - **Target Files**: `TurnstileProperties.java`, `TurnstileClientConfig.java`, `TurnstileService.java`, `TurnstileServiceImpl.java`
  - **Step-by-Step Requirements**:
    1. Implement `validateOrThrow(String token, String remoteIp)` using Spring `RestClient` POSTing to `https://challenges.cloudflare.com/turnstile/v0/siteverify`.
    2. If `success == false`, throw `BusinessException(HttpStatus.BAD_REQUEST, "Invalid CAPTCHA token")`.
  - **Verify**: Unit test `TurnstileServiceImpl` with `MockRestServiceServer`.

- [ ] **Task 2.3: JWT Service & Redis Refresh/Blacklist Store**
  - **Target Files**: `JwtService.java`, `JwtServiceImpl.java`, `RedisTokenService.java`
  - **Step-by-Step Requirements**:
    1. `JwtService`: Issue Access (`type: "ACCESS"`, 15 min) and `MFA_TEMP` (`type: "MFA_TEMP"`, 5 min) tokens.
    2. `RedisTokenService`: Store `refresh_token:{tokenHash}` (TTL 7 days) and `jwt_blacklist:{jti}` (remaining TTL on logout).
  - **Verify**: Unit test token generation, claim parsing, and `MFA_TEMP` claim check.

- [ ] **Task 2.4: TOTP 2FA Engine, Auth & User Management Endpoints**
  - **Target Files**: `TotpService.java`, `TotpServiceImpl.java`, `AuthService.java`, `AuthServiceImpl.java`, `AuthController.java`, `UserController.java`, DTO records
  - **Step-by-Step Requirements**:
    1. `TotpService` (`com.eatthepath:java-otp` + `QRGen`): `generateSecret()`, `generateQrDataUri()`, `verifyCode()`.
    2. `AuthController`: `/register`, `/login`, `/totp/verify`, `/totp/setup`, `/totp/enable`, `/totp/disable`, `/logout`, `/refresh`.
    3. `UserController`: `GET /api/v1/users/me`, `GET /api/v1/users` (`ROLE_ADMIN`), `PATCH /api/v1/users/{id}/roles` (`ROLE_ADMIN`).
  - **Verify**: Test full flow in Postman via `http://localhost:8080/api/v1/auth/...` using Google Authenticator.

- [ ] **Task 2.5: Gateway JWT Authentication Filter**
  - **Target Files**: `api-gateway/.../JwtAuthGatewayFilter.java`, `GatewaySecurityConfig.java`
  - **Step-by-Step Requirements**:
    1. Whitelist public paths (`/api/v1/auth/register`, `/login`, `/refresh`, `/totp/verify`, `GET /api/v1/products/**`, `GET /api/v1/categories/**`, `POST /api/v1/payments/webhook`).
    2. Validate JWT signature, reject `MFA_TEMP` tokens, check `jwt_blacklist:{jti}` in Redis, inject `X-User-Id` and `X-User-Roles` headers, and block `/internal/**` (`403`).
  - **Verify**: Call `GET /api/v1/users/me` without token → `401`; with valid token → `200`; after logout → `401`.

---

## Phase 3: Product, Stock & Image Upload (`product-inventory-service`)

- [ ] **Task 3.1: Flyway Migration, Entities & Repositories**
  - **Target Files**: `V1__init_product.sql`, `CategoryEntity.java`, `ProductEntity.java`, `StockMovementEntity.java`, Repositories
  - **Step-by-Step Requirements**: Copy `V1__init_product.sql` and annotate `ProductEntity.version` with `@Version`.
  - **Verify**: Run `./gradlew :product-inventory-service:bootRun` and verify tables in `product_db`.

- [ ] **Task 3.2: Product & Category CRUD + Redis Caching**
  - **Target Files**: `CategoryController.java`, `ProductController.java`, `ProductServiceImpl.java`
  - **Step-by-Step Requirements**: Paginated `GET /api/v1/products`, `@Cacheable` on product detail, `@CacheEvict` on update/delete, `ROLE_ADMIN` guard on write endpoints.
  - **Verify**: Fetch `GET /api/v1/products/{id}` twice and observe SQL query only runs once.

- [ ] **Task 3.3: Product Image Upload (Cloudflare R2 / S3)**
  - **Target Files**: `R2StorageProperties.java`, `S3Config.java`, `ImageStorageService.java`, `ProductController.uploadImage(...)`
  - **Step-by-Step Requirements**: Configure AWS S3 SDK pointing to Cloudflare R2; validate MIME type (`jpeg/png/webp`) and max 2 MB; upload under `products/{productId}/{uuid}.{ext}` and update `image_url` + `image_key`.
  - **Verify**: Upload an image via Postman `form-data` on `POST /api/v1/products/{id}/image`.

- [ ] **Task 3.4: Internal Stock Reserve & Release (`@Version` Optimistic Locking)**
  - **Target Files**: `InternalInventoryController.java`, `InventoryServiceImpl.java`
  - **Step-by-Step Requirements**: Deduct stock inside `@Transactional` (sorted by `productId`), retry up to 3 times on `OptimisticLockingFailureException`, record `stock_movements`, return `409 Conflict` when insufficient.
  - **Verify**: Concurrent JUnit test (10 threads reserving 1 item when stock = 5 → 5 succeed, 5 return `409`).

---

## Phase 4: Checkout, Midtrans Payment & RabbitMQ Saga (`order-checkout-service` & `payment-service`)

- [ ] **Task 4.1: Flyway Migrations & Entities**
  - **Target Files**: `V1__init_order.sql`, `V1__init_payment.sql`, `OrderEntity.java`, `OrderItemEntity.java`, `PaymentEntity.java`
  - **Verify**: Boot both services and verify `orders`, `order_items`, and `payments` tables.

- [ ] **Task 4.2: OpenFeign Clients & Resilience4j (`order-checkout-service`)**
  - **Target Files**: `InventoryClient.java`, `PaymentClient.java`, `order-checkout-service/src/main/resources/application.yaml`
  - **Step-by-Step Requirements**: `@EnableFeignClients`, `feign-micrometer` for `traceId` propagation, and Resilience4j timeouts/circuit breaker.
  - **Verify**: Confirm `traceId` propagates from `order-checkout-service` to `product-inventory-service`.

- [ ] **Task 4.3: Idempotent Checkout Flow**
  - **Target Files**: `OrderController.java`, `OrderServiceImpl.java`
  - **Step-by-Step Requirements**: Enforce `X-Idempotency-Key`, reserve stock via `InventoryClient`, create payment via `PaymentClient`, compensate by calling `InventoryClient.release(...)` if payment creation fails.
  - **Verify**: Call checkout twice with the same `X-Idempotency-Key` → only 1 order created.

- [ ] **Task 4.4: Midtrans Snap Integration & Idempotent Webhook (`payment-service`)**
  - **Target Files**: `MidtransProperties.java`, `MidtransClient.java`, `PaymentServiceImpl.java`, `PaymentController.java`, `RabbitMqConfig.java`
  - **Step-by-Step Requirements**: Call Midtrans Snap API, verify SHA-512 `signature_key` on webhook, enforce idempotency, publish `PaymentResultEvent` to RabbitMQ.
  - **Verify**: Simulate Midtrans webhook POST and confirm event arrives in RabbitMQ.

- [ ] **Task 4.5: RabbitMQ Event Consumers & Stale Order Expiration**
  - **Target Files**: `OrderPaymentListener.java`, `InventoryPaymentListener.java`, `OrderExpirationJob.java`
  - **Step-by-Step Requirements**: Update Order status (`PAID` / `CANCELLED`), release stock on `FAILED` / `EXPIRED`, and add `@Scheduled` cleanup for stale `PENDING_PAYMENT` orders.
  - **Verify**: Trigger `FAILED` webhook → order becomes `CANCELLED` and `stock_qty` is restored.

---

## Phase 5: Logging, Tracing, Swagger UI, Cloudflare Tunnel & Native Experiment

- [ ] **Task 5.1: Structured JSON Logging, Micrometer Tracing & Swagger UI**
  - **Target Files**: `application.yaml` across all 6 services
  - **Step-by-Step Requirements**: Enable `logging.structured.format.console: logstash`, `management.tracing.sampling.probability: 1.0`, `MdcUserFilter`, SLF4J Fluent API (`addKeyValue`), and optional `springdoc-openapi-starter-webflux-ui` on `api-gateway`.
  - **Verify**: Confirm `docker compose logs` outputs valid JSON with `traceId` and `spanId`.

- [ ] **Task 5.2: Grafana + Loki Log Dashboard**
  - **Target Files**: `infra/grafana/provisioning/dashboards/microservices-logs.json` *(optional pre-built dashboard)*
  - **Step-by-Step Requirements**:
    1. Open Grafana (`http://localhost:3000`) → **Explore** → select pre-provisioned **Loki** datasource.
    2. Verify log streams per service: `{compose_project="ecommerce-microservices", container=~".*-service.*"}`.
    3. Trace a single request across services using JSON log parsing: `{compose_project="ecommerce-microservices"} | json | traceId="<traceId>"`.
    4. Filter error logs across all services: `{compose_project="ecommerce-microservices"} | json | level="ERROR"`.
  - **Verify**: Trigger `POST /api/v1/orders/checkout`, copy `traceId` from the JSON response, run the LogQL `traceId` query in Grafana Explore, and confirm logs from `api-gateway`, `order-checkout-service`, `product-inventory-service`, and `payment-service` appear in sequence.

- [ ] **Task 5.3: Cloudflare Tunnel (`cloudflared`)**
  - **Step-by-Step Requirements**: Run `cloudflared tunnel --url http://localhost:8080` and test HTTPS access from Postman/mobile.

- [ ] **Task 5.4: (Optional Experiment) GraalVM Native Image**
  - **Step-by-Step Requirements**: `org.graalvm.buildtools.native` (`1.1.18`) is already configured in `product-inventory-service/build.gradle`; run `./gradlew :product-inventory-service:bootBuildImage -Pbp.native=true` (or add selectively to `api-gateway` as well) to build and verify a native image.
