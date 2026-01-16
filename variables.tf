variable "location" {
  type        = string
  description = "Hetzner location for the servers."
  default     = "fsn1"
}

variable "network_zone" {
  type        = string
  description = "Hetzner network zone for private networking."
  default     = "eu-central"
}

variable "image" {
  type        = string
  description = "Server image slug."
  default     = "ubuntu-24.04"
}

variable "mgmt_server_type" {
  type        = string
  description = "Server type for the management node."
  default     = "cx23"
}

variable "server_type" {
  type        = string
  description = "Server type for managed nodes."
  default     = "cx23"
}

variable "ssh_key_name" {
  type        = string
  description = "Name for the uploaded SSH key in Hetzner."
  default     = "choria"
}

variable "ssh_public_key_path" {
  type        = string
  description = "Path to the public SSH key used for server access."
  default     = "./generated/ssh/id_ed25519.pub"
}

variable "network_cidr" {
  type        = string
  description = "CIDR for the private network."
  default     = "10.10.0.0/16"
}

variable "subnet_cidr" {
  type        = string
  description = "CIDR for the private subnet."
  default     = "10.10.0.0/24"
}

variable "mgmt_private_ip" {
  type        = string
  description = "Private IP for the management node."
  default     = "10.10.0.10"
}

variable "server_names" {
  type        = list(string)
  description = "Names for the managed servers."
  default     = ["choria-srv-1", "choria-srv-2"]
}

variable "server_private_ips" {
  type        = list(string)
  description = "Private IPs for the managed servers, aligned with server_names."
  default     = ["10.10.0.11", "10.10.0.12"]

  validation {
    condition     = length(var.server_private_ips) == length(var.server_names)
    error_message = "server_private_ips must have the same length as server_names."
  }
}

variable "choria_image" {
  type        = string
  description = "Container image for Choria broker/server."
  default     = "registry.choria.io/choria-nightly/choria:nightly"
}

variable "aaa_image" {
  type        = string
  description = "Container image for Choria AAA."
  default     = "registry.choria.io/choria/aaasvc:latest"
}

variable "provisioner_image" {
  type        = string
  description = "Container image for Choria provisioner."
  default     = "registry.choria.io/choria/provisioner:latest"
}
