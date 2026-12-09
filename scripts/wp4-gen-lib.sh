#!/usr/bin/env bash
# Generates lib/alz/ (ADR-0003 Option B tailoring) from the upstream library platform/alz@2026.04.2, so every file
# keeps the upstream schema. Only names, membership, and the 2 custom policies' content are ours.
# Usage: wp4-gen-lib.sh <upstream library dir> <output lib/alz dir>
set -euo pipefail
L=${1:?upstream library dir}; O=${2:?output dir}
f(){ local r; r=$(find "$L" -name "$1" | head -1); [ -n "$r" ] || { echo "STOP: $1 not in upstream library" >&2; exit 1; }; echo "$r"; }
mkdir -p "$O/architecture_definitions" "$O/archetype_definitions" "$O/policy_set_definitions" "$O/policy_assignments"

# 1 architecture: 11 MGs with the mg- prefix (ADR-0002 Amendment 1), no `local` (ADR-0003 D3)
jq --sort-keys '
  {"root":"lz_root","platform":"lz_platform","landing_zones":"lz_landing_zones","corp":"lz_corp",
   "identity":"lz_identity","connectivity":"lz_connectivity","management":"lz_management"} as $arch
  | {"alz":"ALZ","platform":"Platform","management":"Management","connectivity":"Connectivity","identity":"Identity",
     "security":"Security","landingzones":"Landing zones","corp":"Corp","online":"Online","sandbox":"Sandbox",
     "decommissioned":"Decommissioned"} as $dn
  | .name = "lz"
  | .management_groups = [ .management_groups[] | select(.id != "local")
      | .display_name = $dn[.id]
      | .parent_id = (if .parent_id == null then null else "mg-" + .parent_id end)
      | .archetypes = [ .archetypes[] | ($arch[.] // .) ]
      | .id = "mg-" + .id ]' "$(f alz.alz_architecture_definition.json)" > "$O/architecture_definitions/lz.alz_architecture_definition.json"

# 2 archetypes: upstream archetype, renamed, assignments filtered to the ADR-0003 D5 "Include" list
arch(){ # base new keep-csv add-assignments-csv add-setdefs-csv
  jq --sort-keys --arg n "$2" --arg k "$3" --arg a "$4" --arg s "$5" '
    ($k|split(",")|map(select(length>0))) as $keep | ($a|split(",")|map(select(length>0))) as $add
    | ($s|split(",")|map(select(length>0))) as $sets
    | .name = $n
    | .policy_assignments = ([.policy_assignments[] | select(. as $x | $keep | index($x))] + $add | sort)
    | .policy_set_definitions = ((.policy_set_definitions // []) + $sets | unique)' \
    "$(f "$1.alz_archetype_definition.json")" > "$O/archetype_definitions/$2.alz_archetype_definition.json"; }
arch root           lz_root           "Audit-ResourceRGLocation,Deny-Classic-Resources,Deny-UnmanagedDisk" "Enforce-Allowed-Locs,Enforce-Required-Tags" "Enforce-Allowed-Locs,Enforce-Required-Tags"
arch platform       lz_platform       "" "" ""
arch landing_zones  lz_landing_zones  "Deny-IP-forwarding,Deny-MgmtPorts-Internet,Deny-Storage-http,Deny-Subnet-Without-Nsg,Enforce-TLS-SSL-Q225" "" ""
arch corp           lz_corp           "Deny-Public-IP-On-NIC" "" ""
arch identity       lz_identity       "Deny-MgmtPorts-Internet,Deny-Subnet-Without-Nsg" "" ""
arch connectivity   lz_connectivity   "" "" ""
# WP5 DP1 A (register F-020): the hub VNet lives in subscription 1, which is in mg-management, so the subnet-NSG deny
# is assigned there too. The upstream management archetype has no assignments; this adds the existing ALZ one.
arch management     lz_management     "" "Deny-Subnet-Without-Nsg" ""

# 3 custom set definitions (ADR-0003 D5 "Add"), built from built-in definitions, in the upstream set-definition shape
SETT=$(f Enforce-ALZ-Sandbox.alz_policy_set_definition.json)
BI=/providers/Microsoft.Authorization/policyDefinitions
jq --sort-keys --arg bi "$BI" '
  .name = "Enforce-Allowed-Locs"
  | .properties.displayName = "Allowed locations for resources and resource groups (ADR-0002)"
  | .properties.description = "Denies resources and resource groups outside the regions allowed by ADR-0002. Global resources are allowed by the built-in definitions."
  | .properties.metadata = {"category":"General","version":"1.0.0","source":"lib/alz (WP4)"}
  | del(.properties.policyDefinitionGroups)
  | .properties.parameters = {"listOfAllowedLocations":{"type":"Array","metadata":{"displayName":"Allowed locations","strongType":"location"}}}
  | .properties.policyDefinitions = [
      {"policyDefinitionReferenceId":"AllowedLocations-Resources","policyDefinitionId":($bi+"/e56962a6-4747-49cd-b67b-bf8b01975c4c"),
       "parameters":{"listOfAllowedLocations":{"value":"[parameters('"'"'listOfAllowedLocations'"'"')]"}}},
      {"policyDefinitionReferenceId":"AllowedLocations-ResourceGroups","policyDefinitionId":($bi+"/e765b5de-1225-4ba3-bd56-1ac6695af988"),
       "parameters":{"listOfAllowedLocations":{"value":"[parameters('"'"'listOfAllowedLocations'"'"')]"}}} ]' \
  "$SETT" > "$O/policy_set_definitions/Enforce-Allowed-Locs.alz_policy_set_definition.json"
jq --sort-keys --arg bi "$BI" '
  ["owner","environment","workload","cost-center","managed-by","repository"] as $tags
  | .name = "Enforce-Required-Tags"
  | .properties.displayName = "Required tags on resources and resource groups (ADR-0002)"
  | .properties.description = "Denies resources and resource groups that lack any of the six tags required by ADR-0002."
  | .properties.metadata = {"category":"Tags","version":"1.0.0","source":"lib/alz (WP4)"}
  | del(.properties.policyDefinitionGroups)
  | .properties.parameters = {}
  | .properties.policyDefinitions = [ $tags[] as $t
      | {"policyDefinitionReferenceId":("Tag-"+$t+"-Resources"),"policyDefinitionId":($bi+"/871b6d14-10aa-478d-b590-94f262ecfa99"),"parameters":{"tagName":{"value":$t}}},
        {"policyDefinitionReferenceId":("Tag-"+$t+"-ResourceGroups"),"policyDefinitionId":($bi+"/96670d01-0a4d-4649-9c89-2d3abc0a5025"),"parameters":{"tagName":{"value":$t}}} ]' \
  "$SETT" > "$O/policy_set_definitions/Enforce-Required-Tags.alz_policy_set_definition.json"

# 3b ADR-0003 follow-up 1 / E4 rule R4: our own copy of the TLS set without the two members whose identity needs
# Contributor. Their effects are Disabled by the assignment anyway (D5 "Modify"); the module grants roles from the set's
# members regardless of effect, so the members themselves must go. Their two set parameters go too: Azure rejects a
# set that declares parameters no member uses (UnusedPolicyParameters, found by the WP4 Step 2b apply).
TLSSET=Enforce-EncryptTransit_20241211; DROP="MySQLEnableSSLDeployEffect,PostgreSQLEnableSSLDeployEffect"
jq --sort-keys --arg d "$DROP" '($d|split(",")) as $drop
  | .properties.policyDefinitions |= map(select(.policyDefinitionReferenceId as $r | $drop | index($r) | not))
  | .properties.parameters |= del(.[$drop[]])
  | .properties.description += " (lib/alz WP4: MySQL/PostgreSQL deploy members removed; their Deny members remain. ADR-0003 follow-up 1.)"' \
  "$(f "$TLSSET.alz_policy_set_definition.json")" > "$O/policy_set_definitions/$TLSSET.alz_policy_set_definition.json"
[ $(( $(jq '.properties.policyDefinitions|length' "$(f "$TLSSET.alz_policy_set_definition.json")") - $(jq '.properties.policyDefinitions|length' "$O/policy_set_definitions/$TLSSET.alz_policy_set_definition.json") )) = 2 ] \
  || { echo "STOP: expected to remove exactly 2 members from $TLSSET" >&2; exit 1; }

# Every parameter a generated set declares must be used by one of its members (UnusedPolicyParameters).
for sf in "$O"/policy_set_definitions/*.json; do
  u=$(jq -r '(.properties.parameters // {} | keys) - ([.properties.policyDefinitions[].parameters // {} | .[] | .value | tostring | scan("parameters\\(.([A-Za-z0-9_]+).\\)") | .[0]] | unique) | join(",")' "$sf")
  [ -z "$u" ] || { echo "STOP: $(basename "$sf") declares unused parameters: $u" >&2; exit 1; }; done

# 4 custom assignments, in the upstream assignment shape (template: Deny-Storage-http, no identity)
ASST=$(f Deny-Storage-http.alz_policy_assignment.json)
asg(){ # name display description set params-json
  jq --sort-keys --arg n "$1" --arg d "$2" --arg ds "$3" --arg s "$4" --argjson p "$5" '
    .name = $n | .properties.displayName = $d | .properties.description = $ds
    | .properties.policyDefinitionId = ("/providers/Microsoft.Management/managementGroups/placeholder/providers/Microsoft.Authorization/policySetDefinitions/" + $s)
    | .properties.parameters = $p
    | .properties.nonComplianceMessages = [{"message": $ds}]
    | .properties.metadata = {"source":"lib/alz (WP4)"}
    | del(.properties.definitionVersion)' "$ASST" > "$O/policy_assignments/$1.alz_policy_assignment.json"; }
# The template (Deny-Storage-http) pins definitionVersion 2.*.* to ITS definition. Our sets declare no version, so a
# copied pin fails with PolicySetDefinitionVersionNotFound (WP4 Step 2d). Our assignments carry no definitionVersion.
asg Enforce-Allowed-Locs  "Allowed locations (ADR-0002)" "Resources and resource groups only in East US 2 and Central US." Enforce-Allowed-Locs '{"listOfAllowedLocations":{"value":["eastus2","centralus"]}}'
asg Enforce-Required-Tags "Required tags (ADR-0002)" "Resources and resource groups must carry the six ADR-0002 tags." Enforce-Required-Tags '{}'

# 5 checks on what was generated
for af in "$O"/policy_assignments/*.json; do
  jq -e '.properties | has("definitionVersion") | not' "$af" > /dev/null || { echo "STOP: $(basename "$af") pins definitionVersion" >&2; exit 1; }; done
jq -e '.management_groups | length == 11 and all(.id | startswith("mg-")) and (map(.id) | index("mg-local") | not)' \
  "$O/architecture_definitions/lz.alz_architecture_definition.json" > /dev/null || { echo "STOP: architecture not 11 mg- groups" >&2; exit 1; }
n=$(cat "$O"/archetype_definitions/*.json | jq -s '[.[].policy_assignments[]] | length')
echo "generated: $(find "$O" -name '*.json' | wc -l) files (TLS set copy: $(jq '.properties.policyDefinitions|length' "$O/policy_set_definitions/$TLSSET.alz_policy_set_definition.json") members); assignments in tailored archetypes: $n (lz_* only; plus 1 each in sandbox and decommissioned upstream)"
