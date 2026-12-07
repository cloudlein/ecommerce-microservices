# Complete Dependency List per Module (Gradle Groovy)

## 1. Version Catalog (`gradle/libs.versions.toml`)
```toml
[versions]
springBoot = "3.4.2"
springCloud = "2024.0.0"
jjwt = "0.12.6"
totp = "1.7.1"
awsSdkS3 = "2.29.51"
springdoc = "2.8.4"
```

---

## 2. Shared Dependencies (All 6 Runnable Microservices)
- `org.springframework.boot:spring-boot-starter-actuator` (healthchecks & metrics)
- `io.micrometer:micrometer-tracing-bridge-brave` (distributed `traceId` / `spanId` propagation)
- `org.projectlombok:lombok` *(optional, `compileOnly` / `annotationProcessor`)*
- `testImplementation`: `org.springframework.boot:spring-boot-starter-test`, `org.springframework.boot:spring-boot-testcontainers`, `org.testcontainers:junit-jupiter`

---

## 3. Per-Module Dependencies

| Module | Dependencies (`implementation`) |
| :--- | :--- |
| **`common-lib`** *(plain `java-library`)* | • `org.springframework.boot:spring-boot-starter-web` *(compileOnly / api for `ResponseEntity` & `@RestControllerAdvice`)*<br>• `org.springframework.boot:spring-boot-starter-validation` *(Jakarta Bean Validation)*<br>• `com.fasterxml.jackson.core:jackson-databind` |
| **`service-registry`** | • `org.springframework.cloud:spring-cloud-starter-netflix-eureka-server` |
| **`api-gateway`** | • `project(':common-lib')`<br>• `org.springframework.cloud:spring-cloud-starter-gateway`<br>• `org.springframework.cloud:spring-cloud-starter-netflix-eureka-client`<br>• `org.springframework.boot:spring-boot-starter-data-redis-reactive` *(Rate Limiter & JWT blacklist check)*<br>• `io.jsonwebtoken:jjwt-api`, `jjwt-impl`, `jjwt-jackson` (`0.12.6`)<br>• `org.springdoc:springdoc-openapi-starter-webflux-ui` *(optional Swagger aggregation)* |
| **`auth-user-service`** | • `project(':common-lib')`<br>• `org.springframework.boot:spring-boot-starter-web`<br>• `org.springframework.boot:spring-boot-starter-security`<br>• `org.springframework.boot:spring-boot-starter-data-jpa`<br>• `org.springframework.boot:spring-boot-starter-data-redis`<br>• `org.springframework.boot:spring-boot-starter-validation`<br>• `org.springframework.cloud:spring-cloud-starter-netflix-eureka-client`<br>• `org.flywaydb:flyway-core` + `org.flywaydb:flyway-database-postgresql`<br>• `org.postgresql:postgresql` (`runtimeOnly`)<br>• `io.jsonwebtoken:jjwt-api`, `jjwt-impl`, `jjwt-jackson` (`0.12.6`)<br>• `dev.samstevens.totp:totp-spring-boot-starter` (`1.7.1`) |
| **`product-inventory-service`** | • `project(':common-lib')`<br>• `org.springframework.boot:spring-boot-starter-web`<br>• `org.springframework.boot:spring-boot-starter-data-jpa`<br>• `org.springframework.boot:spring-boot-starter-data-redis` *(product caching)*<br>• `org.springframework.boot:spring-boot-starter-amqp` *(RabbitMQ stock release consumer)*<br>• `org.springframework.boot:spring-boot-starter-validation`<br>• `org.springframework.cloud:spring-cloud-starter-netflix-eureka-client`<br>• `org.flywaydb:flyway-core` + `org.flywaydb:flyway-database-postgresql`<br>• `org.postgresql:postgresql` (`runtimeOnly`)<br>• `software.amazon.awssdk:s3` (`2.29.51` — Cloudflare R2 upload) |
| **`order-checkout-service`** | • `project(':common-lib')`<br>• `org.springframework.boot:spring-boot-starter-web`<br>• `org.springframework.boot:spring-boot-starter-data-jpa`<br>• `org.springframework.boot:spring-boot-starter-amqp` *(RabbitMQ payment status consumer)*<br>• `org.springframework.boot:spring-boot-starter-validation`<br>• `org.springframework.cloud:spring-cloud-starter-netflix-eureka-client`<br>• `org.springframework.cloud:spring-cloud-starter-openfeign`<br>• `org.springframework.cloud:spring-cloud-starter-circuitbreaker-resilience4j`<br>• `io.github.openfeign:feign-micrometer` *(propagate `traceId` on Feign calls)*<br>• `org.flywaydb:flyway-core` + `org.flywaydb:flyway-database-postgresql`<br>• `org.postgresql:postgresql` (`runtimeOnly`) |
| **`payment-service`** | • `project(':common-lib')`<br>• `org.springframework.boot:spring-boot-starter-web`<br>• `org.springframework.boot:spring-boot-starter-data-jpa`<br>• `org.springframework.boot:spring-boot-starter-amqp` *(RabbitMQ payment event publisher)*<br>• `org.springframework.boot:spring-boot-starter-validation`<br>• `org.springframework.cloud:spring-cloud-starter-netflix-eureka-client`<br>• `org.flywaydb:flyway-core` + `org.flywaydb:flyway-database-postgresql`<br>• `org.postgresql:postgresql` (`runtimeOnly`) |
