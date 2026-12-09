# Landing zone architecture

Source of truth for the design: [ADR-0003](../adr/0003-landing-zone-architecture.md). Region: East US 2 (`eus2`), pair Central US ([ADR-0002](../adr/0002-naming-and-region.md)).

## 1. Management groups, subscriptions and guardrails

```mermaid
flowchart TB
  root["Tenant Root Group<br/>no role assignments; 3 Microsoft-managed<br/>policy assignments pinned (MFA, region block)"]
  alz["mg-alz<br/>Deny classic resources, unmanaged disks<br/>Allowed locations: eastus2, centralus<br/>Required tags"]
  plat["mg-platform"]
  mgmt["mg-management<br/>NSG on subnets (Deny)"]
  conn["mg-connectivity"]
  idn["mg-identity"]
  sec["mg-security"]
  lz["mg-landingzones<br/>TLS in transit (Deny), storage HTTPS,<br/>no mgmt ports from internet, NSG on subnets"]
  corp["mg-corp<br/>No public endpoints, no public IP on NIC"]
  onl["mg-online"]
  sbx["mg-sandbox"]
  dec["mg-decommissioned<br/>VM auto-shutdown"]

  subP[("Subscription 1: platform<br/>state, Log Analytics, hub VNet")]
  subW[("Subscription 2: workload<br/>spoke VNet, sample app")]

  root --> alz
  alz --> plat & lz & sbx & dec
  plat --> mgmt & conn & idn & sec
  lz --> corp & onl
  mgmt --- subP
  onl --- subW

  classDef sub fill:#eef,stroke:#446;
  class subP,subW sub;
```

Notes:
- Subscription 2 is created in the landing zone phase. Until then, only subscription 1 exists ([ADR-0003](../adr/0003-landing-zone-architecture.md) D4).
- Labels show representative guardrails only. The full included, modified, replaced, excluded and deferred lists are in ADR-0003 D5 and `lib/alz/README.md`.
- Not deployed, for cost reasons: Azure Firewall, VPN/ExpressRoute gateways, Bastion, DDoS Network Protection plan, Virtual WAN, paid Defender plans (ADR-0003 D6).

## 2. Stacks, state and deployment identity

```mermaid
flowchart LR
  gh["GitHub Actions<br/>OIDC, no secrets"]
  id["Pipeline identity (OIDC)<br/>mg-alz: MG Contributor, Resource Policy<br/>Contributor, RBAC Admin (conditioned)<br/>subscriptions only: Contributor"]
  st[("Remote state<br/>storage account, eus2")]

  s00["00-bootstrap<br/>state + OIDC identity<br/>(applied locally once)"]
  s10["10-management<br/>Log Analytics (daily cap),<br/>DCRs, AMA identity,<br/>activity-log diagnostic setting"]
  s20["20-alz-core<br/>avm-ptn-alz 0.23.0 + lib/alz<br/>11 MGs, tailored policy,<br/>subscription placement"]
  s30["30-connectivity<br/>hub VNet + NSGs"]
  s40["40-landing-zones<br/>workload subscription,<br/>spoke, sample app"]

  gh --> id
  s00 --> s10
  s20 --> s30 --> s40
  id -.deploys.-> s10 & s20 & s30 & s40
  s00 -.state.- st
  s10 -.state.- st
  s20 -.state.- st
  s30 -.state.- st
  s40 -.state.- st
  s10 -- "workspace, DCR, identity IDs<br/>(remote state outputs)" --> s20
```

Notes:
- Each stack has its own state file in the same storage account ([ADR-0001](../adr/0001-repository-strategy.md)).
- The RBAC Administrator condition lets the pipeline assign only the roles on the E4 allow-list. Owner, Contributor and User Access Administrator are never on it.

## 3. Hub network (WP5)

```mermaid
flowchart TB
  subgraph sub1["Subscription 1 (mg-management), East US 2"]
    subgraph nwrg["NetworkWatcherRG"]
      nw["NetworkWatcher_eastus2<br/>created first (F-013), free;<br/>no flow logs until WP6 (F-025)"]
    end
    subgraph crg["rg-connectivity-prod-eus2-001"]
      subgraph hub["vnet-hub-prod-eus2-001  10.100.0.0/22"]
        snet["snet-shared-prod-eus2-001<br/>10.100.0.0/26, empty,<br/>no default outbound access"]
        gw["GatewaySubnet 10.100.1.0/27<br/>reserved, not created"]
        fw["AzureFirewallSubnet 10.100.2.0/26<br/>reserved, not created"]
        bas["AzureBastionSubnet 10.100.3.0/26<br/>reserved, not created"]
      end
      nsg["nsg-shared-prod-eus2-001<br/>Azure default rules only"]
    end
  end
  spokes["Spokes 10.101.0.0/16 and up<br/>(WP6, peered to the hub)"]
  nsg --- snet
  hub -.future peering.- spokes

  classDef res fill:#eef,stroke:#446;
  classDef reserved fill:#f7f7f7,stroke:#999,stroke-dasharray: 4 3;
  class nw,snet,nsg res;
  class gw,fw,bas,spokes reserved;
```

Notes:
- Address plan and reserved ranges: [ADR-0005](../adr/0005-hub-network-address-plan.md). Microsoft default names for the watcher: [ADR-0002](../adr/0002-naming-and-region.md) Amendment 2.
- The subnet is declared inline on the VNet so its NSG is attached in the same request; `Deny-Subnet-Without-Nsg` at `mg-management` refuses a subnet without one.
- Everything shown is free. Checked live by `scripts/platform-validate.sh` P19 and P21.

## 4. Design-area coverage

| ALZ design area | Coverage |
|---|---|
| Azure billing and Entra tenant | Partial: PAYG subscriptions, budget with alerts |
| Identity and access management | In scope: OIDC, least-privilege deployer at `mg-alz` |
| Resource organization | In scope: 11 MGs, naming, tags, allowed locations |
| Network topology and connectivity | Partial: hub/spoke VNets and NSGs, no paid appliances |
| Security | Partial: free Defender CSPM, TLS guardrails, repo secret scanning |
| Management | Partial: central Log Analytics with a cap; workload monitoring deferred |
| Governance | In scope: tailored ALZ policy with recorded exclusions |
| Platform automation and DevOps | In scope: Terraform, numbered stacks, GitHub Actions, phase gates |
