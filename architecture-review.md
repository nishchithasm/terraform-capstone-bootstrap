# Capstone Architecture & Design Decisions

## Architecture

Currency exchange rate tracker: an HTTP API triggers a Lambda function that calls ExchangeRate-API and records results in DynamoDB. Provisioned via Terraform (AWS provider `~>5.0`) in `us-east-1`.

```mermaid
flowchart LR
    Client["Client"] -->|"GET /rates"| API["API Gateway<br/>currency-rate-tracker-api"]
    API --> Lambda["Lambda<br/>currency-rate-tracker-fixed-response"]
    Lambda -->|"read API key"| Secrets[("Secrets Manager<br/>currency-rate-tracker/exchangerate-api-key")]
    Lambda -->|"latest rates (EUR base)"| External(["ExchangeRate-API<br/>(external)"])
    Lambda -->|"PutItem"| Table[("DynamoDB<br/>currency-rate-tracker-rates<br/>PAY_PER_REQUEST")]
```

Client calls `GET /rates` → API Gateway invokes `currency-rate-tracker-fixed-response` → Lambda reads the ExchangeRate-API key from Secrets Manager, fetches EUR-based rates for INR/USD/GBP, and writes one item per currency pair to DynamoDB (partition key `currency_pair`, sort key `recorded_at`).

## Three Decisions

**1. DynamoDB over RDS — Cost pillar.**
Chose DynamoDB for an append-style rate-history access pattern (one row per currency pair per fetch, keyed by `currency_pair` + `recorded_at`) with unpredictable, low-baseline traffic. Rejected RDS: RDS wins on ad-hoc/relational queries and joins, but it costs more idle (always-on instance, patching/capacity overhead) — DynamoDB has zero idle cost.

**2. API Gateway HTTP API over a Lambda Function URL — Operational Excellence pillar.**
Chose API Gateway HTTP API as the trigger. Rejected a bare Lambda Function URL: a Function URL is simpler to wire up, but IAM-authorized URLs require every caller to SigV4-sign requests, and open (`NONE` auth) URLs skip API Gateway's built-in request routing, throttling, and stage-based deploys — features this capstone gets for free with HTTP API at negligible extra cost.

**3. Secrets Manager over an environment-variable-literal API key — Security pillar.**
Chose Secrets Manager, read by the Lambda at invocation time. Rejected embedding the key directly as a Lambda environment variable string: env vars are visible in plaintext to anyone with `lambda:GetFunctionConfiguration` and in the Lambda console — the same class of mistake as the hardcoded AWS credentials found and fixed in this repo (see findings.md). Secrets Manager centralizes rotation and access control instead.
