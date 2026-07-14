# Capstone Architecture & Design Decisions

## Architecture

Single-resource serverless data layer, provisioned via Terraform (AWS provider `~>5.0`) in `us-east-1`:

```mermaid
flowchart LR
    Client["Client / app code<br/>(AWS SDK)"] -->|"GetItem / PutItem<br/>on 'id'"| Table[("Amazon DynamoDB<br/>LearnerLab-OnDemand-Table<br/>PAY_PER_REQUEST")]
```

No compute or API layer is defined yet — the current infra is the data tier only: one DynamoDB table, partition key `id` (String), no GSIs/LSIs, no PITR, no CMK (default AWS-owned encryption). This is intentionally scoped small; see decisions and findings below for what was chosen and what's deferred.

## Three Decisions

**1. DynamoDB over RDS — Cost pillar.**
Chose DynamoDB for a single-key lookup access pattern with unpredictable, low-baseline traffic. Rejected RDS: RDS wins on ad-hoc/relational queries and joins, but it costs more idle (always-on instance, patching/capacity overhead) — DynamoDB has zero idle cost.

**2. On-demand (PAY_PER_REQUEST) over Provisioned capacity — Cost / Operational Excellence pillar.**
Chose on-demand because traffic is unknown and spiky in a lab environment. Rejected provisioned capacity: it's cheaper per-request at steady, predictable high volume, but requires capacity planning and risks throttling if traffic spikes unexpectedly.

**3. Single-region (us-east-1) over multi-region (Global Tables) — Reliability pillar.**
Chose single-region for simplicity and zero replication cost. Rejected Global Tables: multi-region protects against a regional outage and lowers latency for distributed users, but adds write-conflict resolution complexity and roughly doubles storage/replication cost — not justified at this workload's current scale.

## Findings (self-review) — accept or push back

1. **Hardcoded AWS credentials committed in `providers.tf` and `credentials.txt`.** Accept — real secret-exposure risk; fixed this pass (see commit).
2. **Duplicate `provider "aws"` block in `main.tf` and `providers.tf`.** Accept — invalid Terraform config that blocks `apply` entirely (explains the empty `terraform.tfstate`); fixed this pass.
3. **No point-in-time recovery (PITR) on the DynamoDB table.** Accept — cheap insurance against accidental writes/deletes; not yet fixed, tracked as follow-up.
4. **No customer-managed KMS key for table encryption.** Push back — DynamoDB encrypts at rest by default with an AWS-owned key; a CMK adds cost and key-management overhead with no material benefit at this workload's sensitivity and scale.
5. **No tags on the table for cost allocation/ownership.** Accept — low-cost fix, deferred to follow-up.
6. **Local Terraform state instead of a remote backend (S3 + lock table).** Accept for now, push back on urgency — fine for a solo lab exercise, doesn't scale to team use; needs an S3 bucket outside current scope, tracked as follow-up.

## Fixed this pass

Removed hardcoded AWS credentials from `providers.tf`, deleted `credentials.txt` from version control via `.gitignore`, and collapsed the duplicate `provider "aws"` block into one. See the fix commit in this repo.
