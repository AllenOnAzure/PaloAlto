## palo-alto-vm-series-azure-ha-terraform-deployment ##
## FAST HA FAILOVER ENABLED - EXPRESSROUTE OPTIMIZED ##

## INSTRUCTIONS:
# 1. Login to Azure and accept marketplace terms (run once per subscription):
#    az vm image terms accept --publisher paloalnetworks --offer vmseries1 --plan bundle2 --subscription "YOUR_SUBSCRIPTION_ID"
#
# 2. Create bootstrap files in ./bootstrap_files/ before deploying
#    Required structure:
#    bootstrap_files/
#    ├── config/
#    │   ├── init-cfg.txt
#    │   └── config.xml
#
# 3. To deploy with the PAYGO license:
#    terraform plan -var-file="paygo.tfvars"  # To preview
#    terraform apply -var-file="paygo.tfvars" # To deploy
#
# 4. To deploy with the BYOL license:
#    terraform apply -var-file="byol.tfvars"
#
# Deployment: terraform init > terraform plan > terraform apply
###################################################################

# Random string for unique naming
resource "random_string" "unique" {
  length  = 8
  special = false
  upper   = false
}

# 1. Providers and Resource Group
terraform {
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.0"
    }
  }
}

provider "azurerm" {
  features {}
}

resource "azurerm_resource_group" "palo_rg" {
  name     = "palo-alto-ha-rg"
  location = "uksouth"
}

# 2. Network: VNet and Subnets
module "vnet" {
  source              = "PaloAltoNetworks/swfw-modules/azurerm//modules/vnet"
  version             = "3.4.5"
  name                = "allen-palo-vnet"
  resource_group_name = azurerm_resource_group.palo_rg.name
  region              = azurerm_resource_group.palo_rg.location
  address_space       = ["10.0.0.0/16"]

  subnets = {
    management = {
      name             = "management"
      address_prefixes = ["10.0.0.0/24"]
    }
    untrust = {
      name             = "untrust"
      address_prefixes = ["10.0.1.0/24"]
    }
    trust = {
      name             = "trust"
      address_prefixes = ["10.0.2.0/24"]
    }
    # NEW: HA subnet for session synchronization (HA2)
    ha = {
      name             = "ha"
      address_prefixes = ["10.0.4.0/24"]
    }
    GatewaySubnet = {
      name             = "GatewaySubnet"
      address_prefixes = ["10.0.3.0/27"]
    }
  }
}

# 3. Bootstrap Storage Account for VM-Series Configuration
# USING OFFICIAL PALO ALTO BOOTSTRAP MODULE
module "bootstrap" {
  source  = "PaloAltoNetworks/swfw-modules/azurerm//modules/bootstrap"
  version = "3.4.5"

  name                = "paloaltoboot${random_string.unique.result}"
  resource_group_name = azurerm_resource_group.palo_rg.name
  region              = azurerm_resource_group.palo_rg.location

  # Define file shares for each VM-Series instance
  file_shares = {
    "fw-az1" = {
      name                   = "fw-az1-bootstrap"
      bootstrap_package_path = "${path.module}/bootstrap_files"
    }
    "fw-az2" = {
      name                   = "fw-az2-bootstrap"
      bootstrap_package_path = "${path.module}/bootstrap_files"
    }
  }

  tags = {}
}

# 4a. Internal Load Balancer for UNTRUST (North-South: ExpressRoute → VMs)
# FAST HA: Added health probes and floating IP
module "lb_internal_untrust" {
  source              = "PaloAltoNetworks/swfw-modules/azurerm//modules/loadbalancer"
  version             = "3.4.5"
  name                = "lb-palo-untrust"
  resource_group_name = azurerm_resource_group.palo_rg.name
  region              = azurerm_resource_group.palo_rg.location
  backend_name        = "palo-untrust-backend"

  # FAST HA: HTTPS health probe for dataplane health checking
  health_probes = {
    "https-probe" = {
      name                = "untrust-https-probe"
      protocol            = "Https"
      port                = 443
      request_path        = "/php/login.php"
      interval_in_seconds = 5
      number_of_probes    = 2
    }
  }

