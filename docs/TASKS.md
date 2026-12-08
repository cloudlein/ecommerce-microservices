# Implementation Task Checklist (Phase 1 – Phase 5) — Beginner-Friendly Guide

This document is a step-by-step guide to building the **E-Commerce Microservices** project from scratch.
Follow the tasks **in order from Phase 1 to Phase 5**, as each phase builds on the previous one.

> [!TIP]
> **Beginner Rules of Thumb:**
> 1. **Do not skip tasks.** Make sure the **"How to Verify"** section of a task passes before moving on to the next one.
> 2. **Gradle Command on Windows:** In PowerShell/CMD, use `.\gradlew.bat ...`. In Git Bash / macOS / Linux, use `./gradlew ...`.
> 3. **Companion Docs:** Keep these files handy while working:
>    - `docs/DATABASE_DESIGN.md` → SQL table schemas and database relationships.
>    - `docs/API_SPEC.md` → REST endpoints, JSON request/response formats, and error codes.
>    - `docs/ARCHITECTURE.md` → high-level architecture and folder structure.
>    - `docs/DEPENDENCIES.md` → libraries and versions used in this project.

---

## Prerequisites (Before You Start Coding)

Make sure your machine has:
1. **Java 21 (JDK 21)** — verify with: `java -version`
2. **Docker Desktop** — open it and make sure it is *Running* (verify with `docker --version` and `docker compose version`).
3. **IDE** — IntelliJ IDEA (strongly recommended for Java/Spring Boot) or VS Code with the Java Extension Pack.
4. **API Client** — Postman, Insomnia, or VS Code REST Client / Thunder Client to test endpoints.
5. **`.env` file** — Copy `env.example` to `.env` in the project root (`e:\project\ecommerce-microservices\.env`). For local development, fill in dummy values (e.g., `JWT_SECRET` with at least 32 random characters, `DB_USER=postgres`, `DB_PASSWORD=postgres`).

---

## Phase 1: Monorepo, Infrastructure, Registry & Gateway

### - [x] **Task 1.1: Initialize Gradle Multi-Project Root (Completed)**
> **Concept:** This project uses a **Monorepo** — meaning all 7 modules (1 shared library + 6 microservice apps) live in one root folder and are managed by a single Gradle setup.

- **Related Files:** `settings.gradle`, `build.gradle`, `gradle.properties`, `gradlew` / `gradlew.bat`, and each module's `build.gradle`.
- **What Is Already Configured:**
  1. Gradle Wrapper (`9.9.3`) with **Java 21** toolchain.
  2. `settings.gradle` registers all 7 modules: `common-lib`, `service-registry`, `api-gateway`, `auth-user-service`, `product-inventory-service`, `order-checkout-service`, `payment-service`.
  3. Root `build.gradle` configures Spring Boot (`4.2.0`) and Spring Cloud (`2026.0.0`) BOMs for all subprojects.
- **How to Verify:**
  Run from the project root:
  ```powershell
  .\gradlew.bat projects
  ```
  **Expected result:** All 7 subprojects are listed with `BUILD SUCCESSFUL` and zero errors.

---

### - [x] **Task 1.2: Setup Docker Compose Infrastructure (Completed)**
> **Concept:** Before writing Java services, we need supporting infrastructure: **PostgreSQL** (databases), **Redis** (caching & token store), **RabbitMQ** (async message broker), and **Loki + Promtail + Grafana** (centralized log viewing).

- **Related Files:** `docker-compose.yaml`, `infra/postgres/init-databases.sql`, `infra/loki/loki-config.yaml`, `infra/loki/promtail-config.yaml`, `infra/grafana/provisioning/...`, `env.example`.
- **What Is Already Configured:**
  1. `init-databases.sql` automatically creates 4 empty databases: `auth_db`, `product_db`, `order_db`, `payment_db`.
  2. `docker-compose.yaml` defines `postgres` (`:5432`), `redis` (`:6379`), `rabbitmq` (`:5672` & UI `:15672`), `loki` (`:3100`), `promtail`, and `grafana` (`:3000`).
- **How to Verify:**
  1. Make sure Docker Desktop is running, then run:
     ```powershell
     docker compose up -d postgres redis rabbitmq loki promtail grafana
     ```
  2. Check container status:
     ```powershell
     docker compose ps
     ```
     **Expected result:** All containers show `Up` or `healthy`.
  3. Open `http://localhost:3000` (Grafana) and `http://localhost:15672` (RabbitMQ Management UI, default login `guest` / `guest`).

---

