# Implementation Task Checklist (Phase 1 – Phase 5) — Beginner-Friendly Guide (v2, reviewed & corrected)

This document is a step-by-step guide to building the **E-Commerce Microservices** project from scratch.
Follow the tasks **in order**, as each phase builds on the previous one.

> [!TIP]
> **Beginner Rules of Thumb:**
> 1. **Do not skip tasks.** Make sure the **"How to Verify"** section of a task passes before moving on.
> 2. **Gradle on Windows:** PowerShell/CMD → `.\gradlew.bat ...`. Git Bash / macOS / Linux → `./gradlew ...`.
> 3. **Companion docs:**
>    - `docs/DATABASE_DESIGN.md` → SQL schemas (**source of truth for column names, types and statuses**).
>    - `docs/API_SPEC.md` → endpoints, JSON formats, **error codes catalog** (use those exact `errorCode` values).
>    - `docs/ARCHITECTURE.md` → architecture / folder structure.
>    - `docs/DEPENDENCIES.md` → libraries and BOM/starter versions used in this project (synced with `build.gradle`).

---

## 0. Global Conventions (READ FIRST — these fix inconsistencies of the old guide)

| Topic | Decision (use everywhere) | Why |
| :--- | :--- | :--- |
| **IDs** | `Long` / `BIGINT GENERATED ALWAYS AS IDENTITY` → `@GeneratedValue(strategy = GenerationType.IDENTITY)`. **Not UUID.** | `DATABASE_DESIGN.md` uses `BIGINT`. UUID entities would fail Hibernate `validate`. |
| **Roles** | `ROLE_CUSTOMER` (default on register) and `ROLE_ADMIN`. **Not `ROLE_USER`.** | Seeded in `V1__init_auth.sql` and referenced in `API_SPEC.md`. |
| **Payment/Order statuses** | Payment: `PENDING`, `PAID`, `FAILED`, `EXPIRED`. Order: `CREATING`, `PENDING_PAYMENT`, `PAID`, `CANCELLED`, `EXPIRED`. | `PaymentResultEvent.status` is `PAID/FAILED/EXPIRED`. Old guide mixed `SETTLEMENT` and `PAID`. |
| **Money** | `BigDecimal` in Java, `NUMERIC(15,2)` in DB. Never `double`. | Rounding bugs. |
| **Who frees stock?** | **Only `order-checkout-service`** calls `POST /internal/inventory/release`. `product-inventory-service` does **not** consume RabbitMQ. | The old guide had 3 places releasing stock → stock restored twice. |
| **Idempotent stock ops** | `reserve`/`release` are keyed by `orderNumber` and stored in `stock_movements` (unique index). Calling twice never changes stock twice. | Retries/duplicates are normal in distributed systems. |
| **Trust model** | Only the Gateway validates JWT. Services trust `X-User-Id` / `X-User-Roles`. **Gateway strips these headers from clients**, and `/internal/**` additionally requires `X-Internal-Token`. | Prevents spoofing if someone hits port 8081–8084 directly. |
| **Config / secrets** | Read from environment (`${JWT_SECRET}` etc.). Spring does **not** read `.env` automatically — see Task 1.2 step 3. | `bootRun` otherwise fails with "Could not resolve placeholder". |
| **Ports** | registry `8761`, gateway `8080`, auth `8081`, product `8082`, order `8083`, payment `8084`. | |
| **Startup order** | Docker infra → `service-registry` → business services → `api-gateway`. | Gateway/Feign need Eureka. |
| **Error format** | RFC 9457 `ProblemDetail` + extra props `errorCode`, `timestamp`, `traceId`, `errors[]` (see `API_SPEC.md` §1 & §3). | One consistent contract. |

> [!IMPORTANT]
> **Spring Boot 4 / Spring Cloud 2026 notes** (the repo already uses these in `build.gradle`):
> starters are modular (`spring-boot-starter-webmvc`, `-rabbitmq`, `-flyway`, `-*-test`), and Jackson 3 is the default.
> If a class name from this guide does not exist (e.g. `JacksonJsonMessageConverter`), check the Spring Boot 4 / Spring AMQP 4 docs for the renamed equivalent.
> Never add old names such as `spring-boot-starter-web`, `spring-boot-starter-amqp` or `flyway-core` alone.

---

## Prerequisites (Before You Start Coding)

1. **Java 21 (JDK 21)** — `java -version`
2. **Docker Desktop** *Running* — `docker --version`, `docker compose version`
3. **IDE** — IntelliJ IDEA (recommended) or VS Code + Java Extension Pack.
4. **API Client** — Postman / Insomnia / Thunder Client.
5. **`.env`** — copy `env.example` → `.env` in the project root and fill **every** key (see Task 1.2).

---

## Phase 1: Monorepo, Infrastructure, Common Library, Registry & Gateway

### - [x] **Task 1.1: Initialize Gradle Multi-Project Root (Completed)**
> **Concept:** A **Monorepo**: 1 shared library + 6 apps in one Gradle build.

- **Already configured:** Gradle Wrapper `9.9.3`, Java 21 toolchain, `settings.gradle` with 7 modules, Spring Boot `4.2.0` + Spring Cloud `2026.0.0` BOMs.
- **How to Verify:**
  ```powershell
  .\gradlew.bat projects
  ```
  **Expected:** 7 subprojects listed, `BUILD SUCCESSFUL`.
- **If it fails to resolve versions:** confirm those exact versions exist (Maven Central / Spring Cloud compatibility table) and fix `build.gradle` before continuing — every later task depends on it.

---

### - [x] **Task 1.2: Setup Docker Compose Infrastructure (Completed — plus 3 follow-ups below)**
> **Concept:** PostgreSQL, Redis, RabbitMQ, Loki, Promtail, Grafana via Docker.

- **Verify (already done):**
  ```powershell
  docker compose up -d postgres redis rabbitmq loki promtail grafana
  docker compose ps
  ```
  Grafana `http://localhost:3000`, RabbitMQ UI `http://localhost:15672` (guest/guest).

