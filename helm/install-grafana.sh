#!/usr/bin/env bash
# =============================================================================
# Install Grafana — ShopStream's Observability Dashboard
# =============================================================================
# Grafana is the single pane of glass for the ShopStream SRE team. Instead of
# grepping through logs on 47 different pods, the team opens one browser tab
# and searches all logs with LogQL.
#
# This script installs Grafana with:
#   - The Loki datasource pre-configured (so logs are available immediately)
#   - The Prometheus datasource (for CPU/memory metrics alongside logs)
#   - Sidecar enabled to auto-load dashboard ConfigMaps
# =============================================================================

set -euo pipefail

echo "--- Adding Grafana Helm repository ---"
helm repo add grafana https://grafana.github.io/helm-charts
helm repo update

echo "--- Installing Grafana into the monitoring namespace ---"
helm upgrade --install grafana grafana/grafana \
  --namespace monitoring \
  --create-namespace \
  --set adminPassword='ShopStream2024!' \
  --set sidecar.datasources.enabled=true \
  --set sidecar.dashboards.enabled=true \
  --wait

echo "--- Grafana installed successfully! ---"
echo ""
echo "Access Grafana:"
echo "  kubectl port-forward -n monitoring svc/grafana 3000:80"
echo "  Open http://localhost:3000"
echo "  Username: admin"
echo "  Password: ShopStream2024!"
echo ""
echo "The Loki datasource and ShopStream dashboard will load automatically."
