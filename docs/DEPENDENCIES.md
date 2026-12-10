# Complete Dependency List per Module (Gradle Groovy)

## 1. BOM & Platform Versions (`build.gradle` root)

Proyek ini menggunakan **BOM management di root `build.gradle`** (bukan `gradle/libs.versions.toml`):

```groovy
Java Toolchain : 21
Gradle Wrapper : 9.9.3
Spring Boot    : 4.2.0   (spring-boot-dependencies)
Spring Cloud   : 2026.0.0 (spring-cloud-dependencies)
```

> [!IMPORTANT]
> **Spring Boot 4 Modular Starters:**
> Di Spring Boot 4, starter bersifat modular. Gunakan `spring-boot-starter-webmvc` (bukan `-web`), `spring-boot-starter-rabbitmq` (bukan `-amqp`), `spring-boot-starter-flyway`, dan test starter spesifik (`spring-boot-starter-webmvc-test`, `spring-boot-starter-data-jpa-test`, dll.).

---

## 2. Shared Dependencies (All 6 Runnable Microservices)

- `org.springframework.boot:spring-boot-starter-actuator` *(healthchecks & metrics)*
- `io.micrometer:micrometer-observation`
- `io.micrometer:micrometer-tracing-bridge-brave` *(distributed `traceId` / `spanId` propagation)*
- `org.projectlombok:lombok` *(`compileOnly` / `annotationProcessor`)*
- `org.mapstruct:mapstruct:1.6.3` + `org.mapstruct.extensions.spring:mapstruct-spring-annotations:2.0.0` *(optional per service)*
- `testImplementation`: `org.springframework.boot:spring-boot-starter-*-test`, `org.springframework.boot:spring-boot-testcontainers`, `org.testcontainers:testcontainers-junit-jupiter`, `org.testcontainers:testcontainers-postgresql`

---

## 3. Per-Module Dependencies

| Module | Dependencies |
| :--- | :--- |
| **`common-lib`** *(plain `java-library`, **NO** Spring Boot plugin)* | • `api 'org.springframework:spring-web'` *(ProblemDetail, `@RestControllerAdvice`, `HttpStatus` — tanpa Tomcat/MVC agar aman untuk WebFlux Gateway)*<br>• `api 'org.slf4j:slf4j-api'` *(MDC `traceId`/`userId`)*<br>• `compileOnly 'org.springframework.boot:spring-boot-autoconfigure'`<br>• `compileOnly 'jakarta.servlet:jakarta.servlet-api'` *(servlet-only filter/handler aktif via `@ConditionalOnWebApplication(type = SERVLET)`)*<br>• `compileOnly 'jakarta.validation:jakarta.validation-api'`<br>• `testImplementation 'org.springframework.boot:spring-boot-starter-test'` |
| **`service-registry`** | • `org.springframework.boot:spring-boot-starter-actuator`<br>• `org.springframework.cloud:spring-cloud-starter-netflix-eureka-server` |
| **`api-gateway`** *(WebFlux — **jangan** tambah `starter-webmvc`)* | • `project(':common-lib')`<br>• `org.springframework.cloud:spring-cloud-starter-gateway-server-webflux`<br>• `org.springframework.cloud:spring-cloud-starter-netflix-eureka-client`<br>• `org.springframework.boot:spring-boot-starter-data-redis-reactive` *(Rate Limiter & JWT blacklist check)*<br>• `io.jsonwebtoken:jjwt-api`, `jjwt-impl`, `jjwt-jackson` (`0.13.0`)<br>• `org.springdoc:springdoc-openapi-starter-webflux-ui` *(optional Swagger aggregation, versi Boot 4)* |
| **`auth-user-service`** | • `project(':common-lib')`<br>• `org.springframework.boot:spring-boot-starter-webmvc`<br>• `org.springframework.boot:spring-boot-starter-security`<br>• `org.springframework.boot:spring-boot-starter-data-jpa`<br>• `org.springframework.boot:spring-boot-starter-data-redis` *(ganti `starter-session-data-redis` — stateless, cukup `StringRedisTemplate`)*<br>• `org.springframework.boot:spring-boot-starter-validation`<br>• `org.springframework.boot:spring-boot-starter-flyway` + `org.flywaydb:flyway-database-postgresql`<br>• `org.postgresql:postgresql` (`runtimeOnly`)<br>• `org.springframework.cloud:spring-cloud-starter-netflix-eureka-client`<br>• `io.jsonwebtoken:jjwt-api`, `jjwt-impl`, `jjwt-jackson` (`0.13.0`)<br>• `com.eatthepath:java-otp:1.0.0`, `com.github.kenglxn.QRGen:javase:3.0.1` *(via `jitpack.io`)*, `commons-codec:commons-codec:1.23.0` |
| **`product-inventory-service`** | • `project(':common-lib')`<br>• `org.springframework.boot:spring-boot-starter-webmvc`<br>• `org.springframework.boot:spring-boot-starter-data-jpa`<br>• `org.springframework.boot:spring-boot-starter-data-redis` *(product caching — ganti `starter-session-data-redis`)*<br>• `org.springframework.boot:spring-boot-starter-validation`<br>• `org.springframework.boot:spring-boot-starter-flyway` + `org.flywaydb:flyway-database-postgresql`<br>• `org.postgresql:postgresql` (`runtimeOnly`)<br>• `org.springframework.cloud:spring-cloud-starter-netflix-eureka-client`<br>• `software.amazon.awssdk:s3` *(Cloudflare R2 upload)*<br>• *(Catatan: `spring-boot-starter-rabbitmq` tidak diperlukan di sini karena stock release dipanggil idempotent via Feign oleh `order-checkout-service`)* |
| **`order-checkout-service`** | • `project(':common-lib')`<br>• `org.springframework.boot:spring-boot-starter-webmvc`<br>• `org.springframework.boot:spring-boot-starter-data-jpa`<br>• `org.springframework.boot:spring-boot-starter-rabbitmq` *(RabbitMQ `PaymentResultEvent` consumer + DLQ)*<br>• `org.springframework.boot:spring-boot-starter-validation`<br>• `org.springframework.boot:spring-boot-starter-flyway` + `org.flywaydb:flyway-database-postgresql`<br>• `org.postgresql:postgresql` (`runtimeOnly`)<br>• `org.springframework.cloud:spring-cloud-starter-netflix-eureka-client`<br>• `org.springframework.cloud:spring-cloud-starter-openfeign`<br>• `org.springframework.cloud:spring-cloud-starter-circuitbreaker-resilience4j`<br>• `io.github.openfeign:feign-micrometer` *(propagate `traceId` on Feign calls)* |
| **`payment-service`** | • `project(':common-lib')`<br>• `org.springframework.boot:spring-boot-starter-webmvc`<br>• `org.springframework.boot:spring-boot-starter-data-jpa`<br>• `org.springframework.boot:spring-boot-starter-rabbitmq` *(RabbitMQ `PaymentResultEvent` publisher)*<br>• `org.springframework.boot:spring-boot-starter-validation`<br>• `org.springframework.boot:spring-boot-starter-flyway` + `org.flywaydb:flyway-database-postgresql`<br>• `org.postgresql:postgresql` (`runtimeOnly`)<br>• `org.springframework.cloud:spring-cloud-starter-netflix-eureka-client` |
