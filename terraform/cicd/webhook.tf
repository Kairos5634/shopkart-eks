# Allow GitHub's webhook servers to reach Jenkins. The address list is read from GitHub itself.
data "http" "github_meta" {
  url = "https://api.github.com/meta"
}

resource "aws_vpc_security_group_ingress_rule" "github" {
  for_each          = toset([for c in jsondecode(data.http.github_meta.response_body).hooks : c if !strcontains(c, ":")])
  security_group_id = aws_security_group.ci["jenkins"].id
  cidr_ipv4         = each.value
  ip_protocol       = "tcp"
  from_port         = 8080
  to_port           = 8080
}
