# Partial S3 backend. Copy backend.s3.hcl.example to backend.s3.hcl and pass it
# to terraform init. Do not commit backend.s3.hcl.
terraform {
  backend "s3" {}
}
