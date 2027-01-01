<p align="center">
  <img src="docs/assets/banner.svg" alt="Cloud Security Engineering Lab: write it insecure, detect it, fix it, prove it" width="100%">
</p>

<p align="center">
  <a href="https://github.com/abdhkarim/cloud-security-engineering-lab/actions/workflows/terraform-security.yml"><img alt="Terraform security pipeline status" src="https://github.com/abdhkarim/cloud-security-engineering-lab/actions/workflows/terraform-security.yml/badge.svg?branch=main"></a>
  <img alt="Terraform 1.12" src="https://img.shields.io/badge/Terraform-1.12-7B42BC?logo=terraform&logoColor=white">
  <img alt="AWS provider 6.x" src="https://img.shields.io/badge/AWS_provider-6.x-FF9900">
  <img alt="Scanned with Checkov" src="https://img.shields.io/badge/scanned_with-Checkov-4051B5">
  <img alt="Cloud cost: zero" src="https://img.shields.io/badge/cloud_cost-%E2%82%AC0-2E7D32">
  <img alt="Status: in progress" src="https://img.shields.io/badge/status-in_progress-B26A00">
</p>

A hands-on lab about securing AWS infrastructure **as code**. I write deliberately vulnerable Terraform, detect the flaws with static analysis, then fix them and document why each control matters.

> [!IMPORTANT]
> **This code has never been deployed to a real AWS account.** It uses fake credentials and runs only on a laptop and in GitHub Actions. Results come from static analysis and `terraform plan`, not from live infrastructure.

> [!WARNING]
> Everything in `terraform/examples/insecure/` is **vulnerable on purpose**. Do not reuse it.

## Contents

