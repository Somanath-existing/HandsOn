# HandsOn Internal Evaluation — DevOps PoC

A small Node.js/Express + Postgres microservice deployed on k3s, with full
CI/CD via GitHub Actions, observability via Prometheus/Grafana/Loki, and
two documented failure simulations with RCAs.

## Architecture

```mermaid
flowchart TB
    subgraph Windows["Windows 11 Host"]
        VBox["VirtualBox VM: Ubuntu 22.04 Server\n4 vCPU / 4GB RAM / 40GB disk"]
    end

    subgraph VM["VM: handsonvm (k3s cluster)"]
        subgraph K3s["k3s / Kubernetes"]
            App["handson-app\n(Node.js + Express)"]
            DB["handson-app-postgres"]
            Ingress["Traefik Ingress"]
            Prom["Prometheus"]
            Graf["Grafana"]
            Loki["Loki + Promtail"]
        end
        Runner["Self-hosted GitHub\nActions runner"]
    end

    GH["GitHub Repo\n(Actions CI/CD)"]
    DockerHub["Docker Hub\nsomanathks/handson-app"]

    GH -- "build & push image" --> DockerHub
    GH -- "deploy via Helm\n(self-hosted runner)" --> Runner
    Runner --> K3s
    DockerHub -- "pull image" --> App
    Ingress --> App
    App --> DB
    Prom -- scrape --> App
    Prom -- scrape --> K3s
    Loki -- "collect logs" --> App
    Graf -- "query" --> Prom
    Graf -- "query" --> Loki
```

## Components

| Component | Purpose |
|---|---|
| k3s | Lightweight Kubernetes, single-node cluster |
| Docker | Builds the app image |
| Helm | Packages and deploys the app + Postgres |
| Traefik | Ingress controller (bundled with k3s) |
| GitHub Actions | CI/CD: build, push, deploy |
| Docker Hub | Container registry (`somanathks/handson-app`) |
| Prometheus + kube-prometheus-stack | Metrics, alerting rules, recording rules |
| Grafana | Dashboards (Node Exporter Full, Kubernetes Views Global, Service Health) |
| Loki + Promtail | Log aggregation |

## Prerequisites

- Windows 11 host with VirtualBox installed
- Ubuntu 22.04 Server ISO
- Docker Hub account
- GitHub account

## Environment used

- Linux VM: Ubuntu 22.04.5 LTS, VirtualBox, 4 vCPU / 4 GB RAM / 40 GB disk
- Docker: installed natively inside the VM (`curl -sfL https://get.docker.com | sh`)
- k3s: installed natively inside the VM (`curl -sfL https://get.k3s.io | sh -`)
- Registry: Docker Hub (`somanathks/handson-app`)
- CI/CD runner: self-hosted GitHub Actions runner running inside the same VM

## Setup (reproducing this environment)

### 1. Provision the VM
In VirtualBox: create Ubuntu 22.04 Server VM, 4 vCPU, 4096 MB RAM, 40 GB disk
Enable OpenSSH server during install

### 2. Install Docker and k3s

curl -sfL https://get.docker.com | sh
sudo usermod -aG docker $USER
curl -sfL https://get.k3s.io | sh -
mkdir -p ~/.kube
sudo k3s kubectl config view --raw > ~/.kube/config
chmod 600 ~/.kube/config
export KUBECONFIG=~/.kube/config
echo 'export KUBECONFIG=~/.kube/config' >> ~/.bashrc
kubectl get nodes


### 3. Clone this repo and build the app

git clone https://github.com/Somanath-existing/HandsOn.git
cd HandsOn
docker build -t somanathks/handson-app:latest ./app
docker push somanathks/handson-app:latest # requires docker login


### 4. Deploy the Helm chart

helm install handson ./charts/handson-app
--set postgres.password=<your-db-password>
kubectl get pods


### 5. Set up CI/CD (optional, for automated deploys)
- Add GitHub Secrets: `DOCKERHUB_USERNAME`, `DOCKERHUB_TOKEN`, `DB_PASSWORD`
- Set up a self-hosted runner on the VM (Settings → Actions → Runners → New)
- Push to `main` to trigger `.github/workflows/deploy.yml`

### 6. Install the observability stack

helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm repo add grafana https://grafana.github.io/helm-charts
helm repo update
kubectl create namespace monitoring

helm install kube-prometheus-stack prometheus-community/kube-prometheus-stack
--namespace monitoring
--set grafana.adminPassword=<your-grafana-password>
--set prometheus.prometheusSpec.resources.requests.memory=256Mi
--set prometheus.prometheusSpec.resources.requests.cpu=100m
--set grafana.resources.requests.memory=128Mi
--set grafana.resources.requests.cpu=50m

helm install loki grafana/loki-stack
--namespace monitoring
-f observability/loki/values.yaml

kubectl apply -f observability/prometheus/alert-rules.yaml


## Viewing the deployed system

Everything runs headless on the VM with no public IP. Access is via SSH port
forwarding from Windows, then `kubectl port-forward` on the VM.

### 1. Open an SSH tunnel from Windows (PowerShell)

ssh -L 3000:localhost:3000 -L 9090:localhost:9090 -L 8080:localhost:8080 vboxuser@localhost -p 2222


### 2. Inside that SSH session, start the port-forwards

