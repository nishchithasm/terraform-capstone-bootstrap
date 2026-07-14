variable "exchangerate_api_key" {
  description = "API key for v6.exchangerate-api.com. Pass at apply time via -var or TF_VAR_exchangerate_api_key — never hardcode this."
  type        = string
  sensitive   = true
}
