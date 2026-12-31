# SPDX-FileCopyrightText: 2026 BEAMOps Software Consultancy Limited
#
# SPDX-License-Identifier: Apache-2.0
#
# Plan-only: assertions read the policy document inputs, since the mocked json is fake.

mock_provider "aws" {
  mock_data "aws_iam_policy_document" {
    defaults = { json = "{}" }
  }
}

override_data {
  target = data.aws_iam_openid_connect_provider.github
  values = { arn = "arn:aws:iam::415856811352:oidc-provider/token.actions.githubusercontent.com" }
}

# Distinct documents, so swapped wiring fails.
override_data {
  target = data.aws_iam_policy_document.plan_trust
  values = { json = "{\"Id\":\"plan_trust\"}" }
}

override_data {
  target = data.aws_iam_policy_document.apply_trust
  values = { json = "{\"Id\":\"apply_trust\"}" }
}

override_data {
  target = data.aws_iam_policy_document.plan
  values = { json = "{\"Id\":\"plan\"}" }
}

override_data {
  target = data.aws_iam_policy_document.read
  values = { json = "{\"Id\":\"read\"}" }
}

override_data {
  target = data.aws_iam_policy_document.admin_read
  values = { json = "{\"Id\":\"admin_read\"}" }
}

override_data {
  target = data.terraform_remote_state.github
  values = { outputs = { repo_id = 1111111111 } }
}

override_data {
  target = data.aws_iam_role.gha
  values = { arn = "arn:aws:iam::415856811352:role/GHA" }
}

override_resource {
  target = aws_iam_policy.read
  values = { arn = "arn:aws:iam::415856811352:policy/nerves-terraform-read" }
}

override_resource {
  target = aws_kms_key.dnssec
  values = { arn = "arn:aws:kms:us-east-1:415856811352:key/mock" }
}

override_resource {
  target = aws_iam_role.mail_forwarder
  values = { arn = "arn:aws:iam::415856811352:role/nerves-mail-forwarder" }
}

override_resource {
  target = aws_iam_role.dl_alerts
  values = { arn = "arn:aws:iam::415856811352:role/nerves-dl-alerts" }
}

run "plan_role_is_read_only" {
  command = plan


  assert {
    condition     = aws_iam_role_policy.plan.policy == data.aws_iam_policy_document.plan.json
    error_message = "Plan role inline policy is not the plan document."
  }

  assert {
    condition = alltrue([
      for s in data.aws_iam_policy_document.plan.statement :
      coalesce(s.effect, "Allow") == "Allow" && s.not_actions == null && s.not_resources == null
    ])
    error_message = "Plan policy must be plain Allow statements."
  }

  # Writes only on the state lock file.
  assert {
    condition = alltrue([
      for s in data.aws_iam_policy_document.plan.statement :
      alltrue([for a in s.actions : contains(["s3:GetObject", "s3:ListBucket"], a)]) ||
      alltrue([for r in s.resources : endswith(r, ".tflock")])
    ])
    error_message = "Plan policy may only write the state lock file."
  }
}

