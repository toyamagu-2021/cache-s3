variable "aws_region" {
  type        = string
  description = "Region for the cache bucket and the AWS provider."

  validation {
    condition     = can(regex("^[a-z]{2}-[a-z]+-[0-9]+$", var.aws_region))
    error_message = "aws_region must be an AWS region code such as ap-northeast-1."
  }
}

variable "bucket_name" {
  type        = string
  description = "Globally unique name for the cache bucket."

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]$", var.bucket_name)) && !strcontains(var.bucket_name, "..")
    error_message = "bucket_name must be a valid S3 bucket name."
  }
}

variable "object_prefix" {
  type        = string
  description = "Key prefix the role may use. The workflow sets CACHE_S3_PREFIX to <object_prefix>/<run_id>."
  default     = "e2e"

  validation {
    condition     = length(var.object_prefix) > 0 && !startswith(var.object_prefix, "/") && !endswith(var.object_prefix, "/") && !strcontains(var.object_prefix, "..")
    error_message = "object_prefix must be non-empty and must not start or end with a slash."
  }
}

variable "github_repository" {
  type        = string
  description = "GitHub repository that may assume the role, as owner/repo."

  validation {
    condition     = can(regex("^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$", var.github_repository))
    error_message = "github_repository must be owner/repo."
  }
}

variable "github_repository_id" {
  type        = string
  description = "Numeric GitHub repository id (repository_id claim)."

  validation {
    condition     = can(regex("^[0-9]+$", var.github_repository_id))
    error_message = "github_repository_id must be the numeric repository id."
  }
}

variable "github_owner_id" {
  type        = string
  description = "Numeric GitHub user or org id. Required when oidc_use_immutable_subject is true. Leave empty to skip the repository_owner_id condition."
  default     = ""
}

variable "oidc_use_immutable_subject" {
  type        = bool
  description = "True when the OIDC sub includes owner and repository ids."
  default     = true
}

variable "github_environment" {
  type        = string
  description = "GitHub Environment the workflow job must select."
  default     = "aws-e2e"

  validation {
    condition     = can(regex("^[A-Za-z0-9_.-]{1,64}$", var.github_environment))
    error_message = "github_environment must be 1-64 characters of letters, digits, dot, underscore, or hyphen."
  }
}

variable "allowed_ref" {
  type        = string
  description = "Git ref claim required to assume the role."
  default     = "refs/heads/main"

  validation {
    condition     = startswith(var.allowed_ref, "refs/")
    error_message = "allowed_ref must be a full git ref such as refs/heads/main."
  }
}

variable "extra_allowed_refs" {
  type        = list(string)
  description = "Additional exact refs that may assume the role. Use the release-please branch so its push can run AWS e2e. pull_request refs (refs/pull/<n>/merge) do not match."
  default     = []

  validation {
    condition     = alltrue([for ref in var.extra_allowed_refs : startswith(ref, "refs/")])
    error_message = "Each extra_allowed_refs entry must be a full git ref."
  }
}

variable "create_oidc_provider" {
  type        = bool
  description = "Create the account-wide GitHub OIDC provider. Leave false when token.actions.githubusercontent.com already exists."
  default     = false
}

variable "existing_oidc_provider_arn" {
  type        = string
  description = "ARN of the existing GitHub OIDC provider. Required when create_oidc_provider is false."
  default     = ""
}

variable "force_destroy" {
  type        = bool
  description = "Allow terraform destroy to delete remaining objects. Leave false."
  default     = false
}

variable "role_name" {
  type        = string
  description = "IAM role name. Empty uses cache-s3-<owner>-<repo>."
  default     = ""
}
