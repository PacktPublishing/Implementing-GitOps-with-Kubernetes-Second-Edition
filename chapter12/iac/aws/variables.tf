variable "region" {
  type    = string
  default = "eu-central-1"
}

variable "cluster_name" {
  type    = string
  default = "eks-gitops-ch08"
}

# One IAM role per tenant namespace. Add a namespace here when onboarding a team.
variable "tenant_namespaces" {
  type    = set(string)
  default = ["weather-app"]
}

# The single platform secret that the ClusterSecretStore may read.
variable "platform_secret_name" {
  type    = string
  default = "platform-registry-dockerconfig"
}