  frontend_ips = {
    "untrust-vip" = {
      name               = "untrust-vip"
      subnet_id          = module.vnet.subnet_ids["untrust"]
      private_ip_address = "10.0.1.10"
      zones              = ["1", "2", "3"]
      rules = {
        "ha-untrust" = {
          name     = "ha-untrust"
          port     = 0
          protocol = "All"
          # FAST HA: Enable Floating IP (DSR mode) for fast failover without API calls
          enable_floating_ip = true
          # FAST HA: Associate health probe
          health_probe_name = "untrust-https-probe"
        }
      }
    }
  }
}

# 4b. Internal Load Balancer for TRUST (South-North: VMs → ExpressRoute)
# FAST HA: Added health probes and floating IP
module "lb_internal_trust" {
  source              = "PaloAltoNetworks/swfw-modules/azurerm//modules/loadbalancer"
  version             = "3.4.5"
  name                = "lb-palo-trust"
  resource_group_name = azurerm_resource_group.palo_rg.name
  region              = azurerm_resource_group.palo_rg.location
  backend_name        = "palo-trust-backend"

  # FAST HA: HTTPS health probe for dataplane health checking
  health_probes = {
    "https-probe" = {
      name                = "trust-https-probe"
      protocol            = "Https"
      port                = 443
      request_path        = "/php/login.php"
      interval_in_seconds = 5
      number_of_probes    = 2
    }
  }

  frontend_ips = {
    "trust-vip" = {
      name               = "trust-vip"
      subnet_id          = module.vnet.subnet_ids["trust"]
      private_ip_address = "10.0.2.10"
      zones              = ["1", "2", "3"]
      rules = {
        "ha-trust" = {
          name     = "ha-trust"
          port     = 0
          protocol = "All"
          # FAST HA: Enable Floating IP (DSR mode) for fast failover without API calls
          enable_floating_ip = true
          # FAST HA: Associate health probe
          health_probe_name = "trust-https-probe"
        }
      }
    }
  }
}

# 5. Zonal VM-Series Instances (AZ1 and AZ2)
# FAST HA: Bootstrap is handled by the bootstrap module only - no arguments needed
module "vmseries" {
  source  = "PaloAltoNetworks/swfw-modules/azurerm//modules/vmseries"
  version = "3.4.5"
  for_each = {
    "fw-az1" = { zone = "1", suffix = "az1" }
    "fw-az2" = { zone = "2", suffix = "az2" }
  }

  name                = each.key
  resource_group_name = azurerm_resource_group.palo_rg.name
  region              = azurerm_resource_group.palo_rg.location

  # Authentication block
  authentication = {
    username = var.admin_username
    password = var.admin_password
    ssh_keys = ["ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABgQDzlW87j9t7IgD7CnoHOf+TG5wRBTlWGeuCBkfR//R5bMW8U3h5Gwp19Q6A0/H1QKoZgR5lXmSP+dclzpsbOPonU7gHPGdm8G/eKK/N77bnJM5Oduc5/VaoXRK7jR0TMV9a1+wt3QVrqBFNJW8sy3hitf+gMyxIwtXsSdRuIVPUEhkr0kRwtlu8ECasqfc3qfqqJfrHeoXcq/qvJTOnoB36l5rkQ+b8JcIHp0+zPiSYQ6dLqL+zwJ2yOzSNxG574eqQBeVGkldxDENA7vvpsq7lFaUIf0Z28KFCDwP3U2A1zjP5MPuxkgDXWxgiBDKiNMCmUgcpqiUe90s4jYwpQYt0fG/QjRnVHLCqD0uw6IDOuujogeoLs82RyNxU9DNaCdlaoXWIcdtf8U6Pv2Awb6zPe7r3KgJ/KDsayxZs7gPgD3Iax1tVeV5gIj1+RYgTM/C3ekllSfrIIZAqOzR6B4+jA+v69ebuKGo4ssNgYwxsqHPPM0PoqPAu9daqcqoQ6tE="]
  }

