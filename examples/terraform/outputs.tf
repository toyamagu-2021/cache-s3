output "role_arn" {
  description = "IAM role ARN. Set the GitHub Environment variable AWS_ROLE_ARN to this value."
  value       = aws_iam_role.this.arn
}

output "bucket_name" {
  description = "Cache bucket name. Set the GitHub Environment variable CACHE_S3_BUCKET to this value."
  value       = aws_s3_bucket.this.id
}
