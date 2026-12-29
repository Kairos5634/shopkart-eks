resource "aws_ecs_cluster" "agents" {
  name = "shopkart-agents"
}

resource "aws_cloudwatch_log_group" "agents" {
  name              = "/ecs/shopkart-agents"
  retention_in_days = 3
}

# ---------- Roles ----------
resource "aws_iam_role" "agent" {
  for_each = {
    host      = "ec2.amazonaws.com"       # the ECS EC2 instance
    execution = "ecs-tasks.amazonaws.com" # pulls the image, writes logs
    task      = "ecs-tasks.amazonaws.com" # what the pipeline itself may do
  }
  name = "shopkart-agent-${each.key}"
  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Principal = { Service = each.value }, Action = "sts:AssumeRole" }]
  })
}

resource "aws_iam_role_policy_attachment" "agent" {
  for_each = {
    ecs       = { role = "host", arn = "service-role/AmazonEC2ContainerServiceforEC2Role" }
    ssm       = { role = "host", arn = "AmazonSSMManagedInstanceCore" }
    execution = { role = "execution", arn = "service-role/AmazonECSTaskExecutionRolePolicy" }
  }
  role       = aws_iam_role.agent[each.value.role].name
  policy_arn = "arn:aws:iam::aws:policy/${each.value.arn}"
}

resource "aws_iam_role_policy" "push" {
  name = "ecr-push"
  role = aws_iam_role.agent["task"].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      { Effect = "Allow", Action = "ecr:GetAuthorizationToken", Resource = "*" },
      {
        Effect = "Allow"
        Action = ["ecr:BatchCheckLayerAvailability", "ecr:InitiateLayerUpload", "ecr:UploadLayerPart",
        "ecr:CompleteLayerUpload", "ecr:PutImage", "ecr:BatchGetImage", "ecr:GetDownloadUrlForLayer"]
        Resource = [for r in aws_ecr_repository.this : r.arn]
      }
    ]
  })
}

resource "aws_iam_role_policy" "jenkins_ecs" {
  name = "run-ecs-agents"
  role = aws_iam_role.ci["jenkins"].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = ["ecs:ListClusters", "ecs:DescribeClusters", "ecs:DescribeContainerInstances", "ecs:ListContainerInstances",
          "ecs:RegisterTaskDefinition", "ecs:DeregisterTaskDefinition", "ecs:DescribeTaskDefinition",
        "ecs:ListTaskDefinitions", "ecs:ListTaskDefinitionFamilies", "ecs:ListTagsForResource", "ecs:TagResource"]
        Resource = "*"
      },
      {
        Effect    = "Allow"
        Action    = ["ecs:RunTask", "ecs:StopTask", "ecs:DescribeTasks"]
        Resource  = "*"
        Condition = { ArnEquals = { "ecs:cluster" = aws_ecs_cluster.agents.arn } }
      },
      {
        Effect   = "Allow"
        Action   = "iam:PassRole"
        Resource = [aws_iam_role.agent["execution"].arn, aws_iam_role.agent["task"].arn]
      }
    ]
  })
}

# ---------- The EC2 instance that runs the agents ----------
resource "aws_security_group" "agent" {
  name   = "shopkart-agent"
  vpc_id = module.vpc.vpc_id
}

resource "aws_vpc_security_group_egress_rule" "agent" {
  security_group_id = aws_security_group.agent.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}

resource "aws_vpc_security_group_ingress_rule" "from_agent" {
  for_each                     = { jenkins = 8080, sonarqube = 9000 }
  security_group_id            = aws_security_group.ci[each.key].id
  referenced_security_group_id = aws_security_group.agent.id
  ip_protocol                  = "tcp"
  from_port                    = each.value
  to_port                      = each.value
}

data "aws_ssm_parameter" "ecs_ami" {
  name = "/aws/service/ecs/optimized-ami/amazon-linux-2023/recommended/image_id"
}

resource "aws_iam_instance_profile" "agent" {
  name = "shopkart-agent-host"
  role = aws_iam_role.agent["host"].name
}

resource "aws_instance" "agent" {
  ami                    = data.aws_ssm_parameter.ecs_ami.insecure_value
  instance_type          = "m7i-flex.large"
  subnet_id              = module.vpc.public_subnet_ids[0]
  vpc_security_group_ids = [aws_security_group.agent.id]
  iam_instance_profile   = aws_iam_instance_profile.agent.name
  user_data              = "#!/bin/bash\necho ECS_CLUSTER=${aws_ecs_cluster.agents.name} >> /etc/ecs/ecs.config\n"
  root_block_device {
    volume_size = 30
    volume_type = "gp3"
  }
  tags = { Name = "shopkart-agent" }
  lifecycle {
    ignore_changes = [ami]
  }
}

output "agent_cluster_arn" { value = aws_ecs_cluster.agents.arn }
output "agent_image" { value = "${aws_ecr_repository.this["agent"].repository_url}:v1" }
output "agent_execution_role_arn" { value = aws_iam_role.agent["execution"].arn }
output "agent_task_role_arn" { value = aws_iam_role.agent["task"].arn }
output "jenkins_private_url" { value = "http://${aws_instance.ci["jenkins"].private_ip}:8080" }

resource "aws_vpc_security_group_ingress_rule" "agent_tcp" {
  security_group_id            = aws_security_group.ci["jenkins"].id
  referenced_security_group_id = aws_security_group.agent.id
  ip_protocol                  = "tcp"
  from_port                    = 50000
  to_port                      = 50000
}
