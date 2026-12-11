#---------------------------------------------------
# Storage Account (via module)
#---------------------------------------------------
#tfsec:ignore:azure-storage-default-action-deny
module "sa" {
  source = "git::https://github.com/hmcts/cnp-module-storage-account.git?ref=master"

  env = var.env

  storage_account_name = "${replace(lower(local.service_name), "-", "")}sa"
  common_tags          = module.ctags.common_tags

  sa_subnets     = var.sa_allowed_subnets
  ip_rules       = var.sa_allowed_ips
  default_action = var.sa_default_action

  resource_group_name = azurerm_resource_group.rg.name
  location            = azurerm_resource_group.rg.location

  account_tier             = var.sa_account_tier
  account_kind             = var.sa_account_kind
  account_replication_type = var.sa_account_replication_type
  access_tier              = var.sa_access_tier
  retention_period         = var.retention_period
  containers = [
    {
      name        = local.main_container_name
      access_type = "private"
    },
    {
      name        = local.wowza_logs_container_name
      access_type = "private"
    },
    {
      name        = local.crime_container_name
      access_type = "private"
    },
    {
      name        = local.cft_container_name
      access_type = "private"
    },
    {
      name        = local.crime_car_container_name
      access_type = "private"
    },
    // Keep these containers until all recordings have been migrated to `recordings` container
    {
      name        = "${local.main_container_name}01"
      access_type = "private"
    },
    {
      name        = "${local.main_container_name}02"
      access_type = "private"
    }
  ]
}

resource "azurerm_storage_management_policy" "sa" {
  storage_account_id = module.sa.storageaccount_id
  rule {
    name    = "RecordingRetention"
    enabled = var.sa_policy_enabled
    filters {
      prefix_match = ["${local.main_container_name}/"]
      blob_types   = ["blockBlob"]
    }
    actions {
      base_blob {
        delete_after_days_since_creation_greater_than = var.sa_recording_retention
      }
    }
  }
}

#module "sa_pexip" {
#  #count = var.env == "sbox" ? 1 : 0 # Only create in sbox
#
#  source = "git::https://github.com/hmcts/cnp-module-storage-account.git?ref=master"
#
#  env = var.env
#
#  storage_account_name = "${replace(lower(local.service_name), "-", "")}pexipsa"
#  common_tags          = module.ctags.common_tags
#
#  sa_subnets     = var.sa_allowed_subnets
#  ip_rules       = var.sa_allowed_ips
#  default_action = var.sa_default_action
#
#  resource_group_name = azurerm_resource_group.rg.name
#  location            = azurerm_resource_group.rg.location
#
#  account_tier             = var.sa_account_tier
#  account_kind             = var.sa_account_kind_pexip
#  account_replication_type = var.sa_account_replication_type
#  access_tier              = var.sa_access_tier
#  retention_period         = var.retention_period
#  containers = [
#    {
#      name        = local.crime_container_name
#      access_type = "private"
#    },
#    {
#      name        = local.cft_container_name
#      access_type = "private"
#    },
#    {
#      name        = local.crime_car_container_name
#      access_type = "private"
#    }
#  ]
#}

#resource "azurerm_storage_management_policy" "sa_pexip" {
#  #count = var.env == "sbox" ? 1 : 0 # Only create in sbox
#
#  storage_account_id = module.sa_pexip.storageaccount_id
#  rule {
#    name    = "RecordingRetention"
#    enabled = var.sa_policy_enabled
#    filters {
#      prefix_match = ["${local.main_container_name}/"]
#      blob_types   = ["blockBlob"]
#    }
#    actions {
#      base_blob {
#        delete_after_days_since_creation_greater_than = var.sa_recording_retention
#      }
#    }
#  }
#}

module "pexip_sa" {
  source = "git::https://github.com/hmcts/cnp-module-storage-account.git?ref=master"

  env = var.env

  storage_account_name = "${replace(lower(local.service_name), "-", "")}pexipsa"
  common_tags          = module.ctags.common_tags

  sa_subnets     = var.sa_allowed_subnets
  ip_rules       = var.sa_allowed_ips
  default_action = var.sa_default_action

  resource_group_name = azurerm_resource_group.pexip_rg.name
  location            = azurerm_resource_group.pexip_rg.location

  account_tier             = var.sa_account_tier
  account_kind             = var.sa_account_kind_pexip
  account_replication_type = var.sa_account_replication_type
  access_tier              = var.sa_access_tier
  retention_period         = var.retention_period
  containers = [
    {
      name        = local.crime_container_name
      access_type = "private"
    },
    {
      name        = local.cft_container_name
      access_type = "private"
    },
    {
      name        = local.crime_car_container_name
      access_type = "private"
    }
  ]
}

resource "azurerm_storage_management_policy" "pexip_sa" {
  storage_account_id = module.pexip_sa.storageaccount_id
  rule {
    name    = "RecordingRetention"
    enabled = var.sa_policy_enabled
    filters {
      prefix_match = ["${local.crime_container_name}/", "${local.cft_container_name}/", "${local.crime_car_container_name}/"]
      blob_types   = ["blockBlob"]
    }
    actions {
      base_blob {
        delete_after_days_since_creation_greater_than = var.sa_recording_retention
      }
    }
  }
}


# #---------------------------------------------------
# # Event Grid Subscription for crime recording blobs
# #---------------------------------------------------

resource "azurerm_eventgrid_event_subscription" "eventgrid_crime" {
  name  = "${replace(lower(local.service_name), "-", "")}crime-aees"
  scope = module.sa.storageaccount_id

  included_event_types = ["Microsoft.Storage.BlobCreated"]

  azure_function_endpoint {
    function_id = "${azapi_resource.function_app_crime.id}/functions/ProcessRecording"
  }

  subject_filter {
    subject_begins_with = "/blobServices/default/containers/${local.crime_container_name}/"
    subject_ends_with   = ".mp4"
  }
}

#---------------------------------------------------
# Lock to prevent deletion of storage account
#---------------------------------------------------
resource "azurerm_management_lock" "sa" {
  count = var.env == "prod" ? 1 : 0

  name       = "resource-sa"
  scope      = module.sa.storageaccount_id
  lock_level = "CanNotDelete"
  notes      = "Lock to prevent deletion of storage account"
}

resource "azurerm_management_lock" "pexip_sa" {
  count = var.env == "prod" ? 1 : 0

  name       = "resource-pexip-sa"
  scope      = module.pexip_sa.storageaccount_id
  lock_level = "CanNotDelete"
  notes      = "Lock to prevent deletion of storage account"
}
