# aws-banking-eks-infra

Terraform for an **EKS cluster and an RDS PostgreSQL database** in their own private network, plus the files to build and deploy a five-service card checkout app on them **by hand**.

- `terraform/` creates the infrastructure.
- `app/`, `db/` and `k8s/` hold the app's code, its database setup and its Kubernetes manifests.
- **[docs/eks-app-deployment-guide.md](docs/eks-app-deployment-guide.md)** walks you through building the image, creating the database and deploying every service yourself.

Built from the module library [bkrrajmali/aws-terraform-modules](https://github.com/bkrrajmali/aws-terraform-modules) at tag `v1.3.0`. Every setting lives in `terraform/terraform.tfvars`.

**Not included:**
- Terraform deploys no app: you do that by hand with the guide;
- no monitoring, alerting or tracing: no CloudWatch alarms, dashboards, log groups, SNS topics, Container Insights, X-Ray or RDS Enhanced Monitoring;
- no container registry (you create one in the console, as part of the guide) and no EC2 server.

AWS still publishes the free basic metrics it always does (for example RDS CPU and connections).

## What gets created

```mermaid
flowchart LR
  subgraph VPC["VPC 10.70.0.0/16 (2 availability zones)"]
    subgraph PUB["Public subnets"]
      NAT["NAT gateway"]
    end
    subgraph PRIV["Private subnets"]
      EKS["EKS node group<br/>2 x t3.large"]
      RDS[("RDS PostgreSQL 16<br/>db.t4g.medium")]
    end
  end
  CP["EKS control plane<br/>(AWS managed)"] --- EKS
  EKS -- "5432" --> RDS
  PRIV -- "outbound only" --> NAT --> IGW["Internet gateway"]
  SM["Secrets Manager<br/>RDS admin password"] -.- RDS
  YOU["You"] -- "kubectl (HTTPS)" --> CP
```

| Part | Details | Terraform file |
|---|---|---|
| VPC | `10.70.0.0/16`; 2 public + 2 private subnets; internet gateway; 1 NAT gateway; route tables | `network.tf` |
| EKS | cluster `banking-eks-eks`, Kubernetes 1.33; 2 × t3.large nodes (min 2, max 3) in private subnets; add-ons vpc-cni, kube-proxy, eks-pod-identity-agent, coredns. Nodes can pull images from ECR repositories in your account | `eks.tf` |
| RDS | PostgreSQL 16, db.t4g.medium, 20 GiB (grows to 50 GiB), private, single-AZ, database `bankdb`, admin user `bankadmin`; password generated into Secrets Manager (never in Terraform state); reachable **only from the EKS cluster** on port 5432 | `rds.tf` |

Nothing is reachable from the internet except the Kubernetes API endpoint, which you restrict to your own IP.

The VPC uses `10.70.0.0/16`, so this lab can run beside `aws-banking-infra` (`10.50.0.0/16`) and `aws-banking-ec2-infra` (`10.60.0.0/16`) in the same account.

## Before you start

You need:
- an AWS account, and credentials that can create VPC, EKS, RDS, IAM and Secrets Manager resources (`aws configure`);
- **Terraform 1.11 or newer** (the RDS module keeps the password write-only), the **AWS CLI v2**, **kubectl** and **jq**.

On Windows, use Git Bash; the scripts handle Windows paths.

## Deploy

**1. Clone and set your values.**
```bash
git clone https://github.com/bkrrajmali/aws-banking-eks-infra.git
cd aws-banking-eks-infra
cat > terraform/my.auto.tfvars <<EOF
tags = { Owner = "your-name" }
eks  = { public_access_cidrs = ["$(curl -s https://checkip.amazonaws.com)/32"] }
EOF
cat terraform/my.auto.tfvars
```

`my.auto.tfvars` is git-ignored, so your name and IP are never committed. Terraform loads it after `terraform.tfvars`, and a block set there replaces the same block in `terraform.tfvars`, so repeat any other `eks` keys you change.

If your IP changes later (home router restart, other network), update it here and run `scripts/01-deploy.sh` again, or kubectl stops reaching the cluster.

**2. Check, deploy, verify.**
```bash
scripts/00-check-prereqs.sh   # tools, Terraform version, AWS access, settings
scripts/01-deploy.sh          # review the plan, type yes (about 20 minutes)
scripts/02-verify.sh          # every line should be PASS
```

`02-verify.sh` checks the cluster is ACTIVE, nodes are Ready, CoreDNS and all four add-ons are running, and the database is available and private. It also points your `kubectl` at the cluster.

The same commands as `make check`, `make deploy`, `make verify`, `make connect` and `make destroy`.

## Connect

```bash
scripts/03-connect.sh          # prints the endpoints and how to reach them
```

| To reach | Command |
|---|---|
| Kubernetes | `aws eks update-kubeconfig --region us-east-1 --name banking-eks-eks`, then `kubectl get nodes` |
| PostgreSQL | `scripts/03-connect.sh psql`: runs `psql` in a temporary pod inside the cluster, because the database is private |
| Admin password | `aws secretsmanager get-secret-value --secret-id "$(terraform -chdir=terraform output -raw rds_secret_arn)" --query SecretString --output text \| jq -r .password` |

`terraform -chdir=terraform output` lists every endpoint and ID: cluster name and endpoint, RDS host, port, database name and secret ARN.

## The app: Kestrel Bank card checkout

Five small Python services, built from one image, each with its own database login and schema:

| Service | Does | Database |
|---|---|---|
| `gateway` | serves the web page and `/checkout`; calls orders | none |
| `orders` | loads an order; issues the card and takes payment; calls the three below | `orders` schema, read and write |
| `customers` | looks up the account holder | `customers` schema, read only |
| `catalog` | looks up the card product and its fee | `catalog` schema, read only |
| `inventory` | checks and reserves card stock | `inventory` schema, read and write |

Deploying it by hand, as the guide shows:

1. **Image:** create the ECR repository `banking-eks/app` in the console, `docker build` the `app/` folder, push it.
2. **Kubernetes basics:** apply `k8s/00-namespace.yaml` and `k8s/01-configmap.yaml`; put the four service passwords in a Secret.
3. **Database:** start `k8s/02-psql-client.yaml` and run `db/01` … `db/05` through it: schemas, logins, tables, permissions, data.
4. **Services:** apply `k8s/10-gateway.yaml` … `k8s/14-inventory.yaml`, then `kubectl port-forward svc/gateway 8080:80` and open http://localhost:8080.

Passwords are generated on your PC and go straight into a Kubernetes Secret: they are never in git or on your screen.

**Monitoring** (the CloudWatch Observability add-on, log groups, alarms on RDS metrics, SNS email, dashboards) is up to you on top of this. Every service already writes one JSON log line per event, with a request ID shared by all five.

Anything you create by hand (the `banking` namespace, ECR repositories, CloudWatch alarms, dashboards, log groups, SNS topics, add-ons and their IAM roles) is unknown to Terraform. Delete it yourself before destroying, or it keeps costing money and can block the destroy.

## Cost

This stack is billed while it runs: roughly **US$9.30 a day** in us-east-1.

| Item | About |
|---|---|
| EKS control plane | $2.40/day |
| 2 × t3.large nodes | $4.00/day |
| NAT gateway + its public IPv4 address (+ data) | $1.20/day |
| RDS db.t4g.medium + 20 GiB | $1.70/day |

Prices are approximate on-demand rates; check the [AWS Pricing Calculator](https://calculator.aws/) for your region. **Destroy it when you're done.**

## Destroy

```bash
kubectl delete namespace banking     # the app, if you deployed it
scripts/99-destroy.sh
```

Delete the ECR repository `banking-eks/app` in the console too: Terraform didn't create it.

`99-destroy.sh` deletes everything Terraform created, including the database (no final snapshot) and its secret, so you can deploy again straight away.

Before you run it, delete from the cluster anything that created AWS resources of its own, such as a Service of type `LoadBalancer` or an Ingress. Their load balancers live in this VPC and block deleting it.

## Settings reference

All settings are in `terraform/terraform.tfvars`, grouped as `network`, `eks` and `rds`. `terraform/variables.tf` documents every key and its default; any key you leave out keeps its default. Common changes:

| Want to | Set |
|---|---|
| Use another region | `region = "ap-south-1"` |
| Restrict the Kubernetes API to your IP | `eks.public_access_cidrs = ["<your-ip>/32"]` |
| Bigger or more nodes | `eks.node_instance_types`, `eks.node_desired_size`, `eks.node_max_size` |
| Another database name or admin user | `rds.db_name`, `rds.username` |
| Survive an AZ outage (costs more) | `rds.multi_az = true` |
| Keep the database on destroy | `rds.deletion_protection = true`, `rds.skip_final_snapshot = false` |

## Repository layout

```
aws-banking-eks-infra/
├── README.md
├── Makefile                   make check | deploy | verify | connect | destroy
├── docs/
│   └── eks-app-deployment-guide.md   build, database and deployment, step by step
├── app/                       the five services: Python code, web page, Dockerfile
├── db/                        01-schemas-and-users.sql … 05-sample-data.sql
├── k8s/                       00-namespace.yaml … 14-inventory.yaml
├── terraform/
│   ├── terraform.tfvars       every setting (safe placeholder values)
│   ├── variables.tf           what each setting means, and its default
│   ├── versions.tf            Terraform and provider versions, AWS provider, tags
│   ├── network.tf  eks.tf  rds.tf
│   └── outputs.tf             endpoints, IDs and ready-to-run commands
└── scripts/
    ├── 00-check-prereqs.sh    tools, Terraform version, AWS access, settings
    ├── 01-deploy.sh           terraform init + apply
    ├── 02-verify.sh           checks the cluster, nodes, add-ons and database
    ├── 03-connect.sh          endpoints; psql to RDS through a temporary pod
    └── 99-destroy.sh          terraform destroy
```
