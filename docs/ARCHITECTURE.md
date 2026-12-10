# Architecture & Monorepo Design

## 1. System Architecture

```mermaid
flowchart LR
    Client["Client (Web / Mobile / Postman)"] --> CF["Cloudflare (DNS / WAF / Tunnel / Turnstile)"]
    CF --> GW["API Gateway (Spring Cloud Gateway :8080)"]

    GW --> Auth["auth-user-service (:8081)"]
    GW --> Prod["product-inventory-service (:8082)"]
    GW --> Order["order-checkout-service (:8083)"]
    GW --> Pay["payment-service (:8084)"]

    Eureka["service-registry / Eureka (:8761)"]
    Auth -.-> Eureka
    Prod -.-> Eureka
    Order -.-> Eureka
    Pay -.-> Eureka
    GW -.-> Eureka

    Order -- "OpenFeign + X-Internal-Token (Reserve / Release)" --> Prod
    Order -- "OpenFeign + X-Internal-Token (Create / Cancel Tx)" --> Pay
    Pay -- "Event: PaymentResultEvent (Outbox Relay)" --> RMQ["RabbitMQ"]
    RMQ -- "Consume Event (Update Order / Release Stock)" --> Order

    Auth --> DB1[("PostgreSQL: auth_db")]
    Auth --> Redis[("Redis: Blacklist / Refresh / Rate Limit")]
    Prod --> DB2[("PostgreSQL: product_db")]
    Order --> DB3[("PostgreSQL: order_db")]
    Pay --> DB4[("PostgreSQL: payment_db")]
    Pay --> PG["Midtrans Snap Sandbox"]
```

---

## 2. Monorepo Structure (Gradle Multi-Project - Groovy DSL)

