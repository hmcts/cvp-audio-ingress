data "azuread_user" "darts_storage_blob_contributors" {
  for_each = var.darts_storage_blob_contributors

  user_principal_name = each.value
}

#---------------------------------------------------
# User assigned Identity
#---------------------------------------------------
resource "azurerm_user_assigned_identity" "mi" {
  resource_group_name = "managed-identities-${var.env}-rg"
  location            = azurerm_resource_group.rg.location

  name = "cvp-${var.env}-mi"
}

#---------------------------------------------------
# MI for function app 
#---------------------------------------------------
resource "azurerm_user_assigned_identity" "mi_function" {
  resource_group_name = azurerm_resource_group.rg.name
  location            = azurerm_resource_group.rg.location
  name                = "cvp-function-app-${var.env}-mi"
}

#---------------------------------------------------
# Retrieve Darts MI
#---------------------------------------------------
#data "azurerm_user_assigned_identity" "darts_stg" {
#  provider = azurerm.sharedservices_stg
#  count    = contains(var.darts_environments, "stg") ? 1 : 0
#
#  resource_group_name = "managed-identities-stg-rg"
#  name                = "darts-stg-mi"
#}
#
#data "azurerm_user_assigned_identity" "darts_ithc" {
#  provider = azurerm.sharedservices_ithc
#  count    = contains(var.darts_environments, "ithc") ? 1 : 0
#
#  resource_group_name = "managed-identities-ithc-rg"
#  name                = "darts-ithc-mi"
#}
#
#data "azurerm_user_assigned_identity" "darts_test" {
#  provider = azurerm.sharedservices_test
#  count    = contains(var.darts_environments, "test") ? 1 : 0
#
#  resource_group_name = "managed-identities-test-rg"
#  name                = "darts-test-mi"
#}
#
#data "azurerm_user_assigned_identity" "darts_demo" {
#  provider = azurerm.sharedservices_demo
#  count    = contains(var.darts_environments, "demo") ? 1 : 0
#
#  resource_group_name = "managed-identities-demo-rg"
#  name                = "darts-demo-mi"
#}
#
#---------------------------------------------------
# Allow the Darts MIs to read blob data
#---------------------------------------------------
resource "azurerm_role_assignment" "darts" {
  for_each = var.darts_principal_ids

  scope                = module.sa_pexip.storageaccount_id
  role_definition_name = "Storage Blob Data Reader"
  principal_id         = each.value
}

#---------------------------------------------------
# Allow the Function to read and update blob data
#---------------------------------------------------
resource "azurerm_role_assignment" "mi_sa_function" {
  scope                = module.sa.storageaccount_id
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = azurerm_user_assigned_identity.mi_function.principal_id
}

#---------------------------------------------------
# Add role assignment to read identity
#---------------------------------------------------
resource "azurerm_role_assignment" "mi" {
  scope                = azurerm_user_assigned_identity.mi.id
  role_definition_name = "Reader"
  principal_id         = azurerm_user_assigned_identity.mi.principal_id
}

#---------------------------------------------------
# Allow MI to manage AKV (used by SAS runbook)
#---------------------------------------------------
resource "azurerm_role_assignment" "mi_akv" {
  scope                = data.azurerm_key_vault.cvp_kv.id
  role_definition_name = "Key Vault Contributor"
  principal_id         = azurerm_user_assigned_identity.mi.principal_id
}

#---------------------------------------------------
# Allow MI to manage Storage (used by SAS runbook)
#---------------------------------------------------
resource "azurerm_role_assignment" "mi_sa" {
  scope                = module.sa.storageaccount_id
  role_definition_name = "Contributor"
  principal_id         = azurerm_user_assigned_identity.mi.principal_id
}

#---------------------------------------------------
# Role definition for controlling Wowza VMs
#---------------------------------------------------
resource "azurerm_role_definition" "vm-status-control" {
  name = "${var.product}-vm-status-control-${var.env}"

  scope       = azurerm_resource_group.rg.id
  description = "Custom Role for controlling virtual machines on off status"

  permissions {
    actions = [
      "Microsoft.Compute/virtualMachines/read",
      "Microsoft.Compute/virtualMachines/start/action",
      "Microsoft.Compute/virtualMachines/deallocate/action",
      "Microsoft.Compute/virtualMachines/runCommand/action",
    ]
    not_actions = []
  }
  assignable_scopes = [
    azurerm_resource_group.rg.id,
  ]
}

#---------------------------------------------------
# Role definition for CVP Pexip App Registration
#---------------------------------------------------
resource "azurerm_role_definition" "pexip-app-registration" {
  name = "${var.product}-pexip-app-registration-${var.env}"

  scope       = azurerm_resource_group.pexip_rg.id
  description = "Custom Role for CVP Pexip App Registration to Read and Write to Storage Account"

  permissions {
    actions = []

    data_actions = [
      "Microsoft.Storage/storageAccounts/blobServices/containers/blobs/read",
      "Microsoft.Storage/storageAccounts/blobServices/containers/blobs/write"
    ]
  }
  assignable_scopes = [
    azurerm_resource_group.pexip_rg.id
  ]
}

resource "azurerm_role_assignment" "pexip-app-registration" {
  scope              = module.sa_pexip.storageaccount_id
  role_definition_id = azurerm_role_definition.pexip-app-registration.role_definition_resource_id
  principal_id       = var.pexip_service_principal_object_id
}

#---------------------------------------------------
# Assign VM role to identity
#---------------------------------------------------
resource "azurerm_role_assignment" "cvp-auto-acct-mi-role" {
  scope              = azurerm_resource_group.rg.id
  role_definition_id = azurerm_role_definition.vm-status-control.role_definition_resource_id
  principal_id       = azurerm_user_assigned_identity.mi.principal_id

  depends_on = [
    azurerm_role_definition.vm-status-control # Required otherwise terraform destroy will fail
  ]
}

resource "azurerm_role_assignment" "darts_storage_blob_contributors" {
  for_each = data.azuread_user.darts_storage_blob_contributors

  scope                = module.sa_pexip.storageaccount_id
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = each.value.object_id
}
