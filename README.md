# Logging & Observability Lab — ShopStream E-Commerce Platform

## The Scenario

You have just joined the **ShopStream** platform engineering team. ShopStream is an online retail platform processing thousands of orders per day, with massive traffic spikes during Black Friday, Cyber Monday, and flash sales.

Last Black Friday was a disaster.

Orders started failing silently around 2:47 PM. Customers were being charged but never received order confirmations. The payment-service was timing out against the Stripe gateway, the inventory-service lost sync with two warehouses, and the shipping-service was getting 503s from the FedEx API. But nobody knew any of this was happening — because there was no centralized logging.

The on-call engineer spent **6 hours** manually SSH-ing into **47 different pods** across 3 Kubernetes nodes, running `grep "ERROR" /var/log/*.log` on each one, trying to piece together what went wrong. By the time the team identified the root cause (a database connection pool that maxed out under load), ShopStream had lost an estimated **$2.3 million** in failed orders and abandoned carts.

The CEO mandated a fix before the next peak sale event. Your job is to implement the **PLG stack** — Promtail, Loki, and Grafana — so the team can search all logs from one dashboard, correlate errors with metrics, and catch failures in real time.

This lab walks you through that implementation from scratch.

---

## What You'll Learn

- **Loki** — How to deploy a lightweight, cost-effective log aggregation system (the "warehouse" for all your logs)
- **Promtail** — How to collect logs from every pod automatically using a DaemonSet (the "delivery trucks")
- **Grafana** — How to query logs with LogQL and build dashboards (the "search engine" for your logs)
- **LogQL** — Loki's query language for filtering, counting, and analyzing log streams
- **Log-Metric Correlation** — How to display Prometheus CPU/memory charts alongside log panels so you can connect resource spikes with application errors
- **Structured Logging** — Why JSON logs matter and how label extraction makes searching fast

---

## Architecture

```
┌──────────────────────────────────────────────────────────────────────┐
│                        Kubernetes Cluster                            │
│                                                                      │
│   ┌─────────────────────────────────────────────────────────────┐    │
│   │  shopstream-ns                                              │    │
│   │                                                             │    │
│   │   ┌──────────────┐    ┌──────────────┐                     │    │
│   │   │ shopstream-  │    │ shopstream-  │                     │    │
│   │   │ orders pod 1 │    │ orders pod 2 │   (Order Simulator) │    │
│   │   │  (stdout)    │    │  (stdout)    │                     │    │
│   │   └──────┬───────┘    └──────┬───────┘                     │    │
│   └──────────┼───────────────────┼─────────────────────────────┘    │
│              │  logs             │  logs                              │
│              ▼                   ▼                                    │
│   ┌──────────────────────────────────────┐                           │
│   │          Promtail (DaemonSet)        │  ← Runs on every node    │
│   │  "The delivery trucks"               │  ← Collects logs from    │
│   │  Extracts: level, service, order_id  │    every container        │
│   └──────────────────┬───────────────────┘                           │
│                      │  pushes logs                                  │
│                      ▼                                               │
│   ┌──────────────────────────────────────┐                           │
│   │             Loki                      │  ← Stores & indexes     │
│   │  "The log warehouse"                 │    all logs               │
│   │  TSDB index + filesystem storage     │                           │
│   └──────────────────┬───────────────────┘                           │
│                      │  queries                                      │
│                      ▼                                               │
│   ┌──────────────────────────────────────┐      ┌──────────────┐    │
│   │           Grafana                    │◄─────│  Prometheus  │    │
│   │  "The search engine"                 │      │  (metrics)   │    │
│   │  LogQL queries + dashboards          │      └──────────────┘    │
│   └──────────────────────────────────────┘                           │
│              ▲                                                        │
└──────────────┼───────────────────────────────────────────────────────┘
               │
         Browser (you)
         http://localhost:3000
```

---

## Understanding the PLG Stack (For Beginners)

If centralized logging is a new concept, here is a real-world analogy.

### The Old Way (What ShopStream Was Doing)

