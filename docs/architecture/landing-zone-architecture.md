# Landing zone architecture

Source of truth for the design: [ADR-0003](../adr/0003-landing-zone-architecture.md). Region: East US 2 (`eus2`), pair Central US ([ADR-0002](../adr/0002-naming-and-region.md)).

## 1. Management groups, subscriptions and guardrails

```mermaid
flowchart TB
  root["Tenant Root Group<br/>(no project role assignments after Phase 7)"]
  alz["mg-alz<br/>Deny classic resources, unmanaged disks<br/>Allowed locations: eastus2, centralus<br/>Required tags"]
  plat["mg-platform"]
  mgmt["mg-management"]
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

## 3. Design-area coverage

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
