# --- Basic Environment Variables ---
variable "location" {
  description = "The Azure region to deploy to."
  type        = string
}

variable "resource_group_name" {
  description = "Name of the resource group."
  type        = string
}

# --- Licensing & Images (New) ---
variable "vmseries_license_type" {
  description = "Either 'payg' or 'byol'."
  type        = string
}

variable "vmseries_image_name" {
  description = "The full marketplace image path."
  type        = string
}

variable "license_plan" {
  description = "Marketplace plan: bundle1, bundle2, or byol."
  type        = string
  default     = "bundle2"
}

# --- Networking ---
variable "vnet_address_space" {
  type = list(string)
}

variable "on_prem_cidr" {
  description = "On-premises network range."
  type        = string
}

# --- Load Balancer VIPs (New) ---
variable "lb_untrust_private_ip" {
  type = string
}

variable "lb_trust_private_ip" {
  type = string
}

# --- Credentials & VM Specs ---
variable "admin_username" {
  type    = string
  default = "panadmin"
}

variable "admin_password" {
  type      = string
  sensitive = true
}

variable "vm_size" {
  type    = string
  default = "Standard_D3_v2"
}

variable "panos_version" {
  type    = string
  default = "11.1.0"
}

variable "ssh_public_key_path" {
  description = "Path to the SSH public key file"
  type        = string
}