run "reads_are_scoped" {
  command = plan

  assert {
    condition = (
      aws_iam_role_policy_attachment.plan_read.role == aws_iam_role.plan.name &&
      aws_iam_role_policy_attachment.plan_read.policy_arn == aws_iam_policy.read.arn &&
      aws_iam_role_policy_attachment.apply_read.role == aws_iam_role.apply.name &&
      aws_iam_role_policy_attachment.apply_read.policy_arn == aws_iam_policy.read.arn
    )
    error_message = "Both roles must attach the scoped read policy, not ReadOnlyAccess."
  }

  assert {
    condition = alltrue([
      for s in data.aws_iam_policy_document.read.statement :
      coalesce(s.effect, "Allow") == "Allow" && s.not_actions == null && s.not_resources == null &&
      alltrue([for a in s.actions : a != "*" && !endswith(a, ":*")])
    ])
    error_message = "Read policy must be plain Allow statements without service wildcards."
  }

  # Bucket ARNs only, so no object reads; the plan role reads objects only at the state key.
  assert {
    condition = alltrue(flatten([
      for s in concat(data.aws_iam_policy_document.read.statement, data.aws_iam_policy_document.plan.statement) : [
        for r in coalesce(s.resources, ["unscoped"]) :
        can(regex("^arn:aws:s3:::[^/*]+$", r)) ||
        contains([
          "arn:aws:s3:::nerves-tofu-state/nerves/terraform.tfstate",
          "arn:aws:s3:::nerves-tofu-state/nerves/terraform.tfstate.tflock",
          "arn:aws:s3:::nerves-tofu-state/bootstrap/ci.tfstate",
          "arn:aws:s3:::nerves-tofu-state/bootstrap/identity/terraform.tfstate",
          "arn:aws:s3:::nerves-tofu-state/github/terraform.tfstate",
        ], r)
      ]
      if anytrue([for a in s.actions : startswith(lower(a), "s3:")])
    ]))
    error_message = "S3 reads must target bucket ARNs or the state key, never other objects."
  }

  assert {
    condition = alltrue(flatten([
      for s in data.aws_iam_policy_document.read.statement : [
        for a in s.actions : !startswith(lower(a), "s3:getobject") && !startswith(lower(a), "logs:get") && !startswith(lower(a), "logs:filter")
      ]
    ]))
    error_message = "Read policy must not read S3 objects or log events."
  }
}

run "apply_role_iam_is_pass_role_only" {
  command = plan

  assert {
    condition = alltrue([
      for s in data.aws_iam_policy_document.apply.statement :
      s.not_actions == null if coalesce(s.effect, "Allow") == "Allow"
    ])
    error_message = "Apply policy must not Allow with not_actions."
  }

  assert {
    condition = flatten([
      for s in data.aws_iam_policy_document.apply.statement : [
        for a in s.actions : a if startswith(lower(a), "iam:") || a == "*"
      ] if coalesce(s.effect, "Allow") == "Allow"
    ]) == ["iam:PassRole"]
    error_message = "The only IAM action the apply role may Allow is iam:PassRole."
  }

  assert {
    condition     = aws_iam_role.mail_forwarder.name == "nerves-mail-forwarder" && aws_iam_role.dl_alerts.name == "nerves-dl-alerts"
    error_message = "Lambda roles must be nerves-mail-forwarder and nerves-dl-alerts."
  }

  assert {
    condition = alltrue([
      for s in data.aws_iam_policy_document.apply.statement :
      toset(s.resources) == toset([aws_iam_role.mail_forwarder.arn, aws_iam_role.dl_alerts.arn]) &&
      anytrue([
        for c in s.condition :
        c.test == "StringEquals" && c.variable == "iam:PassedToService" && toset(c.values) == toset(["lambda.amazonaws.com"])
      ])
      if coalesce(s.effect, "Allow") == "Allow" && contains(s.actions, "iam:PassRole")
    ])
    error_message = "iam:PassRole must be scoped to the Lambda roles and passed to Lambda only."
  }

  assert {
    condition = anytrue([
      for s in data.aws_iam_policy_document.apply.statement :
      s.effect == "Deny" && try(contains(s.actions, "iam:*"), false) &&
      try(toset(s.not_resources) == toset([aws_iam_role.mail_forwarder.arn, aws_iam_role.dl_alerts.arn]), false)
    ])
    error_message = "Apply policy must Deny iam:* outside the Lambda roles."
  }
}

run "dl_alerts_role" {
  command = plan

  assert {
    condition = (
      aws_iam_role_policy.dl_alerts.role == aws_iam_role.dl_alerts.id &&
      toset(flatten([for s in data.aws_iam_policy_document.dl_alerts.statement : s.actions])) ==
      toset(["sns:Publish", "logs:CreateLogStream", "logs:PutLogEvents"])
    )
    error_message = "The dl alerts role may only publish to SNS and write its logs."
  }

  assert {
    condition = alltrue([
      for s in data.aws_iam_policy_document.dl_alerts.statement :
      toset(s.resources) == toset(["arn:aws:sns:us-east-1:415856811352:nerves-alerts"]) if contains(s.actions, "sns:Publish")
    ])
    error_message = "The dl alerts role may publish only to nerves-alerts."
  }
}