### - [ ] **Task 1.3: Build the Shared Library (`common-lib`)**
> **Concept:** `common-lib` is a shared "toolbox". It holds classes reused across multiple microservices (standard API response wrapper, error handling, custom exceptions, and RabbitMQ event payloads) so we don't copy-paste the same code into 6 services.
>
> **Beginner Note:** `common-lib` is **not** a runnable app (`bootRun` won't work on it). It is a plain Java library (`id 'java-library'`).

- **Prerequisites:** Task 1.1 completed.
- **Target Files (inside `common-lib/src/main/java/com/app/common/`):**
  1. `common-lib/build.gradle` *(already exists, check dependencies)*
  2. `dto/ApiResponse.java` *(skeleton exists, needs completion)*
  3. `dto/ApiError.java`
  4. `dto/PageResponse.java`
  5. `exception/BusinessException.java`
  6. `exception/GlobalExceptionHandler.java`
  7. `security/JwtConstants.java`
  8. `event/PaymentResultEvent.java`

- **Step-by-Step Instructions:**
  1. **Check `common-lib/build.gradle`:** Make sure it uses `id 'java-library'` (do **not** apply `org.springframework.boot`). Add `spring-boot-starter-web` so `ProblemDetail`, `@RestControllerAdvice`, and `HttpStatus` are available:
     ```groovy
     api 'org.springframework.boot:spring-boot-starter-web'
     ```
     *(Using `api` exposes these classes to any service that depends on `common-lib`.)*
  2. **Complete `dto/ApiResponse.java`** (see JSON examples in `docs/API_SPEC.md` Section 1):
     - Use a Java `record` with generic `<T>`:
       `public record ApiResponse<T>(boolean success, String message, T data, Object meta, Instant timestamp)`
     - Add static factory methods so controllers stay clean, for example:
       - `ApiResponse.ok(T data)` → `success = true`, `message = "Success"`, `timestamp = Instant.now()`
       - `ApiResponse.ok(String message, T data)`
       - `ApiResponse.ok(T data, Object meta)` → for paginated responses.
  3. **Create `dto/PageResponse.java`:**
     - A record holding pagination metadata: `page`, `size`, `totalElements`, `totalPages`, `last`.
  4. **Create `dto/ApiError.java`:**
     - Optional record for field-level validation errors (e.g., `field`, `message`).
  5. **Create `exception/BusinessException.java`:**
     - Extends `RuntimeException`.
     - Holds `private final HttpStatus status;` and `private final String errorCode;`.
     - Add constructor `(HttpStatus status, String errorCode, String message)` (plus convenient overloads if needed).
     - **Why?** Whenever a business rule fails (e.g., "Out of stock", "Email already exists", "Invalid CAPTCHA"), a service can simply `throw new BusinessException(HttpStatus.CONFLICT, "OUT_OF_STOCK", "Insufficient stock")`.
  6. **Create `exception/GlobalExceptionHandler.java`:**
     - Annotate with `@RestControllerAdvice`.
     - Handle at least 3 exception types using RFC 9457 `ProblemDetail`:
       1. `@ExceptionHandler(BusinessException.class)` → return a `ProblemDetail` with the `status`, `message`, and `errorCode` property.
       2. `@ExceptionHandler(MethodArgumentNotValidException.class)` → catch `@Valid` DTO validation errors and return `400 Bad Request` with the failing fields.
       3. `@ExceptionHandler(Exception.class)` → fallback for unexpected errors, returning `500 Internal Server Error` (never leak stack traces to clients!).
  7. **Create `security/JwtConstants.java`:**
     - Constants shared across Gateway and services to avoid typos:
       - `HEADER_AUTHORIZATION = "Authorization"`
       - `TOKEN_PREFIX = "Bearer "`
       - `HEADER_USER_ID = "X-User-Id"`
       - `HEADER_USER_ROLES = "X-User-Roles"`
       - `CLAIM_TYPE = "type"`, `TYPE_ACCESS = "ACCESS"`, `TYPE_MFA_TEMP = "MFA_TEMP"`
  8. **Create `event/PaymentResultEvent.java`:**
     - Define the record exactly as:
       ```java
       public record PaymentResultEvent(
           String orderNumber,
           String status,
           String externalTxId,
           Instant paidAt
       ) {}
       ```

- **How to Verify:**
  Run:
  ```powershell
  .\gradlew.bat :common-lib:build
  ```
  **Expected result:** `BUILD SUCCESSFUL` with zero compilation errors.

---

### - [ ] **Task 1.4: Setup Service Discovery (`service-registry`) & API Gateway (`api-gateway`)**
> **Concept:**
> - **`service-registry` (Eureka Server, port `8761`):** Think of this as a "phonebook". Every microservice registers itself here on startup ("Hi, I am `auth-user-service`, running on port `8081`").
> - **`api-gateway` (port `8080`):** The single "front door". Frontend/Postman **only** calls port `8080`. The Gateway asks Eureka where to forward each request (e.g., `/api/v1/auth/**` → `lb://auth-user-service`).

- **Prerequisites:** Task 1.2 (Redis running in Docker) and Task 1.3 completed.
- **Target Files:**
  - `service-registry/build.gradle`
  - `service-registry/src/main/java/com/app/registry/ServiceRegistryApplication.java`
  - `service-registry/src/main/resources/application.yaml`
  - `api-gateway/build.gradle`
  - `api-gateway/src/main/java/com/app/gateway/ApiGatewayApplication.java`
  - `api-gateway/src/main/java/com/app/gateway/config/RateLimiterConfig.java` *(for Redis RateLimiter `KeyResolver`)*
  - `api-gateway/src/main/resources/application.yaml`

- **Step-by-Step Instructions:**
  1. **Setup `service-registry`:**
     - Check `service-registry/build.gradle`: ensure `org.springframework.cloud:spring-cloud-starter-netflix-eureka-server` is present.
     - Open `ServiceRegistryApplication.java` and add `@EnableEurekaServer` above the class.
     - Configure `service-registry/src/main/resources/application.yaml`:
       ```yaml
       server:
         port: 8761
       spring:
         application:
           name: service-registry
       eureka:
         client:
           register-with-eureka: false   # Eureka server doesn't register with itself
           fetch-registry: false
       ```
  2. **Setup `api-gateway`:**
     - Check `api-gateway/build.gradle`: ensure it includes:
       - `org.springframework.cloud:spring-cloud-starter-gateway-server-webflux`
       - `org.springframework.cloud:spring-cloud-starter-netflix-eureka-client`
       - `org.springframework.boot:spring-boot-starter-data-redis-reactive`
       - `implementation project(':common-lib')`
     - **Beginner Watch-out:** `api-gateway` uses **WebFlux (Reactive)**, so do **not** add `spring-boot-starter-web` (MVC) to `api-gateway`, or it will fail to start!
     - Create `RateLimiterConfig.java` with a `KeyResolver` bean (e.g., resolving by client IP) so Redis `RequestRateLimiter` knows how to bucket requests.
     - Configure `api-gateway/src/main/resources/application.yaml`:
       - Set `server.port: 8080`, `spring.application.name: api-gateway`.
       - Point `eureka.client.service-url.defaultZone: http://localhost:8761/eureka/`.
       - Configure Redis (`spring.data.redis.host: localhost`, `port: 6379`).
       - Add gateway routes using `lb://` (Eureka Load Balancer):
         - `/api/v1/auth/**` & `/api/v1/users/**` → `lb://auth-user-service`
         - `/api/v1/products/**` & `/api/v1/categories/**` → `lb://product-inventory-service`
         - `/api/v1/orders/**` → `lb://order-checkout-service`
         - `/api/v1/payments/**` → `lb://payment-service`
       - Attach `RequestRateLimiter` filter to sensitive routes (like `/api/v1/auth/**`).

- **How to Verify:**
  1. In **Terminal 1**, start `service-registry` first:
     ```powershell
     .\gradlew.bat :service-registry:bootRun
     ```
     Wait until you see `Started ServiceRegistryApplication`.
  2. In **Terminal 2**, start `api-gateway`:
     ```powershell
     .\gradlew.bat :api-gateway:bootRun
     ```
  3. Open `http://localhost:8761` in your browser.
  4. **Expected result:** Under **Instances currently registered with Eureka**, `API-GATEWAY` appears with status `UP`.

---

## Phase 2: Auth, Role, JWT, TOTP & Cloudflare Turnstile (`auth-user-service`)

> **Phase 2 Big Picture:** We are building user registration, login protected by anti-bot verification (Cloudflare Turnstile), 2-Factor Authentication (TOTP / Google Authenticator), JWT issuance, and request-level JWT enforcement at `api-gateway`.

### - [ ] **Task 2.1: Flyway Migration, Entities & Repositories**
> **Concept:**
> - **Flyway:** Automatically creates database tables from versioned SQL files (`V1__...sql`). We never create tables manually in pgAdmin/DBeaver.
> - **Entity:** A Java class mapped to a database table (1 row = 1 Entity object).
> - **Repository:** A Spring Data JPA interface that gives us `save`, `findByEmail`, etc. without writing boilerplate SQL.

- **Prerequisites:** PostgreSQL running in Docker (`auth_db` already exists).
- **Target Files:**
  - `auth-user-service/build.gradle` *(ensure `spring-boot-starter-data-jpa`, `postgresql`, `flyway-core`, `flyway-database-postgresql`, `project(':common-lib')`)*
  - `auth-user-service/src/main/resources/application.yaml`
  - `auth-user-service/src/main/resources/db/migration/V1__init_auth.sql`
  - `auth-user-service/src/main/java/com/app/auth/entity/RoleEntity.java`
  - `auth-user-service/src/main/java/com/app/auth/entity/UserEntity.java`
  - `auth-user-service/src/main/java/com/app/auth/repository/RoleRepository.java`
  - `auth-user-service/src/main/java/com/app/auth/repository/UserRepository.java`

- **Step-by-Step Instructions:**
  1. **Create `V1__init_auth.sql`:** Open `docs/DATABASE_DESIGN.md` Section **1. `auth_db`**, copy the SQL for `roles`, `users`, `user_roles` (and seed roles `ROLE_USER`, `ROLE_ADMIN`) into `auth-user-service/src/main/resources/db/migration/V1__init_auth.sql`.
     *(Note: Flyway requires a **double underscore** `V1__`, not a single one.)*
  2. **Configure `application.yaml`:**
     - `server.port: 8081`, `spring.application.name: auth-user-service`.
     - Point datasource to `jdbc:postgresql://localhost:5432/auth_db`.
     - Set `spring.jpa.hibernate.ddl-auto: validate` (Flyway creates the tables; Hibernate only validates that your Entities match).
     - Register with Eureka (`http://localhost:8761/eureka/`).
  3. **Create `RoleEntity.java` & `UserEntity.java`:**
     - Match column names and types to `V1__init_auth.sql` (e.g., `UUID` primary key with `@GeneratedValue(strategy = GenerationType.UUID)`).
     - In `UserEntity`, map `@ManyToMany(fetch = FetchType.EAGER)` to `RoleEntity` via `@JoinTable(name = "user_roles", ...)`.
  4. **Create `RoleRepository` & `UserRepository`:**
     - `RoleRepository extends JpaRepository<RoleEntity, UUID>` with `Optional<RoleEntity> findByName(String name);`.
     - `UserRepository extends JpaRepository<UserEntity, UUID>` with `Optional<UserEntity> findByEmail(String email);` and `boolean existsByEmail(String email);`.

- **How to Verify:**
  Run:
  ```powershell
  .\gradlew.bat :auth-user-service:bootRun
  ```
  **Expected result:** Service starts with no Flyway or Hibernate validation errors. Check tables in `auth_db`:
  ```powershell
  docker exec -it $(docker compose ps -q postgres) psql -U postgres -d auth_db -c "\dt"
  ```
  You should see `flyway_schema_history`, `roles`, `users`, and `user_roles`.

---

### - [ ] **Task 2.2: Cloudflare Turnstile Verification (Anti-Bot)**
> **Concept:** Cloudflare Turnstile works like a modern CAPTCHA. The frontend sends a `turnstileToken` on register/login, and our backend asks Cloudflare's API if the token came from a real human.

- **Target Files (in `auth-user-service/src/main/java/com/app/auth/`):**
  - `config/TurnstileProperties.java`
  - `config/TurnstileClientConfig.java`
  - `service/TurnstileService.java`
  - `service/TurnstileServiceImpl.java`

- **Step-by-Step Instructions:**
  1. **`TurnstileProperties.java`:** Use `@ConfigurationProperties(prefix = "app.turnstile")` for `secretKey`, `verifyUrl` (`https://challenges.cloudflare.com/turnstile/v0/siteverify`), and `enabled` (boolean — super handy to set `false` during local Postman testing!).
  2. **`TurnstileClientConfig.java`:** Define a `@Bean RestClient turnstileRestClient()` (modern Spring Boot uses `RestClient` instead of `RestTemplate`).
  3. **`TurnstileService` & `TurnstileServiceImpl`:**
     - Implement `void validateOrThrow(String token, String remoteIp)`.
     - If `!properties.enabled()`, return immediately.
     - POST `secret`, `response`, and `remoteip` to Cloudflare's `siteverify` URL.
     - If response is null or `success == false`, throw `new BusinessException(HttpStatus.BAD_REQUEST, "INVALID_CAPTCHA", "Invalid CAPTCHA token")`.

- **How to Verify:**
  Write a unit test `TurnstileServiceTest.java` in `src/test/java/com/app/auth/service/` using `MockRestServiceServer` (to mock Cloudflare returning `{"success": true}` and `{"success": false}` offline). Run:
  ```powershell
  .\gradlew.bat :auth-user-service:test --tests "*TurnstileServiceTest"
  ```
  **Expected result:** All tests pass (`BUILD SUCCESSFUL`).

---

### - [ ] **Task 2.3: JWT Service & Redis Refresh/Blacklist Store**
> **Concept:**
> - **Access Token (JWT, 15 min):** Short-lived "ID card" sent on every API request.
> - **MFA_TEMP Token (JWT, 5 min):** Temporary token issued right after password check when 2FA is enabled. It **must not** be accepted for normal shopping APIs!
> - **Refresh Token (Redis, 7 days):** Used to get a fresh Access Token without logging in again.
> - **Token Blacklist (Redis):** When a user logs out, their active Access Token's `jti` is stored in Redis until it naturally expires.

- **Target Files (in `auth-user-service/src/main/java/com/app/auth/`):**
  - `service/JwtService.java` & `service/JwtServiceImpl.java`
  - `service/RedisTokenService.java`

- **Step-by-Step Instructions:**
  1. Ensure `jjwt` (`0.13.0`) (`jjwt-api`, `jjwt-impl`, `jjwt-jackson`) is in `auth-user-service/build.gradle`.
  2. **In `JwtServiceImpl`:**
     - Build signing key with `Keys.hmacShaKeyFor(...)` from `app.jwt.secret`.
     - `generateAccessToken(UserEntity user)` → `subject` = `userId`, `id` (`jti`) = `UUID.randomUUID()`, `roles` claim, `type = "ACCESS"`, 15-minute expiry.
     - `generateMfaTempToken(UUID userId)` → `subject` = `userId`, `type = "MFA_TEMP"`, 5-minute expiry.
     - `Claims parseToken(String token)` to validate signature and extract claims.
  3. **In `RedisTokenService`:**
     - Inject `StringRedisTemplate`.
     - `saveRefreshToken(String rawToken, UUID userId, Duration ttl)` → SHA-256 hash the token, store under `refresh_token:{tokenHash}` with 7-day TTL.
     - `getUserIdByRefreshToken(String rawToken)` & `deleteRefreshToken(String rawToken)`.
     - `blacklistJwt(String jti, Duration remainingTtl)` → store `jwt_blacklist:{jti}` with remaining token TTL.
     - `isBlacklisted(String jti)` → return `Boolean.TRUE.equals(redisTemplate.hasKey("jwt_blacklist:" + jti))`.

- **How to Verify:**
  Write `JwtServiceTest.java` to verify:
  1. Access token generation & parsing (`userId`, `roles`, `type == "ACCESS"`).
  2. `MFA_TEMP` token generation & `type == "MFA_TEMP"` claim check.
  Run: `.\gradlew.bat :auth-user-service:test --tests "*JwtServiceTest"`.

---

### - [ ] **Task 2.4: TOTP 2FA Engine, Auth & User Management Endpoints**
> **Concept:** Here we wire everything into REST endpoints (`/register`, `/login`, Google Authenticator 2FA, `/logout`, `/refresh`, and user/role management).

- **Target Files (in `auth-user-service/src/main/java/com/app/auth/`):**
  - `config/SecurityConfig.java` *(configure `BCryptPasswordEncoder` bean and permit requests since Gateway handles JWT validation)*
  - `service/TotpService.java` & `service/TotpServiceImpl.java`
  - `service/AuthService.java` & `service/AuthServiceImpl.java`
  - `dto/*` *(records: `RegisterRequest`, `LoginRequest`, `AuthResponse`, `TotpVerifyRequest`, `TotpSetupResponse`, `UserResponse`, `UpdateRolesRequest`)*
  - `controller/AuthController.java`
  - `controller/UserController.java`

- **Step-by-Step Instructions:**
  1. **`TotpServiceImpl` (`com.eatthepath:java-otp` + `QRGen`):**
     - `generateSecret()`: generate random Base32 secret.
     - `generateQrDataUri(String email, String secret)`: build `otpauth://totp/EcommerceApp:{email}?secret={secret}&issuer=EcommerceApp` and render it as a Base64 PNG Data URI using QRGen.
     - `verifyCode(String secret, String code)`: validate the 6-digit code against current time (±1 30s window tolerance).
  2. **`AuthController` (`/api/v1/auth/...` — see full contract in `docs/API_SPEC.md`):**
     - `POST /register`: validate Turnstile → check unique email → hash password with BCrypt → assign `ROLE_USER` → save user.
     - `POST /login`: validate Turnstile → verify email & password → if `totpEnabled == true`, return `mfaRequired = true` + `MFA_TEMP` token; otherwise return Access + Refresh tokens.
     - `POST /totp/verify`: accept `mfaToken` + 6-digit code → verify token has `type == "MFA_TEMP"` → verify TOTP code → issue Access + Refresh tokens.
     - `POST /totp/setup`, `POST /totp/enable`, `POST /totp/disable`: read `X-User-Id` header (injected by Gateway) to generate/enable/disable TOTP.
     - `POST /refresh`: exchange valid Refresh token for a new Access token.
     - `POST /logout`: blacklist Access token `jti` in Redis and delete Refresh token.
  3. **`UserController` (`/api/v1/users/...`):**
     - `GET /api/v1/users/me`: return current user profile via `X-User-Id`.
     - `GET /api/v1/users`: `ROLE_ADMIN` only (check `X-User-Roles`).
     - `PATCH /api/v1/users/{id}/roles`: `ROLE_ADMIN` only, update user roles.

- **How to Verify:**
  1. Start `service-registry`, `api-gateway`, and `auth-user-service`.
  2. Test `/register` and `/login` in Postman via `http://localhost:8080/api/v1/auth/...`.
  3. Call `POST /api/v1/auth/totp/setup`, scan the QR code with **Google Authenticator** on your phone, enable it via `/totp/enable`, and test logging in with 2FA.

---

### - [ ] **Task 2.5: Gateway JWT Authentication Filter**
> **Concept:** Now we put a "Security Guard" inside `api-gateway`. Every incoming request on port `8080` (except public routes) is validated here once, so downstream services only need to trust the `X-User-Id` and `X-User-Roles` headers.

- **Target Files:**
  - `api-gateway/src/main/java/com/app/gateway/filter/JwtAuthGatewayFilter.java`
  - `api-gateway/src/main/java/com/app/gateway/config/GatewaySecurityConfig.java`

- **Step-by-Step Instructions:**
  1. Add `jjwt` (`0.13.0`) to `api-gateway/build.gradle`.
  2. In `JwtAuthGatewayFilter` (implements `GlobalFilter, Ordered`):
     - **Block `/internal/**`:** If path starts with `/internal/`, immediately reject with `403 Forbidden` (internal endpoints are for service-to-service calls only).
     - **Whitelist public paths:** Allow without a token:
       - `/api/v1/auth/register`, `/api/v1/auth/login`, `/api/v1/auth/refresh`, `/api/v1/auth/totp/verify`
       - `GET /api/v1/products/**`, `GET /api/v1/categories/**`
       - `POST /api/v1/payments/webhook`
     - **Validate JWT:** Read `Authorization: Bearer <token>`. Missing/invalid → `401 Unauthorized`.
     - **Reject `MFA_TEMP`:** If claim `type` is not `"ACCESS"` → `401 Unauthorized`.
     - **Check Redis Blacklist (Reactive):** Check `jwt_blacklist:{jti}` using `ReactiveStringRedisTemplate`. If present → `401 Unauthorized`.
     - **Inject Headers:** Mutate the request to set `X-User-Id` and `X-User-Roles` before forwarding.
     - *(Security Tip: Strip any incoming `X-User-Id` / `X-User-Roles` headers sent by the client first so nobody can spoof another user!)*

- **How to Verify:**
  1. Call `GET http://localhost:8080/api/v1/users/me` **without** a token → `401`.
  2. Call with a valid Access Token → `200`.
  3. Call `POST /api/v1/auth/logout`, then retry `GET /api/v1/users/me` with the same token → `401` (blocked by Redis blacklist).

---

## Phase 3: Product, Stock & Image Upload (`product-inventory-service`)

### - [ ] **Task 3.1: Flyway Migration, Entities & Repositories**
> **Concept:** Manages categories, products, and inventory stock. We add `@Version` on `ProductEntity` for **Optimistic Locking** — preventing two buyers from claiming the last item in stock at the exact same millisecond without locking the whole database table.

- **Target Files:**
  - `product-inventory-service/src/main/resources/application.yaml` *(port `8082`, DB `product_db`, Eureka client, Redis)*
  - `product-inventory-service/src/main/resources/db/migration/V1__init_product.sql` *(copy from `docs/DATABASE_DESIGN.md` Section 2)*
  - `product-inventory-service/src/main/java/com/app/product/entity/`: `CategoryEntity.java`, `ProductEntity.java` (must include `@Version private Long version;`), `StockMovementEntity.java`
  - `product-inventory-service/src/main/java/com/app/product/repository/`: `CategoryRepository.java`, `ProductRepository.java`, `StockMovementRepository.java`

- **How to Verify:**
  Run `.\gradlew.bat :product-inventory-service:bootRun` and confirm `categories`, `products`, and `stock_movements` tables are created in `product_db`.

---

### - [ ] **Task 3.2: Product & Category CRUD + Redis Caching**
> **Concept:** Products are read often and updated rarely. With **Redis Cache (`@Cacheable`)**, repeated reads for the same product are served straight from Redis RAM without hitting PostgreSQL. When a product is updated or deleted, `@CacheEvict` clears the stale cache.

- **Target Files:**
  - `config/RedisCacheConfig.java` *(enable `@EnableCaching` & configure JSON serializer + TTL, e.g., 10 minutes)*
  - `controller/CategoryController.java` (`/api/v1/categories`)
  - `controller/ProductController.java` (`/api/v1/products`)
  - `service/ProductServiceImpl.java` & `CategoryServiceImpl.java`

- **Step-by-Step Instructions:**
  1. Implement paginated `GET /api/v1/products` (`Pageable`) with optional filters (`categoryId`, `search`).
  2. Annotate `getProductById(UUID id)` with `@Cacheable(value = "products", key = "#id")`.
  3. Annotate `updateProduct(...)` and `deleteProduct(...)` with `@CacheEvict(value = "products", key = "#id")`.
  4. Protect `POST`, `PUT`, `DELETE` endpoints so only `ROLE_ADMIN` can call them (check `X-User-Roles`).

- **How to Verify:**
  Temporarily set `spring.jpa.show-sql: true` in `application.yaml`. Call `GET http://localhost:8080/api/v1/products/{id}` **twice** in Postman.
  **Expected result:** The `SELECT ... FROM products` SQL query appears in the console only on the first call, not on the second.

---

### - [ ] **Task 3.3: Product Image Upload (Cloudflare R2 / S3)**
> **Concept:** Never store uploaded images inside a container's local disk (they vanish on restart/redeploy). We upload them to Object Storage (Cloudflare R2, which is S3-compatible).

- **Target Files:**
  - `config/R2StorageProperties.java` (`endpoint`, `accessKey`, `secretKey`, `bucket`, `publicBaseUrl`)
  - `config/S3Config.java` *(creates `S3Client` bean pointing to R2 endpoint with `pathStyleAccessEnabled(true)`)*
  - `service/ImageStorageService.java`
  - Add `uploadImage` endpoint to `ProductController.java` (`POST /api/v1/products/{id}/image`, `consumes = MediaType.MULTIPART_FORM_DATA_VALUE`)

- **Step-by-Step Instructions:**
  1. Validate the file: max size 2 MB (`2 * 1024 * 1024`) and MIME type must be `image/jpeg`, `image/png`, or `image/webp`. Throw `BusinessException(400)` otherwise.
  2. Generate object key: `products/{productId}/{uuid}.{ext}`.
  3. Upload using `s3Client.putObject(...)`.
  4. Update `image_key` and `image_url` on the product and evict its cache.

- **How to Verify:**
  In Postman, send `POST http://localhost:8080/api/v1/products/{id}/image` using `form-data` with key `file` (`< 2MB` image) and an Admin token.
  **Expected result:** `200 OK` with the new `imageUrl`. *(If you don't have an R2 account yet, you can test against a local MinIO container or mock S3 in tests.)*

---

### - [ ] **Task 3.4: Internal Stock Reserve & Release (`@Version` Optimistic Locking)**
> **Concept:** `/internal/inventory/reserve` and `/release` are called internally by `order-checkout-service` during checkout or order cancellation.

- **Target Files:**
  - `controller/InternalInventoryController.java`
  - `service/InventoryServiceImpl.java`

- **Step-by-Step Instructions:**
  1. **Reserve Stock (`POST /internal/inventory/reserve`):**
     - Accept a list of `(productId, quantity)` items and `orderNumber`.
     - **Sort items by `productId`** before updating (prevents database deadlocks when two concurrent orders buy the same products in reverse order).
     - Inside `@Transactional`: check `stockQty >= quantity`. If insufficient, throw `BusinessException(HttpStatus.CONFLICT, "OUT_OF_STOCK", ...)`.
     - Deduct `stockQty` and insert a row in `stock_movements` (`type = "RESERVE"`).
     - Catch `OptimisticLockingFailureException` and **retry up to 3 times**.
  2. **Release Stock (`POST /internal/inventory/release`):**
     - Restore `stockQty` and record `stock_movements` (`type = "RELEASE"`).

- **How to Verify:**
  Write a JUnit test `InventoryConcurrencyTest.java`: create a product with `stockQty = 5`, then launch 10 concurrent threads (`ExecutorService` + `CountDownLatch`) each reserving 1 unit.
  **Expected result:** Exactly 5 threads succeed (`200`), 5 fail (`409 Conflict`), and final `stockQty` in DB is `0` (never negative!).

---

## Phase 4: Checkout, Midtrans Payment & RabbitMQ Saga (`order-checkout-service` & `payment-service`)

> **Phase 4 Big Picture (The Saga Flow):**
> 1. User clicks Checkout (`order-checkout-service`).
> 2. Order reserves stock from `product-inventory-service` (via OpenFeign).
> 3. Order requests a payment link from `payment-service` (Midtrans Snap).
> 4. If Step 3 fails, Order releases the stock from Step 2 (**Compensating Action**).
> 5. When the user pays, Midtrans sends a Webhook to `payment-service` → `payment-service` broadcasts `PaymentResultEvent` via **RabbitMQ** → `order-checkout-service` & `product-inventory-service` react to it asynchronously.

### - [ ] **Task 4.1: Flyway Migrations & Entities (`order` & `payment`)**
- **Target Files:**
  - `order-checkout-service`: `application.yaml` (`:8083`, `order_db`), `V1__init_order.sql`, `OrderEntity.java`, `OrderItemEntity.java`, `OrderRepository.java`.
  - `payment-service`: `application.yaml` (`:8084`, `payment_db`), `V1__init_payment.sql`, `PaymentEntity.java`, `PaymentRepository.java`.
- **Steps:** Copy SQL from `docs/DATABASE_DESIGN.md` Sections 3 & 4, then create matching Entities and Repositories.
- **How to Verify:** Boot both services (`:order-checkout-service:bootRun` and `:payment-service:bootRun`) and verify `orders`, `order_items`, and `payments` tables exist.

---

### - [ ] **Task 4.2: OpenFeign Clients & Resilience4j (`order-checkout-service`)**
> **Concept:** **OpenFeign** lets you call another microservice's HTTP API like a normal Java interface method. **Resilience4j** acts as a circuit breaker + timeout guard so a slow `payment-service` doesn't freeze `order-checkout-service`.

- **Target Files:**
  - `OrderCheckoutServiceApplication.java` *(add `@EnableFeignClients` and `@EnableScheduling`)*
  - `client/InventoryClient.java` (`@FeignClient(name = "product-inventory-service")`)
  - `client/PaymentClient.java` (`@FeignClient(name = "payment-service")`)
  - `order-checkout-service/src/main/resources/application.yaml` *(Resilience4j timeouts & circuit breaker config)*

- **How to Verify:**
  Ensure `feign-micrometer` is in `order-checkout-service/build.gradle`. When `order-checkout-service` calls `InventoryClient`, verify that the exact same `traceId` appears in both services' logs.

---

### - [ ] **Task 4.3: Idempotent Checkout Flow**
> **Concept:** **Idempotency** ensures that if a user accidentally double-clicks "Checkout" (or a mobile app retries on a flaky network), the server creates **only 1 order** and deducts stock only once, using the `X-Idempotency-Key` header (a unique UUID from the client).

- **Target Files:**
  - `controller/OrderController.java` (`POST /api/v1/orders/checkout`, `GET /api/v1/orders`, `GET /api/v1/orders/{orderNumber}`)
  - `service/OrderServiceImpl.java`

- **Step-by-Step Instructions:**
  1. Read `X-Idempotency-Key` and `X-User-Id` headers.
  2. Check `orderRepository.findByIdempotencyKey(key)`: if found, return the existing order immediately (`200 OK`) without calling stock or payment again.
  3. Otherwise:
     - Call `InventoryClient.reserve(...)`.
     - Save `OrderEntity` with status `PENDING_PAYMENT`.
     - Call `PaymentClient.createPayment(...)` inside a `try-catch`.
     - **Compensating Action:** If `PaymentClient` fails, in the `catch` block call `InventoryClient.release(...)` to restore stock, mark order `CANCELLED`, and rethrow the error.

- **How to Verify:**
  Send `POST http://localhost:8080/api/v1/orders/checkout` twice with the exact same `X-Idempotency-Key`.
  **Expected result:** Only **1 row** is created in `orders`, and stock is deducted only once.

---

### - [ ] **Task 4.4: Midtrans Snap Integration & Idempotent Webhook (`payment-service`)**
> **Concept:** `payment-service` requests a `snap_token` and `redirect_url` from Midtrans Sandbox, and exposes a webhook endpoint to receive payment status updates from Midtrans.

- **Target Files:**
  - `config/MidtransProperties.java` (`serverKey`, sandbox `baseUrl`, `isProduction`)
  - `client/MidtransClient.java` *(uses `RestClient` with Basic Auth `Base64(serverKey + ":")`)*
  - `config/RabbitMqConfig.java` *(declares `TopicExchange`, Queues for order & inventory, Bindings, and `Jackson2JsonMessageConverter`)*
  - `controller/InternalPaymentController.java` (`POST /internal/payments`)
  - `controller/PaymentController.java` (`POST /api/v1/payments/webhook`)
  - `service/PaymentServiceImpl.java`

- **Step-by-Step Instructions:**
  1. **Create Payment (`/internal/payments`):** Call Midtrans Snap `/snap/v1/transactions`, save `snapToken` & `redirectUrl` in `payments` (`status = PENDING`).
  2. **Midtrans Webhook (`/api/v1/payments/webhook`):**
     - **Verify Signature (Critical!):** Compute SHA-512 of `order_id + status_code + gross_amount + serverKey` and compare it to `signature_key` in the payload. Reject mismatches (`403` / `400`).
     - **Webhook Idempotency:** If the payment status in DB is already final (`PAID` / `FAILED` / `EXPIRED`), return `200 OK` immediately without re-publishing events.
     - Update DB status (`settlement`/`capture` → `PAID`, `deny`/`cancel` → `FAILED`, `expire` → `EXPIRED`).
     - Publish `PaymentResultEvent` to RabbitMQ Exchange.

- **How to Verify:**
  Simulate a Midtrans webhook POST from Postman to `POST http://localhost:8080/api/v1/payments/webhook` with a valid SHA-512 `signature_key`.
  **Expected result:** Payment status updates in `payment_db` and the event appears in RabbitMQ (`http://localhost:15672`).

---

### - [ ] **Task 4.5: RabbitMQ Event Consumers & Stale Order Expiration**
> **Concept:** Once `payment-service` publishes `PaymentResultEvent`, `order-checkout-service` and `product-inventory-service` react asynchronously. A `@Scheduled` cleanup job also expires unpaid orders after a timeout.

- **Target Files:**
  - `order-checkout-service`: `messaging/OrderPaymentListener.java`, `job/OrderExpirationJob.java`
  - `product-inventory-service`: `messaging/InventoryPaymentListener.java`

- **Step-by-Step Instructions:**
  1. **`OrderPaymentListener` (`@RabbitListener`):**
     - If `event.status()` is `"PAID"` → update order status to `PAID`.
     - If `"FAILED"` or `"EXPIRED"` → update order status to `CANCELLED`.
     - *(Keep it idempotent: if the order is already `PAID` or `CANCELLED`, ignore duplicate events.)*
  2. **`InventoryPaymentListener` (`@RabbitListener`):**
     - If `"FAILED"` or `"EXPIRED"` → call `inventoryService.release(...)` to restore product stock.
  3. **`OrderExpirationJob` (`@Scheduled(fixedRate = 60000)`):**
     - Query `PENDING_PAYMENT` orders where `expiresAt < Instant.now()`.
     - Mark them `EXPIRED`/`CANCELLED` and call `InventoryClient.release(...)` to free reserved stock.

- **How to Verify:**
  1. Place an order via `/checkout` (stock decreases).
  2. Trigger a `FAILED` webhook to `payment-service`.
  3. **Expected result:** Order status becomes `CANCELLED`, and `stock_qty` is restored to its original count.

---

## Phase 5: Logging, Tracing, Swagger UI, Cloudflare Tunnel & Native Experiment

### - [ ] **Task 5.1: Structured JSON Logging, Micrometer Tracing & Swagger UI**
> **Concept:** In microservices, one user action can cross 4 services. **Structured JSON Logging** + **Micrometer Tracing** stamps every log line with the same `traceId` so you can follow a request from start to finish.

- **Target Files:** `application.yaml` across all 6 services, `common-lib/.../logging/MdcUserFilter.java` (recommended).
- **Step-by-Step Instructions:**
  1. Add to each service's `application.yaml`:
     ```yaml
     logging:
       structured:
         format:
           console: logstash
     management:
       tracing:
         sampling:
           probability: 1.0
     ```
  2. In `common-lib`, create `MdcUserFilter` (`OncePerRequestFilter`) that reads `X-User-Id` into `MDC.put("userId", userId)` (and calls `MDC.clear()` in `finally`) so `userId` appears in JSON logs.
  3. *(Optional)* Add `springdoc-openapi-starter-webflux-ui` on `api-gateway` for aggregated Swagger UI.

- **How to Verify:**
  Inspect console output or `docker compose logs`: every log line should be valid JSON containing `"traceId"`, `"spanId"`, `"level"`, and `"logger_name"`.

---

### - [ ] **Task 5.2: Grafana + Loki Log Dashboard**
- **Step-by-Step Instructions:**
  1. Open Grafana (`http://localhost:3000`) → **Explore** → select the pre-provisioned **Loki** datasource (from Task 1.2).
  2. View logs across services:
     `{compose_project="ecommerce-microservices", container=~".*-service.*"}`
  3. Trace a single checkout request across services:
     `{compose_project="ecommerce-microservices"} | json | traceId="<paste-traceId-here>"`
  4. Filter all error logs:
     `{compose_project="ecommerce-microservices"} | json | level="ERROR"`

- **How to Verify:**
  Trigger `POST /api/v1/orders/checkout`, copy its `traceId` from the logs, and run the `traceId` LogQL query in Grafana Explore.
  **Expected result:** Logs from `api-gateway`, `order-checkout-service`, `product-inventory-service`, and `payment-service` appear together in sequence.

---

### - [ ] **Task 5.3: Cloudflare Tunnel (`cloudflared`)**
> **Concept:** To let Midtrans's real servers on the internet send webhooks to `localhost:8080` on your laptop, we expose a temporary public HTTPS URL using `cloudflared`.

- **Step-by-Step Instructions:**
  1. Install `cloudflared` on your machine.
  2. Run:
     ```powershell
     cloudflared tunnel --url http://localhost:8080
     ```
  3. Copy the generated `https://....trycloudflare.com` URL.
  4. Paste `<TUNNEL_URL>/api/v1/payments/webhook` into Midtrans Sandbox Dashboard → Settings → Payment Notification URL.

- **How to Verify:**
  Open `<TUNNEL_URL>/api/v1/products` from Postman or your phone's browser. It should respond identically to `http://localhost:8080/api/v1/products`.

---

### - [ ] **Task 5.4: (Optional Experiment) GraalVM Native Image**
> **Concept:** Compiles a Java service into a native machine binary for sub-second startup and lower memory usage.

- **Step-by-Step Instructions:**
  `org.graalvm.buildtools.native` (`1.1.18`) is already configured in `product-inventory-service/build.gradle`. With Docker Desktop running, execute:
  ```powershell
  .\gradlew.bat :product-inventory-service:bootBuildImage -Pbp.native=true
  ```
- **How to Verify:**
  The Docker image build completes without errors (note: this takes several minutes and significant RAM) and can be started with `docker run`.
