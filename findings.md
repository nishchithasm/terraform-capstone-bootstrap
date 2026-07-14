# Architecture Review Findings

1. **Accept:** Hardcoded AWS credentials were committed in the provider config and a separate `credentials.txt`. Real secret-exposure risk — fixed by removing hardcoded auth and excluding the credentials file via `.gitignore`.
2. **Accept:** `main.tf` and a separate providers file each declared a `provider "aws" {}` block. Invalid Terraform config that blocks `apply` entirely (explains why `terraform.tfstate` showed zero applied resources) — consolidated to one block.
3. **Accept:** No point-in-time recovery (PITR) on the DynamoDB table. Cheap insurance against accidental writes/deletes; not yet fixed, tracked as follow-up.
4. **Push back:** No customer-managed KMS key for table encryption. DynamoDB encrypts at rest by default with an AWS-owned key; a CMK adds cost and key-management overhead with no material benefit at this workload's sensitivity and scale.
5. **Accept:** No tags on any resource for cost allocation/ownership. Low-cost fix, deferred to follow-up.
6. **Push back (on urgency):** Local Terraform state instead of a remote backend (S3 + lock table). Fine for a lab exercise, doesn't scale to team use; needs an S3 bucket outside current scope.
7. **Push back (for this environment):** Lambda runs under the shared `LabRole` instead of a least-privilege custom role. AWS Academy Learner Lab accounts cannot create IAM roles/policies, so `LabRole` is the only option available; would be a hard accept (fix required) on any non-lab AWS account.
8. **Accept:** The `/rates` endpoint has no auth, throttling, or usage plan — anyone with the URL can invoke it. No sensitive data is exposed by the response itself, but an API Gateway usage plan + API key (or a Cognito authorizer) should be added before this leaves a lab context, to prevent abuse of the external rate-provider quota.