run "apply_role_services" {
  command = plan

  assert {
    condition = toset(flatten([
      for s in data.aws_iam_policy_document.apply.statement : [
        for a in s.actions : split(":", a)[0]
      ] if coalesce(s.effect, "Allow") == "Allow"
      ])) == toset([
      "s3", "cloudfront", "acm", "route53", "ses", "lambda", "wafv2", "logs", "iam", "kms", "cloudwatch", "sns",
    ])
    error_message = "Apply role services changed: update bootstrap/ci and this test together."
  }
}

run "apply_role_denies_dl_deletes" {
  command = plan

  assert {
    condition = anytrue([
      for s in data.aws_iam_policy_document.apply.statement :
      s.effect == "Deny" &&
      try(contains(s.resources, "arn:aws:s3:::dl.nerves-project.org/*"), false) &&
      try(contains(s.actions, "s3:DeleteObject") && contains(s.actions, "s3:DeleteObjectVersion"), false)
    ])
    error_message = "Apply policy must Deny object deletes on dl.nerves-project.org."
  }
}

run "apply_role_logs_are_scoped" {
  command = plan

  assert {
    condition = alltrue(flatten([
      for s in data.aws_iam_policy_document.apply.statement : [
        for r in coalesce(s.resources, ["unscoped"]) :
        can(regex("^arn:aws:logs:us-east-[12]:415856811352:log-group:/aws/lambda/nerves-", r))
      ]
      if coalesce(s.effect, "Allow") == "Allow" && anytrue([for a in s.actions : startswith(a, "logs:")])
    ]))
    error_message = "Apply role logs actions must be scoped to /aws/lambda/nerves-*."
  }
}

run "apply_role_alarms_are_scoped" {
  command = plan

  assert {
    condition = alltrue(flatten([
      for s in data.aws_iam_policy_document.apply.statement : [
        for r in coalesce(s.resources, ["unscoped"]) :
        r == "arn:aws:cloudwatch:*:415856811352:alarm:nerves-*"
      ]
      if coalesce(s.effect, "Allow") == "Allow" && anytrue([for a in s.actions : startswith(a, "cloudwatch:")])
    ]))
    error_message = "Apply role CloudWatch actions must be scoped to nerves-* alarms."
  }

  assert {
    condition = alltrue(flatten([
      for s in data.aws_iam_policy_document.apply.statement : [
        for r in coalesce(s.resources, ["unscoped"]) :
        r == "arn:aws:sns:*:415856811352:nerves-*"
      ]
      if coalesce(s.effect, "Allow") == "Allow" && anytrue([for a in s.actions : startswith(a, "sns:")])
    ]))
    error_message = "Apply role SNS actions must be scoped to nerves-* topics."
  }

  assert {
    condition = alltrue(flatten([
      for s in data.aws_iam_policy_document.apply.statement : [
        for a in s.actions : !endswith(a, ":*")
      ]
      if coalesce(s.effect, "Allow") == "Allow" && anytrue([for a in s.actions : startswith(a, "cloudwatch:") || startswith(a, "sns:")])
    ]))
    error_message = "Apply role CloudWatch and SNS access must list actions, not wildcards."
  }
}

