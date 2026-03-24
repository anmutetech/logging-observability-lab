# Logging & Observability Lab — PLG Stack

Learn centralized logging and observability using **Promtail**, **Loki**, and **Grafana** on Kubernetes (Amazon EKS).

By the end of this lab you will be able to collect, store, query, and visualize container logs from a Kubernetes cluster — and correlate those logs with metrics from Prometheus.

---

## What is the PLG Stack?

The **PLG stack** is a lightweight, Kubernetes-native logging pipeline built by Grafana Labs:

| Component | Role |
|-----------|------|
| **Promtail** | A DaemonSet agent that runs on every node, discovers pod log files, and ships them to Loki. Think of it as "the log collector." |
| **Loki** | A horizontally-scalable log aggregation engine. Unlike Elasticsearch it only indexes metadata (labels), which makes it fast and cheap to operate. |
| **Grafana** | The visualization layer. You query logs with **LogQL** (Loki's query language) and build dashboards that combine logs and metrics side by side. |

```
┌──────────┐     push      ┌──────────┐    query     ┌──────────┐
│ Promtail │ ────────────► │   Loki   │ ◄─────────── │ Grafana  │
│ (agent)  │               │ (store)  │              │  (UI)    │
└──────────┘               └──────────┘              └──────────┘
   ▲  runs on every node        ▲ stores log streams       ▲ dashboards + explore
   │  tails pod logs            │ indexed by labels         │ LogQL queries
```

---

## What Gets Created

| Resource | Namespace | Description |
|----------|-----------|-------------|
| Loki (Helm release) | `monitoring` | Log aggregation backend (single-binary mode) |
| Promtail (Helm release) | `monitoring` | Log collection DaemonSet |
| Grafana (Helm release) | `monitoring` | Dashboarding and log exploration UI |
| Loki datasource ConfigMap | `monitoring` | Auto-provisions Loki in Grafana |
| log-demo Deployment (2 replicas) | `log-demo-ns` | Sample app that emits structured JSON logs |
| log-demo Service | `log-demo-ns` | ClusterIP service for the sample app |

---

## Prerequisites

- **EKS cluster** — `migration-eks-cluster` in `us-east-1`, deployed via the [cloud-migration-infra](https://github.com/anmutetech/cloud-migration-infra) lab.
- **Prometheus** already running in the `monitoring` namespace (installed during cloud-migration-infra).
- **kubectl** configured to talk to the cluster (`aws eks update-kubeconfig --name migration-eks-cluster --region us-east-1`).
- **Helm 3** installed (`brew install helm` or see [helm.sh](https://helm.sh/docs/intro/install/)).
- **AWS CLI** authenticated with sufficient permissions.

Verify your connection before starting:

```bash
kubectl cluster-info
kubectl get nodes
helm version
```

---

## Step 1 — Fork and Clone

1. Fork this repository to your own GitHub account.
2. Clone your fork:

```bash
git clone https://github.com/<YOUR_USERNAME>/logging-observability-lab.git
cd logging-observability-lab
```

---

## Step 2 — Install Grafana

> If you already have Grafana running from the cloud-migration-infra lab, skip this step.

```bash
chmod +x helm/install-grafana.sh
./helm/install-grafana.sh
```

This installs Grafana as a **LoadBalancer** service so you can reach it from your browser. The script waits for the pod to become ready before printing access instructions.

Confirm Grafana is running:

```bash
kubectl get pods -n monitoring -l app.kubernetes.io/name=grafana
```

---

## Step 3 — Install Loki and Promtail

```bash
chmod +x helm/install-loki.sh
./helm/install-loki.sh
```

**What just happened?**

- **Loki** was deployed in *single-binary* mode with local filesystem storage. This is perfect for a lab — in production you would use S3 and a distributed deployment.
- **Promtail** was deployed as a DaemonSet. It automatically discovers every pod on every node and begins tailing their stdout/stderr logs.

Verify everything is healthy:

```bash
kubectl get pods -n monitoring
```

You should see pods for `loki`, `promtail` (one per node), and `grafana`.

---

## Step 4 — Deploy the Sample Application

The sample app is a lightweight Alpine container that prints a JSON log line every 2 seconds with randomised levels (INFO, WARN, ERROR) and realistic messages.

```bash
kubectl apply -f sample-app/namespace.yaml
kubectl apply -f sample-app/deployment.yaml
kubectl apply -f sample-app/service.yaml
```

Verify the pods are running:

```bash
kubectl get pods -n log-demo-ns
```

Peek at the logs to confirm structured output:

```bash
kubectl logs -n log-demo-ns -l app=log-demo --tail=5
```

You should see JSON lines like:

```json
{"timestamp":"2026-03-24T14:32:01Z","level":"INFO","message":"Processing order #48291","host":"log-demo-xyz","seq":42}
```

---

## Step 5 — Access Grafana

Get the LoadBalancer URL:

```bash
export GRAFANA_URL=$(kubectl get svc grafana -n monitoring \
  -o jsonpath='{.status.loadBalancer.ingress[0].hostname}')
echo "http://${GRAFANA_URL}"
```

Open the URL in your browser and log in:

| Field | Value |
|-------|-------|
| Username | `admin` |
| Password | `admin` |

You will be prompted to change the password — you can skip this for the lab.

---

## Step 6 — Add Loki as a Datasource

### Option A — Automatic (ConfigMap)

Apply the datasource ConfigMap. If the Grafana Helm chart was installed with the sidecar enabled, Loki appears automatically:

```bash
kubectl apply -f monitoring/grafana-datasource.yaml
```

Restart Grafana to pick up the change if it does not appear immediately:

```bash
kubectl rollout restart deployment grafana -n monitoring
```

### Option B — Manual (UI)

1. In Grafana go to **Connections > Data sources > Add data source**.
2. Select **Loki**.
3. Set the URL to `http://loki-gateway.monitoring.svc.cluster.local`.
4. Click **Save & Test**. You should see "Data source successfully connected."

---

## Step 7 — Explore Logs in Grafana

1. Navigate to **Explore** (compass icon in the left sidebar).
2. Select the **Loki** datasource from the dropdown at the top.
3. Enter the following LogQL query:

```logql
{namespace="log-demo-ns"}
```

4. Click **Run query**. You should see a stream of JSON log lines from both replicas of the sample app.

### LogQL Basics

| Query | What it does |
|-------|-------------|
| `{namespace="log-demo-ns"}` | All logs from the namespace |
| `{namespace="log-demo-ns", pod=~"log-demo.*"}` | Filter by pod name regex |
| `{namespace="log-demo-ns"} \| json` | Parse JSON fields for filtering |
| `count_over_time({namespace="log-demo-ns"}[5m])` | Count log lines in 5-minute windows |

---

## Step 8 — Filter Logs

### Find errors

```logql
{namespace="log-demo-ns"} |= "ERROR"
```

This uses a **line filter** (`|=`) to keep only lines containing the string `ERROR`.

### Structured filtering with JSON parsing

```logql
{namespace="log-demo-ns"} | json | level = "ERROR"
```

This parses each log line as JSON and filters on the `level` field — more precise than a string match.

### Filter by pod

```logql
{namespace="log-demo-ns", pod="log-demo-<TAB_COMPLETE>"}
```

Replace `<TAB_COMPLETE>` with the actual pod name (Grafana will autocomplete).

### Count errors per minute

```logql
sum(count_over_time({namespace="log-demo-ns"} | json | level = "ERROR" [1m]))
```

---

## Step 9 — Import the Dashboard

1. In Grafana go to **Dashboards > New > Import**.
2. Click **Upload JSON file** and select `dashboards/logs-metrics-dashboard.json`.
3. On the import screen, map the datasource variables:
   - **Loki** — select your Loki datasource
   - **Prometheus** — select your Prometheus datasource (from cloud-migration-infra)
4. Click **Import**.

### Dashboard panels

| Panel | Description |
|-------|-------------|
| **Log Volume Over Time** | Stacked bar chart showing log lines per minute, coloured by level (green = INFO, orange = WARN, red = ERROR). |
| **Error Logs** | Live log stream filtered to ERROR level. Expand any line to see all JSON fields. |
| **Container CPU Usage** | Time series of CPU usage for log-demo pods pulled from Prometheus. Use this to correlate resource spikes with log events. |

---

## Step 10 — Correlate Metrics and Logs

One of the biggest advantages of the PLG stack alongside Prometheus is the ability to jump between metrics and logs in the same time window.

1. Open the **Container CPU Usage** panel and notice a time range of interest (e.g., a spike).
2. Click and drag on the graph to zoom into that time window.
3. Open the **Error Logs** panel — it automatically adjusts to the same time range.
4. Alternatively, right-click a point on any Prometheus panel and select **Explore** to open it in the Explore view, then switch the datasource to Loki to see logs for that exact moment.

This workflow — "see alert, check metric, read logs" — is the foundation of effective observability.

---

## Cleanup

When you are finished with the lab, remove everything in reverse order:

```bash
# Delete the sample application
kubectl delete -f sample-app/service.yaml
kubectl delete -f sample-app/deployment.yaml
kubectl delete -f sample-app/namespace.yaml

# Remove the datasource ConfigMap
kubectl delete -f monitoring/grafana-datasource.yaml

# Uninstall Helm releases
helm uninstall promtail -n monitoring
helm uninstall loki -n monitoring
helm uninstall grafana -n monitoring    # skip if Grafana was installed by cloud-migration-infra

# Delete the monitoring namespace (only if no other workloads use it)
kubectl delete namespace monitoring
```

> **EKS cluster teardown** — to destroy the underlying EKS cluster and all AWS resources, follow the cleanup instructions in the [cloud-migration-infra](https://github.com/anmutetech/cloud-migration-infra) lab.

---

## What You Learned

- How the **PLG stack** (Promtail + Loki + Grafana) provides centralized logging for Kubernetes.
- How to deploy Loki in **single-binary mode** with Helm.
- How Promtail automatically discovers and ships **pod logs**.
- How to write **LogQL** queries to search, filter, and aggregate logs.
- How to build **Grafana dashboards** that combine log panels and metric panels.
- How to **correlate metrics and logs** in the same time window for faster incident investigation.

---

## Project Structure

```
logging-observability-lab/
├── README.md                              # This guide
├── helm/
│   ├── install-loki.sh                    # Installs Loki + Promtail via Helm
│   └── install-grafana.sh                 # Installs Grafana via Helm
├── monitoring/
│   ├── loki-values.yaml                   # Loki Helm chart values
│   ├── promtail-values.yaml               # Promtail Helm chart values
│   └── grafana-datasource.yaml            # ConfigMap to auto-provision Loki datasource
├── sample-app/
│   ├── namespace.yaml                     # log-demo-ns namespace
│   ├── deployment.yaml                    # Log-generating demo app (2 replicas)
│   └── service.yaml                       # ClusterIP service for the demo app
└── dashboards/
    └── logs-metrics-dashboard.json        # Grafana dashboard with log + metric panels
```
