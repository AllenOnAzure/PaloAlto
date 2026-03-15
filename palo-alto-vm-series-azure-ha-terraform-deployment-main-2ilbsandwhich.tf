## palo-alto-vm-series-azure-ha-terraform-deployment ##

## INSTRUCTIONS:
# 1. Login to Azure and accept marketplace terms (run once per subscription):
#    az vm image terms accept --publisher paloaltonetworks --offer vmseries1 --plan bundle2 --subscription "<subscription id>"
#
# 2. To deploy with the PAYGO license:
#    terraform plan -var-file="paygo.tfvars"  # To preview
#    terraform apply -var-file="paygo.tfvars" # To deploy
#
# 3. To deploy with the BYOL license:
#    terraform apply -var-file="byol.tfvars"
#
# Deployment: terraform init > terraform plan > terraform apply
###################################################################


# 1. Providers
terraform {
  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0"
    }
  }
}

provider "azurerm" {
  features {}
}


# 2. Define the resource group name:
resource "azurerm_resource_group" "palo_rg" {
  name     = "palo-alto-ha-rg"
  location = "uksouth"
}


# 3. Network: VNet and Subnets
module "vnet" {
  source              = "PaloAltoNetworks/swfw-modules/azurerm//modules/vnet"
  version             = "3.4.5"
  name                = "allen-palo-vnet" # TODO: Update this to your desired VNet name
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
    GatewaySubnet = {
      name             = "GatewaySubnet"
      address_prefixes = ["10.0.3.0/27"]
    }
  }
}


# 3a. Internal Load Balancer for UNTRUST (North-South: ExpressRoute → VMs)
module "lb_internal_untrust" {
  source              = "PaloAltoNetworks/swfw-modules/azurerm//modules/loadbalancer"
  version             = "3.4.5"
  name                = "lb-palo-untrust"
  resource_group_name = azurerm_resource_group.palo_rg.name
  region              = azurerm_resource_group.palo_rg.location
  backend_name        = "palo-untrust-backend"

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
        }
      }
    }
  }
}


# 3b. Internal Load Balancer for TRUST (South-North: VMs → ExpressRoute)
module "lb_internal_trust" {
  source              = "PaloAltoNetworks/swfw-modules/azurerm//modules/loadbalancer"
  version             = "3.4.5"
  name                = "lb-palo-trust"
  resource_group_name = azurerm_resource_group.palo_rg.name
  region              = azurerm_resource_group.palo_rg.location
  backend_name        = "palo-trust-backend"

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
        }
      }
    }
  }
}


# 4. Zonal VM-Series Instances (AZ1 and AZ2)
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

  # Add required authentication block
  authentication = {
    username = var.admin_username
    password = var.admin_password
    ssh_keys = ["ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAAB....PAu9daqcqoQ6tE="]
  }


  # Add required image configuration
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

  # Add required virtual_machine configuration
  virtual_machine = {
    vm_size                          = var.vm_size
    zone                             = each.value.zone
    delete_os_disk_on_termination    = true
    delete_data_disks_on_termination = true
    disk_name                        = "panos-disk-${each.key}"
  }

  # Network interfaces configuration with unique names per instance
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
    }
  ]
}




# 5. Routing: GatewaySubnet to Firewall (North-South)
resource "azurerm_route_table" "gateway_udr" {
  name                = "rt-er-gateway"
  location            = azurerm_resource_group.palo_rg.location
  resource_group_name = azurerm_resource_group.palo_rg.name

  route {
    name                   = "to-internal-vnet"
    address_prefix         = "10.0.2.0/24"
    next_hop_type          = "VirtualAppliance"
    next_hop_in_ip_address = "10.0.1.10" 
  }
}



# 6. Routing: Trust Subnet to ExpressRoute (South-North)
resource "azurerm_route_table" "trust_udr" {
  name                          = "rt-trust-sub"
  location                      = azurerm_resource_group.palo_rg.location
  resource_group_name           = azurerm_resource_group.palo_rg.name
  bgp_route_propagation_enabled = true

  route {
    name                   = "to-onprem"
    address_prefix         = "192.168.0.0/16"
    next_hop_type          = "VirtualAppliance"
    next_hop_in_ip_address = "10.0.2.10" 
  }
}




# 7. Route Table Association
resource "azurerm_subnet_route_table_association" "trust_assoc" {
  subnet_id      = module.vnet.subnet_ids["trust"]
  route_table_id = azurerm_route_table.trust_udr.id
}


# 8. GatewaySubnet Route Table Association
#This associates (attaches) the route table rt-er-gateway to the GatewaySubnet, which forces traffic inspection. 
#Without this UDR, traffic entering from the ExpressRoute would bypass the firewall and go directly to resources in the Trust subnet.
resource "azurerm_subnet_route_table_association" "gateway_assoc" {
  subnet_id      = module.vnet.subnet_ids["GatewaySubnet"]
  route_table_id = azurerm_route_table.gateway_udr.id
}
