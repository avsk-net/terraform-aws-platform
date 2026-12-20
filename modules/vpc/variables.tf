variable "name" {
  description = "Prefix for resource names, for example platform-dev."
  type        = string
  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{2,30}$", var.name))
    error_message = "name must be 3 to 31 characters: lowercase letters, digits and hyphens, starting with a letter."
  }
}

variable "cidr_block" {
  description = "VPC CIDR. A /16 leaves room for 3 tiers x 3 AZs of /20 subnets."
  type        = string
  validation {
    condition     = can(cidrhost(var.cidr_block, 0)) && tonumber(split("/", var.cidr_block)[1]) == 16
    error_message = "cidr_block must be a valid IPv4 CIDR with a /16 prefix."
  }
}

variable "azs" {
  description = "Availability zones to spread the three tiers across (2 or 3)."
  type        = list(string)
  validation {
    condition     = length(var.azs) >= 2 && length(var.azs) <= 3
    error_message = "Use 2 or 3 availability zones: one is a single point of failure, more than 3 is not supported by the subnet plan."
  }
}

variable "single_nat_gateway" {
  description = "One NAT gateway for all AZs (cheap, dev) instead of one per AZ (resilient, prod)."
  type        = bool
  default     = true
}

variable "flow_logs_retention_days" {
  description = "CloudWatch retention for VPC flow logs. One year is the default: incident investigations look back further than a month."
  type        = number
  default     = 365
}

variable "tags" {
  description = "Extra tags. The mandatory ones (Environment, Owner, CostCenter) come from the provider's default_tags, see docs/adr/0003."
  type        = map(string)
  default     = {}
}

variable "encrypt_flow_logs" {
  description = "Encrypt the flow log group with a customer-managed key. Only switch off where the platform cannot (LocalStack Community does not implement CloudWatch Logs AssociateKmsKey)."
  type        = bool
  default     = true
}
