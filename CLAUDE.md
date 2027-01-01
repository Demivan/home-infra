# Homelab Infrastructure

Personal Kubernetes homelab on Hetzner Cloud, managed with OpenTofu + Talos Linux + ArgoCD.

## Architecture

- **Compute:** 1x Hetzner CX43 (8 x86 vCPU / 16GB RAM), Falkenstein (`fsn1`), Talos Linux
- **Networking:** Cilium (CNI + kube-proxy replacement), NetBird (VPN mesh), Gateway API CRDs (standard channel v1.2.1)
- **Internal DNS:** Split-horizon via `*.home.demivan.me` — CoreDNS rewrites to Cilium Gateway (NodePort), NetBird routing peer + match-domain nameserver for VPN client access
- **Storage:** democratic-csi local-hostpath (local disk, dynamic PVs) + smb-client (Storage Box BX11, 1TB HDD) for bulk data via SMB/CIFS
- **Backup:** K8up (PVC file-level restic backup) + CNPG Barman Cloud (PostgreSQL WAL + PITR) → Backblaze B2
- **Secrets:** Infisical → External Secrets Operator (Kubernetes Auth) → K8s Secrets. Also Infisical Terraform provider for OpenTofu secrets.
- **State:** HCP Terraform (free tier) — remote state with locking
- **Identity:** Authentik (SSO via OIDC/LDAP for all services)
- **GitOps:** ArgoCD with ApplicationSet (git directory generator), Kustomize + helmCharts
- **DNS/TLS:** Cloudflare (demivan.me) via external-dns + cert-manager (DNS-01 wildcard)
- **Monitoring:** VictoriaMetrics + Grafana
- **Updates:** Renovate Bot on GitHub

## Applications