  # Image configuration
  image = {
    publisher = "paloaltonetworks"
    offer     = var.vmseries_license_type == "payg" ? "vmseries1" : "vmseries1-byol"
    sku       = var.license_plan
    version   = var.panos_version

    plan = {
      name      = var.license_plan
      product   = var.vmseries_license_type == "payg" ? "vmseries1" : "vmseries1-byol"
      publisher = "paloaltonetworks"
    }
  }

  # Virtual machine configuration
  virtual_machine = {
    vm_size                          = var.vm_size
    zone                             = each.value.zone
    delete_os_disk_on_termination    = true
    delete_data_disks_on_termination = true
    disk_name                        = "panos-disk-${each.key}"
  }

  # NO BOOTSTRAP ARGUMENTS NEEDED - The bootstrap module alone handles everything
  # VM-Series automatically discovers the storage account in the same resource group

  # Network interfaces configuration
  interfaces = [
    {
      name             = "mgmt-${each.value.suffix}"
      subnet_id        = module.vnet.subnet_ids["management"]
      create_public_ip = true
      ip_configurations = {
        ipconfig1 = {
          name                       = "ipconfig1"
          private_ip_address         = null
          private_ip_address_version = "IPv4"
        }
      }
    },
    {
      name               = "untrust-${each.value.suffix}"
      subnet_id          = module.vnet.subnet_ids["untrust"]
      lb_backend_pool_id = module.lb_internal_untrust.backend_pool_id
      create_public_ip   = false
      ip_configurations = {
        ipconfig1 = {
          name                       = "ipconfig1"
          private_ip_address         = null
          private_ip_address_version = "IPv4"
        }
      }
    },
    {
      name               = "trust-${each.value.suffix}"
      subnet_id          = module.vnet.subnet_ids["trust"]
      lb_backend_pool_id = module.lb_internal_trust.backend_pool_id
      create_public_ip   = false
      ip_configurations = {
        ipconfig1 = {
          name                       = "ipconfig1"
          private_ip_address         = null
          private_ip_address_version = "IPv4"
        }
      }
    },
    # NEW: HA2 interface for session synchronization
    {
      name             = "ha-${each.value.suffix}"
      subnet_id        = module.vnet.subnet_ids["ha"]
      create_public_ip = false
      ip_configurations = {
        ipconfig1 = {
          name                       = "ipconfig1"
          private_ip_address         = null
          private_ip_address_version = "IPv4"
        }
      }
    }
  ]
}

# 6. Routing: GatewaySubnet to Firewall (North-South)
resource "azurerm_route_table" "gateway_udr" {
  name                = "rt-er-gateway"
  location            = azurerm_resource_group.palo_rg.location
  resource_group_name = azurerm_resource_group.palo_rg.name

  route {
    name                   = "to-internal-vnet"
    address_prefix         = "10.0.2.0/24"
    next_hop_type          = "VirtualAppliance"
    next_hop_in_ip_address = "10.0.1.10" # UNTRUST VIP
  }
}

# 7. Routing: Trust Subnet to ExpressRoute (South-North)
resource "azurerm_route_table" "trust_udr" {
  name                          = "rt-trust-sub"
  location                      = azurerm_resource_group.palo_rg.location
  resource_group_name           = azurerm_resource_group.palo_rg.name
  bgp_route_propagation_enabled = true

  route {
    name                   = "to-onprem"
    address_prefix         = "192.168.0.0/16"
    next_hop_type          = "VirtualAppliance"
    next_hop_in_ip_address = "10.0.2.10" # TRUST VIP
  }
}

# 8. Route Table Associations
resource "azurerm_subnet_route_table_association" "trust_assoc" {
  subnet_id      = module.vnet.subnet_ids["trust"]
  route_table_id = azurerm_route_table.trust_udr.id
}

resource "azurerm_subnet_route_table_association" "gateway_assoc" {
  subnet_id      = module.vnet.subnet_ids["GatewaySubnet"]
  route_table_id = azurerm_route_table.gateway_udr.id
}