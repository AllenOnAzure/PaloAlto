# --- Azure Environment Settings ---
location            = "uksouth"
resource_group_name = "palo-alto-ha-rg"

# --- Networking CIDRs ---
vnet_address_space = ["10.0.0.0/16"]
on_prem_cidr       = "192.168.0.0/16"

# --- Licensing (BYOL) ---
vmseries_license_type = "byol"
# Correct format: publisher/offer/sku/version
vmseries_image_name   = "paloaltonetworks/vmseries1-byol/bundle2/11.1.0"
license_plan          = "bundle2"  # ⚠️ IMPORTANT: Use "bundle2", NOT "byol"

# --- VM-Series Authentication ---
admin_username = "panadmin"
admin_password = "Dimension100" # ⚠️ CHANGE THIS to a strong password before deployment

# SSH key path - using forward slashes (works on Windows)
ssh_public_key_path = "C:/allens-ssh-key/host-linux.pem"

# --- Firewall Performance & Version ---
vm_size       = "Standard_D3_v2"
panos_version = "11.1.0"  # Must match the version in vmseries_image_name

# --- Load Balancer IPs (Fast HA Floating IP Configuration) ---
lb_untrust_private_ip = "10.0.1.10"
lb_trust_private_ip   = "10.0.2.10"
