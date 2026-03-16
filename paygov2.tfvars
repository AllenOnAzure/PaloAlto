# --- Azure Environment Settings ---
location            = "uksouth"
resource_group_name = "palo-alto-ha-rg"

# --- Networking CIDRs ---
vnet_address_space = ["10.0.0.0/16"]
on_prem_cidr       = "192.168.0.0/16"

# --- Licensing (PAYGO) ---
vmseries_license_type = "payg"
vmseries_image_name   = "paloaltonetworks/vmseries1/bundle2/9.1.16"
license_plan          = "bundle2"

# --- VM-Series Authentication ---
admin_username = "panadmin"
admin_password = "Dimension100" # ⚠️ CHANGE THIS to a strong password before deployment

# SSH key path - using forward slashes (works on Windows)
ssh_public_key_path = "C:/allens-ssh-key/host-linux.pem"

# --- Firewall Performance & Version ---
vm_size       = "Standard_D3_v2"
panos_version = "9.1.16" # Changed from 10.2.3 to a valid version
# 🔧 Why 9.1.16 is Your Best Choice:
# - It's the latest 9.1.x version in your list (9.1.16 > 9.1.0)
# - 9.1.x is a mature, stable branch with broad feature support
# - Works with Fast HA features - health checks and floating IP are supported
# - Good balance - newer than 8.x/9.0.x but not as new as unavailable 10.x versions

# --- Load Balancer IPs (Fast HA Floating IP Configuration) ---
lb_untrust_private_ip = "10.0.1.10" # UNTRUST VIP
lb_trust_private_ip   = "10.0.2.10" # TRUST VIP
