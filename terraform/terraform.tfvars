# All settings for this project. Change values here, then run scripts/01-deploy.sh.
# Anything you remove falls back to the default in variables.tf.

region      = "us-east-1"
project     = "banking-eks" # name prefix for every resource
environment = "sandbox"

tags = {
  Owner = "your-name" # change me
}

network = {
  vpc_cidr             = "10.70.0.0/16"
  az_count             = 2
  public_subnet_cidrs  = ["10.70.0.0/24", "10.70.1.0/24"]
  private_subnet_cidrs = ["10.70.16.0/20", "10.70.32.0/20"]
}

eks = {
  kubernetes_version = "1.33"
  # Who may reach the Kubernetes API. Replace with your own IP, e.g. ["203.0.113.10/32"]
  # (find it with: curl -s https://checkip.amazonaws.com).
  public_access_cidrs = ["0.0.0.0/0"]

  node_instance_types = ["t3.large"]
  node_desired_size   = 2
  node_min_size       = 2
  node_max_size       = 3
}

rds = {
  instance_class    = "db.t4g.medium"
  engine_version    = "16"
  db_name           = "bankdb"
  username          = "bankadmin"
  allocated_storage = 20
}