| Service | Purpose | Auth | URL |
|---|---|---|---|
| Authentik | SSO/Identity (OIDC/LDAP) | — | `auth.home.demivan.me` |
| Vaultwarden | Password manager | OIDC | `vault.home.demivan.me` |
| ArgoCD | GitOps | — | `argocd.home.demivan.me` |
| Immich | Google Photos replacement | OIDC | |
| oCIS | Google Drive replacement | OIDC | |
| Radicale | Calendar/Contacts (CalDAV/CardDAV) | LDAP | |
| AdventureLog | Travel/trip log (PostGIS) | OIDC | `trips.home.demivan.me` |
| Mealie | Recipes, meal planning, cook-from-what's-on-hand finder | OIDC | `recipes.home.demivan.me` |
| Audiobookshelf | Audiobooks & podcasts (library on Storage Box) | OIDC (configured in its UI) | `audiobooks.home.demivan.me` |
| BookOrbit | Ebooks, comics and audiobooks (ebooks on local disk, Audiobookshelf's library mounted read-only) | OIDC (configured in its UI) | `books.home.demivan.me` |
| Trilium | Notes and saved web articles, linked zettelkasten style (SQLite) | OIDC (selected in its UI; the web clipper signs in with the local password) | `notes.home.demivan.me` |
| FileBrowser Quantum | Web file manager over the whole Storage Box and slskd downloads (in the `lidarr` namespace) | OIDC, `admin` group only | `files.home.demivan.me` |
| SearXNG | Metasearch engine behind the Homepage search box; stateless, configured from git | None (VPN-only) | `search.home.demivan.me` |
| Stalwart | Mail server (SMTP/IMAP/JMAP); mail ports public via a Cilium node-IPAM LoadBalancer; manages its own DNS records and DKIM keys | Internal directory | `mail.home.demivan.me` |
| Minecraft GTNH | Game server (VPN-only) | N/A | |
| Homepage | Dashboard; cards discovered from HTTPRoute annotations | None (VPN-only) | `home.demivan.me` |

## Repo Structure

```
infra/
├── terraform/
│   ├── main.tf              # HCP backend + hcloud-talos module + Infisical provider + Storage Box
│   ├── talos-image.tf       # Talos image factory schematic + imager upload
│   ├── variables.tf         # server_type, location, talos/k8s versions (secrets from Infisical)
│   └── outputs.tf           # server IP, network ID, talosconfig, kubeconfig, storagebox
├── kubernetes/
│   ├── bootstrap/           # ArgoCD initial Helm values
│   ├── root-app.yaml        # Points to kubernetes/system/, applies ApplicationSet
│   ├── system/              # Each subdirectory = one ArgoCD Application (auto-discovered)
│   │   ├── applicationset.yaml  # Git directory generator for system/*
│   │   ├── argocd/          # ArgoCD self-management
│   │   ├── cilium/          # Cilium + Gateway API CRDs + cilium-internal GatewayClass
│   │   ├── cilium-gateway/  # internal Gateway + wildcard cert for *.home.demivan.me; public Gateway + its cert
│   │   ├── cert-manager/    # cert-manager + ClusterIssuers + ExternalSecret
│   │   ├── external-dns/    # external-dns + ExternalSecret
│   │   ├── external-secrets/ # ESO + Infisical ClusterSecretStore
│   │   ├── hetzner-ccm/     # Hetzner CCM + ExternalSecret
│   │   ├── k8up/            # K8up backup operator + ClusterExternalSecret
│   │   ├── democratic-csi/  # democratic-csi local-hostpath + smb-client (Storage Box)
│   │   ├── cnpg-system/     # CloudNativePG operator
│   │   ├── netbird/         # NetBird routing peer for the service CIDR + ExternalSecret
│   │   ├── tailscale/       # Tailscale operator, kept only until its resources are cleaned up
│   │   └── common/          # Priority classes
│   └── apps/                # immich, ocis, vaultwarden, radicale, minecraft, adventurelog
├── docs/                    # Architecture docs, plans
└── flake.nix                # devShell (opentofu, talosctl, kubectl, helm, kustomize, etc.)
```

## Key Conventions

- **OpenTofu** (not Terraform) for all infrastructure provisioning
- **x86_64 (amd64)** — switched from ARM due to availability/pricing
- **FOSS preferred** throughout; exceptions: Hetzner, Backblaze B2, HCP Terraform
- **Kustomize + helmCharts** — each component is a kustomization.yaml with `helmCharts:` for upstream charts and `resources:` for extra manifests. No wrapper Helm charts.
- **ApplicationSet** (git directory generator) — auto-discovers `kubernetes/system/*` directories. Folder name = namespace (`CreateNamespace=true`). No per-app Application manifests needed.
- **Gateway API** (HTTPRoute) — no Ingress API, no Traefik. CRDs managed in Cilium kustomization.
- **Dashboard cards live on the route** — annotate a new app's HTTPRoute with `gethomepage.dev/*` (enabled, name, group, weight, icon, `pod-selector` matching its pods, `siteMonitor` on the in-cluster Service URL). Widget API keys go in as `{{HOMEPAGE_VAR_*}}`, never literal values.
- **`cilium-internal` GatewayClass** — NodePort-backed (no Hetzner LB), used for all internal services via `*.home.demivan.me`
- **`cilium-public` GatewayClass** — LoadBalancer Service with `loadBalancerClass: io.cilium/node` (Cilium Node IPAM, no Hetzner LB), so the `public` Gateway listens on the node's public IP. Routes attach only from namespaces labelled `home.demivan.me/public-gateway: allowed`; add each hostname to the `public-gateway` Certificate. `externalTrafficPolicy` must stay `Cluster` for Gateway Services.
- **Split-horizon DNS** — CoreDNS rewrites `*.home.demivan.me` → `cilium-gateway-internal.cilium-gateway.svc.cluster.local`. The NetBird routing peer serves the service CIDR `10.0.8.0/21`, and a NetBird nameserver with match domain `home.demivan.me` sends those queries to CoreDNS at `10.0.8.10`. The network, access policy and nameserver are configured in the NetBird dashboard.
- **No NetBird operator** — its chart installs a fail-closed webhook on all pods, which can stop this single-node cluster from recovering after a restart. Run the plain client instead.
- **democratic-csi local-hostpath** for dynamic volume provisioning on local disk; **smb-client** for Storage Box bulk data via SMB/CIFS
- **K8up** for PVC backup to Backblaze B2 (restic, per-namespace Schedule CRDs). **CNPG Barman Cloud** for PostgreSQL (WAL archiving + PITR). Namespaces with `backup: enabled` label receive backup credentials via ClusterExternalSecret.
- **ExternalSecrets co-located with consumers** — each component owns its ExternalSecret, not centralized
- **Priority classes:** infra-critical (Cilium, CCM/CSI) > platform (ArgoCD, Authentik, cert-manager) > app-default (Immich, oCIS, etc.) > best-effort (Minecraft)
- **Talos image extensions:** qemu-guest-agent, nfs-utils, iscsi-tools — baked via Image Factory schematic
- **hcloud-talos module** (v4) manages Hetzner infra + Talos bootstrap + initial Cilium/CCM deploy
- **HCP Terraform** runs apply remotely — `firewall_use_current_ip` doesn't work, use explicit source CIDRs
- **Infisical** for all secrets — K8s Auth for ESO, Universal Auth (env vars) for Terraform
- **Server-side diff** enabled in ArgoCD (`controller.diff.server.side: "true"`)
- **Immich ML** needs explicit resource limits to avoid starving other pods during photo import
- Secrets never in git — all via ESO + Infisical
- Do not commit without user review