- **Follow-up A — complete `env.example` / `.env`.** Add the missing keys (Spring needs all of them):
  ```properties
  DB_USER=shop
  DB_PASSWORD=shop
  JWT_SECRET=change-me-to-at-least-32-random-characters-1234
  INTERNAL_TOKEN=change-me-internal-service-token
  TOTP_ENC_KEY=<base64 of 32 random bytes>
  TURNSTILE_ENABLED=false
  CF_TURNSTILE_SECRET=1x0000000000000000000000000000000AA
  MIDTRANS_SERVER_KEY=SB-Mid-server-xxxx
  R2_ENDPOINT=
  R2_ACCESS_KEY=
  R2_SECRET_KEY=
  R2_BUCKET=
  R2_PUBLIC_BASE_URL=
  ```
  Generate `TOTP_ENC_KEY` in PowerShell:
  ```powershell
  [Convert]::ToBase64String((1..32 | % { Get-Random -Maximum 256 }) -as [byte[]])
  ```
  *(`1x000…AA` is Cloudflare's official always-pass Turnstile **test** secret — use it locally.)*
  **Never commit `.env`** (check it is in `.gitignore`). These credentials are for **local only**.

- **Follow-up B — make Spring read `.env`.** Docker Compose reads `.env`, but `bootRun` does **not**. Add this at the top of **every** service's `application.yaml` (Gradle runs `bootRun` with the *module folder* as working dir, hence `../`):
  ```yaml
  spring:
    config:
      import: optional:file:../.env[.properties]
  ```
  Now `${JWT_SECRET}` etc. resolve. (Alternative: IntelliJ "EnvFile" plugin or setting env vars manually.)

- **Follow-up C — Promtail cannot see host processes.** Services run with `bootRun` **on your host**, but Promtail only scrapes **Docker containers**. Fixed in Task 5.2 (file-based log shipping). Nothing to do now.

---

### - [ ] **Task 1.3: Build the Shared Library (`common-lib`)**
> **Concept:** A shared "toolbox" (response wrapper, error handling, exceptions, event payloads, helpers) reused by all services. It is a plain `java-library`, **not** runnable.
>
> **Critical design rule:** `common-lib` is used by **both** the MVC services and the **WebFlux** gateway. Therefore it must **NOT** expose `spring-boot-starter-web` (Tomcat/MVC) — that would break the gateway ("Spring MVC found on classpath, which is incompatible with Spring Cloud Gateway"). Servlet-only classes are registered through **auto-configuration** that only activates in servlet apps. This also fixes a second bug: services scan `com.app.auth`, `com.app.product`… so a `@RestControllerAdvice` in `com.app.common` would **never be picked up** by `@ComponentScan`.

- **Prerequisites:** Task 1.1.
- **Target Files (`common-lib/src/main/java/com/app/common/`):**
  1. `common-lib/build.gradle` *(rewrite)*
  2. `dto/ApiResponse.java`, `dto/PageResponse.java`, `dto/ApiError.java`
  3. `exception/BusinessException.java`
  4. `web/GlobalExceptionHandler.java`
  5. `web/CurrentUser.java`
  6. `web/MdcUserFilter.java`
  7. `web/InternalTokenFilter.java`
  8. `config/CommonWebAutoConfiguration.java`
  9. `security/JwtConstants.java`
  10. `event/PaymentResultEvent.java`
  11. `src/main/resources/META-INF/spring/org.springframework.boot.autoconfigure.AutoConfiguration.imports`
  12. `src/test/java/com/app/common/dto/ApiResponseTest.java`

- **Step-by-Step Instructions:**
  1. **`common-lib/build.gradle`:**
     ```groovy
     plugins { id 'java-library' }   // do NOT apply org.springframework.boot

     dependencies {
         api 'org.springframework:spring-web'                  // HttpStatus, ProblemDetail, @RestControllerAdvice (no Tomcat!)
         api 'org.slf4j:slf4j-api'                             // MDC
         compileOnly 'org.springframework.boot:spring-boot-autoconfigure'
         compileOnly 'jakarta.servlet:jakarta.servlet-api'     // servlet-only classes (loaded only in MVC apps)
         compileOnly 'jakarta.validation:jakarta.validation-api'
         compileOnly 'org.projectlombok:lombok'
         annotationProcessor 'org.projectlombok:lombok'
         testImplementation 'org.springframework.boot:spring-boot-starter-test'
         testRuntimeOnly 'org.junit.platform:junit-platform-launcher'
     }
     ```
     *(Versions come from the Boot BOM in the root `build.gradle`.)*
  2. **`ApiResponse<T>`** (matches `API_SPEC.md` §1):
     `public record ApiResponse<T>(boolean success, String message, T data, Object meta, Instant timestamp, String traceId)`
     - Factories: `ok(T data)`, `ok(String message, T data)`, `ok(T data, Object meta)`.
     - `traceId` = `MDC.get("traceId")` (filled automatically by Micrometer Tracing; may be `null` before Task 1.5).
  3. **`PageResponse`**: record `(int page, int size, long totalElements, int totalPages, boolean hasNext)` + `static PageResponse from(org.springframework.data.domain.Page<?>)` is **not allowed here** (common-lib has no Spring Data) — build it with a plain constructor in each service instead.
     **`ApiError`**: record `(String field, String message)`.
  4. **`BusinessException extends RuntimeException`** with `HttpStatus status`, `String errorCode`. Constructor `(HttpStatus, String errorCode, String message)`. Use only the codes in `API_SPEC.md` §3, e.g. `new BusinessException(HttpStatus.CONFLICT, "INSUFFICIENT_STOCK", "…")`.
  5. **`GlobalExceptionHandler`** (`@RestControllerAdvice`, **no** `@Component` scan reliance — registered in step 8). Return RFC 9457 `ProblemDetail` with properties `errorCode`, `timestamp`, `traceId`, plus `instance` = request URI. Handle at least:
     1. `BusinessException` → its status + `errorCode`.
     2. `MethodArgumentNotValidException` and `ConstraintViolationException` → `400` + `errorCode=VALIDATION_ERROR` + `errors:[{field,message}]`.
     3. `HttpMessageNotReadableException` → `400 MALFORMED_REQUEST`.
     4. `MaxUploadSizeExceededException` → `413 IMAGE_SIZE_EXCEEDED`.
     5. `OptimisticLockingFailureException` → `409 STOCK_CONCURRENCY_CONFLICT`.
     6. `Exception` (fallback) → `500 INTERNAL_SERVER_ERROR`, generic message, **log the stack trace server-side, never return it**.
  6. **`CurrentUser`** (helper to avoid copy-paste in controllers): `static CurrentUser from(HttpServletRequest r)` reads `X-User-Id` (parse `Long`; missing → `BusinessException(401, "UNAUTHORIZED")`) and `X-User-Roles` (comma-separated). Methods: `Long id()`, `boolean isAdmin()`, `void requireAdmin()` (throws `403 FORBIDDEN`).
  7. **`MdcUserFilter`** (`OncePerRequestFilter`): `MDC.put("userId", header)`; `MDC.remove("userId")` in `finally`. **`InternalTokenFilter`** (`OncePerRequestFilter`): for paths starting with `/internal/`, require header `X-Internal-Token` equal to `app.internal.token` (compare with `MessageDigest.isEqual`); otherwise `403 INTERNAL_ROUTE_BLOCKED` as `application/problem+json`.
  8. **`CommonWebAutoConfiguration`:**
     ```java
     @AutoConfiguration
     @ConditionalOnWebApplication(type = ConditionalOnWebApplication.Type.SERVLET)
     public class CommonWebAutoConfiguration {
         @Bean GlobalExceptionHandler globalExceptionHandler() { return new GlobalExceptionHandler(); }
         @Bean MdcUserFilter mdcUserFilter() { return new MdcUserFilter(); }
         @Bean @ConditionalOnProperty("app.internal.token")
         InternalTokenFilter internalTokenFilter(@Value("${app.internal.token}") String token) { return new InternalTokenFilter(token); }
     }
     ```
     Register it: create the `.imports` file containing one line: `com.app.common.config.CommonWebAutoConfiguration`.
  9. **`JwtConstants`:** `HEADER_AUTHORIZATION="Authorization"`, `TOKEN_PREFIX="Bearer "`, `HEADER_USER_ID="X-User-Id"`, `HEADER_USER_ROLES="X-User-Roles"`, `HEADER_INTERNAL_TOKEN="X-Internal-Token"`, `CLAIM_TYPE="type"`, `CLAIM_ROLES="roles"`, `TYPE_ACCESS="ACCESS"`, `TYPE_MFA_TEMP="MFA_TEMP"`.
  10. **`PaymentResultEvent`:**
      ```java
      public record PaymentResultEvent(String orderNumber, String status /* PAID|FAILED|EXPIRED */,
                                       String externalTxId, Instant paidAt) {}
      ```
  11. **Test:** `ApiResponseTest` — `ApiResponse.ok("x")` has `success=true`, non-null `timestamp`.

- **How to Verify:**
  ```powershell
  .\gradlew.bat :common-lib:build
  ```
  **Expected:** `BUILD SUCCESSFUL`. Also run `.\gradlew.bat :common-lib:dependencies --configuration compileClasspath` and confirm there is **no** `spring-boot-starter-web` / `tomcat-embed-core`.

---

### - [ ] **Task 1.4: Service Discovery (`service-registry`) & API Gateway (`api-gateway`)**
> **Concept:** `service-registry` (Eureka, `8761`) is the "phonebook"; `api-gateway` (`8080`) is the only public entrance and routes with `lb://service-name`.

- **Prerequisites:** Task 1.2 (Redis up) and Task 1.3.
- **Target Files:** `service-registry/.../ServiceRegistryApplication.java`, `service-registry/src/main/resources/application.yaml`, `api-gateway/.../config/RateLimiterConfig.java`, `api-gateway/src/main/resources/application.yaml`.

- **Step-by-Step Instructions:**
  1. **`service-registry`:** add `@EnableEurekaServer`. `application.yaml`:
     ```yaml
     spring:
       config: { import: "optional:file:../.env[.properties]" }
       application: { name: service-registry }
     server: { port: 8761 }
     eureka:
       client: { register-with-eureka: false, fetch-registry: false }
       server: { enable-self-preservation: false }   # local dev only: removes dead instances quickly
     ```
  2. **`api-gateway`** (WebFlux): ensure deps `spring-cloud-starter-gateway-server-webflux`, `spring-cloud-starter-netflix-eureka-client`, `spring-boot-starter-data-redis-reactive`, `project(':common-lib')` (already there). **Never add `spring-boot-starter-webmvc`.**
  3. **Rate limiter:** `RateLimiterConfig` with `KeyResolver`: use the first value of `CF-Connecting-IP` if present (when behind Cloudflare Tunnel), otherwise `exchange.getRequest().getRemoteAddress()`. Define **two** `RedisRateLimiter` beans: `defaultLimiter` (e.g. 20 req/s, burst 40) and `authLimiter` (e.g. 5 req/s, burst 10).
     > ⚠ `CF-Connecting-IP` is client-controlled when **not** behind Cloudflare; it's fine locally, but only trust it in the tunnel setup (Task 5.3).
  4. **`application.yaml` (gateway):**
     ```yaml
     server: { port: 8080 }
     spring:
       config: { import: "optional:file:../.env[.properties]" }
       application: { name: api-gateway }
       data: { redis: { host: localhost, port: 6379 } }
       cloud:
         gateway:
           server:
             webflux:        # property prefix in Spring Cloud 2025+; if routes are ignored, check the docs for your version
               routes:
                 - id: auth
                   uri: lb://auth-user-service
                   predicates: [ "Path=/api/v1/auth/**,/api/v1/users/**" ]
                   filters:
                     - name: RequestRateLimiter
                       args: { redis-rate-limiter.replenishRate: 5, redis-rate-limiter.burstCapacity: 10, key-resolver: "#{@ipKeyResolver}" }
                 - { id: product, uri: "lb://product-inventory-service", predicates: [ "Path=/api/v1/products/**,/api/v1/categories/**" ] }
                 - { id: order,   uri: "lb://order-checkout-service",   predicates: [ "Path=/api/v1/orders/**" ] }
                 - { id: payment, uri: "lb://payment-service",          predicates: [ "Path=/api/v1/payments/**" ] }
     eureka:
       client: { service-url: { defaultZone: "http://localhost:8761/eureka/" } }
       instance: { prefer-ip-address: true }
     ```
     > Do **not** create any route for `/internal/**`. (The JWT filter in Task 2.5 also blocks it explicitly.)
     > Note: `RequestRateLimiter` args can also be wired in Java (`RouteLocatorBuilder`) if the YAML property prefix differs in your version.
  5. **Every service** (also later ones) must add `eureka.instance.prefer-ip-address: true` — otherwise Windows hostnames sometimes fail to resolve through `lb://`.
  6. *(Optional)* CORS for a browser frontend: configure `spring.cloud.gateway.server.webflux.globalcors`.

- **How to Verify:**
  1. Terminal 1: `.\gradlew.bat :service-registry:bootRun` → wait for `Started ServiceRegistryApplication`.
  2. Terminal 2: `.\gradlew.bat :api-gateway:bootRun`.
  3. Open `http://localhost:8761` → **`API-GATEWAY` = `UP`**.
  4. `curl http://localhost:8080/api/v1/products` → `503` (no product service yet) **not** a stack-trace/500 — proves routing works.

---

### - [ ] **Task 1.5: Structured Logging & Tracing Baseline (moved here from Phase 5)**
> **Concept:** Tracing is needed from Phase 4 on (Feign calls). Setting it up now means every later task can be debugged by `traceId`.

- **Apply to all 6 services' `application.yaml`:**
  ```yaml
  management:
    tracing:
      sampling: { probability: 1.0 }
  logging:
    file:
      name: ../logs/${spring.application.name}.log     # shared ./logs folder (used by Promtail in Task 5.2)
    structured:
      format:
        file: logstash                                  # JSON in the file …
        # console: logstash   # <- enable only if you want JSON on the console too (hard to read locally)
  ```
  Add `logs/` to `.gitignore`. Keep the **console** human-readable while developing.
- `micrometer-tracing-bridge-brave` + `micrometer-observation` are already in the `build.gradle` files. `MdcUserFilter` (Task 1.3) already adds `userId`.
- **How to Verify:** start any service, hit an actuator endpoint, then:
  ```powershell
  Get-Content ..\logs\api-gateway.log -Tail 3
  ```
  Each line is JSON with `@timestamp`, `level`, `logger_name`; request-scoped lines also contain `traceId` and `spanId`.

---

## Phase 2: Auth, Role, JWT, TOTP & Cloudflare Turnstile (`auth-user-service`)

> **Big Picture:** registration/login protected by Turnstile, optional 2FA (TOTP), JWT issued by `auth-user-service` and **enforced at the Gateway**.

### - [ ] **Task 2.1: Flyway Migration, Entities & Repositories**
> **Concept:** Flyway creates tables from `V1__…sql`; Hibernate only **validates** them.

- **Prerequisites:** PostgreSQL running (`auth_db` exists).
- **Target Files (under `auth-user-service/`):** `build.gradle`, `src/main/resources/application.yaml`, `db/migration/V1__init_auth.sql`, `entity/RoleEntity.java`, `entity/UserEntity.java`, `repository/RoleRepository.java`, `repository/UserRepository.java`.

- **Steps:**
  1. **`build.gradle` fix:** replace `spring-boot-starter-session-data-redis` with **`spring-boot-starter-data-redis`**. (Spring Session would try to store HTTP sessions in Redis; we are stateless and only need `StringRedisTemplate`.) Do the same in `product-inventory-service`.
  2. **`V1__init_auth.sql`:** copy `DATABASE_DESIGN.md` §1 as-is (**`BIGINT` identity ids**, `ROLE_CUSTOMER`, `ROLE_ADMIN`). Double underscore in `V1__`.
  3. **`application.yaml`:**
     ```yaml
     server: { port: 8081 }
     spring:
       config: { import: "optional:file:../.env[.properties]" }
       application: { name: auth-user-service }
       datasource:
         url: jdbc:postgresql://localhost:5432/auth_db
         username: ${DB_USER}
         password: ${DB_PASSWORD}
       jpa:
         hibernate: { ddl-auto: validate }
         open-in-view: false
       data: { redis: { host: localhost, port: 6379 } }
     eureka:
       client: { service-url: { defaultZone: "http://localhost:8761/eureka/" } }
       instance: { prefer-ip-address: true }
     app:
       jwt: { secret: ${JWT_SECRET} }
       internal: { token: ${INTERNAL_TOKEN} }
       totp: { encryption-key: ${TOTP_ENC_KEY} }
       turnstile: { enabled: ${TURNSTILE_ENABLED:true}, secret-key: ${CF_TURNSTILE_SECRET:}, verify-url: "https://challenges.cloudflare.com/turnstile/v0/siteverify" }
     ```
  4. **Entities:** map every column in the SQL (`full_name`, `is_totp_enabled` → field `totpEnabled`, `totp_secret`, `is_active` → `active`, `created_at`, `updated_at`, `deleted_at`). `Long id` + `GenerationType.IDENTITY`. Use `Instant` for `TIMESTAMPTZ`. `UserEntity.roles` = `@ManyToMany(fetch = EAGER)` + `@JoinTable(name = "user_roles", …)`. Use `Set<RoleEntity>`.
  5. **Repositories:** `RoleRepository extends JpaRepository<RoleEntity, Long>` → `Optional<RoleEntity> findByName(String)`. `UserRepository extends JpaRepository<UserEntity, Long>` → `Optional<UserEntity> findByEmailAndDeletedAtIsNull(String)`, `boolean existsByEmailAndDeletedAtIsNull(String)` (soft-deleted users must not block/allow login).

- **How to Verify:**
  ```powershell
  .\gradlew.bat :auth-user-service:bootRun
  docker exec shop-postgres psql -U shop -d auth_db -c "\dt"
  ```
  **Expected:** service starts, no Flyway/Hibernate validation errors; tables `flyway_schema_history`, `roles`, `users`, `user_roles` exist; `SELECT name FROM roles` → `ROLE_CUSTOMER`, `ROLE_ADMIN`; service is `UP` in Eureka.

---

### - [ ] **Task 2.2: Cloudflare Turnstile Verification (Anti-Bot)**
> **Concept:** Frontend sends `turnstileToken`; backend asks Cloudflare if it is valid.

- **Target Files (`com.app.auth`):** `config/TurnstileProperties.java`, `config/TurnstileClientConfig.java`, `service/TurnstileService.java`, `service/TurnstileServiceImpl.java`.
- **Steps:**
  1. `TurnstileProperties`: `@ConfigurationProperties("app.turnstile")` record `(boolean enabled, String secretKey, String verifyUrl)`; annotate with `@Validated` and fail **at startup** when `enabled=true` and `secretKey` is blank (so production can never silently run without a secret). Register with `@EnableConfigurationProperties` or `@ConfigurationPropertiesScan`.
  2. `TurnstileClientConfig`: `@Bean RestClient turnstileRestClient(RestClient.Builder builder)` — **inject the builder** (needed so tests can bind `MockRestServiceServer`). Set connect/read timeouts (e.g. 3s / 5s).
  3. `TurnstileServiceImpl.validateOrThrow(String token, String remoteIp)`:
     - `enabled == false` → return. *(Only for local; keep `TURNSTILE_ENABLED=true` default in any shared/prod config.)*
     - token blank → `400 INVALID_CAPTCHA`.
     - POST form-data (`secret`, `response`, `remoteip`) to `verifyUrl`.
     - Cloudflare says `success=false` → `400 INVALID_CAPTCHA`.
     - Network/5xx/timeout (`RestClientException`) → `502 CAPTCHA_VERIFICATION_FAILED` (see `API_SPEC.md`).
- **How to Verify:** `TurnstileServiceTest` (`@RestClientTest` or manual `MockRestServiceServer.bindTo(builder)`) with cases: success, `success=false`, blank token, server error → 502, `enabled=false` → no HTTP call.
  ```powershell
  .\gradlew.bat :auth-user-service:test --tests "*TurnstileServiceTest"
  ```

---

### - [ ] **Task 2.3: JWT Service & Redis Refresh/Blacklist Store**
> **Concept:** Access JWT (15 min), `MFA_TEMP` JWT (5 min, only usable on `/totp/verify`), opaque Refresh token in Redis (7 days, **rotated** on every use), blacklist by `jti` on logout.

- **Target Files:** `service/JwtService(.Impl).java`, `service/RedisTokenService.java`.
- **Steps:**
  1. `JwtServiceImpl`: key = `Keys.hmacShaKeyFor(secret.getBytes(UTF_8))` — **fail at startup if the secret is < 32 bytes**. Same secret is used by the Gateway.
     - `generateAccessToken(UserEntity)`: `sub = userId` (string), `jti`, claim `roles` (list of names), `type=ACCESS`, `iat`, `exp = +15m`.
     - `generateMfaTempToken(Long userId)`: `type=MFA_TEMP`, `exp = +5m`, **has a `jti`** so it can be made one-time-use.
     - `Claims parseToken(String)` — wrap `ExpiredJwtException` → `401 TOKEN_EXPIRED`; other `JwtException` → `401 UNAUTHORIZED` (and `401 INVALID_MFA_TEMP_TOKEN` where the caller expects an MFA token).
  2. `RedisTokenService` (`StringRedisTemplate`) — key design from `DATABASE_DESIGN.md` §1:
     - `createRefreshToken(Long userId)`: generate 32 random bytes (`SecureRandom`) → Base64URL; store `refresh_token:{sha256(token)}` → `userId` (TTL 7d) **and** add hash to set `user_refresh:{userId}`. Return the raw token.
     - `consumeRefreshToken(String raw)`: look up, **delete it (rotation)**, return `Optional<Long>`.
     - `revokeAllForUser(Long userId)`: delete all hashes in `user_refresh:{userId}` (used when disabling 2FA / changing roles/password).
     - `blacklistJwt(String jti, Duration remaining)` (ignore if ≤ 0) → `jwt_blacklist:{jti}`.
     - `markMfaTokenUsed(String jti)` → `setIfAbsent("mfa_used:"+jti, "1", 5m)`; returns `false` if already used.
     - `incrementFailedTotp(Long userId)` / `resetFailedTotp` with TTL 5 min (used in Task 2.4 for lockout).
- **How to Verify:** `JwtServiceTest` (access: `userId`, `roles`, `type=ACCESS`; MFA: `type=MFA_TEMP`; expired token → exception; tampered token → exception) and `RedisTokenServiceTest` (Testcontainers Redis, or mock `StringRedisTemplate`): rotation really invalidates the old refresh token.
  ```powershell
  .\gradlew.bat :auth-user-service:test --tests "*JwtServiceTest"
  ```

---

### - [ ] **Task 2.4: TOTP 2FA, Auth & User Management Endpoints**
> **Concept:** Wire everything into REST endpoints per `docs/API_SPEC.md` §2A.

- **Target Files (`com.app.auth`):** `config/SecurityConfig.java`, `config/TotpSecretConverter.java`, `service/TotpService(.Impl)`, `service/AuthService(.Impl)`, `dto/*` (records), `controller/AuthController.java`, `controller/UserController.java`.
- **Steps:**
  1. **`SecurityConfig`** — Spring Security is on the classpath and would otherwise secure *everything* with a generated password. Define:
     - `@Bean PasswordEncoder` = `BCryptPasswordEncoder`.
     - `@Bean SecurityFilterChain`: `csrf.disable()`, `sessionManagement(STATELESS)`, `formLogin/httpBasic` disabled, `authorizeHttpRequests(a -> a.anyRequest().permitAll())` (**the Gateway authenticates; role checks use `CurrentUser`**).
  2. **`TotpSecretConverter`** (`@Converter(autoApply = false)` `AttributeConverter<String,String>` on `UserEntity.totpSecret`): AES-256-GCM encrypt/decrypt with `app.totp.encryption-key` (random 12-byte IV prefixed to the ciphertext, Base64). Secrets must not sit in the DB in plaintext.
  3. **`TotpServiceImpl`** (`java-otp` + QRGen): `generateSecret()` (Base32, 20 bytes), `generateQrDataUri(email, secret)` (`otpauth://totp/EcommerceApp:{email}?secret=…&issuer=EcommerceApp`), `verifyCode(secret, code)` (6 digits, ±1 step window). If `com.eatthepath:java-otp` / `QRGen` fail to resolve, check the version on Maven Central/JitPack and fix `build.gradle`.
  4. **`AuthServiceImpl` / `AuthController`** (`/api/v1/auth`):
     - `POST /register`: Turnstile → normalise email (`trim().toLowerCase()`) → create user with `ROLE_CUSTOMER`. Duplicate = `409 EMAIL_ALREADY_EXISTS` **also when the DB unique index fires** (catch `DataIntegrityViolationException`, since two simultaneous requests can pass the `exists` check). Validation: email format, password 8–100 chars. **Never return `passwordHash`/`totpSecret`.**
     - `POST /login`: Turnstile → find user → on unknown email *or* wrong password return the **same** `401 INVALID_CREDENTIALS` (no user enumeration; compare against a dummy BCrypt hash when the user is missing to keep timing similar). Inactive → `403 ACCOUNT_DISABLED`. If `totpEnabled` → `{ mfaRequired: true, tempToken }`; else access + refresh tokens.
     - `POST /totp/verify` (`tempToken` + `code`): parse token → must be `type=MFA_TEMP` (else `401 INVALID_MFA_TEMP_TOKEN`) → `markMfaTokenUsed(jti)` → **lockout**: if failed attempts ≥ 5 in 5 min → `429 RATE_LIMIT_EXCEEDED` → verify code (+ **replay protection**: `setIfAbsent("totp_used:{userId}:{code}", 90s)`) → wrong code `401 TOTP_INVALID_CODE` (increment counter) → success → issue tokens, reset counter.
     - `POST /totp/setup` (auth): `409 TOTP_ALREADY_ENABLED` if on; store secret (not yet enabled), return secret + QR. `POST /totp/enable`: `400 TOTP_SETUP_REQUIRED` if no secret; verify code; set `totpEnabled=true`. `POST /totp/disable`: requires **password + valid TOTP code**; `400 TOTP_NOT_ENABLED` if off; revoke all refresh tokens.
     - `POST /refresh`: `consumeRefreshToken` (rotation) → user must still exist & be active → return **new access + new refresh** token. Unknown/expired → `401 INVALID_REFRESH_TOKEN`.
     - `POST /logout`: read the `Authorization` header (the Gateway forwards it), parse `jti` + `exp`, blacklist for the remaining TTL; optional body `refreshToken` is deleted too.
  5. **`UserController`** (`/api/v1/users`, use `CurrentUser`): `GET /me`; `GET /` (**ADMIN**, paginated; response = `UserResponse` without secrets); `PATCH /{id}/roles` (**ADMIN**, `404 USER_NOT_FOUND` / `404 ROLE_NOT_FOUND`; after change call `revokeAllForUser(id)`; note the current access token still carries old roles until it expires in ≤ 15 min).
  6. `@Valid` on every request DTO; return `ApiResponse<…>`.

- **How to Verify:**
  1. Start registry, auth service (gateway optional for now: call `http://localhost:8081/api/v1/auth/...` directly).
  2. Register → login → `200` + tokens. Wrong password ×1 → `401 INVALID_CREDENTIALS`. Register same email twice → `409`.
  3. `/totp/setup` → scan QR in Google Authenticator → `/totp/enable` → login now returns `mfaRequired` → `/totp/verify` works **once**; reuse the same `tempToken` → `401`.
  4. Redis check: `docker exec shop-redis redis-cli keys "*"` shows `refresh_token:*`.
  5. Write at least one `@SpringBootTest` + Testcontainers (Postgres+Redis) test for register→login, and unit tests for `TotpServiceImpl`.

---

### - [ ] **Task 2.5: Gateway JWT Authentication Filter**
> **Concept:** The "security guard". Validates JWT once; downstream services trust injected headers.

- **Target Files (`api-gateway/.../`):** `filter/JwtAuthGatewayFilter.java`, `config/JwtProperties.java` (`app.jwt.secret` from `${JWT_SECRET}`), `application.yaml` (add `app.jwt.secret`).
- **`JwtAuthGatewayFilter implements GlobalFilter, Ordered`** (order `-100`, i.e. before routing). Algorithm:
  1. **Always remove** inbound `X-User-Id`, `X-User-Roles` and `X-Internal-Token` from the client request (also for public routes) — prevents spoofing.
  2. Path starts with `/internal/` (check after normalising: lower-case, collapse `//`, decode `%2e`) → `403 INTERNAL_ROUTE_BLOCKED`.
  3. Public (no token) — match **method + path**:
     - `POST /api/v1/auth/register`, `/login`, `/refresh`, `/totp/verify`
     - `GET /api/v1/products/**`, `GET /api/v1/categories/**`
     - `POST /api/v1/payments/webhook`
     - everything else (incl. `/auth/logout`, `/auth/totp/setup|enable|disable`, `/users/**`, orders) requires a token.
  4. Read `Authorization: Bearer <jwt>`; missing/invalid signature → `401 UNAUTHORIZED`; expired → `401 TOKEN_EXPIRED`.
  5. `type != ACCESS` → `403 MFA_TOKEN_NOT_ALLOWED` (per `API_SPEC.md`).
  6. `ReactiveStringRedisTemplate.hasKey("jwt_blacklist:" + jti)` → `true` → `401 TOKEN_REVOKED`. **If Redis is down → fail closed (`503`)**, don't let revoked tokens through.
  7. Mutate request: `X-User-Id = sub`, `X-User-Roles = String.join(",", roles)`, then `chain.filter`.
  8. Errors are written as `application/problem+json` using the same shape as `GlobalExceptionHandler` (`errorCode`, `timestamp`, `status`, `detail`). Write a small helper `GatewayErrors.write(exchange, status, errorCode, detail)`.
- **How to Verify** (full chain through port 8080):
  1. `GET /api/v1/users/me` no token → `401 UNAUTHORIZED`.
  2. Valid access token → `200`.
  3. Send a fake header `X-User-Id: 999` with a valid token of user 1 → profile of **user 1** (spoof stripped).
  4. `GET /internal/inventory/reserve` → `403`.
  5. Use a `tempToken` on `/users/me` → `403 MFA_TOKEN_NOT_ALLOWED`.
  6. `POST /api/v1/auth/logout`, retry `/users/me` with the same token → `401 TOKEN_REVOKED`.
  7. Add a `JwtAuthGatewayFilterTest` (WebTestClient + mocked Redis) for steps 1, 3, 5, 6.

---

## Phase 3: Product, Stock & Image Upload (`product-inventory-service`)

### - [ ] **Task 3.1: Flyway Migration, Entities & Repositories**
> **Concept:** categories, products, stock. `@Version` (optimistic lock) protects **admin edits** from overwriting each other; stock *reservation* uses an atomic SQL update (Task 3.4).

- **Target Files:** `application.yaml` (port `8082`, `product_db`, Redis, Eureka, `app.internal.token`; same pattern as Task 2.1), `V1__init_product.sql`, `entity/{Category,Product,StockMovement}Entity.java`, `repository/*`.
- **Steps:**
  1. `build.gradle`: replace `starter-session-data-redis` with `spring-boot-starter-data-redis` (Task 2.1 step 1). Check that `software.amazon.awssdk:s3` is present (add if missing — needed in Task 3.3) and add test deps `spring-boot-testcontainers`, `org.testcontainers:testcontainers-junit-jupiter`, `org.testcontainers:testcontainers-postgresql` if missing.
  2. `V1__init_product.sql`: copy `DATABASE_DESIGN.md` §2 (**including the partial unique index on `stock_movements` added there** — it is what makes reserve/release idempotent).
  3. Entities: `Long id` (IDENTITY), `ProductEntity` has `@Version Long version`, `deletedAt`, `BigDecimal price`, `Integer stockQty`. `StockMovementEntity`: `changeQty`, `movementType` (enum stored as `String`), `referenceId`.
  4. Repositories: `ProductRepository` — `findByIdAndDeletedAtIsNull`, a paged search (`categoryId`, `search` with `lower(name) like`) that **excludes soft-deleted** rows. Stock queries are added in Task 3.4.
- **How to Verify:** `bootRun` → tables `categories`, `products`, `stock_movements` exist in `product_db`; service `UP` in Eureka.

---

### - [ ] **Task 3.2: Product & Category CRUD + Redis Caching**
- **Target Files:** `config/RedisCacheConfig.java`, `controller/{Category,Product}Controller.java`, `service/{Category,Product}ServiceImpl.java`, DTO records (`ProductResponse implements Serializable`).
- **Endpoints:** exactly the ones in `API_SPEC.md` §2B (incl. `PATCH /products/{id}/stock` and soft `DELETE`).
- **Steps:**
  1. Paginated `GET /products` (`Pageable`, max `size` capped at 100), response `ApiResponse<List<ProductResponse>>` with `meta` (`page,size,totalElements,totalPages,hasNext`).
  2. **Caching:** `@EnableCaching`, cache `products`, TTL **5 min**. Cache only `ProductResponse` by id (`@Cacheable(value="products", key="#id")` on `getProductById`) — **never cache `Page`**. Make DTOs `Serializable` and use the default JDK serializer (simple and safe), or if you prefer JSON, write a test proving a cached record is read back correctly.
  3. `@CacheEvict(value="products", key="#id")` on update, delete, image upload, stock adjust **and** after reserve/release (Task 3.4). Stock shown on a cached product may be up to 5 min stale; checkout always checks the DB, never the cache.
  4. Admin-only endpoints: `CurrentUser.from(request).requireAdmin()` (`403 FORBIDDEN`). Errors: `404 PRODUCT_NOT_FOUND`, `409 PRODUCT_SKU_ALREADY_EXISTS` (also on unique-index violation), `409 CATEGORY_ALREADY_EXISTS`, `400 INVALID_STOCK_ADJUSTMENT`.
  5. Admin updates / stock adjust use the `@Version` field; a concurrent edit → `409 STOCK_CONCURRENCY_CONFLICT` (handled in `GlobalExceptionHandler`). Stock adjust also writes an `ADJUSTMENT`/`RESTOCK` row in `stock_movements`.
- **How to Verify:** `spring.jpa.show-sql: true` temporarily; `GET /api/v1/products/{id}` twice through the Gateway → the `select … from products` only logs **once**; after `PUT` it queries again. Non-admin `POST /products` → `403`.

---

### - [ ] **Task 3.3: Product Image Upload (Cloudflare R2 / S3)**
- **Target Files:** `config/R2StorageProperties.java`, `config/S3Config.java`, `service/ImageStorageService.java`, endpoint in `ProductController`.
- **Steps:**
  1. `application.yaml`: `app.r2.{endpoint,access-key,secret-key,bucket,public-base-url}` from env; `spring.servlet.multipart.max-file-size: 2MB`, `max-request-size: 3MB`.
  2. `S3Config`: `S3Client.builder().endpointOverride(URI.create(endpoint)).region(Region.of("auto")).credentialsProvider(StaticCredentialsProvider…).forcePathStyle(true).build()`.
  3. Validation in `ImageStorageService` (do **not** trust `Content-Type` alone): size ≤ 2 MB → else `413 IMAGE_SIZE_EXCEEDED`; MIME in `jpeg/png/webp` **and** magic bytes match (`FF D8 FF`, `89 50 4E 47`, `RIFF….WEBP`) → else `415 INVALID_IMAGE_FORMAT`.
  4. Key = `products/{productId}/{uuid}.{ext}` (derive `ext` from the detected type, not the client filename). `putObject`, update `image_key` + `image_url` (= `publicBaseUrl + "/" + key`), evict cache, then **delete the old object** (best-effort).
  5. Wrap S3 failures into `502`/`500` generic error (no secrets in message).
- **How to Verify:** Postman `form-data` key `file` with an admin token → `200` + `imageUrl`; a 3 MB file → `413`; a `.txt` renamed `.png` → `415`. No R2 account? Run MinIO locally in Docker and point `R2_ENDPOINT` at it, or test with a mocked `S3Client`.

---

### - [ ] **Task 3.4: Internal Stock Reserve & Release (idempotent + atomic)**
> **Concept:** `order-checkout-service` calls these. Two guarantees: (1) stock never goes negative, even under concurrency; (2) calling twice with the same `orderNumber` never double-reserves/double-releases.

- **Target Files:** `controller/InternalInventoryController.java`, `service/InventoryService(.Impl)`, `repository/ProductRepository` (+ query), `repository/StockMovementRepository`.
- **Contracts** (all under `/internal/inventory`, protected by `InternalTokenFilter`):
  - `POST /reserve` — body `{ orderNumber, items:[{productId, quantity}] }` → `ApiResponse<ReserveResponse>` where `ReserveResponse.items = [{productId, productName, unitPrice, quantity}]` (the order service must use **these** authoritative prices, never prices from the client).
  - `POST /release` — body `{ orderNumber }` (the quantities are read from the stored `RESERVE` movements, so a caller cannot release more than was reserved).
- **Steps:**
  1. **Atomic decrement query** (no read-modify-write race):
     ```java
     @Modifying @Query("""
        update ProductEntity p set p.stockQty = p.stockQty - :qty, p.version = p.version + 1
        where p.id = :id and p.deletedAt is null and p.stockQty >= :qty""")
     int tryReserve(Long id, int qty);          // 1 = ok, 0 = insufficient / missing
     ```
     and the opposite `restore(id, qty)` (`stockQty + :qty`).
  2. **Reserve** (`@Transactional`, one transaction = all items or none):
     - If `existsByReferenceIdAndMovementType(orderNumber, RESERVE)` → idempotent replay: return the stored result (rebuild from movements + product data) without touching stock.
     - Merge duplicate productIds, **sort by `productId`** (consistent lock order → no deadlocks).
     - For each item: load product (`404 PRODUCT_NOT_FOUND`), `tryReserve` → `0` ⇒ `409 INSUFFICIENT_STOCK` (transaction rolls back everything), else insert `stock_movements(RESERVE, -qty, referenceId=orderNumber)`.
     - Evict `products` cache entries after commit.
  3. **Concurrent duplicate calls with the same `orderNumber`**: the unique index makes the second transaction fail with `DataIntegrityViolationException`. Catch it in a thin **non-transactional** wrapper and return the idempotent replay result.
  4. **Release** (`@Transactional`): load `RESERVE` rows for `orderNumber`; if none → return OK (nothing to release; e.g. reserve never happened); for each row without a matching `RELEASE` row → `restore(productId, qty)` and insert `RELEASE` movement (+qty). Idempotent by the unique index.
  5. (Why not retry-on-`OptimisticLockException`? Retrying inside the same `@Transactional` method never works, and bounded retries make heavy contention fail even though stock remains. The atomic `UPDATE … WHERE stock_qty >= :qty` is deterministic.)
- **How to Verify:** `InventoryConcurrencyTest` (`@SpringBootTest` + Testcontainers Postgres): product with `stockQty = 5`; 10 threads (`ExecutorService` + `CountDownLatch`) each reserve 1 unit with **different** `orderNumber`s.
  **Expected:** exactly 5 succeed, 5 get `409 INSUFFICIENT_STOCK`, final `stock_qty = 0`. Extra tests: same `orderNumber` reserved twice → stock decreased once; release twice → stock restored once; release for an unknown order → OK, no change; multi-item reserve where item 2 is insufficient → item 1 stock unchanged.

---

## Phase 4: Checkout, Midtrans Payment & RabbitMQ (`order-checkout-service` & `payment-service`)

> **Saga overview (fixed version):**
> 1. Client → `POST /orders/checkout` (with `X-Idempotency-Key`). Order row is inserted first as `CREATING` (unique key = atomic idempotency).
> 2. Order → Inventory `reserve` (idempotent) → order becomes `PENDING_PAYMENT` with real prices/total.
> 3. Order → Payment `createPayment` (idempotent by `orderNumber`) → Midtrans Snap link.
> 4. Any failure after step 2 → Order calls `release` (idempotent) and marks `CANCELLED` (**compensation**).
> 5. Midtrans webhook → Payment updates status → publishes `PaymentResultEvent` via RabbitMQ (with a DB flag + retry job so it is never lost) → Order consumes it (idempotent) and, for `FAILED/EXPIRED`, releases stock.
> 6. A scheduler expires stale orders (and releases their stock) — the same code path as cancellation.
>
> **Never hold a DB transaction open while calling another service.** Use short `TransactionTemplate` blocks (or separate `@Transactional` methods in another bean), and make the checkout method itself **non-transactional**.

### - [ ] **Task 4.1: Flyway Migrations & Entities (`order` & `payment`)**
- **Target Files:**
  - `order-checkout-service`: `application.yaml` (`8083`, `order_db`, RabbitMQ, Eureka, internal token), `V1__init_order.sql`, `OrderEntity`, `OrderItemEntity`, `OrderRepository`.
  - `payment-service`: `application.yaml` (`8084`, `payment_db`, RabbitMQ, Midtrans), `V1__init_payment.sql`, `PaymentEntity`, `PaymentRepository`.
- **Steps:** copy SQL from `DATABASE_DESIGN.md` §3 and §4 (**use the updated versions**: `orders` has `expires_at`, `request_hash`, status `CREATING`; `payments` has `event_published`, status `PAID`). `Long` ids, `BigDecimal` money, `Instant` timestamps.
  RabbitMQ in each `application.yaml`: `spring.rabbitmq.{host: localhost, port: 5672, username: guest, password: guest}`; for the **payment** service also `spring.rabbitmq.publisher-confirm-type: correlated`, `publisher-returns: true`.
  For `OrderRepository` add atomic transition methods (used later):
  ```java
  @Modifying @Query("update OrderEntity o set o.status = :to, o.updatedAt = CURRENT_TIMESTAMP where o.orderNumber = :n and o.status in :from")
  int transition(String n, Collection<String> from, String to);
  ```
- **How to Verify:** boot both → tables `orders`, `order_items`, `payments` exist; `\d orders` shows `expires_at`, `request_hash`.

---

### - [ ] **Task 4.2: OpenFeign Clients, Resilience4j & Internal Auth (`order-checkout-service`)**
- **Target Files:** `OrderCheckoutServiceApplication` (`@EnableFeignClients`, `@EnableScheduling`), `client/InventoryClient.java`, `client/PaymentClient.java`, `config/FeignConfig.java`, `application.yaml`.
- **Steps:**
  1. Confirm `feign-micrometer` (`io.github.openfeign:feign-micrometer`) is in `build.gradle`.
  2. Clients return `ApiResponse<T>`. `InventoryClient`: `reserve(ReserveRequest)`, `release(ReleaseRequest)`. `PaymentClient`: `createPayment(CreatePaymentRequest)` (**includes `userId`, `orderNumber`, `amount`, customer info**), `cancelPayment(String orderNumber)`.
  3. `FeignConfig`: (a) `RequestInterceptor` adding `X-Internal-Token: ${app.internal.token}`; (b) `ErrorDecoder` that parses the downstream `ProblemDetail` (`status`, `errorCode`, `detail`) and throws `BusinessException` with the **same** status/errorCode, so `INSUFFICIENT_STOCK` reaches the end user as `409`, not as a generic 500.
  4. `application.yaml`:
     ```yaml
     spring:
       cloud:
         openfeign:
           circuitbreaker: { enabled: true }
           client:
             config:
               default: { connect-timeout: 2000, read-timeout: 5000 }
               payment-service: { read-timeout: 10000 }     # Midtrans can be slow
     resilience4j:
       circuitbreaker:
         configs:
           default:
             sliding-window-size: 10
             failure-rate-threshold: 50
             wait-duration-in-open-state: 10s
             ignore-exceptions: [ com.app.common.exception.BusinessException ]   # 4xx business errors must not open the circuit
     ```
     **Do not auto-retry** non-idempotent calls. (`reserve`, `release` and `createPayment` are idempotent by `orderNumber`, so a manual retry is safe.)
- **How to Verify:** with inventory running, call a Feign method; the same `traceId` appears in both services' logs (`..\logs\*.log`). Stop inventory → fast failure (`503`) instead of a hanging request; an `INSUFFICIENT_STOCK` response does **not** count as a circuit failure.

---

### - [ ] **Task 4.3: Idempotent Checkout Flow + Cancel + Expiration**
- **Target Files:** `controller/OrderController.java` (`POST /checkout`, `GET /`, `GET /{orderNumber}`, `POST /{orderNumber}/cancel`), `service/OrderServiceImpl.java`, `service/OrderLifecycleService.java`, `job/OrderExpirationJob.java`, DTOs.
- **Steps (`checkout`, non-transactional method):**
  1. Headers: `X-User-Id` (via `CurrentUser`) and `X-Idempotency-Key` (blank → `400 MISSING_IDEMPOTENCY_KEY`). Body: `items` non-empty (`@Size(min=1,max=50)`), each `productId`, `quantity` `@Min(1) @Max(1000)` — else `400 EMPTY_ORDER_ITEMS`/`VALIDATION_ERROR`. Merge duplicate productIds.
  2. `requestHash = sha256(userId + sorted(productId:qty))`. `findByIdempotencyKey(key)`:
     - exists & same user & same hash → **return it** (`200`; if still `PENDING_PAYMENT` it includes `paymentUrl`);
     - exists & (different hash or user) → `409 IDEMPOTENCY_CONFLICT`;
     - status `CREATING` and not yet finished → `409 IDEMPOTENCY_CONFLICT` ("in progress").
  3. **Short TX #1:** insert order `status=CREATING`, `orderNumber = "ORD-" + yyyyMMdd + "-" + 8 random upper-case alphanumerics` (unique constraint; retry once on collision), `expires_at = now + 35 min`, `total_amount = 0`. `DataIntegrityViolationException` on `idempotency_key` ⇒ another request with the same key won the race → return `409 IDEMPOTENCY_CONFLICT`.
  4. Call `InventoryClient.reserve(orderNumber, items)`.
     - **Business failure** (e.g. `INSUFFICIENT_STOCK`): `transition(CREATING → CANCELLED)`, rethrow.
     - **Technical failure/timeout** (unknown outcome): call `release(orderNumber)` (safe: idempotent, no-op when nothing reserved), `transition → CANCELLED`, rethrow as `503`.
  5. **Short TX #2:** insert `order_items` from the **reserve response** (name, price snapshot), compute `total_amount`, `transition(CREATING → PENDING_PAYMENT)`.
  6. `PaymentClient.createPayment(...)`. On success save `payment_url`. On **any** exception: `release(orderNumber)`, `transition(PENDING_PAYMENT → CANCELLED)`, rethrow.
  7. Return `ApiResponse` with `orderNumber`, `status`, `totalAmount`, `paymentUrl`.
- **`OrderLifecycleService.cancelAndRelease(orderNumber, fromStatuses, toStatus)`** — the **single** place that frees stock:
  `int n = repo.transition(orderNumber, fromStatuses, toStatus); if (n == 1) { inventoryClient.release(orderNumber); }`
  (Release is idempotent, so it is also safe if the process crashes between the two lines — the expiration job picks it up again, see below.) Used by the cancel endpoint, the RabbitMQ listener (Task 4.5) and the expiration job.
- **`POST /{orderNumber}/cancel`:** order must belong to the user (`404 ORDER_NOT_FOUND` otherwise); only `PENDING_PAYMENT` → else `409 ORDER_CANNOT_BE_CANCELLED`; call `cancelAndRelease(..., CANCELLED)` then best-effort `PaymentClient.cancelPayment(orderNumber)` so the customer can no longer pay it.
- **`OrderExpirationJob`** (`@Scheduled(fixedDelay = 60000)`): find orders with `status in (CREATING, PENDING_PAYMENT) and expires_at < now` (batch of 100), for each `cancelAndRelease(…, EXPIRED)`. If a **previous run crashed after the transition but before `release`**, also re-run `release` for orders that are `CANCELLED/EXPIRED` in the last hour (idempotent, cheap).
- **`GET /orders`** paged for the current user only; **`GET /{orderNumber}`** returns `404 ORDER_NOT_FOUND` if it is not the caller's.
- **How to Verify:**
  1. Same `X-Idempotency-Key` twice (also 2 parallel requests) → **1 row** in `orders`, stock decreased once, 2nd response identical (or `409` while in progress).
  2. Same key, different items → `409 IDEMPOTENCY_CONFLICT`.
  3. Stop `payment-service`, checkout → error returned, order `CANCELLED`, stock restored.
  4. Quantity bigger than stock → `409 INSUFFICIENT_STOCK`, order `CANCELLED`, stock unchanged.
  5. Set `expires_at` in the past in DB for a `PENDING_PAYMENT` order → within a minute it becomes `EXPIRED` and stock is restored once.
  6. Write `OrderServiceImplTest` with mocked Feign clients covering steps 1–4.

---

### - [ ] **Task 4.4: Midtrans Snap, Idempotent Webhook & Event Publishing (`payment-service`)**
- **Target Files:** `config/MidtransProperties.java`, `client/MidtransClient.java`, `config/RabbitMqConfig.java`, `controller/InternalPaymentController.java`, `controller/PaymentController.java`, `service/PaymentServiceImpl.java`, `job/PaymentEventRelayJob.java`, `@EnableScheduling` on the application class.
- **Steps:**
  1. `MidtransProperties`: `serverKey` (`${MIDTRANS_SERVER_KEY}`), `snapUrl` (sandbox `https://app.sandbox.midtrans.com/snap/v1/transactions`), `expiryMinutes: 30` (must be **shorter** than the order's 35-minute `expires_at`, so Midtrans expires the payment first). `MidtransClient` uses `RestClient` + Basic Auth `Base64(serverKey + ":")`, timeouts set.
  2. **`POST /internal/payments`** (protected by `InternalTokenFilter`): idempotent by `orderNumber`.
     - Existing `PENDING` payment with `snapToken` → return it (`200`).
     - Existing final payment (`PAID/FAILED/EXPIRED`) → `409 PAYMENT_ALREADY_EXISTS`.
     - New: insert `PENDING` row first (unique `order_number` also protects concurrent calls — on violation return the existing one), then call Snap with `transaction_details{order_id = orderNumber, gross_amount = amount as integer}` (IDR has no decimals; send `amount.setScale(0)`), `expiry{unit:"minute", duration: 30}`; save `snapToken`, `paymentUrl`. Snap failure → mark `FAILED`, return `502 PAYMENT_PROVIDER_ERROR`.
  3. **`POST /internal/payments/{orderNumber}/cancel`**: set `PENDING → FAILED` and call Midtrans `POST /v2/{order_id}/cancel` (best-effort).
  4. **`POST /api/v1/payments/webhook`** (public via Gateway, no JWT):
     1. Missing `order_id/status_code/gross_amount/signature_key` → `400 INVALID_WEBHOOK_PAYLOAD`.
     2. **Verify signature:** `SHA512(order_id + status_code + gross_amount + serverKey)` as lowercase hex, compare with `MessageDigest.isEqual` → mismatch `401 INVALID_WEBHOOK_SIGNATURE`. Use the strings **exactly as received** (`gross_amount` looks like `"250000.00"`).
     3. Load payment by `order_id`. Unknown → log WARN and return `200` (so Midtrans stops retrying). **Check amount:** `new BigDecimal(gross_amount).compareTo(payment.amount) == 0`, else log ERROR and return `200` without changing anything.
     4. Map status: `settlement` → `PAID`; `capture` → `PAID` only if `fraud_status == "accept"` (otherwise keep `PENDING`); `deny/cancel/failure` → `FAILED`; `expire` → `EXPIRED`; `pending` (and anything unknown) → no change, return `200`.
     5. **Idempotent update:** atomic `UPDATE payments SET status=:new, paid_at=…, external_tx_id=…, raw_webhook_payload=…, event_published=false WHERE order_number=:o AND status='PENDING'`. `0` rows ⇒ already final → return `200` without publishing again.
     6. After the transaction commits, publish `PaymentResultEvent` and, on broker ack, set `event_published=true`.
  5. **`PaymentEventRelayJob`** (`@Scheduled(fixedDelay = 30000)`): publish every payment that is final (`PAID/FAILED/EXPIRED`) with `event_published=false`, then mark it published. This guarantees the event even if RabbitMQ was down or the app crashed (DB update and message publish can't be one atomic operation). Consumers must therefore be idempotent (they are).
  6. **`RabbitMqConfig`:** `TopicExchange payment.exchange`, routing key `payment.result`, queue `order.payment-result.queue` with `x-dead-letter-exchange=payment.dlx` and a DLQ `order.payment-result.dlq` bound to that exchange. A `MessageConverter` bean using Jackson (`JacksonJsonMessageConverter`, or `Jackson2JsonMessageConverter` if that is what your Spring AMQP version provides). **Only `order-checkout-service` needs a queue** — there is no inventory queue (see Global Conventions). Declare the same converter bean in `order-checkout-service`.
  7. `GET /api/v1/payments/order/{orderNumber}`: `CurrentUser` must own the payment (`payment.userId`), else `404 PAYMENT_NOT_FOUND`.
- **How to Verify:**
  1. Create a payment (via checkout) → row `PENDING` with `snap_token`.
  2. Generate a valid signature in PowerShell and POST the webhook to `http://localhost:8080/api/v1/payments/webhook`:
     ```powershell
     $s = "ORD-XXXX" + "200" + "250000.00" + $env:MIDTRANS_SERVER_KEY
     $h = [Security.Cryptography.SHA512]::Create().ComputeHash([Text.Encoding]::UTF8.GetBytes($s))
     ($h | % { $_.ToString("x2") }) -join ""
     ```
     Body JSON: `order_id`, `status_code:"200"`, `gross_amount:"250000.00"`, `transaction_status:"settlement"`, `signature_key`, `transaction_id`.
  3. Expected: payment `PAID`, `event_published=true`, message visible/consumed in RabbitMQ UI (`http://localhost:15672`).
  4. Send the same webhook again → `200`, **no** second message. Wrong signature → `401`. Wrong amount → no status change.
  5. Stop RabbitMQ, send webhook → payment `PAID` with `event_published=false`; start RabbitMQ → within 30 s the relay job publishes it.

---

### - [ ] **Task 4.5: RabbitMQ Consumer (`order-checkout-service`)**
- **Target Files:** `messaging/OrderPaymentListener.java` (no inventory listener — removed on purpose).
- **Steps:**
  1. `@RabbitListener(queues = "order.payment-result.queue")` method `onPaymentResult(PaymentResultEvent e)`:
     - `PAID` → `repo.transition(orderNumber, [PENDING_PAYMENT], PAID)`.
       If it is already `CANCELLED/EXPIRED` (customer paid after cancellation/expiry) → log `ERROR` "PAID event for closed order – manual refund needed" (don't change state; real systems would trigger a refund).
     - `FAILED` → `cancelAndRelease(orderNumber, [PENDING_PAYMENT], CANCELLED)`.
     - `EXPIRED` → `cancelAndRelease(orderNumber, [PENDING_PAYMENT], EXPIRED)`.
     - Unknown order → log WARN and **acknowledge** (do not retry forever).
     Duplicates are naturally ignored because `transition` updates `0` rows.
  2. `application.yaml` (order service):
     ```yaml
     spring:
       rabbitmq:
         listener:
           simple:
             default-requeue-rejected: false
             retry: { enabled: true, max-attempts: 5, initial-interval: 1s, multiplier: 2 }
     ```
     After 5 failures the message goes to the DLQ (configured in Task 4.4) instead of looping forever.
- **How to Verify:**
  1. Checkout → stock decreases. Send a `FAILED`/`deny` webhook → order `CANCELLED`, stock restored **exactly once** (check `stock_movements`: one `RESERVE`, one `RELEASE`).
  2. Replay the same message (RabbitMQ UI "publish") → nothing changes.
  3. Send a `settlement` webhook for another order → `PAID`.
  4. Stop `product-inventory-service`, send a `FAILED` webhook → the message is retried then lands in `order.payment-result.dlq`; restart inventory and re-queue from the DLQ → order becomes `CANCELLED`.

---

## Phase 5: Logs Dashboard, Swagger, Cloudflare Tunnel & Native Experiment

### - [ ] **Task 5.1: Swagger UI & Logging Polish**
> Logging/tracing itself was done in Task 1.5. This task adds the remaining polish.
- Add `springdoc-openapi-starter-webmvc-ui` per MVC service (and optionally aggregate in the gateway with `springdoc-openapi-starter-webflux-ui`). Use the Boot-4-compatible springdoc version (3.x line); if it does not resolve, skip — it is optional.
- Check that `traceId` stays the same across gateway → order → inventory → payment lines for one checkout (`Select-String -Path ..\logs\*.log -Pattern <traceId>`).
- **How to Verify:** `http://localhost:8083/swagger-ui.html` loads (if added); one `traceId` appears in ≥ 3 log files.

---

### - [ ] **Task 5.2: Grafana + Loki Log Dashboard (file-based shipping)**
> **Why the old steps showed nothing:** Promtail only scraped *Docker containers*, but our services run on the **host** with `bootRun`, and the `compose_project`/`container` labels did not exist. We ship the JSON log **files** (`logs/*.log`, from Task 1.5) instead.

- **Steps:**
  1. In `docker-compose.yaml`, mount the log folder into the `promtail` service: `- ./logs:/var/log/services:ro` (create an empty `logs/` folder first).
  2. Add a job to `infra/loki/promtail-config.yaml` under `scrape_configs`:
     ```yaml
       - job_name: services
         static_configs:
           - targets: [localhost]
             labels: { job: services, __path__: /var/log/services/*.log }
         pipeline_stages:
           - json:
               expressions: { level: level, logger_name: logger_name, traceId: traceId, spanId: spanId, userId: userId }
           - labels: { level: }
           - structured_metadata: { logger_name: , traceId: , spanId: , userId: }
     ```
     (`filename` label is added automatically, e.g. `/var/log/services/order-checkout-service.log`.)
  3. `docker compose up -d promtail` (restart it after editing).
  4. In Grafana (`http://localhost:3000`) → **Explore** → Loki:
     - All service logs: `{job="services"}`
     - One service: `{job="services", filename=~".*order-checkout-service.*"}`
     - Trace a checkout: `{job="services"} | traceId="<paste-traceId>"` (traceId is *structured metadata*, so filter it like a label filter, not with `| json`)
     - Errors: `{job="services", level="ERROR"}`
- **How to Verify:** trigger `POST /api/v1/orders/checkout`, copy the `traceId` from `..\logs\order-checkout-service.log`, run the trace query → lines from gateway, order, inventory and payment appear. *(If the bind mount does not show new lines on Windows, restart the promtail container; Promtail polls files, so a short delay is normal.)*

---

### - [ ] **Task 5.3: Cloudflare Tunnel (`cloudflared`)**
> **Concept:** Midtrans' servers must reach your laptop's webhook URL.
1. Install `cloudflared`, then `cloudflared tunnel --url http://localhost:8080`.
2. Copy `https://….trycloudflare.com`; set Midtrans Sandbox → Settings → Payment Notification URL = `<TUNNEL_URL>/api/v1/payments/webhook`.
3. Note: the URL **changes every time** you restart the tunnel — update Midtrans each time. Behind the tunnel, the real client IP is `CF-Connecting-IP` (already used by the rate limiter, Task 1.4).
4. Security reminder: the tunnel exposes the **whole gateway** publicly. `/internal/**` is blocked there and the webhook is protected by the signature check; don't leave the tunnel running unattended.
- **How to Verify:** `<TUNNEL_URL>/api/v1/products` equals `http://localhost:8080/api/v1/products`; pay a sandbox order and watch the order change to `PAID`.

---

### - [ ] **Task 5.4: (Optional) GraalVM Native Image**
- `org.graalvm.buildtools.native` is configured in `product-inventory-service/build.gradle`. With Docker running:
  ```powershell
  .\gradlew.bat :product-inventory-service:bootBuildImage -Pbp.native=true
  ```
- Takes several minutes and lots of RAM. Libraries using reflection (AWS SDK, Redis serializers) may need extra native hints; treat failures here as an experiment, not a blocker.
- **How to Verify:** the image builds and `docker run` starts it (needs env vars + network access to Postgres/Redis/Eureka).

---

## Appendix: Final End-to-End Smoke Test
1. `docker compose up -d` → registry → auth, product, order, payment → gateway.
2. Register → login (+ 2FA) → admin creates category/product/stock → customer checks out → pays in Midtrans sandbox → order becomes `PAID`.
3. Negative cases: out-of-stock, duplicate `X-Idempotency-Key`, expired token, logout then reuse token, forged webhook signature, direct call to a service's `/internal/**` without `X-Internal-Token` (`403`).