[Project status](#project-status) · [Architecture](#architecture) · [Quick start](#quick-start) · [Case study](#case-study-the-leaky-s3-bucket) · [Before and after](#before-and-after) · [Security pipeline](#security-pipeline) · [What the results prove](#what-the-results-prove) · [Design decisions](#design-decisions) · [Certification mapping](#certification-mapping) · [Structure](#repository-structure)

## Project status

| | Component | Goal | Status |
|:-:|---|---|---|
| **A** | **Secure Terraform infrastructure** | Reusable modules for S3, KMS, IAM, VPC and security groups | 🟡 S3 example: insecure and hardened |
| **B** | **IAM Security Auditor** | Python tool that scores risky IAM policies and exports JSON and HTML reports | ⚪ Planned |
| **C** | **DevSecOps pipeline** | GitHub Actions checks on every pull request | 🟢 Running and required |

<details>
<summary><b>Detailed roadmap</b></summary>

- [x] Pinned toolchain and provider lock file
- [x] Insecure S3 example, scanned with Checkov
- [x] Hardened version of the S3 example, with a before/after comparison
- [x] CI pipeline with required checks: format, validate, TFLint, Checkov
- [ ] S3, KMS and IAM modules with `terraform test`
- [ ] IAM Security Auditor with unit tests
- [ ] VPC, security groups, state and workspaces
- [ ] Threat model and control mapping to PCI DSS and MAS TRM
- [ ] Detection exercises on synthetic CloudTrail logs

</details>

## Architecture

### How the lab works

<p align="center">
  <img src="docs/assets/workflow.svg" alt="Workflow. On a laptop: write Terraform, validate and plan it, scan it with Checkov, then fix or document each finding. On every pull request: GitHub Actions repeats the checks, and a failed check blocks the merge. The IAM auditor is planned." width="100%">
</p>

1. **Write** Terraform code, vulnerable on purpose.
2. **Validate and plan** it with fake credentials: nothing reaches AWS.
3. **Scan** it with Checkov to find security problems.
4. **Fix** each finding, or accept it with a written reason.
5. **Open a pull request**: GitHub repeats the checks and blocks the merge if one fails.

### Target design

This is where the lab is heading. Only the data bucket is written today, and **nothing is deployed**.

<p align="center">
  <img src="docs/assets/target-architecture.svg" alt="Target AWS design: a workload in a private subnet reaches an encrypted S3 bucket through a VPC endpoint, using an IAM role. KMS controls the key. CloudTrail and S3 access logs go to a separate log bucket." width="100%">
</p>

| Service | Role in the design | Question it answers |
|---|---|---|
| **VPC and security group** | Keep the workload off the internet | Who can reach it? |
| **S3 endpoint** | Reach S3 without crossing the internet | Which path does the data take? |
| **IAM role** | Temporary credentials with minimal rights | What is it allowed to do? |
| **S3 data bucket** | Store the data, never public | Where is the data? |
| **KMS key** | Control and audit decryption | Who can read it? |
| **CloudTrail and log bucket** | Keep evidence in a separate place | What happened? |

## Quick start

**Requirements:** macOS or Linux, [tfenv](https://github.com/tfutils/tfenv) and [uv](https://docs.astral.sh/uv/). No AWS account, no credit card.

```bash
git clone https://github.com/abdhkarim/cloud-security-engineering-lab.git
cd cloud-security-engineering-lab

tfenv install                            # reads .terraform-version
uv tool install --python 3.12 checkov    # isolated environment

cd terraform/examples/insecure
terraform init
terraform validate
terraform plan
checkov -d . --compact --quiet
```

Expected output:

```text
Plan: 2 to add, 0 to change, 0 to destroy.
Passed checks: 5, Failed checks: 11, Skipped checks: 0
```

Checkov exits with an error code here. That is the point: the same behaviour blocks a pull request in the pipeline. Counts may change slightly with newer Checkov releases (tested with 3.4.20).

## Case study: the leaky S3 bucket

[`main.tf`](terraform/examples/insecure/main.tf) defines an S3 bucket and turns off all four S3 Block Public Access settings:

```hcl
resource "aws_s3_bucket_public_access_block" "leaky" {
  bucket = aws_s3_bucket.leaky.id

  block_public_acls       = false
  block_public_policy     = false
  ignore_public_acls      = false
  restrict_public_buckets = false
}
```

`terraform validate` accepts this code, because it checks that the configuration is **well formed**, not that it is **safe**. Checkov compares it with security policies and reports 11 failures.

**The risk.** These settings do not make the bucket public by themselves. They remove the safety net: one overly broad bucket policy is then enough to expose the data.

### Findings and triage

The priority column is my own assessment, not a Checkov severity.

| Priority | Check | What is missing |
|---|---|---|
| 🔴 **High** | `CKV_AWS_53` | Block new public ACLs |
| 🔴 **High** | `CKV_AWS_54` | Block public bucket policies |
| 🔴 **High** | `CKV_AWS_55` | Ignore existing public ACLs |
| 🔴 **High** | `CKV_AWS_56` | Restrict access to buckets with a public policy |
| 🔴 **High** | `CKV2_AWS_6` | An effective public access block on the bucket |
| 🟠 **Medium** | `CKV_AWS_18` | Access logging, needed to investigate an incident |
| 🟠 **Medium** | `CKV_AWS_21` | Versioning, to recover from deletion or overwrite |
| 🟠 **Medium** | `CKV_AWS_145` | Encryption with a KMS key |
| 🔵 **Context** | `CKV_AWS_144` | Cross-region replication |
| 🔵 **Context** | `CKV2_AWS_61` | Lifecycle configuration |
| 🔵 **Context** | `CKV2_AWS_62` | Event notifications |

A scanner finding is a starting point, not a verdict. S3 already encrypts new objects by default, so `CKV_AWS_145` is about **control over the key**, not about missing encryption. Cross-region replication depends on recovery needs and can even conflict with data residency rules.

## Before and after

[`examples/secure`](terraform/examples/secure/main.tf) is the hardened version of the same bucket.

<p align="center">
  <img src="docs/assets/s3-before-after.svg" alt="The same S3 bucket before and after hardening. Before: public access guardrails are off. After: public access is blocked, and encryption, versioning and lifecycle rules are set." width="100%">
</p>

| | Insecure | Hardened |
|---|:-:|:-:|
| Passed checks | 5 | **13** |
| Failed checks | 11 | **2** |
| Documented exceptions | 0 | **2** |

**Fixed:** all four public access settings, versioning, explicit encryption at rest (SSE-S3), expiry of old object versions after 30 days, and cleanup of unfinished uploads after 7 days.

**Not fixed, and why:**

| Check | Decision | Reason |
|---|---|---|
| `CKV_AWS_145` KMS encryption | Open | Planned with the KMS module |
| `CKV_AWS_18` Access logging | Open | Useful for investigations, but needs a separate log bucket |
| `CKV_AWS_144` Cross-region replication | Accepted | No cross-region recovery requirement for a lab bucket |
| `CKV2_AWS_62` Event notifications | Accepted | No workload consumes these events |

Accepted findings are suppressed in the code with a written reason. Open findings keep failing on purpose, so they stay visible.

## Security pipeline

[`terraform-security.yml`](.github/workflows/terraform-security.yml) runs on every pull request. All four checks are **required** to merge into `main`, with no bypass, even for the repository owner.

| Check | What it verifies |
|---|---|
| **Terraform (insecure)** and **Terraform (secure)** | Formatting, locked provider, valid configuration |
| **TFLint** | No unused code, missing types or values that AWS would reject |
| **Checkov** | No new finding in the hardened example, and the insecure example is still detected |

The workflow has read-only access to the code. Its GitHub Actions are pinned to a commit, because a tag can be moved.

### Lesson learned: detecting is not blocking

| Step | What happened | Evidence |
|:-:|---|---|
| **1** | I reintroduced a public access flaw to test the pipeline. Terraform accepted it, Checkov failed | [PR #10](https://github.com/abdhkarim/cloud-security-engineering-lab/pull/10) |
| **2** | I could still merge it, because the checks were not required yet. The flaw reached `main` | [PR #10](https://github.com/abdhkarim/cloud-security-engineering-lab/pull/10) |
| **3** | I reverted it through a new pull request, with all checks passing | [PR #11](https://github.com/abdhkarim/cloud-security-engineering-lab/pull/11) |
| **4** | I made the checks required, then tried the same flaw again. **GitHub refused the merge** | [PR #12](https://github.com/abdhkarim/cloud-security-engineering-lab/pull/12) |

Nothing was deployed at any point. The takeaway: an alert that can be ignored is not a control.

## What the results prove

| Method | Shows | Does not show |
|---|---|---|
| Static analysis | Known misconfigurations in the code | Runtime behaviour |
| `terraform plan` with fake credentials | What Terraform intends to create | That AWS would accept it |
| `terraform test` with mocks *(planned)* | Module logic | Real API responses |
| Local simulation with Moto *(planned)* | Resource lifecycle and state handling | Real IAM enforcement, encryption or networking |

## Design decisions

| Decision | Reason |
|---|---|
| **Fake AWS credentials** | The lab cannot create resources, generate costs or leak a real key |
| **Terraform pinned to 1.12** | Reproducible runs, and the version covered by the Terraform Associate (004) exam |
| **`.terraform.lock.hcl` committed** | Everyone gets the same provider, verified by checksum |
| **State and plan files ignored** | Both can contain secrets in plain text |
| **Insecure code kept in its own folder** | It can never be mistaken for a reusable module |

## Certification mapping

This lab supports my preparation for two exams. Only topics already covered are listed.

| Topic in this repository | Terraform Associate (004) | AWS Security – Specialty (SCS-C03) |
|---|---|---|
| Provider and version constraints, lock file | 2a | – |
| `init`, `validate`, `plan`, `fmt` | 3b, 3c, 3d, 3g | – |
| Resource references, implicit and explicit dependencies | 4b, 4f | – |
| S3 public access, encryption, versioning and lifecycle | 4a | Domain 5: Data Protection |

## Repository structure

```text
.
├── .github/workflows/              # Security pipeline
├── .terraform-version              # Terraform version, read by tfenv
├── .tflint.hcl                     # TFLint rules
├── docs/assets/                    # Diagrams and banner
└── terraform/examples/
    ├── insecure/                   # Deliberately vulnerable S3 bucket
    └── secure/                     # Hardened version of the same bucket
        ├── versions.tf             # Terraform and provider constraints
        ├── main.tf                 # Resources
        └── .terraform.lock.hcl     # Exact provider version and checksums
```

## Author

**Abdallah Karim** · AWS Certified Solutions Architect – Associate

[GitHub](https://github.com/abdhkarim) · [LinkedIn](https://www.linkedin.com/in/karimabd)

---

<sub>AWS service icons come from the AWS Architecture Icons. Product names and logos belong to their respective owners. This project is not affiliated with or endorsed by them.</sub>
