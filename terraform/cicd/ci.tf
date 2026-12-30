variable "my_ip" {
  description = "Public IP of the computer whose browser opens Jenkins and SonarQube"
  type        = string
}

# ---------- ECR ----------
resource "aws_ecr_repository" "this" {
  for_each     = toset(["backend", "frontend", "agent"])
  name         = "shopkart-${each.key}"
  force_delete = true # lets terraform destroy remove repos that still hold images
  image_scanning_configuration {
    scan_on_push = true
  }
}

resource "aws_ecr_lifecycle_policy" "this" {
  for_each   = aws_ecr_repository.this
  repository = each.value.name
  policy = jsonencode({ rules = [{
    rulePriority = 1
    description  = "Keep the last 10 images"
    selection    = { tagStatus = "any", countType = "imageCountMoreThan", countNumber = 10 }
    action       = { type = "expire" }
  }] })
}

# ---------- IAM: shell access through Session Manager, no SSH keys ----------
resource "aws_iam_role" "ci" {
  for_each = toset(["jenkins", "sonarqube"])
  name     = "shopkart-${each.key}"
  assume_role_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Allow", Principal = { Service = "ec2.amazonaws.com" }, Action = "sts:AssumeRole" }]
  })
}

resource "aws_iam_role_policy_attachment" "ssm" {
  for_each   = aws_iam_role.ci
  role       = each.value.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_instance_profile" "ci" {
  for_each = aws_iam_role.ci
  name     = each.value.name
  role     = each.value.name
}

# ---------- Security groups ----------
resource "aws_security_group" "ci" {
  for_each = toset(["jenkins", "sonarqube"])
  name     = "shopkart-${each.key}"
  vpc_id   = module.vpc.vpc_id
}

resource "aws_vpc_security_group_egress_rule" "all" {
  for_each          = aws_security_group.ci
  security_group_id = each.value.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}

resource "aws_vpc_security_group_ingress_rule" "browser" {
  for_each          = { jenkins = 8080, sonarqube = 9000 }
  security_group_id = aws_security_group.ci[each.key].id
  cidr_ipv4         = "${var.my_ip}/32"
  ip_protocol       = "tcp"
  from_port         = each.value
  to_port           = each.value
}

# Jenkins -> SonarQube (analysis) and SonarQube -> Jenkins (quality gate webhook)
resource "aws_vpc_security_group_ingress_rule" "internal" {
  for_each = {
    sonarqube = { from = "jenkins", port = 9000 }
    jenkins   = { from = "sonarqube", port = 8080 }
  }
  security_group_id            = aws_security_group.ci[each.key].id
  referenced_security_group_id = aws_security_group.ci[each.value.from].id
  ip_protocol                  = "tcp"
  from_port                    = each.value.port
  to_port                      = each.value.port
}

# ---------- EC2 ----------
data "aws_ssm_parameter" "ubuntu" {
  name = "/aws/service/canonical/ubuntu/server/24.04/stable/current/amd64/hvm/ebs-gp3/ami-id"
}

locals {
  docker_setup = "#!/bin/bash\nset -e\napt-get update\napt-get install -y docker.io\nsystemctl enable --now docker\n"
  user_data = {
    jenkins   = "${local.docker_setup}docker run -d --name jenkins --restart unless-stopped -p 8080:8080 -p 50000:50000 -v jenkins_home:/var/jenkins_home jenkins/jenkins:lts-jdk21\n"
    sonarqube = "${local.docker_setup}echo 'vm.max_map_count=524288' > /etc/sysctl.d/99-sonar.conf\nsysctl --system\ndocker run -d --name sonarqube --restart unless-stopped --ulimit nofile=131072:131072 -p 9000:9000 -v sonar_data:/opt/sonarqube/data -v sonar_ext:/opt/sonarqube/extensions sonarqube:community\n"
  }
}

resource "aws_instance" "ci" {
  for_each               = local.user_data
  ami                    = data.aws_ssm_parameter.ubuntu.insecure_value
  instance_type          = "m7i-flex.large"
  subnet_id              = module.vpc.public_subnet_ids[0]
  vpc_security_group_ids = [aws_security_group.ci[each.key].id]
  iam_instance_profile   = aws_iam_instance_profile.ci[each.key].name
  user_data              = each.value

  metadata_options {
    http_tokens                 = "required"
    http_put_response_hop_limit = 2 # lets the Jenkins container use the instance role
  }
  root_block_device {
    volume_size = 30
    volume_type = "gp3"
  }
  tags = { Name = "shopkart-${each.key}" }

  lifecycle {
    ignore_changes = [ami] # a newer Ubuntu image must not replace the server
  }
}

# Fixed address, so the URL and GitHub webhook survive a stop/start
resource "aws_eip" "jenkins" {
  domain   = "vpc"
  instance = aws_instance.ci["jenkins"].id
}

output "jenkins_url" { value = "http://${aws_eip.jenkins.public_ip}:8080" }
output "sonarqube_url" { value = "http://${aws_instance.ci["sonarqube"].public_ip}:9000" }
output "sonarqube_private_url" { value = "http://${aws_instance.ci["sonarqube"].private_ip}:9000" }
