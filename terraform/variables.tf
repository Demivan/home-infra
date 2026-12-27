variable "server_type" {
  description = "Hetzner Cloud server type"
  type        = string
  default     = "cx43"
}

variable "location" {
  description = "Hetzner Cloud location"
  type        = string
  default     = "fsn1"
}

# Changing this does not upgrade the running node; use talosctl upgrade first.
# Never lower it: the Talos provider then replaces the cluster secrets.
variable "talos_version" {
  description = "Talos Linux version to deploy"
  type        = string
  default     = "v1.14.9"
}

variable "kubernetes_version" {
  description = "Kubernetes version (must match Talos support matrix)"
  type        = string
  default     = "1.35.2"
}
