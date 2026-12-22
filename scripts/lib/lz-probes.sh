#!/usr/bin/env bash
# Landing-zone deny probes (WP6 Step 5c, register F-041): one copy of the templates, sourced by platform-validate.sh P7c.
# Step 5c ran the same probes from scripts/steps/wp6-step5.sh (a record, not reused). Validate only: a subscription-scope
# preflight of a template that creates a resource group and deploys a nested template into it (the nested method was
# calibrated on subscription 1 in WP6 Step 5a A6). Nothing is created.
# lz_probe_write <dir>: writes <dir>/<probe>.json for every probe in LZ_PROBES plus <dir>/ctl.json (positive control).
# LZ_PROBES lines: "<probe>|<assignment that must refuse it>|<label>".
LZ_PROBE_RG=rg-platform-probe-lz
# shellcheck disable=SC2034  # LZ_PROBES is read by the sourcing script (platform-validate.sh P7c)
LZ_PROBES='loc|Enforce-Allowed-Locs|resource group in westeurope
tags|Enforce-Required-Tags|resource group without the 6 tags
http|Deny-Storage-http|storage account with HTTPS-only off
tls|Enforce-TLS-SSL-Q225|storage account with minimum TLS 1.0 (member Deny-Storage-Tls)
mgmt|Deny-MgmtPorts-Internet|NSG rule 3389 from Internet
ipfwd|Deny-IP-forwarding|NIC with IP forwarding
nonsg|Deny-Subnet-Without-Nsg|VNet with a subnet without NSG'
lz_probe_write(){
  local T=$1 q="'" SA TAGS snid nsgid SNWITH RDP
  SA="stprobe$(tr -dc 'a-z0-9' < /dev/urandom | head -c 10)"
  TAGS='{"owner":"probe","environment":"prod","workload":"landingzone","cost-center":"lab","managed-by":"terraform","repository":"cyberpac38/azure-enterprise-landing-zone"}'
  _rg(){ printf '{"$schema":"https://schema.management.azure.com/schemas/2018-05-01/subscriptionDeploymentTemplate.json#","contentVersion":"1.0.0.0","resources":[{"type":"Microsoft.Resources/resourceGroups","apiVersion":"2022-09-01","name":"%s","location":"%s","tags":%s}]}' "$LZ_PROBE_RG" "$1" "$2"; }
  _nested(){ printf '{"$schema":"https://schema.management.azure.com/schemas/2018-05-01/subscriptionDeploymentTemplate.json#","contentVersion":"1.0.0.0","resources":[{"type":"Microsoft.Resources/resourceGroups","apiVersion":"2022-09-01","name":"%s","location":"eastus2","tags":%s},{"type":"Microsoft.Resources/deployments","apiVersion":"2022-09-01","name":"probe-inner","resourceGroup":"%s","dependsOn":["[subscriptionResourceId(%sMicrosoft.Resources/resourceGroups%s,%s%s%s)]"],"properties":{"mode":"Incremental","expressionEvaluationOptions":{"scope":"inner"},"template":{"$schema":"https://schema.management.azure.com/schemas/2019-04-01/deploymentTemplate.json#","contentVersion":"1.0.0.0","resources":%s}}}]}' "$LZ_PROBE_RG" "$TAGS" "$LZ_PROBE_RG" "$q" "$q" "$q" "$LZ_PROBE_RG" "$q" "$1"; }
  nsgid="[resourceId(${q}Microsoft.Network/networkSecurityGroups${q},${q}nsg-platform-probe${q})]"
  snid="[resourceId(${q}Microsoft.Network/virtualNetworks/subnets${q},${q}vnet-platform-probe${q},${q}snet-probe${q})]"
  _nsg(){ printf '{"type":"Microsoft.Network/networkSecurityGroups","apiVersion":"2024-05-01","name":"nsg-platform-probe","location":"eastus2","tags":%s,"properties":{"securityRules":%s}}' "$TAGS" "$1"; }
  _vnet(){ printf '{"type":"Microsoft.Network/virtualNetworks","apiVersion":"2024-05-01","name":"vnet-platform-probe","location":"eastus2","tags":%s,"dependsOn":["%s"],"properties":{"addressSpace":{"addressPrefixes":["10.250.0.0/24"]},"subnets":[{"name":"snet-probe","properties":%s}]}}' "$TAGS" "$nsgid" "$1"; }
  _nic(){ printf '{"type":"Microsoft.Network/networkInterfaces","apiVersion":"2024-05-01","name":"nic-platform-probe","location":"eastus2","tags":%s,"dependsOn":["[resourceId(%sMicrosoft.Network/virtualNetworks%s,%svnet-platform-probe%s)]"],"properties":{"enableIPForwarding":%s,"ipConfigurations":[{"name":"ipconfig1","properties":{"privateIPAllocationMethod":"Dynamic","subnet":{"id":"%s"}}}]}}' "$TAGS" "$q" "$q" "$q" "$q" "$1" "$snid"; }
  _st(){ printf '{"type":"Microsoft.Storage/storageAccounts","apiVersion":"2023-05-01","name":"%s","location":"eastus2","tags":%s,"sku":{"name":"Standard_LRS"},"kind":"StorageV2","properties":{"supportsHttpsTrafficOnly":%s,"minimumTlsVersion":"%s","allowBlobPublicAccess":false}}' "$SA" "$TAGS" "$1" "$2"; }
  SNWITH="{\"addressPrefix\":\"10.250.0.0/26\",\"networkSecurityGroup\":{\"id\":\"$nsgid\"}}"
  RDP='[{"name":"allow-rdp-internet","properties":{"priority":100,"direction":"Inbound","access":"Allow","protocol":"Tcp","sourcePortRange":"*","destinationPortRange":"3389","sourceAddressPrefix":"Internet","destinationAddressPrefix":"*"}}]'
  _rg westeurope "$TAGS" > "$T/loc.json"
  _rg eastus2 '{}' > "$T/tags.json"
  _nested "[$(_st false TLS1_2)]" > "$T/http.json"
  _nested "[$(_st true TLS1_0)]" > "$T/tls.json"
  _nested "[$(_nsg "$RDP")]" > "$T/mgmt.json"
  _nested "[$(_nsg '[]'),$(_vnet "$SNWITH"),$(_nic true)]" > "$T/ipfwd.json"
  _nested "[$(_nsg '[]'),$(_vnet '{"addressPrefix":"10.250.0.0/26"}')]" > "$T/nonsg.json"
  _nested "[$(_nsg '[]'),$(_vnet "$SNWITH"),$(_nic false),$(_st true TLS1_2)]" > "$T/ctl.json"
  jq -e . "$T"/*.json > /dev/null 2>&1; }