run "dnssec_key" {
  command = plan

  assert {
    condition     = aws_kms_key.dnssec.customer_master_key_spec == "ECC_NIST_P256" && aws_kms_key.dnssec.key_usage == "SIGN_VERIFY"
    error_message = "Route 53 DNSSEC needs an ECC_NIST_P256 SIGN_VERIFY key."
  }

  assert {
    condition     = aws_kms_alias.dnssec.name == "alias/nerves-dnssec"
    error_message = "The main config reads the DNSSEC key by alias/nerves-dnssec."
  }

  assert {
    condition = toset(flatten([
      for s in data.aws_iam_policy_document.dnssec_key.statement : s.actions
      if anytrue([for p in s.principals : contains(p.identifiers, "dnssec-route53.amazonaws.com")])
    ])) == toset(["kms:DescribeKey", "kms:GetPublicKey", "kms:Sign", "kms:CreateGrant"])
    error_message = "Key policy must let Route 53 DNSSEC describe, read, sign and grant."
  }

  assert {
    condition = alltrue([
      for s in data.aws_iam_policy_document.dnssec_key.statement :
      anytrue([
        for c in s.condition :
        c.test == "StringEquals" && c.variable == "aws:SourceAccount" && toset(c.values) == toset(["415856811352"])
      ]) &&
      anytrue([
        for c in s.condition :
        c.test == "ArnLike" && c.variable == "aws:SourceArn" && toset(c.values) == toset(["arn:aws:route53:::hostedzone/*"])
      ])
      if anytrue([for p in s.principals : contains(p.identifiers, "dnssec-route53.amazonaws.com")])
    ])
    error_message = "Every Route 53 DNSSEC statement must be scoped by aws:SourceAccount and aws:SourceArn."
  }

  assert {
    condition = alltrue([
      for s in data.aws_iam_policy_document.apply.statement :
      toset(s.resources) == toset([aws_kms_key.dnssec.arn]) &&
      alltrue([for a in s.actions : contains(["kms:DescribeKey", "kms:GetPublicKey", "kms:Sign", "kms:CreateGrant"], a)])
      if anytrue([for a in coalesce(s.actions, []) : startswith(lower(a), "kms:")])
    ])
    error_message = "Apply role KMS access must be the DNSSEC actions on the DNSSEC key only."
  }
}

run "oidc_trust_is_this_repo" {
  command = plan

  assert {
    condition     = aws_iam_role.plan.assume_role_policy == data.aws_iam_policy_document.plan_trust.json
    error_message = "Plan role must use the plan trust policy."
  }

  assert {
    condition     = aws_iam_role.apply.assume_role_policy == data.aws_iam_policy_document.apply_trust.json
    error_message = "Apply role must use the apply trust policy."
  }

  assert {
    condition = alltrue([
      for d in [data.aws_iam_policy_document.plan_trust, data.aws_iam_policy_document.apply_trust] :
      alltrue([
        for s in d.statement :
        toset(s.actions) == toset(["sts:AssumeRoleWithWebIdentity"]) &&
        alltrue([
          for p in s.principals :
          p.type == "Federated" && toset(p.identifiers) == toset([data.aws_iam_openid_connect_provider.github.arn])
        ]) &&
        anytrue([
          for c in s.condition :
          c.test == "StringEquals" && c.variable == "token.actions.githubusercontent.com:aud" && toset(c.values) == toset(["sts.amazonaws.com"])
        ])
      ])
    ])
    error_message = "Trust must be GitHub OIDC web identity with aud sts.amazonaws.com."
  }

  assert {
    condition = toset(flatten([
      for s in data.aws_iam_policy_document.plan_trust.statement : [
        for c in s.condition : c.values if c.variable == "token.actions.githubusercontent.com:sub"
      ]
      ])) == toset([
      "repo:nerves-project@1404231/nerves_terraform@1111111111:pull_request:job_workflow_ref:nerves-project/nerves_terraform/.github/workflows/tofu.yml@refs/pull/*/merge",
      "repo:nerves-project@1404231/nerves_terraform@1111111111:ref:refs/heads/main:job_workflow_ref:nerves-project/nerves_terraform/.github/workflows/tofu.yml@refs/heads/main",
    ])
    error_message = "Plan role must trust only this repo's PRs and main, via tofu.yml."
  }

  assert {
    condition = toset(flatten([
      for s in data.aws_iam_policy_document.apply_trust.statement : [
        for c in s.condition : c.values if c.variable == "token.actions.githubusercontent.com:sub"
      ]
      ])) == toset([
      "repo:nerves-project@1404231/nerves_terraform@1111111111:ref:refs/heads/main:job_workflow_ref:nerves-project/nerves_terraform/.github/workflows/tofu.yml@refs/heads/main",
    ])
    error_message = "Apply role must trust only this repo's main, via tofu.yml."
  }

  assert {
    condition = alltrue(flatten([
      for s in data.aws_iam_policy_document.apply_trust.statement : [
        for c in s.condition : c.test == "StringEquals" if c.variable == "token.actions.githubusercontent.com:sub"
      ]
    ]))
    error_message = "Apply role sub must use StringEquals, not a wildcard match."
  }

  # StringLike only for the PR number.
  assert {
    condition = alltrue(flatten([
      for s in data.aws_iam_policy_document.plan_trust.statement : [
        for c in s.condition : [
          for v in c.values : !strcontains(replace(v, "@refs/pull/*/merge", ""), "*") && !strcontains(v, "?")
        ] if c.variable == "token.actions.githubusercontent.com:sub"
      ]
    ]))
    error_message = "Plan role sub may only wildcard the PR number."
  }
}

