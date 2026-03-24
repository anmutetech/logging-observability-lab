#!/usr/bin/env bash
set -euo pipefail

###############################################################################
# install-loki.sh — Install Loki and Promtail into the monitoring namespace
###############################################################################

echo "==> Adding Grafana Helm chart repository..."
helm repo add grafana https://grafana.github.io/helm-charts

echo "==> Updating Helm repositories..."
helm repo update

echo "==> Installing Loki (log aggregation engine)..."
helm install loki grafana/loki \
  -f monitoring/loki-values.yaml \
  -n monitoring \
  --create-namespace

echo "==> Installing Promtail (log collection agent)..."
helm install promtail grafana/promtail \
  -f monitoring/promtail-values.yaml \
  -n monitoring

echo ""
echo "============================================="
echo "  Loki + Promtail installed successfully!"
echo "============================================="
echo ""
echo "Loki is now accepting log streams in the 'monitoring' namespace."
echo "Promtail is running as a DaemonSet and will ship pod logs to Loki."
echo ""
echo "Verify the pods are running:"
echo "  kubectl get pods -n monitoring -l app.kubernetes.io/name=loki"
echo "  kubectl get pods -n monitoring -l app.kubernetes.io/name=promtail"
