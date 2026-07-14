# Capstone Architecture & Design Decisions

## Architecture

Currency exchange rate tracker: an HTTP API triggers a Lambda function that calls an external rate provider and records results in DynamoDB. Provisioned via Terraform (AWS provider `~>5.0`) in `us-east-1`.

```mermaid
flowchart LR
    Client["Client"] -->|"GET /rates"| API["API Gateway<br/>HTTP API"]
    API --> Lambda["Lambda<br/>rate_lookup"]
    Lambda -->|"read API key"| Secrets[("Secrets Manager<br/>exchangerate-api-key")]
    Lambda -->|"latest rates"| External(["ExchangeRate-API<br/>(external)"])
    Lambda -->|"PutItem"| Table[("DynamoDB<br/>LearnerLab-OnDemand-Table<br/>PAY_PER_REQUEST")]
```

Client calls `GET /rates` → API Gateway invokes the Lambda → Lambda reads the provider API key from Secrets Manager, calls the external rate API for USD-based rates against EUR/GBP/JPY, and writes one item per currency pair to the DynamoDB table (partition key `id`, no GSIs/LSIs, no PITR, default AWS-owned encryption).

## Three Decisions

**1. DynamoDB over RDS — Cost pillar.**
Chose DynamoDB for a single-key lookup access pattern (write-heavy, append-style rate history) with unpredictable, low-baseline traffic. Rejected RDS: RDS wins on ad-hoc/relational queries and joins, but it costs more idle (always-on instance, patching/capacity overhead) — DynamoDB has zero idle cost.

**2. API Gateway HTTP API over a Lambda Function URL — Operational Excellence pillar.**
Chose API Gateway HTTP API as the trigger. Rejected a bare Lambda Function URL: a Function URL is simpler to wire up, but IAM-authorized URLs require every caller to SigV4-sign requests, and open (`NONE` auth) URLs skip API Gateway's built-in request routing, throttling, and stage-based deploys — features this capstone gets for free with HTTP API at negligible extra cost.

**3. Secrets Manager over an environment-variable-literal API key — Security pillar.**
Chose Secrets Manager, read by the Lambda at invocation time. Rejected embedding the key directly as a Lambda environment variable string: env vars are visible in plaintext to anyone with `lambda:GetFunctionConfiguration` and in the Lambda console — the same class of mistake as the hardcoded AWS credentials found and fixed in this repo (see findings.md). Secrets Manager centralizes rotation and access control instead.
