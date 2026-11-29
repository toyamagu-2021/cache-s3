locals {
  owner          = split("/", var.github_repository)[0]
  repo           = split("/", var.github_repository)[1]
  role_name      = var.role_name != "" ? var.role_name : "cache-s3-${local.owner}-${local.repo}"
  subject_prefix = var.oidc_use_immutable_subject ? "repo:${local.owner}@${var.github_owner_id}/${local.repo}@${var.github_repository_id}" : "repo:${local.owner}/${local.repo}"
  sub            = "${local.subject_prefix}:environment:${var.github_environment}"
  # AWS no longer validates these thumbprints for token.actions.githubusercontent.com,
  # and the CreateOpenIDConnectProvider API still rejects an empty list.
  github_thumbprints = [
    "6938fd4d98bab03faadb97b34396831e3780aea1",
    "1c58a3a8518e8759bf075b76b750d4f2df264fcd",
  ]
  oidc_provider_arn = var.create_oidc_provider ? aws_iam_openid_connect_provider.github[0].arn : var.existing_oidc_provider_arn
}

resource "aws_s3_bucket" "this" {
  bucket        = var.bucket_name
  force_destroy = var.force_destroy
}

resource "aws_s3_bucket_public_access_block" "this" {
  bucket = aws_s3_bucket.this.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_ownership_controls" "this" {
  bucket = aws_s3_bucket.this.id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "this" {
  bucket = aws_s3_bucket.this.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_versioning" "this" {
  bucket = aws_s3_bucket.this.id

  versioning_configuration {
    status = "Suspended"
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "this" {
  bucket = aws_s3_bucket.this.id

  rule {
    id     = "expire-e2e"
    status = "Enabled"

    filter {
      prefix = "${var.object_prefix}/"
    }

    expiration {
      days = 7
    }

    abort_incomplete_multipart_upload {
      days_after_initiation = 1
    }
  }

  depends_on = [aws_s3_bucket_versioning.this]
}

data "aws_iam_policy_document" "tls" {
  statement {
    sid     = "DenyInsecureTransport"
    effect  = "Deny"
    actions = ["s3:*"]
    resources = [
      aws_s3_bucket.this.arn,
      "${aws_s3_bucket.this.arn}/*",
    ]

    principals {
      type        = "*"
      identifiers = ["*"]
    }

    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }
}

resource "aws_s3_bucket_policy" "tls" {
  bucket = aws_s3_bucket.this.id
  policy = data.aws_iam_policy_document.tls.json

  depends_on = [
    aws_s3_bucket_public_access_block.this,
    aws_s3_bucket_ownership_controls.this,
  ]
}

resource "aws_iam_openid_connect_provider" "github" {
  count = var.create_oidc_provider ? 1 : 0

  url             = "https://token.actions.githubusercontent.com"
  client_id_list  = ["sts.amazonaws.com"]
  thumbprint_list = local.github_thumbprints
}

data "aws_iam_policy_document" "trust" {
  statement {
    sid     = "GitHubActionsThisRepo"
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [local.oidc_provider_arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:repository"
      values   = [var.github_repository]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:repository_id"
      values   = [var.github_repository_id]
    }

    # STS maps repository_owner_id. Skip the key when the id is unset so a
    # classic (non-immutable) subject can still assume the role.
    dynamic "condition" {
      for_each = var.github_owner_id != "" ? [var.github_owner_id] : []
      content {
        test     = "StringEquals"
        variable = "token.actions.githubusercontent.com:repository_owner_id"
        values   = [condition.value]
      }
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:ref"
      values   = concat([var.allowed_ref], var.extra_allowed_refs)
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:environment"
      values   = [var.github_environment]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values   = [local.sub]
    }

    # Do not add token.actions.githubusercontent.com:workflow_ref or :event_name.
    # Those claims are unmapped, so StringEquals never matches and AssumeRole
    # is always denied. job_workflow_ref is omitted. GitHub includes it only
    # for reusable-workflow jobs, and these jobs are inline.
  }
}

data "aws_iam_policy_document" "s3" {
  statement {
    sid       = "ListE2EPrefix"
    effect    = "Allow"
    actions   = ["s3:ListBucket"]
    resources = [aws_s3_bucket.this.arn]

    condition {
      test     = "StringLike"
      variable = "s3:prefix"
      values = [
        "${var.object_prefix}/",
        "${var.object_prefix}/*",
      ]
    }
  }

  # PutObject is not tag-gated. This action does not tag objects.
  statement {
    sid    = "ObjectAccess"
    effect = "Allow"
    actions = [
      "s3:GetObject",
      "s3:PutObject",
      "s3:DeleteObject",
      "s3:AbortMultipartUpload",
      "s3:ListMultipartUploadParts",
    ]
    resources = ["${aws_s3_bucket.this.arn}/${var.object_prefix}/*"]
  }
}

resource "aws_iam_role" "this" {
  name                 = local.role_name
  description          = "GitHub Actions OIDC role for cache-s3 on ${var.bucket_name}."
  assume_role_policy   = data.aws_iam_policy_document.trust.json
  max_session_duration = 3600

  lifecycle {
    precondition {
      condition     = !var.create_oidc_provider || length(var.existing_oidc_provider_arn) == 0
      error_message = "Leave existing_oidc_provider_arn empty when create_oidc_provider is true."
    }

    precondition {
      condition     = var.create_oidc_provider || startswith(var.existing_oidc_provider_arn, "arn:aws:iam::")
      error_message = "Set existing_oidc_provider_arn when create_oidc_provider is false."
    }

    precondition {
      condition     = !var.oidc_use_immutable_subject || can(regex("^[0-9]+$", var.github_owner_id))
      error_message = "Immutable OIDC subjects require a numeric github_owner_id."
    }

    precondition {
      condition     = length(local.role_name) <= 64 && can(regex("^[A-Za-z0-9+=,.@_-]+$", local.role_name))
      error_message = "role_name must be a valid IAM role name of at most 64 characters."
    }
  }
}

resource "aws_iam_role_policy" "s3" {
  name   = "s3-cache"
  role   = aws_iam_role.this.id
  policy = data.aws_iam_policy_document.s3.json
}
