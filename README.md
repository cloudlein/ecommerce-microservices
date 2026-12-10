# E-Commerce Microservices (Spring Boot + Gradle Monorepo)

A learning-focused **Spring Boot Microservices** e-commerce backend built as a **Gradle Multi-Project Monorepo (Groovy DSL)**. It demonstrates production-grade backend patterns—service discovery, API gateway routing, JWT + TOTP 2FA, Cloudflare Turnstile & Tunnel, optimistic stock locking, event-driven payment sagas with RabbitMQ & Midtrans Snap, Flyway database migrations, and centralized structured logging with Grafana Loki.

---

## Key Features

- **Monorepo Architecture (Gradle Groovy)**: Single repository managing independent Spring Boot microservices plus a shared `common-lib` module.
- **Security & Auth**:
  - Role-Based Access Control (`ROLE_CUSTOMER`, `ROLE_ADMIN`)
  - Stateless **JWT** (Access + Refresh Tokens) with Redis refresh token storage and logout blacklisting
  - **TOTP 2FA** (Google Authenticator QR setup, verification, and ephemeral `MFA_TEMP` token isolation)
  - **Cloudflare Turnstile** anti-bot verification on registration & login
- **Product & Inventory Management**:
  - Category & Product CRUD with soft deletes, Redis caching, and product image upload to **Cloudflare R2 (S3)**
  - Concurrent-safe, idempotent stock reservation (`UPDATE ... WHERE stock_qty >= :qty`) and `@Version` optimistic locking for admin edits, plus `stock_movements` audit logs
- **Checkout & Payment Saga**:
  - Idempotent checkout (`X-Idempotency-Key`) orchestrating stock reservation and **Midtrans Snap (Sandbox)** payment creation via OpenFeign + Resilience4j
  - Idempotent webhook verification (SHA-512 `signature_key`) publishing `PaymentResultEvent` to **RabbitMQ** to confirm orders or release reserved stock
- **Observability & Edge**:
  - Structured JSON logging (`logstash` format) with `traceId` / `spanId` propagation via **Micrometer Tracing**
  - Centralized log aggregation with **Grafana + Loki + Promtail**
  - **Cloudflare Tunnel (`cloudflared`)** for exposing the API Gateway over HTTPS

---

## Tech Stack

| Layer | Technology |
| :--- | :--- |
| **Language & Framework** | Java 21 LTS, Spring Boot 4.2.x, Spring Cloud 2026.0.x |
| **Build Tool** | Gradle 9.9.3 Multi-Project (Groovy DSL) |
| **API Gateway & Discovery** | Spring Cloud Gateway (WebFlux), Netflix Eureka, OpenFeign, Resilience4j |
| **Databases & Migrations** | PostgreSQL 17 (Database-per-Service), Flyway, Redis |
| **Messaging** | RabbitMQ (Outbox Relay + DLQ) |
| **Payment & Edge** | Midtrans Snap Sandbox, Cloudflare Turnstile, R2 & Tunnel |
| **Logging & Tracing** | SLF4J Fluent API, Micrometer Tracing (Brave), Grafana Loki + Promtail |
| **Containerization** | Docker & Docker Compose *(optional GraalVM Native Image on selected services)* |

---

## Services Overview

| Module | Port | Responsibility |
| :--- | :--- | :--- |
| `common-lib` | — | Shared DTOs, exceptions, security constants, and RabbitMQ event schemas |
| `service-registry` | `8761` | Netflix Eureka Server for service discovery |
| `api-gateway` | `8080` | Single entry point, JWT validation, Redis rate limiting, and routing |
| `auth-user-service` | `8081` | User & role management, JWT, TOTP 2FA, Cloudflare Turnstile (`auth_db`) |
| `product-inventory-service` | `8082` | Product/category CRUD, R2 image upload, stock reserve/release (`product_db`) |
| `order-checkout-service` | `8083` | Idempotent checkout, order lifecycle, RabbitMQ consumer (`order_db`) |
| `payment-service` | `8084` | Midtrans Snap integration, webhook verification, event publisher (`payment_db`) |

---

## Documentation Index

- [Architecture & Logging Design](docs/ARCHITECTURE.md)
- [REST API Specification](docs/API_SPEC.md)
- [Database Design (PostgreSQL + Flyway)](docs/DATABASE_DESIGN.md)
- [Gradle Dependencies](docs/DEPENDENCIES.md)
- [Implementation Task Checklist](docs/TASKS.md)

---

## Quick Start (Planned Workflow)

1. **Start Infrastructure (PostgreSQL, Redis, RabbitMQ, Loki, Promtail, Grafana)**:
   ```powershell
   cp env.example .env
   docker compose up -d postgres redis rabbitmq loki promtail grafana
   ```
2. **Build All Modules**:
   ```powershell
   .\gradlew.bat clean build
   ```
3. **Run Services Locally (in startup order: `service-registry` -> business services -> `api-gateway`)**:
   ```powershell
   .\gradlew.bat :service-registry:bootRun
   ```
4. **Access Dashboards**:
   - **API Gateway**: `http://localhost:8080`
   - **Eureka Registry**: `http://localhost:8761`
   - **RabbitMQ Management**: `http://localhost:15672`
   - **Grafana (Loki Logs)**: `http://localhost:3000`
