# Let the Jenkins agent role deploy to the staging and prod namespaces only
resource "aws_eks_access_entry" "agent" {
  cluster_name  = aws_eks_cluster.this.name
  principal_arn = data.terraform_remote_state.cicd.outputs.agent_task_role_arn
}

resource "aws_eks_access_policy_association" "agent" {
  cluster_name  = aws_eks_cluster.this.name
  principal_arn = aws_eks_access_entry.agent.principal_arn
  policy_arn    = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSEditPolicy"
  access_scope {
    type       = "namespace"
    namespaces = tolist(local.envs)
  }
}

resource "aws_iam_role_policy" "agent_eks" {
  name = "describe-eks"
  role = element(split("/", data.terraform_remote_state.cicd.outputs.agent_task_role_arn), 1)
  policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Action = "eks:DescribeCluster", Resource = aws_eks_cluster.this.arn }]
  })
}

# Agents reach the cluster API over its private address
data "aws_security_group" "agent" {
  name   = "shopkart-agent"
  vpc_id = data.terraform_remote_state.cicd.outputs.vpc_id
}

resource "aws_vpc_security_group_ingress_rule" "agent_to_api" {
  security_group_id            = aws_eks_cluster.this.vpc_config[0].cluster_security_group_id
  referenced_security_group_id = data.aws_security_group.agent.id
  ip_protocol                  = "tcp"
  from_port                    = 443
  to_port                      = 443
}
