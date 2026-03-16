# --- Licensing (BYOL) ---
vmseries_license_type = "byol"
vmseries_image_name   = "paloaltonetworks/vmseries-ngfw:11.1.0"
license_plan          = "byol"

# --- Azure Environment Settings ---
location            = "uksouth"
resource_group_name = "palo-alto-ha-rg"

# --- Networking CIDRs ---
vnet_address_space = ["10.0.0.0/16"]
on_prem_cidr       = "192.168.0.0/16"

# --- VM-Series Authentication ---
admin_username = "panadmin"
admin_password = "Dimension100"

# --- Firewall Performance ---
vm_size       = "Standard_D3_v2"
panos_version = "11.1.0"

# --- Load Balancer IPs ---
lb_untrust_private_ip = "10.0.1.10"
lb_trust_private_ip   = "10.0.2.10"
