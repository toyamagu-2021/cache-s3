# Apply the AWS end-to-end stack

This example creates one S3 bucket and one GitHub OIDC role for the opt-in AWS check. It creates no budget.

The bucket blocks public access, enforces bucket-owner ownership, encrypts with SSE-S3 AES256, denies non-TLS requests, and leaves versioning off. Objects under `e2e/` expire after 7 days. Incomplete multipart uploads abort after 1 day. `force_destroy` defaults to false.

The role can list, read, write, and delete objects only under `e2e/`. `PutObject` is not limited by object tags. An empty `role_name` renders `cache-s3-toyamagu-2021-cache-s3`.

Do not commit `terraform.tfvars`, `backend.s3.hcl`, `override.tf`, or any state file.

## Initialize

Copy the examples, then initialize Terraform with the backend file.

```bash
cd examples/terraform
cp terraform.tfvars.example terraform.tfvars
cp backend.s3.hcl.example backend.s3.hcl
terraform init -backend-config=backend.s3.hcl
```

## Apply

Apply the stack with your own AWS credentials. GitHub Actions does not apply this example.

```bash
terraform apply
```

## Create the environment

Create Environment `aws-e2e` with deployment branches `main` and `release-please--branches--main--components--cache`, and no required reviewers.

```bash
gh api --method PUT repos/toyamagu-2021/cache-s3/environments/aws-e2e --input - <<'EOF'
{
  "deployment_branch_policy": {
    "protected_branches": false,
    "custom_branch_policies": true
  }
}
EOF

gh api --method POST \
  repos/toyamagu-2021/cache-s3/environments/aws-e2e/deployment-branch-policies \
  -f name=main \
  -f type=branch

gh api --method POST \
  repos/toyamagu-2021/cache-s3/environments/aws-e2e/deployment-branch-policies \
  -f name=release-please--branches--main--components--cache \
  -f type=branch
```

## Set the variables

Set the three environment variables. `AWS_ROLE_ARN` and `CACHE_S3_BUCKET` come from the outputs. `AWS_REGION` is the region you applied.

```bash
gh variable set AWS_ROLE_ARN --env aws-e2e --body "$(terraform output -raw role_arn)"
gh variable set CACHE_S3_BUCKET --env aws-e2e --body "$(terraform output -raw bucket_name)"
gh variable set AWS_REGION --env aws-e2e --body "ap-northeast-1"
```

Set the repository variable `AWS_E2E_ENABLED` to `true`. The workflow reads it before selecting the environment, so it is not an environment variable.

```bash
gh variable set AWS_E2E_ENABLED --body "true"
```

## Dispatch

Dispatch AWS e2e on `main` after `.github/workflows/aws-e2e.yml` is on `main`.

```bash
gh workflow run aws-e2e.yml --ref main
```

A green run shows that restored `cache-dir/file.txt` is `alpha`, and the run prefix is deleted.

A push to `main` can assume the role, but that trigger stays commented so ordinary `main` pushes do not call AWS.

The workflow also runs on a push to `release-please--branches--main--components--cache`. release-please pushes that branch to open or update a release pull request, and the check is attached to that commit. Both `main` and `release-please--branches--main--components--cache` must be listed in the `aws-e2e` deployment branch policy, and `extra_allowed_refs` must include `refs/heads/release-please--branches--main--components--cache`. Run `terraform apply` after updating `extra_allowed_refs` so the IAM role trust policy allows that ref.

Pull requests still cannot assume the role: their OIDC `ref` is `refs/pull/<n>/merge`, which is not an allowed ref, and the workflow has no `pull_request` trigger.
