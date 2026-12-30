# ShopKart on Amazon EKS

A small e-commerce app (HTML/JS on Nginx, Express API, DynamoDB) with its infrastructure in Terraform and a Jenkins pipeline that tests, scans, builds and deploys it.

## Architecture

```mermaid
flowchart LR
  GH[GitHub] -->|webhook| J[Jenkins on EC2]
  J --> A[Build agents on ECS]
  A --> S[SonarQube]
  A -->|push images| R[ECR]
  A -->|deploy| K[EKS: staging and prod]
  R --> K
  U[User] --> ALB --> F[Frontend pods] --> B[Backend pods] --> D[(DynamoDB)]
```

## Pipeline

| Stage | What it does |
|---|---|
| Test | `npm ci`, `npm test` |
| SonarQube and quality gate | stops the build if the gate fails |
| Trivy (code and images) | fails on fixable HIGH or CRITICAL findings |
| Build and push | images tagged with the commit ID, pushed from `develop` and `main` |
| Deploy | `develop` to staging; `main` to production after manual approval |

## Repository

| Path | Contents |
|---|---|
| `backend/`, `frontend/` | application and Dockerfiles |
| `jenkins-agent/` | build agent image |
| `terraform/bootstrap` | S3 bucket for Terraform state |
| `terraform/cicd` | VPC, Jenkins, SonarQube, ECS agents, ECR |
| `terraform/eks` | cluster, node group, DynamoDB tables, IAM |
| `k8s/` | Kustomize base, staging and prod overlays, deploy script |

## Run locally

```bash
cp .env.example .env    # set JWT_SECRET and ADMIN_PASSWORD
docker compose up -d --build
docker compose exec backend node seed.js
```

## Design choices

- **IAM roles instead of keys:** pods use EKS Pod Identity, and each environment can reach only its own tables.
- **ECS on EC2 for agents:** builds need the host's Docker daemon.
- **Two Terraform stacks:** the cluster can be destroyed on its own to save cost.
- **DynamoDB:** chosen to learn it and keep cost low. For a store that needs reporting and rich search, RDS PostgreSQL would be the more natural choice.

## Limitations

- HTTP only, with no CDN or custom domain.
- One worker node (account vCPU limit), so not highly available.
- SonarQube uses its built-in database and keeps one history for all branches.
- Mounting the Docker socket gives build jobs control of the agent host.

## Problems solved

- A stray quote in a role ARN caused `iam:PassRole` to be denied.
- A push was rejected because Terraform providers and the AWS CLI installer were committed.
- Trivy blocked a build on an Alpine `busybox` CVE, fixed with `apk upgrade`.
- EKS nodes failed to launch at the 8 vCPU limit.

## Screenshots

### The shop

**ShopKart with an order placed**

![ShopKart with an order placed](docs/screenshots/working-site.png)

### Pipeline

**Multibranch pipeline**

![Multibranch pipeline](docs/screenshots/multi-branch-pipeline.png)

**develop: deploys to staging**

![develop: deploys to staging](docs/screenshots/development-stages.png)

**main: manual approval**

![main: manual approval](docs/screenshots/production-confirmation.png)

**main: all stages passed**

![main: all stages passed](docs/screenshots/production-stages.png)

**Production rollout log**

![Production rollout log](docs/screenshots/production-build-success.png)

### Code quality

**SonarQube quality gate passed**

![SonarQube quality gate passed](docs/screenshots/sonarqube-test-passed.png)

### Kubernetes

**All pods and both ingresses**

![All pods and both ingresses](docs/screenshots/pods-ingress.png)

**Staging pods**

![Staging pods](docs/screenshots/pods-running-staging.png)

**Production pods**

![Production pods](docs/screenshots/prod-pods.png)

### AWS

**ECR repositories**

![ECR repositories](docs/screenshots/ecr-repos.png)

**ECS agent cluster (agents start only during builds)**

![ECS agent cluster (agents start only during builds)](docs/screenshots/ecs-cluster.png)

**DynamoDB tables per environment**

![DynamoDB tables per environment](docs/screenshots/dynamodb-tables.png)
