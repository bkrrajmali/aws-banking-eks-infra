# Card checkout on EKS with RDS: build, database and deployment, step by step

This guide deploys the **Kestrel Bank card checkout** by hand on the cluster and database this repo creates:

1. **Your PC**: install the tools.
2. **Infrastructure**: deploy the VPC, EKS and RDS with Terraform.
3. **Image**: create a container registry (ECR), build the app's image and push it.
4. **Namespace, settings and passwords**: create them in Kubernetes.
5. **Database**: create the schemas, one login per service, the tables, permissions and data in RDS.
6. **Services**: deploy the five services one by one.
7. **Use it**: open the web page, issue a card, follow one request through every service.
8. **Practise**: scaling, self-healing, a rolling update and an outage.

The app is five small Python services, all built from one image:

| Service | Does | Database login | Schema |
|---|---|---|---|
| `gateway` | serves the web page and `/checkout`; calls orders | none | none |
| `orders` | loads an order; issues the card and takes payment; calls the three below | `svc_orders` (read and write) | `orders` |
| `customers` | looks up the account holder | `svc_customers` (read only) | `customers` |
| `catalog` | looks up the card product and its fee | `svc_catalog` (read only) | `catalog` |
| `inventory` | checks and reserves card stock | `svc_inventory` (read and write) | `inventory` |

```mermaid
flowchart LR
  YOU["Your browser<br/>localhost:8080"] -- "kubectl port-forward" --> GW
  subgraph EKS["EKS cluster, namespace banking (2 pods each)"]
    GW["gateway"] --> OR["orders"]
    OR --> CU["customers"]
    OR --> CA["catalog"]
    OR --> IN["inventory"]
  end
  subgraph RDS["RDS PostgreSQL 16, database bankdb (private)"]
    S1[("orders schema")]
    S2[("customers schema")]
    S3[("catalog schema")]
    S4[("inventory schema")]
  end
  OR -- "svc_orders" --> S1
  CU -- "svc_customers" --> S2
  CA -- "svc_catalog" --> S3
  IN -- "svc_inventory" --> S4
  ECR["ECR banking-eks/app"] -. "image" .-> EKS
```

Commands are run in one of two places, always marked:

| Marker | Where |
|---|---|
| **PC** | Git Bash on your computer, in the repo folder (`/j/aws-banking-eks-infra`) |
| **Console** | the AWS console in your browser, region **N. Virginia (us-east-1)** |

The files you use are all in this repo:

| Folder | Holds |
|---|---|
| `app/` | the five services' code, the web page, `Dockerfile` and `requirements.txt` |
| `db/` | `01-schemas-and-users.sql` … `05-sample-data.sql`, run in order |
| `k8s/` | `00-namespace.yaml` … `14-inventory.yaml`, applied in order |

---

## Part 0: Set up your PC

Install these once (Windows with Git Bash shown):

