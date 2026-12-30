# ---------- DynamoDB tables, one set per environment ----------
locals {
  table_keys = { users = ["email"], products = ["id"], orders = ["userId", "orderId"] }
  tables = merge([for env in local.envs : {
    for t, keys in local.table_keys : "shopkart-${env}-${t}" => keys
  }]...)
  pod_trust = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Principal = { Service = "pods.eks.amazonaws.com" }, Action = ["sts:AssumeRole", "sts:TagSession"] }]
  })
}

resource "aws_dynamodb_table" "this" {
  for_each     = local.tables
  name         = each.key
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = each.value[0]
  range_key    = length(each.value) > 1 ? each.value[1] : null
  dynamic "attribute" {
    for_each = each.value
    content {
      name = attribute.value
      type = "S"
    }
  }
}

# ---------- Backend pods: each environment reaches only its own tables ----------
resource "aws_iam_role" "backend" {
  for_each           = local.envs
  name               = "shopkart-${each.key}-backend"
  assume_role_policy = local.pod_trust
}

resource "aws_iam_role_policy" "backend" {
  for_each = local.envs
  name     = "dynamodb"
  role     = aws_iam_role.backend[each.key].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["dynamodb:GetItem", "dynamodb:PutItem", "dynamodb:UpdateItem", "dynamodb:Query", "dynamodb:Scan", "dynamodb:DescribeTable"]
      Resource = [for t in keys(local.table_keys) : aws_dynamodb_table.this["shopkart-${each.key}-${t}"].arn]
    }]
  })
}

resource "aws_eks_pod_identity_association" "backend" {
  for_each        = local.envs
  cluster_name    = aws_eks_cluster.this.name
  namespace       = each.key
  service_account = "backend"
  role_arn        = aws_iam_role.backend[each.key].arn
}

# ---------- AWS Load Balancer Controller permissions ----------
data "http" "lbc_policy" {
  url = "https://raw.githubusercontent.com/kubernetes-sigs/aws-load-balancer-controller/v3.6.3/docs/install/iam_policy.json"
}

resource "aws_iam_role" "lbc" {
  name               = "shopkart-lbc"
  assume_role_policy = local.pod_trust
}

resource "aws_iam_role_policy" "lbc" {
  name   = "load-balancer-controller"
  role   = aws_iam_role.lbc.id
  policy = data.http.lbc_policy.response_body
}

resource "aws_eks_pod_identity_association" "lbc" {
  cluster_name    = aws_eks_cluster.this.name
  namespace       = "kube-system"
  service_account = "aws-load-balancer-controller"
  role_arn        = aws_iam_role.lbc.arn
}
