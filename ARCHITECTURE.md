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

Client calls `GET /rates` → API Gateway invokes the `rate_lookup` Lambda → Lambda reads the provider API key from Secrets Manager, calls the external rate API for USD-based rates against EUR/GBP/JPY, and writes one item per currency pair to the existing DynamoDB table (partition key `id`, no GSIs/LSIs, no PITR, default AWS-owned encryption).

## Three Decisions

**1. DynamoDB over RDS — Cost pillar.**
Chose DynamoDB for a single-key lookup access pattern (write-heavy, append-style rate history) with unpredictable, low-baseline traffic. Rejected RDS: RDS wins on ad-hoc/relational queries and joins, but it costs more idle (always-on instance, patching/capacity overhead) — DynamoDB has zero idle cost.

**2. API Gateway HTTP API over a Lambda Function URL — Operational Excellence pillar.**
Chose API Gateway HTTP API as the trigger. Rejected a bare Lambda Function URL: a Function URL is simpler to wire up, but IAM-authorized URLs require every caller to SigV4-sign requests, and open (`NONE` auth) URLs skip API Gateway's built-in request routing, throttling, and stage-based deploys — features this capstone gets for free with HTTP API at negligible extra cost.

**3. Secrets Manager over an environment-variable-literal API key — Security pillar.**
Chose Secrets Manager, read by the Lambda at invocation time. Rejected embedding the key directly as a Lambda environment variable string: env vars are visible in plaintext to anyone with `lambda:GetFunctionConfiguration` and in the Lambda console — the same class of mistake as the hardcoded AWS credentials found and fixed in `providers.tf` (see findings below). Secrets Manager centralizes rotation and access control instead.

## Findings (self-review) — accept or push back

1. **Hardcoded AWS credentials committed in `providers.tf` and `credentials.txt`.** Accept — real secret-exposure risk; fixed (see fix commit).
2. **Duplicate `provider "aws"` block in `main.tf` and `providers.tf`.** Accept — invalid Terraform config that blocks `apply` entirely (explains the empty `terraform.tfstate`); fixed.
3. **No point-in-time recovery (PITR) on the DynamoDB table.** Accept — cheap insurance against accidental writes/deletes; not yet fixed, tracked as follow-up.
4. **No customer-managed KMS key for table encryption.** Push back — DynamoDB encrypts at rest by default with an AWS-owned key; a CMK adds cost and key-management overhead with no material benefit at this workload's sensitivity and scale.
5. **No tags on any resource for cost allocation/ownership.** Accept — low-cost fix, deferred to follow-up.
6. **Local Terraform state instead of a remote backend (S3 + lock table).** Accept for now, push back on urgency — fine for a solo lab exercise, doesn't scale to team use; needs an S3 bucket outside current scope.
7. **Lambda runs under the shared `LabRole` instead of a least-privilege custom role.** Push back for this environment — AWS Academy Learner Lab accounts cannot create IAM roles/policies, so `LabRole` is the only option available; would be a hard accept (fix required) on any non-lab AWS account.
8. **`/rates` endpoint has no auth, throttling, or usage plan — anyone with the URL can invoke it.** Accept — no sensitive data is exposed by the response itself, but an API Gateway usage plan + API key (or a Cognito authorizer) should be added before this ever leaves a lab context, to prevent abuse of the external rate-provider quota.

## Fixed this pass

Removed hardcoded AWS credentials from `providers.tf`, deleted `credentials.txt` from version control via `.gitignore`, and collapsed the duplicate `provider "aws"` block into one. See the fix commit in this repo.

## Added this pass

Built the compute/API layer required by the assignment: `rate_lookup` Lambda (`lambda/rate_lookup.py`), Secrets Manager secret for the provider API key, and an API Gateway HTTP API (`GET /rates`) — see `api.tf`, `variables.tf`, `outputs.tf`.
