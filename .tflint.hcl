# Terraform rules: unused code, missing types, unpinned versions
plugin "terraform" {
  enabled = true
  preset  = "recommended"
}

# AWS rules: values that AWS would reject, such as an invalid instance type
plugin "aws" {
  enabled = true
  version = "0.50.0"
  source  = "github.com/terraform-linters/tflint-ruleset-aws"
}