run "cost_budget" {
  command = plan

  assert {
    condition = (
      aws_budgets_budget.monthly.budget_type == "COST" &&
      aws_budgets_budget.monthly.time_unit == "MONTHLY" &&
      tonumber(aws_budgets_budget.monthly.limit_amount) == 4 &&
      aws_budgets_budget.monthly.limit_unit == "USD" &&
      toset([for n in aws_budgets_budget.monthly.notification : n.notification_type]) == toset(["ACTUAL", "FORECASTED"]) &&
      alltrue([
        for n in aws_budgets_budget.monthly.notification :
        n.comparison_operator == "GREATER_THAN" && n.threshold == 100 && n.threshold_type == "PERCENTAGE" &&
        toset(n.subscriber_email_addresses) == toset(["ops@nerves-project.org"])
      ])
    )
    error_message = "Budget must be 4 USD monthly, alerting ops@ on actual and forecasted spend over 100%."
  }
}

# CI reads the admin-applied states, never writes them.
run "admin_state_is_read_only" {
  command = plan

  assert {
    condition = alltrue(flatten([
      for s in concat(data.aws_iam_policy_document.plan.statement, data.aws_iam_policy_document.apply.statement) : [
        toset(s.actions) == toset(["s3:GetObject"])
      ]
      if coalesce(s.effect, "Allow") == "Allow" && anytrue([for r in coalesce(s.resources, []) : startswith(r, "arn:aws:s3:::nerves-tofu-state/bootstrap/") || startswith(r, "arn:aws:s3:::nerves-tofu-state/github/")])
    ]))
    error_message = "CI may only read the bootstrap/ and github/ states."
  }

  assert {
    condition = anytrue([
      for s in data.aws_iam_policy_document.apply.statement :
      s.effect == "Deny" &&
      try(toset(s.resources) == toset(["arn:aws:s3:::nerves-tofu-state/bootstrap/*", "arn:aws:s3:::nerves-tofu-state/github/*"]), false) &&
      try(contains(s.actions, "s3:PutObject*") && contains(s.actions, "s3:DeleteObject*"), false)
    ])
    error_message = "Apply policy must Deny writes to the bootstrap/ and github/ state keys."
  }
}

# The drift check of the admin-applied modules: plan role only, reads only.
run "admin_reads_are_read_only" {
  command = plan

  assert {
    condition     = aws_iam_role_policy.plan_admin_read.role == aws_iam_role.plan.id
    error_message = "The admin read policy belongs on the plan role."
  }

  assert {
    condition = alltrue(flatten([
      for s in data.aws_iam_policy_document.admin_read.statement : [
        for a in s.actions :
        coalesce(s.effect, "Allow") == "Allow" && s.not_actions == null && s.not_resources == null &&
        can(regex("^(iam|kms|budgets|sso|identitystore):(Get|List|Describe|View)[A-Za-z]+$", a))
      ]
    ]))
    error_message = "Admin read policy must be plain Allow Get, List, Describe or View actions, no wildcards."
  }

  assert {
    condition = alltrue(flatten([
      for s in data.aws_iam_policy_document.admin_read.statement : [
        for a in s.actions : contains(["iam:ListOpenIDConnectProviders", "sso:ListInstances"], a)
      ] if contains(s.resources, "*")
    ]))
    error_message = "Only the account-wide list calls may target \"*\"."
  }

  assert {
    condition = anytrue([
      for s in data.aws_iam_policy_document.apply.statement :
      s.effect == "Deny" && try(contains(s.actions, "sso:*") && contains(s.actions, "identitystore:*") && contains(s.resources, "*"), false)
    ])
    error_message = "Apply policy must Deny Identity Center."
  }

  assert {
    condition = alltrue([
      for s in data.aws_iam_policy_document.admin_read.statement :
      toset(s.actions) == toset(["iam:GetRole"]) if contains(s.resources, "arn:aws:iam::415856811352:role/GHA")
    ])
    error_message = "The plan role may only GetRole on the GHA role."
  }

  # Plan role documents: no inline or attached policy reads on GHA, directly or via a wildcard.
  assert {
    condition = alltrue(flatten([
      for s in concat(data.aws_iam_policy_document.plan.statement, data.aws_iam_policy_document.read.statement, data.aws_iam_policy_document.admin_read.statement) : [
        for r in coalesce(s.resources, ["*"]) : r != "arn:aws:iam::415856811352:role/GHA" && !strcontains(r, "*")
      ]
      if anytrue([for a in s.actions : contains(["iam:GetRolePolicy", "iam:ListRolePolicies", "iam:ListAttachedRolePolicies", "iam:GetPolicy", "iam:GetPolicyVersion"], a) || a == "iam:*" || a == "*"])
    ]))
    error_message = "CI must not read the GHA role's policies."
  }
}