kubectl port-forward svc/kube-prometheus-stack-grafana -n monitoring 3000:80 &
kubectl port-forward svc/kube-prometheus-stack-prometheus -n monitoring 9090:9090 &
kubectl port-forward svc/handson-app 8080:80 &


### 3. Open in your Windows browser
| URL | What it shows |
|---|---|
| http://localhost:8080/health | App health + DB connection status |
| http://localhost:3000 | Grafana (login: `admin` / password set at install) |
| http://localhost:9090/alerts | Prometheus alert rules and their state |

### Importing the Grafana dashboards
Dashboards are exported as JSON in `observability/dashboards/`. To import:
1. Grafana → Dashboards → New → Import
2. Upload the JSON file, or use the dashboard IDs:
   - Node Exporter Full: ID `1860`
   - Kubernetes / Views / Global: ID `k8s_views_global` (community dashboard)
   - HandsOn Service Health: custom dashboard, import `observability/dashboards/service-health.json` directly (select Prometheus and Loki as data sources when prompted)

**Note:** Grafana in this setup has no persistent storage, so imported
dashboards are lost if the Grafana pod restarts. Re-import using the same
steps, or re-run the import script in `observability/dashboards/` if provided.

## Running the failure simulations

cd ~/handson
./tests/simulate-crashloop.sh # Scenario 1: Pod Crash Loop
./tests/simulate-cpu-stress.sh # Scenario 4: High CPU exhaustion


Each script prints a timestamped timeline to the terminal and saves it to
`tests/logs/`. While a script runs, watch:
- Prometheus alerts: http://localhost:9090/alerts
- Grafana → HandsOn Service Health dashboard
- Grafana → Explore → Loki → `{namespace="default", app="handson-app"}`

Full writeups with timelines, root cause analysis, and corrective actions are
in `docs/rca-crashloop.md` and `docs/rca-cpu-stress.md`.

## Teardown

helm uninstall handson
helm uninstall loki -n monitoring
helm uninstall kube-prometheus-stack -n monitoring
kubectl delete namespace monitoring
/usr/local/bin/k3s-uninstall.sh


To remove the GitHub Actions self-hosted runner:

cd ~/actions-runner
sudo ./svc.sh stop
sudo ./svc.sh uninstall
./config.sh remove --token <token-from-github-settings>


## Assumptions and deviations

- **Local VM instead of cloud:** The brief's environment spec (Ubuntu 22.04,
  4 vCPU / 4GB RAM / 40GB disk) was provisioned on a local VirtualBox VM on a
  Windows 11 host, rather than a cloud VM. This was a necessity, not a
  preference — the author had no payment card to create a cloud account with
  any provider (all mainstream free tiers, including Oracle Cloud's Always
  Free tier, require card verification at signup). A local VM meeting the
  exact same spec was used instead.
- **No public IP / live reviewer access:** Because the VM is local and NAT'd,
  there is no public endpoint for reviewers to reach directly. Access is
  provided through the SSH tunnel + port-forward instructions above, which
  work identically whether run by the author or by a reviewer who clones
  this repo and provisions their own equivalent VM. A recorded demo video is
  also provided as an alternative, per the brief's own "URL(s) ... or a
  demo video" allowance.
- **Single-node k3s, single replica:** As specified in the brief. Documented
  as a corrective action (adding a second replica, HPA) in both RCAs.
- **Postgres has no persistent volume:** An in-cluster, ephemeral Postgres
  was used for simplicity, as the brief allows ("may use an in-cluster DB").
  This means a Postgres restart resets its data — acceptable for a PoC, and
  explicitly noted wherever it's relevant (see `docs/runbook.md` section 4).
- **Self-hosted GitHub Actions runner on a public repo:** GitHub's own
  security guidance flags this as a risk. Mitigated by scoping the runner to
  only the `deploy` job, which only triggers on pushes to `main` (not on
  fork pull requests). See `docs/security-notes.md` for full detail and the
  recommended next step (restricting outside-collaborator approval).
- **No image vulnerability scanning or NetworkPolicies implemented** due to
  time constraints. Both are documented with a specific recommended
  implementation in `docs/security-notes.md`.
- **A development placeholder password was present in git history** in an
  early commit, before the GitHub Secrets flow was established. It has been
  removed from the current codebase and rotated; see `docs/security-notes.md`
  for the full explanation.

## Repository structure

.
├── app/ # Node.js + Express + Postgres app, Dockerfile
├── charts/handson-app/ # Helm chart (Deployment, Service, ConfigMap,
│ Secret, Ingress, Postgres, probes, limits)
├── .github/workflows/ # CI/CD: build, push, deploy
├── observability/
│ ├── dashboards/ # Grafana dashboard JSON exports
│ ├── loki/ # Loki & Promtail config/values
│ └── prometheus/ # Alert rules, scrape config, Helm values
├── tests/ # Failure simulation scripts + lib.sh + logs/
└── docs/
    ├── rca-crashloop.md # RCA: Pod Crash Loop
    ├── rca-cpu-stress.md # RCA: High CPU exhaustion
    ├── runbook.md # Common remedial actions
    ├── security-notes.md # Secrets handling, RBAC, network, scanning
    └── evidence/ # Screenshots: alerts firing, dashboards, logs