```text
ecommerce-microservices/
├── settings.gradle                                      # Subproject/module registry
├── build.gradle                                         # Global config (Java 21, Spring Boot & Cloud BOM)
├── gradle.properties                                    # Parallel build & caching flags
├── gradle/
│   └── wrapper/                                         # gradle-wrapper.jar & properties
├── gradlew / gradlew.bat                                # Gradle Wrapper (9.9.3)
├── docker-compose.yaml                                  # Postgres, Redis, RabbitMQ, Loki, Promtail, Grafana
├── env.example                                          # Template for .env (JWT, internal token, TOTP key, CF, Midtrans, R2)
├── logs/                                                # Host bootRun JSON logs (shipped by Promtail to Loki)
├── README.md                                            # Project overview & quick start
├── docs/                                                # Detailed documentation
├── infra/
│   ├── postgres/
│   │   └── init-databases.sql                           # Creates 4 empty DBs only (tables managed by Flyway per service)
│   └── loki/
│       ├── loki-config.yaml                             # Loki storage & retention config
│       └── promtail-config.yaml                         # Scrapes ./logs/*.log JSON logs into Loki
│
├── common-lib/                                          # Shared library (java-library plugin, NOT a runnable app)
│   ├── build.gradle
│   └── src/main/
│       ├── java/com/app/common/
│       │   ├── config/                                  # CommonWebAutoConfiguration.java (@ConditionalOnWebApplication SERVLET)
│       │   ├── dto/                                     # ApiResponse.java, ApiError.java, PageResponse.java
│       │   ├── event/                                   # PaymentResultEvent.java
│       │   ├── exception/                               # BusinessException.java
│       │   ├── security/                                # JwtConstants.java
│       │   └── web/                                     # GlobalExceptionHandler, CurrentUser, MdcUserFilter, InternalTokenFilter
│       └── resources/META-INF/spring/
│           └── org.springframework.boot.autoconfigure.AutoConfiguration.imports
│
├── service-registry/                                    # Netflix Eureka Server (:8761)
│   ├── build.gradle
│   ├── Dockerfile
│   └── src/main/
│       ├── java/com/app/registry/
│       │   └── ServiceRegistryApplication.java          # @EnableEurekaServer
│       └── resources/
│           └── application.yml
│
├── api-gateway/                                         # Spring Cloud Gateway (:8080)
│   ├── build.gradle
│   ├── Dockerfile
│   └── src/
│       ├── main/
│       │   ├── java/com/app/gateway/
│       │   │   ├── ApiGatewayApplication.java
│       │   │   ├── config/                              # GatewaySecurityConfig.java, RateLimiterConfig.java
│       │   │   └── filter/                              # JwtAuthGatewayFilter.java (JWT + Redis blacklist + X-User-* headers)
│       │   └── resources/
│       │       └── application.yml                      # Routes (lb://...), CORS, Redis rate limit
│       └── test/java/com/app/gateway/
│           └── JwtAuthGatewayFilterTest.java
│
├── auth-user-service/                                   # Auth, RBAC, JWT, TOTP 2FA, Turnstile (:8081)
│   ├── build.gradle
│   ├── Dockerfile
│   └── src/
│       ├── main/
│       │   ├── java/com/app/auth/
│       │   │   ├── AuthUserApplication.java
│       │   │   ├── config/                              # SecurityConfig.java, TurnstileProperties.java, RedisConfig.java
│       │   │   ├── controller/                          # AuthController.java, UserController.java
│       │   │   ├── dto/                                 # RegisterRequest, LoginRequest, AuthResponse, TotpSetupResponse, etc.
│       │   │   ├── entity/                              # UserEntity.java, RoleEntity.java
│       │   │   ├── repository/                          # UserRepository.java, RoleRepository.java
│       │   │   └── service/                             # AuthService, JwtService, RedisTokenService, TotpService, TurnstileService
│       │   └── resources/
│       │       ├── application.yml
│       │       └── db/migration/
│       │           └── V1__init_auth.sql                # Flyway: roles, users, user_roles
│       └── test/java/com/app/auth/
│           ├── service/                                 # TotpServiceTest, TurnstileServiceTest, AuthServiceTest
│           └── controller/                              # AuthControllerTest (MockMvc)
│
├── product-inventory-service/                           # Product/Category CRUD, Stock & R2 Image Upload (:8082)
│   ├── build.gradle
│   ├── Dockerfile
│   └── src/
│       ├── main/
│       │   ├── java/com/app/product/
│       │   │   ├── ProductInventoryApplication.java
│       │   │   ├── config/                              # S3Config.java (Cloudflare R2), RedisCacheConfig.java, R2StorageProperties.java
│       │   │   ├── controller/                          # CategoryController.java, ProductController.java, InternalInventoryController.java
│       │   │   ├── dto/                                 # ProductRequest, ProductResponse, ReserveStockRequest, StockAdjustRequest
│       │   │   ├── entity/                              # CategoryEntity.java, ProductEntity.java (@Version), StockMovementEntity.java
│       │   │   ├── repository/                          # CategoryRepository.java, ProductRepository.java, StockMovementRepository.java
│       │   │   └── service/                             # ProductService, InventoryService, ImageStorageService
│       │   └── resources/
│       │       ├── application.yaml
│       │       └── db/migration/
│       │           └── V1__init_product.sql             # Flyway: categories, products, stock_movements
│       └── test/java/com/app/product/
│           └── InventoryConcurrencyTest.java            # Concurrent atomic stock reservation test
│
├── order-checkout-service/                              # Idempotent Checkout & Order Lifecycle (:8083)
│   ├── build.gradle
│   └── src/
│       ├── main/
│       │   ├── java/com/app/order/
│       │   │   ├── OrderCheckoutApplication.java        # @EnableFeignClients, @EnableScheduling
│       │   │   ├── client/                              # InventoryClient.java, PaymentClient.java (OpenFeign + Resilience4j)
│       │   │   ├── config/                              # FeignConfig.java, RabbitMqConfig.java
│       │   │   ├── controller/                          # OrderController.java
│       │   │   ├── dto/                                 # CheckoutRequest, OrderResponse, OrderItemResponse
│       │   │   ├── entity/                              # OrderEntity.java, OrderItemEntity.java
│       │   │   ├── job/                                 # OrderExpirationJob.java (@Scheduled stale order cleanup)
│       │   │   ├── messaging/                       # OrderPaymentListener.java (RabbitMQ consumer + DLQ)
│       │   │   ├── repository/                          # OrderRepository.java
│       │   │   └── service/                             # OrderService.java, OrderServiceImpl.java, OrderLifecycleService.java
│       │   └── resources/
│       │       ├── application.yaml
│       │       └── db/migration/
│       │           └── V1__init_order.sql               # Flyway: orders, order_items
│       └── test/java/com/app/order/
│           └── OrderServiceImplTest.java
│
└── payment-service/                                     # Midtrans Snap Integration & Webhook Handler (:8084)
    ├── build.gradle
    └── src/
        ├── main/
        │   ├── java/com/app/payment/
        │   │   ├── PaymentApplication.java              # @EnableScheduling
        │   │   ├── client/                              # MidtransClient.java (RestClient)
        │   │   ├── config/                              # MidtransProperties.java, RabbitMqConfig.java
        │   │   ├── controller/                          # PaymentController.java, InternalPaymentController.java
        │   │   ├── dto/                                 # CreatePaymentRequest, PaymentResponse, MidtransWebhookRequest
        │   │   ├── entity/                              # PaymentEntity.java
        │   │   ├── job/                                 # PaymentEventRelayJob.java (@Scheduled outbox relay)
        │   │   ├── repository/                          # PaymentRepository.java
        │   │   └── service/                             # PaymentService.java, PaymentServiceImpl.java
        │   └── resources/
        │       ├── application.yaml
        │       └── db/migration/
        │           └── V1__init_payment.sql             # Flyway: payments
        └── test/java/com/app/payment/
            └── PaymentWebhookIdempotencyTest.java
```