run "apply_role_s3_is_scoped" {
  command = plan

  assert {
    condition = alltrue(flatten([
      for s in data.aws_iam_policy_document.apply.statement : [
        for a in s.actions : a != "*" && lower(a) != "s3:*"
      ] if coalesce(s.effect, "Allow") == "Allow"
    ]))
    error_message = "Apply role must not Allow s3:*: list the bucket-level actions."
  }

  # Managed buckets: bucket ARNs only, so no object access. The state key and lock file are the only objects.
  assert {
    condition = alltrue(flatten([
      for s in data.aws_iam_policy_document.apply.statement : [
        for r in coalesce(s.resources, ["unscoped"]) :
        contains([
          "arn:aws:s3:::dl.nerves-project.org",
          "arn:aws:s3:::nerves-project-ping-logs",
          "arn:aws:s3:::nerves-mail-inbound",
          "arn:aws:s3:::nerves-tofu-state",
          "arn:aws:s3:::nerves-tofu-state/nerves/terraform.tfstate",
          "arn:aws:s3:::nerves-tofu-state/nerves/terraform.tfstate.tflock",
          "arn:aws:s3:::nerves-tofu-state/bootstrap/ci.tfstate",
        ], r)
      ]
      if coalesce(s.effect, "Allow") == "Allow" && anytrue([for a in s.actions : startswith(lower(a), "s3:")])
    ]))
    error_message = "Apply role S3 access must target the managed bucket ARNs or the state key, never \"*\" or other objects."
  }

  assert {
    condition = alltrue(flatten([
      for s in data.aws_iam_policy_document.apply.statement : [
        for a in s.actions : contains(["s3:GetObject", "s3:PutObject", "s3:DeleteObject", "s3:ListBucket"], a)
      ]
      if coalesce(s.effect, "Allow") == "Allow" && anytrue([for r in s.resources : startswith(r, "arn:aws:s3:::nerves-tofu-state")])
    ]))
    error_message = "Apply role may only read and write state objects in the state bucket."
  }

  # Lifecycle and encryption are not PutBucket* actions.
  assert {
    condition = alltrue([
      for a in ["s3:PutLifecycleConfiguration", "s3:PutEncryptionConfiguration"] :
      anytrue([
        for s in data.aws_iam_policy_document.apply.statement :
        (contains(s.actions, a) || contains(s.actions, "s3:Put*Configuration")) &&
        toset(s.resources) == toset(local.buckets)
        if coalesce(s.effect, "Allow") == "Allow"
      ])
    ])
    error_message = "Apply role must write lifecycle and encryption config on the managed buckets."
  }

  assert {
    condition = alltrue([
      for a in ["s3:GetLifecycleConfiguration", "s3:GetEncryptionConfiguration"] :
      anytrue([for s in data.aws_iam_policy_document.read.statement : contains(s.actions, a) && toset(s.resources) == toset(local.buckets)])
    ])
    error_message = "Read policy must read lifecycle and encryption config on the managed buckets."
  }
}