Imagine you run a chain of 47 retail stores. A customer calls and says "I bought something yesterday but I was charged twice." To find the receipt, you have to physically drive to each store, walk into the back office, and search through filing cabinets. That is what `kubectl exec -it <pod> -- grep "ERROR" /var/log/app.log` is — going to each pod one by one.

### The New Way (PLG Stack)

Now imagine every store has a **delivery truck** (Promtail) that picks up copies of every receipt at the end of each day and delivers them to a **central warehouse** (Loki). When that customer calls, you just open a **search engine** (Grafana) and type the customer's name. Every receipt from every store appears instantly.

| Component   | Role                  | Real-World Analogy                                      |
|-------------|-----------------------|---------------------------------------------------------|
| **Promtail** | Collects logs from pods | Delivery trucks picking up receipts from every store   |
| **Loki**     | Stores and indexes logs | A central warehouse with a library catalog system      |
| **Grafana**  | Queries and visualizes  | Google search — but for your logs                      |

### Why Loki Instead of Elasticsearch?

You might have heard of the ELK stack (Elasticsearch, Logstash, Kibana). Loki is different:

- **Loki does NOT index the full text** of every log line. It only indexes labels (like `service`, `level`, `namespace`). This makes it **much cheaper** to operate.
- **Loki uses the same label model as Prometheus**, so if you already know PromQL, LogQL will feel familiar.
- **Loki is built for Kubernetes**. Promtail automatically discovers pods and attaches Kubernetes metadata (namespace, pod name, container name) as labels.

The trade-off: full-text search is slower in Loki than in Elasticsearch. But for ShopStream's use case — filtering by service, level, and time range — Loki is faster and costs a fraction of the price.

---

## Prerequisites

- A running Kubernetes cluster (minikube, kind, EKS, GKE, or AKS)
- `kubectl` configured and connected to the cluster
- `helm` v3 installed
- About 15 minutes

---

## Step 1: Install Loki (The Log Warehouse)

Loki is where all ShopStream logs will be stored. Think of it as setting up the central warehouse before the delivery trucks start running.

```bash
cd helm/
chmod +x install-loki.sh
./install-loki.sh
```

Verify Loki is running:

```bash
kubectl get pods -n monitoring -l app.kubernetes.io/name=loki
```

You should see a single Loki pod in `Running` state. ShopStream uses single-binary mode (everything in one pod) because the log volume is manageable. For a company processing millions of orders per day, you would switch to Loki's microservices mode with S3 storage.

---

## Step 2: Install Promtail (The Log Collectors)

Promtail is a DaemonSet — Kubernetes will run one Promtail pod on every node. Each Promtail pod watches the container log files on its node and ships them to Loki.

```bash
helm upgrade --install promtail grafana/promtail \
  --namespace monitoring \
  -f ../monitoring/promtail-values.yaml \
  --wait
```

Verify Promtail is running (you should see one pod per node):

```bash
kubectl get pods -n monitoring -l app.kubernetes.io/name=promtail
```

The pipeline stages in `promtail-values.yaml` are critical. They tell Promtail to parse ShopStream's JSON logs and extract `level`, `service`, `order_id`, and `customer_id` as labels. Without this, you would only be able to search by namespace and pod name — not very useful when you need to find all payment failures.

---

## Step 3: Deploy ShopStream Order Simulator

Now deploy the application that generates realistic e-commerce logs.

```bash
# Create the ShopStream namespace
kubectl apply -f ../sample-app/namespace.yaml

# Deploy the order simulator (2 replicas)
kubectl apply -f ../sample-app/deployment.yaml

# Create the service
kubectl apply -f ../sample-app/service.yaml
```

Verify the pods are running:

```bash
kubectl get pods -n shopstream-ns
```

Check that logs are being generated:

```bash
kubectl logs -n shopstream-ns -l app=shopstream-orders --tail=5
```

You should see JSON log lines like:

```json
{"timestamp":"2024-11-29T14:23:01Z","level":"INFO","service":"order-service","order_id":"ORD-a1b2c3d4","customer_id":"C-e5f6a7b8","message":"Order ORD-a1b2c3d4 placed by customer C-e5f6a7b8 — 3 items, total $127.50"}
```