| Tool | Install | Check (PC) |
|---|---|---|
| Git for Windows (Git Bash) | [git-scm.com](https://git-scm.com/download/win) | `git --version` |
| AWS CLI v2 | [AWS CLI installer](https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html) | `aws --version` |
| Terraform 1.11 or newer | [terraform.io](https://developer.hashicorp.com/terraform/install) | `terraform version` |
| kubectl | [kubectl for Windows](https://kubernetes.io/docs/tasks/tools/install-kubectl-windows/) | `kubectl version --client` |
| jq | `winget install jqlang.jq` | `jq --version` |
| Docker Desktop | [docker.com](https://www.docker.com/products/docker-desktop/), then start it | `docker info` (no error) |

Open a new Git Bash window after installing, so it sees the new tools. Sign in to AWS:

```bash
aws configure                    # access key, secret key, region us-east-1, output json
aws sts get-caller-identity      # shows your account and user
```

---

## Part A: Infrastructure with Terraform

### A1. Clone and set your values (PC)

```bash
mkdir -p /j && cd /j
git clone https://github.com/bkrrajmali/aws-banking-eks-infra.git
cd aws-banking-eks-infra
cat > terraform/my.auto.tfvars <<EOF
tags = { Owner = "your-name" }
eks  = { public_access_cidrs = ["$(curl -s https://checkip.amazonaws.com)/32"] }
EOF
cat terraform/my.auto.tfvars
```

Only your IP can reach the Kubernetes API. `my.auto.tfvars` is git-ignored.

### A2. Check, deploy, verify (PC)

```bash
scripts/00-check-prereqs.sh      # tools, Terraform version, AWS access, settings
scripts/01-deploy.sh             # review the plan, type yes (about 20 minutes)
scripts/02-verify.sh             # every line should be PASS
```

This creates the VPC (`10.70.0.0/16`), the EKS cluster `banking-eks-eks` with 2 × t3.large nodes, and the private RDS PostgreSQL 16 database `bankdb` with admin user `bankadmin`. The admin password is in Secrets Manager. It costs about **US$9.30 a day** while it runs.

### A3. Keep the values you'll need (PC)

Run this in every new Git Bash window you use for this guide:

```bash
cd /j/aws-banking-eks-infra
export AWS_REGION=$(terraform -chdir=terraform output -raw region)
export CLUSTER=$(terraform -chdir=terraform output -raw cluster_name)
export RDS_HOST=$(terraform -chdir=terraform output -raw rds_endpoint)
export ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
export REGISTRY=$ACCOUNT_ID.dkr.ecr.$AWS_REGION.amazonaws.com
export IMAGE=$REGISTRY/banking-eks/app:v1
aws eks update-kubeconfig --region $AWS_REGION --name $CLUSTER
echo "cluster=$CLUSTER  db=$RDS_HOST  image=$IMAGE"
kubectl get nodes                # 2 nodes, STATUS Ready
```

---

## Part B: The container image

### B1. Create the registry (Console)

1. **Elastic Container Registry → Private registry → Repositories → Create repository.**
2. **Repository name:** `banking-eks/app`. **Image tag mutability:** Mutable. Leave encryption at its default (AES-256).
3. **Create.** Open it and note the **URI**: it matches `$IMAGE` without the `:v1`.
4. Optional: **Actions → Edit** → turn on **Scan on push**, so every pushed image is checked for known vulnerabilities.

The cluster's nodes already have read access to every ECR repository in your account (`AmazonEC2ContainerRegistryReadOnly` on the node role), so nothing else is needed for them to pull it.

### B2. Build the image (PC)

```bash
docker build --platform linux/amd64 -t $IMAGE app
docker images | grep banking-eks
```

| Part | Why |
|---|---|
| `--platform linux/amd64` | the nodes are x86 (t3.large). On an Apple-silicon Mac, leaving it out gives an image the nodes can't run (`exec format error`) |
| `app` | the folder with the `Dockerfile` |
| one image | all five services share it; each Deployment picks its service with `APP_SERVICE` |

The `Dockerfile` installs the Python packages, adds the Amazon RDS certificate bundle (so the services can check the database's certificate) and runs as an unprivileged user (uid 10001).

**Optional quick check:** run the gateway alone. The page loads, and the checkout shows *Checkout unavailable — orders is not responding*, because nothing is behind the gateway yet.
```bash
docker run --rm -p 8085:8080 -e APP_SERVICE=gateway $IMAGE     # open http://localhost:8085, then Ctrl+C
```

### B3. Push it (PC)

```bash
aws ecr get-login-password --region $AWS_REGION | docker login --username AWS --password-stdin $REGISTRY
docker push $IMAGE
```

`Login Succeeded`, then a `v1: digest: sha256:…` line. In the console, the repository now lists the image tag **v1**.

---

## Part C: Namespace, settings and passwords

### C1. The namespace (PC)

```bash
kubectl apply -f k8s/00-namespace.yaml
kubectl get namespace banking --show-labels
```

The label `pod-security.kubernetes.io/enforce=restricted` makes Kubernetes refuse any pod in `banking` that runs as root or asks for extra privileges. Every manifest in `k8s/` already meets that standard.

### C2. Shared settings: the ConfigMap (PC)

`k8s/01-configmap.yaml` holds the settings every service reads: database host, port and name, TLS mode, and the other services' addresses. Fill in your database host as you apply it:

```bash
sed "s/RDS_ENDPOINT/$RDS_HOST/" k8s/01-configmap.yaml | kubectl apply -f -
kubectl -n banking get configmap banking-config -o yaml | grep -E 'DB_HOST|DB_SSLMODE'
```

### C3. The service passwords: a Secret (PC)

Each service gets its own database login with a random password. Generate the four passwords into a file, load them into a Kubernetes Secret, then delete the file:

```bash
( umask 077
  for s in orders customers catalog inventory; do echo "$s=$(openssl rand -hex 16)"; done > db-passwords.env )
kubectl -n banking create secret generic db-passwords --from-env-file=db-passwords.env
rm db-passwords.env
kubectl -n banking describe secret db-passwords          # 4 keys, 32 bytes each; values not shown
```

`db-passwords.env` is git-ignored, and the Secret is now the only copy. A Secret is only **base64-encoded**, not encrypted, so anyone allowed to read Secrets in `banking` can read the passwords:
```bash
kubectl -n banking get secret db-passwords -o jsonpath='{.data.orders}' | base64 -d; echo
```

### C4. The admin password, for the database setup only (PC)

The database setup runs as `bankadmin`. Copy its password from Secrets Manager into a temporary Secret; you'll delete it in D5:

```bash
ADMIN_PW=$(aws secretsmanager get-secret-value \
  --secret-id "$(terraform -chdir=terraform output -raw rds_secret_arn)" \
  --query SecretString --output text | jq -r .password)
kubectl -n banking create secret generic db-admin --from-literal=password="$ADMIN_PW"
unset ADMIN_PW
```

---

## Part D: The database

The database is private: only the cluster can reach it. So you run `psql` in a pod inside the cluster, **psql-client**, and send it the SQL files from your PC.

### D1. Start the psql-client pod (PC)

```bash
kubectl apply -f k8s/02-psql-client.yaml
kubectl -n banking wait --for=condition=Ready pod/psql-client --timeout=120s
kubectl -n banking exec psql-client -- psql -X -c "SELECT version();"      # PostgreSQL 16.x on RDS
```

The pod reads the database host from the ConfigMap, the admin password from `db-admin`, and the service passwords from `db-passwords` (as `PW_orders`, `PW_customers`, `PW_catalog`, `PW_inventory`). It just sleeps until you send it work.

### D2. Run the five SQL files in order (PC)

Each command streams one file from your PC into `psql` inside the pod. `ON_ERROR_STOP=1` stops at the first error.

```bash
kubectl -n banking exec -i psql-client -- sh -c \
  'psql -X -v ON_ERROR_STOP=1 -v orders_pw="$PW_orders" -v customers_pw="$PW_customers" -v catalog_pw="$PW_catalog" -v inventory_pw="$PW_inventory"' \
  < db/01-schemas-and-users.sql

kubectl -n banking exec -i psql-client -- psql -X -v ON_ERROR_STOP=1 < db/02-tables.sql
kubectl -n banking exec -i psql-client -- psql -X -v ON_ERROR_STOP=1 < db/03-grants.sql
kubectl -n banking exec -i psql-client -- psql -X -v ON_ERROR_STOP=1 < db/04-seed-data.sql
kubectl -n banking exec -i psql-client -- psql -X -v ON_ERROR_STOP=1 -q < db/05-sample-data.sql
```

| File | Creates | You should see |
|---|---|---|
| `01-schemas-and-users.sql` | schemas `orders`, `customers`, `catalog`, `inventory`; logins `svc_orders` … `svc_inventory` with the Secret's passwords; each login's default schema and a 5-second limit per query | the 4 `svc_` roles and 4 schemas listed |
| `02-tables.sql` | 6 tables: `account_holders`, `card_products`, `card_stock`, `reservations`, `card_orders`, `payments` | the tables of each schema listed |
| `03-grants.sql` | what each login may do: orders and inventory read and write their own schema; customers and catalog only read; nobody sees another service's schema | the privileges on `orders.*` |
| `04-seed-data.sql` | 4 customers, 4 card products with stock, 4 orders (ORD-1001 to ORD-1004) | `4 | 4 | 4 | 4` |
| `05-sample-data.sql` | 296 more customers, 8 more products with stock, 1,496 more orders (fictional) | `300 | 12 | 12 | 1500` |

The passwords travel from the Secret into `psql` variables inside the pod, so they never appear on your screen or in your shell history. All five files are safe to run again: they skip what already exists.

### D3. Look around in psql (PC)

```bash
kubectl -n banking exec -it psql-client -- psql -X
```
```sql
\dn
\dt orders.*
SELECT order_id, customer_id, sku, status FROM orders.card_orders ORDER BY order_id LIMIT 5;
SELECT sku, available_units, reserved_units FROM inventory.card_stock ORDER BY sku;
\du svc_*
\q
```

In Git Bash, if `-it` fails with *Unable to use a TTY*, put `winpty` in front: `winpty kubectl -n banking exec -it psql-client -- psql -X`.

### D4. Prove each login only does its own job (PC)

```bash
kubectl -n banking exec psql-client -- sh -c 'PGUSER=svc_customers PGPASSWORD="$PW_customers" psql -X -tAc "SELECT count(*) FROM account_holders"'
#   300                                   <- reads its own table (no schema name needed: search_path)
kubectl -n banking exec psql-client -- sh -c 'PGUSER=svc_customers PGPASSWORD="$PW_customers" psql -X -tAc "UPDATE account_holders SET city = city"'
#   ERROR:  permission denied for table account_holders      <- read only
kubectl -n banking exec psql-client -- sh -c 'PGUSER=svc_orders PGPASSWORD="$PW_orders" psql -X -tAc "SELECT count(*) FROM inventory.card_stock"'
#   ERROR:  permission denied for schema inventory           <- can't see another service's data
```

### D5. Remove the admin access from the cluster (PC)

The services never use `bankadmin`. Now that the database is ready, remove the admin password from Kubernetes:

```bash
kubectl -n banking delete pod psql-client
kubectl -n banking delete secret db-admin
kubectl -n banking get secrets            # only db-passwords is left
```

To change the database later, recreate `db-admin` (C4) and the pod (D1).

---

## Part E: Deploy the services

Each file in `k8s/` holds a **Deployment** (2 pods of one service) and a **Service** (a stable name and address inside the cluster, such as `http://inventory.banking.svc.cluster.local`). Apply them from the bottom of the call chain up, so each service's dependencies are already running when it starts.

### E1. inventory, catalog and customers (PC)

```bash
for svc in inventory catalog customers; do
  sed "s#IMAGE_URI#$IMAGE#" k8s/1?-$svc.yaml | kubectl apply -f -
  kubectl -n banking rollout status deploy/$svc --timeout=180s
done
kubectl -n banking get pods -o wide        # 2 pods each, Running, READY 1/1, spread over both nodes
```

What the manifest sets for each pod:

| Part | Why |
|---|---|
| `image: …/banking-eks/app:v1` (from `IMAGE_URI`) | the image you pushed |
| `APP_SERVICE: inventory` | which of the five services this pod runs |
| `envFrom: banking-config` | the shared settings (C2) |
| `DB_USER: svc_inventory`, `DB_PASSWORD` from Secret `db-passwords`, key `inventory` | its own database login (C3, D2) |
| `readinessProbe` on `/healthz` | no traffic until the pod answers |
| `livenessProbe` on `/healthz` | restarted if it stops answering |
| `runAsNonRoot`, `drop: ["ALL"]`, `seccompProfile` | the restricted standard the namespace enforces |
| `requests` / `limits` | how much CPU and memory it is guaranteed, and the most it may use |
| `topologySpreadConstraints` | puts the two pods on different nodes, so losing one node keeps the service up |

### E2. orders, then gateway (PC)

```bash
for svc in orders gateway; do
  sed "s#IMAGE_URI#$IMAGE#" k8s/1?-$svc.yaml | kubectl apply -f -
  kubectl -n banking rollout status deploy/$svc --timeout=180s
done
kubectl -n banking get deploy,svc,pods
```

You should see 5 Deployments at `2/2`, 5 Services of type `ClusterIP`, and 10 pods `Running`.

### E3. Check from inside the cluster (PC)

```bash
kubectl -n banking run wget-test --rm -i --restart=Never --image=public.ecr.aws/docker/library/busybox:1.36 \
  --overrides='{"spec":{"securityContext":{"runAsNonRoot":true,"runAsUser":65534,"seccompProfile":{"type":"RuntimeDefault"}},"containers":[{"name":"wget-test","image":"public.ecr.aws/docker/library/busybox:1.36","args":["wget","-qO-","http://gateway/checkout?order_id=ORD-1002"],"securityContext":{"allowPrivilegeEscalation":false,"capabilities":{"drop":["ALL"]}}}]}}'
```

It prints the checkout as JSON: `"checkout_status":"CONFIRMED"`, the customer, product, stock, price and `timings_ms` for each service. (The long `--overrides` only makes this one-off pod meet the namespace's restricted standard.)

---

## Part F: Use the app

### F1. Open it in your browser (PC)

The gateway's Service is private (`ClusterIP`). Forward a port from your PC to it, and leave this window open:

```bash
kubectl -n banking port-forward svc/gateway 8080:80
```

Browse to **http://localhost:8080**. The top bar shows **All services healthy**; the page shows the newest orders, and *1,500 orders in RDS*.

### F2. Check out and issue a card (browser)

1. Pick **ORD-1002** (Diya Iyer, Signature Travel Card). The page shows the customer, the card, the price with 18% GST, and the stock.
2. **This request** (right): the request ID, the HTTP status, and how long each service took.
3. Press **Issue card & pay**. *Card issued · payment 700000*. The order shows **Issued**; *Recent card issuances* lists it.
4. Press it again on the same order: *This order was already issued*.
5. Pick **ORD-1004** (Metal Elite Card, 0 in stock): **Out of stock**; the button is disabled.
6. Type **1250** in the box and press **Check out**: any of the 1,500 orders works.

### F3. See the payment in the database (PC)

Recreate `db-admin` (C4) and `psql-client` (D1) if you deleted them, then:

```bash
kubectl -n banking exec psql-client -- psql -X -c \
  "SELECT payment_id, order_id, total_due, request_id, created_at FROM orders.payments ORDER BY payment_id DESC LIMIT 5;"
kubectl -n banking exec psql-client -- psql -X -c \
  "SELECT order_id, sku, quantity FROM inventory.reservations ORDER BY created_at DESC LIMIT 5;"
```

Issuing a card did three things, in two schemas: a stock **reservation** (inventory), the order marked **ISSUED**, and a **payment** row (orders, in one transaction). If the payment had failed, orders would have released the reservation, so stock never leaks.

### F4. Follow one request through all five services (PC)

Every service writes one JSON line per event, with the same `request_id`. Copy the request ID from the page (**Copy**), then:

```bash
RID=req-xxxxxxxxxxxxxxxx      # paste yours
kubectl -n banking logs -l app.kubernetes.io/part-of=banking-checkout --prefix --tail=-1 --max-log-requests=10 | grep "$RID"
```

You see the request enter the gateway, reach orders, and fan out to customers, catalog and inventory, each line with its `latency_ms`. The payment row in F3 carries the same `request_id`, which links the money to the logs.

---

## Part G: Practise operating it

| # | Do (PC) | What you see | Put it back |
|---|---|---|---|
| 1 | `kubectl -n banking delete pod -l app=catalog` | both catalog pods are replaced within seconds (`get pods -w`); the Deployment keeps 2 running | nothing: it heals itself |
| 2 | `kubectl -n banking scale deploy/orders --replicas=4` | 4 orders pods | `--replicas=2` |
| 3 | `kubectl -n banking scale deploy/inventory --replicas=0`, then check out on the page | **Checkout unavailable: inventory is not responding** (HTTP 503 naming inventory); the gateway, orders, customers and catalog are still up | `--replicas=2` |
| 4 | `kubectl -n banking rollout restart deploy/gateway`, then `rollout status deploy/gateway` | new pods start before old ones stop (`maxUnavailable: 0`); the page keeps working. The port-forward may drop: start it again | nothing |
| 5 | `kubectl -n banking set image deploy/catalog catalog=$REGISTRY/banking-eks/app:v9`, then `get pods` | a new pod in `ImagePullBackOff` (no v9 tag); the 2 old pods keep serving | `kubectl -n banking rollout undo deploy/catalog` |
| 6 | `kubectl -n banking rollout history deploy/catalog` | the revisions you made in 5 | nothing |

**A real new version** (for example after you change the page title in `app/bankapp/static/index.html`):
```bash
docker build --platform linux/amd64 -t $REGISTRY/banking-eks/app:v2 app && docker push $REGISTRY/banking-eks/app:v2
kubectl -n banking set image deploy/gateway gateway=$REGISTRY/banking-eks/app:v2
kubectl -n banking rollout status deploy/gateway
```

---

## Part H: Troubleshooting

| Problem | Cause | Fix |
|---|---|---|
| `kubectl` times out or says *Unable to connect to the server* | your public IP changed, so the Kubernetes API no longer accepts you | update the IP in `terraform/my.auto.tfvars`, run `scripts/01-deploy.sh` |
| `docker build` fails at `ADD https://truststore…` | no internet from Docker Desktop, or a proxy | check `docker run --rm public.ecr.aws/docker/library/busybox:1.36 wget -qO- https://truststore.pki.rds.amazonaws.com` |
| `docker push`: *no basic auth credentials* or *denied* | not logged in, or the login expired (12 hours) | repeat the `docker login` line in B3 |
| `docker push`: *name unknown: The repository … does not exist* | the repository wasn't created, or has another name or region | create `banking-eks/app` in us-east-1 (B1) |
| Pod `ImagePullBackOff` | wrong image URI or tag, or `IMAGE_URI` wasn't replaced | `kubectl -n banking describe pod <pod>` (Events); check `echo $IMAGE` and re-apply with `sed` |
| Pod `CrashLoopBackOff`, log says *exec format error* | image built for ARM (Apple silicon) | rebuild with `--platform linux/amd64`, push, `rollout restart` |
| Pod `CreateContainerConfigError` | the Secret `db-passwords` or ConfigMap `banking-config` is missing | `kubectl -n banking get secret,configmap`; redo C2 or C3 |
| *Error creating: pods … is forbidden: violates PodSecurity "restricted"* | a pod asked for root or extra privileges | use the manifests as they are; for one-off pods, copy the `securityContext` from them |
| Page: *Checkout unavailable — orders is not responding*; orders log: *could not translate host name "RDS_ENDPOINT"* | the ConfigMap was applied without `sed` | redo C2, then `kubectl -n banking rollout restart deploy` |
| orders log: *password authentication failed for user "svc_orders"* | the Secret `db-passwords` was deleted and created again with new passwords after the database setup | recreate `db-admin` (C4) and psql-client (D1), rerun the first D2 command (it sets the passwords from the Secret), then `kubectl -n banking rollout restart deploy` |
| orders log: *permission denied for table …* | `03-grants.sql` wasn't run, or ran before `02-tables.sql` | run D2 again in order |
| `psql-client` stays `Pending` or `CreateContainerConfigError` | `db-admin` or `db-passwords` is missing | redo C3/C4, then `kubectl -n banking delete pod psql-client` and D1 |
| `exec -it`: *Unable to use a TTY* in Git Bash | Git Bash's terminal | put `winpty` in front of the command |
| Browser: *ERR_CONNECTION_REFUSED* on localhost:8080 | the port-forward stopped (it does when pods restart) | run the F1 command again |
| `kubectl port-forward`: *address already in use* | something on your PC already uses 8080 | `kubectl -n banking port-forward svc/gateway 8081:80`, then http://localhost:8081 |

Useful look-arounds:
```bash
kubectl -n banking get pods -o wide
kubectl -n banking describe pod <pod-name>                 # Events at the bottom explain most problems
kubectl -n banking logs deploy/orders --tail=20
kubectl -n banking get events --sort-by=.lastTimestamp | tail -15
```

---

## Part I: Clean up

**Keep the cluster, remove the app (PC):**
```bash
kubectl delete namespace banking          # every Deployment, Service, pod, ConfigMap and Secret in it
```
The database keeps its schemas and data. To empty it as well, before deleting the namespace, run in psql-client: `DROP SCHEMA orders, customers, catalog, inventory CASCADE; DROP ROLE svc_orders, svc_customers, svc_catalog, svc_inventory;`.

**Remove everything:**
1. **PC:** `kubectl delete namespace banking`.
2. **Console:** ECR → Repositories → tick `banking-eks/app` → **Delete** (type `delete`). It deletes the images too. Terraform didn't create it, so it won't delete it.
3. **PC:** `scripts/99-destroy.sh` deletes the cluster, the database (with all its data, no final snapshot), its secret, and the network.

The ECR repository costs about $0.10 per GB-month of images; this image is about 60 MB.
