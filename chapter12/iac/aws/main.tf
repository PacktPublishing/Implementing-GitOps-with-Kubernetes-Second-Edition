locals {
  account_id  = data.aws_caller_identity.current.account_id
  secrets_arn = "arn:aws:secretsmanager:${var.region}:${local.account_id}:secret"
}

# -----------------------------------------------------------------------------
# 1. The controller identity: EKS Pod Identity on the ESO service account.
#    It can do exactly one thing: assume the tenant and platform roles.
# -----------------------------------------------------------------------------
data "aws_iam_policy_document" "pod_identity_trust" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole", "sts:TagSession"]
    principals {
      type        = "Service"
      identifiers = ["pods.eks.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "eso_controller" {
  name               = "${var.cluster_name}-eso-controller"
  assume_role_policy = data.aws_iam_policy_document.pod_identity_trust.json
}

data "aws_iam_policy_document" "eso_controller" {
  statement {
    actions = ["sts:AssumeRole", "sts:TagSession"]
    resources = concat(
      [for r in aws_iam_role.tenant : r.arn],
      [aws_iam_role.platform.arn],
    )
  }
}

resource "aws_iam_role_policy" "eso_controller" {
  role   = aws_iam_role.eso_controller.id
  policy = data.aws_iam_policy_document.eso_controller.json
}

resource "aws_eks_pod_identity_association" "eso" {
  cluster_name    = var.cluster_name
  namespace       = "external-secrets"
  service_account = "external-secrets"
  role_arn        = aws_iam_role.eso_controller.arn
}

# -----------------------------------------------------------------------------
# 2. One role per tenant namespace. The trust policy accepts a session only if
#    it is tagged with this namespace, so the role cannot be used on behalf of
#    another namespace, whatever a SecretStore says.
# -----------------------------------------------------------------------------
data "aws_iam_policy_document" "tenant_trust" {
  for_each = var.tenant_namespaces
  statement {
    actions = ["sts:AssumeRole", "sts:TagSession"]
    principals {
      type        = "AWS"
      identifiers = [aws_iam_role.eso_controller.arn]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:RequestTag/esoNamespace"
      values   = [each.key]
    }
  }
}

resource "aws_iam_role" "tenant" {
  for_each           = var.tenant_namespaces
  name               = "${var.cluster_name}-${each.key}-secrets"
  assume_role_policy = data.aws_iam_policy_document.tenant_trust[each.key].json
}

# ABAC: the session may read only secrets tagged with its own namespace.
data "aws_iam_policy_document" "tenant" {
  statement {
    actions   = ["secretsmanager:GetSecretValue", "secretsmanager:DescribeSecret"]
    resources = ["${local.secrets_arn}:*"]
    condition {
      test     = "StringEquals"
      variable = "secretsmanager:ResourceTag/namespace"
      values   = ["$${aws:PrincipalTag/esoNamespace}"]
    }
  }
}

resource "aws_iam_role_policy" "tenant" {
  for_each = var.tenant_namespaces
  role     = aws_iam_role.tenant[each.key].id
  policy   = data.aws_iam_policy_document.tenant.json
}

# -----------------------------------------------------------------------------
# 3. The platform role behind the ClusterSecretStore: one secret, read only.
# -----------------------------------------------------------------------------
data "aws_iam_policy_document" "platform_trust" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = [aws_iam_role.eso_controller.arn]
    }
  }
}

resource "aws_iam_role" "platform" {
  name               = "${var.cluster_name}-platform-secrets"
  assume_role_policy = data.aws_iam_policy_document.platform_trust.json
}

data "aws_iam_policy_document" "platform" {
  statement {
    actions   = ["secretsmanager:GetSecretValue", "secretsmanager:DescribeSecret"]
    resources = ["${local.secrets_arn}:${var.platform_secret_name}-*"]
  }
}

resource "aws_iam_role_policy" "platform" {
  role   = aws_iam_role.platform.id
  policy = data.aws_iam_policy_document.platform.json
}

# -----------------------------------------------------------------------------
# 4. Who may WRITE a tenant's secrets. ABAC is only as strong as the tags:
#    attach this policy to the team's own writer role so that the team can
#    create and tag secrets for its namespace only, and never retag one.
# -----------------------------------------------------------------------------
data "aws_iam_policy_document" "tenant_writer" {
  for_each = var.tenant_namespaces

  statement {
    sid       = "CreateOnlyWithOwnNamespaceTag"
    actions   = ["secretsmanager:CreateSecret", "secretsmanager:TagResource"]
    resources = ["${local.secrets_arn}:*"]
    condition {
      test     = "StringEquals"
      variable = "aws:RequestTag/namespace"
      values   = [each.key]
    }
    condition {
      test     = "ForAllValues:StringEquals"
      variable = "aws:TagKeys"
      values   = ["namespace"]
    }
  }

  statement {
    sid       = "WriteOnlyOwnSecrets"
    actions   = ["secretsmanager:PutSecretValue", "secretsmanager:UpdateSecret", "secretsmanager:DescribeSecret"]
    resources = ["${local.secrets_arn}:*"]
    condition {
      test     = "StringEquals"
      variable = "secretsmanager:ResourceTag/namespace"
      values   = [each.key]
    }
  }

  statement {
    sid       = "NeverRemoveTheNamespaceTag"
    effect    = "Deny"
    actions   = ["secretsmanager:UntagResource"]
    resources = ["*"]
    condition {
      test     = "ForAnyValue:StringEquals"
      variable = "aws:TagKeys"
      values   = ["namespace"]
    }
  }
}

resource "aws_iam_policy" "tenant_writer" {
  for_each = var.tenant_namespaces
  name     = "${var.cluster_name}-${each.key}-secrets-writer"
  policy   = data.aws_iam_policy_document.tenant_writer[each.key].json
}

# Secret VALUES are created out of band so they never reach Terraform state:
#   aws secretsmanager create-secret --name weather-app-db \
#     --secret-string "$(openssl rand -base64 24)" \
#     --tags Key=namespace,Value=weather-app