---

## Step 4: Configure Grafana Datasource for Loki

Tell Grafana where to find Loki:

```bash
kubectl apply -f ../monitoring/grafana-datasource.yaml
```

Then install Grafana (if not already installed):

```bash
chmod +x install-grafana.sh
./install-grafana.sh
```

Access Grafana:

```bash
kubectl port-forward -n monitoring svc/grafana 3000:80
```

Open [http://localhost:3000](http://localhost:3000) in your browser.

- **Username:** admin
- **Password:** ShopStream2024!

---

## Step 5: Import the ShopStream Dashboard

1. In Grafana, click the **+** icon in the left sidebar and select **Import**.
2. Open `dashboards/logs-metrics-dashboard.json` in a text editor, copy the entire contents.
3. Paste it into the "Import via panel json" text box and click **Load**.
4. Click **Import**.

You should now see the **ShopStream — Logs & Metrics Dashboard** with four panels:

| Panel                          | What It Shows                                                |
|--------------------------------|--------------------------------------------------------------|
| Order Log Volume by Service    | Log lines per minute, stacked by microservice                |
| Error Logs — Failed Orders     | Live stream of ERROR logs with expandable details            |
| Payment Failures Over Time     | Red line chart of payment-service errors (5-min windows)     |
| Container CPU Usage            | CPU per pod — correlate with error spikes                    |

---

## Step 6: Your First LogQL Queries

Go to **Explore** in Grafana (compass icon in the left sidebar). Select **Loki** as the datasource. Try these queries:

### Find all payment failures

```logql
{namespace="shopstream-ns"} | json | service = "payment-service" | level = "ERROR"
```

This is the query that would have saved ShopStream 6 hours on Black Friday. Instead of SSH-ing into 47 pods, one query shows every payment failure across all replicas.

### Find orders stuck in processing

```logql
{namespace="shopstream-ns"} | json | message =~ ".*stuck in processing.*"
```

The `=~` operator uses regex matching. This catches the "database connection pool exhausted" errors that were the root cause of the Black Friday outage.

### Filter by a specific customer ID

```logql
{namespace="shopstream-ns"} | json | customer_id = "C-a1b2c3d4"
```

Replace `C-a1b2c3d4` with a real customer ID from the logs. This is useful for customer support — when a customer calls about a failed order, you can pull up every log line related to their session.

### Count errors per service in the last hour

```logql
sum by (service) (count_over_time({namespace="shopstream-ns"} | json | level = "ERROR" [1h]))
```

This gives you a breakdown: "payment-service had 12 errors, shipping-service had 5, order-service had 8." Useful for deciding which team to page.

### Find inventory warnings

```logql
{namespace="shopstream-ns"} | json | service = "inventory-service" | level = "WARN"
```

Catches low-stock warnings before they become stockout errors during a flash sale.

### Find all logs for a specific order

```logql
{namespace="shopstream-ns"} | json | order_id = "ORD-a1b2c3d4"
```

Replace with a real order ID. This shows the full lifecycle of a single order — from placement through payment, inventory, and shipping — across all services.

---

## Step 7: Simulate a Black Friday Incident

Let's recreate the Black Friday scenario by scaling up the order simulator:

```bash
# Scale from 2 to 10 replicas (simulating peak traffic)
kubectl scale deployment shopstream-orders -n shopstream-ns --replicas=10
```

Go back to the Grafana dashboard. You should see:

1. **Order Log Volume** panel spikes — 5x more logs per minute
2. **Error Logs** panel fills up faster — more orders means more failures
3. **Payment Failures** line climbs — the error rate scales with traffic

This is exactly what happened on Black Friday. The difference is that now you can **see** it happening in real time instead of discovering it 6 hours later.

Scale back down when you are done:

```bash
kubectl scale deployment shopstream-orders -n shopstream-ns --replicas=2
```

---

## Step 8: Correlate Logs with Metrics

This is the real power of the PLG stack — seeing logs and metrics side by side.

1. Open the ShopStream dashboard.
2. Look at the **Container CPU Usage** panel (bottom right). It shows CPU usage per pod.
3. If you see a CPU spike at a specific time, click and drag on the CPU panel to zoom into that time range.
4. Now look at the **Error Logs** panel for the same time window.
5. Do the errors align with the CPU spike?

Common patterns you will discover:

| CPU Pattern                    | Likely Log Pattern                                     |
|--------------------------------|--------------------------------------------------------|
| Sudden spike then drop         | "database connection pool exhausted" errors            |
| Gradual climb to limit         | Increasing payment retry warnings before failures      |
| Flat line at 100%              | Container OOMKilled — check for memory errors too      |

This correlation is why the ShopStream CEO invested in centralized logging. Without it, the SRE team would see "CPU is high" in Prometheus but have no idea which code path is causing it.

---

## LogQL Cheat Sheet

| Query                                                                                                  | Description                                 |
|--------------------------------------------------------------------------------------------------------|---------------------------------------------|
| `{namespace="shopstream-ns"}`                                                                          | All logs from ShopStream                    |
| `{namespace="shopstream-ns"} \| json`                                                                  | Parse JSON and show structured fields       |
| `{namespace="shopstream-ns"} \| json \| level = "ERROR"`                                               | Only error logs                             |
| `{namespace="shopstream-ns"} \| json \| service = "payment-service"`                                   | Only payment-service logs                   |
| `{namespace="shopstream-ns"} \| json \| level = "ERROR" \| line_format "{{.message}}"`                 | Show only the message field                 |
| `count_over_time({namespace="shopstream-ns"} \| json \| level = "ERROR" [5m])`                         | Error count in 5-minute windows             |
| `sum by (service) (count_over_time({namespace="shopstream-ns"} \| json \| level = "ERROR" [1h]))`      | Errors per service in the last hour         |
| `rate({namespace="shopstream-ns"} \| json \| level = "ERROR" [5m])`                                    | Error rate (errors per second)              |
| `{namespace="shopstream-ns"} \| json \| message =~ ".*timeout.*"`                                      | Logs containing "timeout"                   |
| `{namespace="shopstream-ns"} \| json \| order_id = "ORD-abc123"`                                       | All logs for a specific order               |
| `topk(5, sum by (service) (count_over_time({namespace="shopstream-ns"} \| json \| level = "ERROR" [1h])))` | Top 5 services by error count           |

---

## Cleanup

When you are finished with the lab, remove everything:

```bash
# Delete the ShopStream application
kubectl delete -f sample-app/namespace.yaml

# Uninstall Loki and Promtail
helm uninstall loki -n monitoring
helm uninstall promtail -n monitoring

# Uninstall Grafana
helm uninstall grafana -n monitoring

# Delete the monitoring namespace
kubectl delete namespace monitoring
```

---

## What's Next?

Now that you have centralized logging working for ShopStream, here are the next steps for a production setup:

1. **Alerting** — Configure Grafana alerts to fire when payment error rate exceeds a threshold. The Black Friday outage would have been caught in minutes instead of hours.

2. **Retention Policies** — Set log retention in Loki (e.g., 30 days) so storage costs don't grow unbounded. ShopStream's legal team requires 90-day retention for financial transaction logs.

3. **Distributed Tracing** — Add Tempo to trace a single order across all four microservices. Right now you can search by `order_id`, but tracing shows you the exact call chain and where latency is introduced.

4. **Log-Based Metrics** — Use Loki's recording rules to create Prometheus metrics from log patterns. For example, automatically track "payment failures per minute" as a metric without modifying application code.

5. **Multi-Cluster** — If ShopStream expands to multiple Kubernetes clusters (US, EU, APAC), configure Promtail on each cluster to push to a central Loki instance with tenant isolation.

6. **Switch to Object Storage** — When daily log volume exceeds 50 GB, migrate from filesystem storage to S3/GCS. The Loki schema and queries stay the same — only the storage backend changes.