### Root `settings.gradle` & `build.gradle`
```groovy
// settings.gradle
rootProject.name = 'ecommerce-microservices'

include(
    'common-lib',
    'service-registry',
    'api-gateway',
    'auth-user-service',
    'product-inventory-service',
    'order-checkout-service',
    'payment-service'
)
```

```groovy
// build.gradle (root)
plugins {
    id 'java'
    id 'org.springframework.boot' version '4.2.0' apply false
    id 'io.spring.dependency-management' version '1.1.7' apply false
}

subprojects {
    apply plugin: 'java'
    apply plugin: 'io.spring.dependency-management'

    group = 'com.app'
    version = '0.0.1-SNAPSHOT'

    java {
        toolchain {
            languageVersion = JavaLanguageVersion.of(21)
        }
    }

    repositories {
        mavenCentral()
    }

    dependencyManagement {
        imports {
            mavenBom "org.springframework.boot:spring-boot-dependencies:4.2.0"
            mavenBom "org.springframework.cloud:spring-cloud-dependencies:2026.0.0"
        }
    }

    tasks.withType(Test).configureEach {
        useJUnitPlatform()
    }
}
```

---

## 3. Logging & Distributed Tracing Best Practices

- **Structured JSON Logging**: Enable Spring Boot's built-in structured logging in `application.yaml` (write JSON to `./logs/*.log` for Promtail while keeping console readable):
  ```yaml
  logging:
    file:
      name: ../logs/${spring.application.name}.log
    structured:
      format:
        file: logstash
  ```
- **Distributed Tracing**: Include `micrometer-tracing-bridge-brave` in every service so `traceId` and `spanId` propagate automatically across OpenFeign HTTP calls and RabbitMQ messages.
- **MDC vs SLF4J Fluent API (Best Combination)**:
  - **MDC (`MDC.put`)**: Use for **request-scoped context** across multiple log lines (`traceId`, `spanId`, `userId` populated by a Filter/Interceptor, always cleared in `finally { MDC.clear(); }`).
  - **SLF4J 2.x Fluent API (`log.atInfo().addKeyValue("orderId", orderId).log("Order created")`)**: Use for **event-specific business fields** (`orderId`, `amount`, `status`). It avoids `MDC.remove()` boilerplate, is safe against context leaks on Virtual Threads, and outputs clean JSON fields.
- **Strict Security Rule**: Never log raw passwords, JWT tokens, TOTP secrets, or Midtrans/Cloudflare secret keys.
- **Centralized Log Aggregation**: Host `bootRun` processes write JSON logs to `./logs/*.log`, and **Promtail** ships them to **Grafana + Loki** in `docker-compose.yaml`, filterable by `job="services"` or `traceId`.

---

## 4. GraalVM Native Image Considerations (Hybrid Approach)

| Aspect | Standard Java 21 JVM | GraalVM Native Image |
| :--- | :--- | :--- |
| **Startup Time** | ~2 – 5 seconds per service | ~50 – 150 ms per service |
| **Memory Usage** | ~300 – 500 MB per container | ~50 – 120 MB per container |
| **Build Time** | Fast (5 – 15 seconds) | Heavy (2 – 5 mins *per service*, needs 4–8 GB RAM) |
| **Library Compatibility** | 100% out-of-the-box | Reflection-heavy libs (Eureka, OpenFeign, TOTP, Midtrans SDK) may need extra metadata |

**Recommendation**: Use **Standard Java 21 JVM** (+ **AppCDS** and **Virtual Threads** `spring.threads.virtual.enabled=true` to reduce memory footprint) during daily development, then experiment with **GraalVM Native Image** selectively on 1–2 services (such as `product-inventory-service` or `api-gateway`).
