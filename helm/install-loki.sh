#!/usr/bin/env bash
# =============================================================================
# Install Loki — ShopStream's Centralized Log Warehouse
# =============================================================================
# This script installs Loki into the "monitoring" namespace using the official
# Grafana Helm chart. Loki is where ALL ShopStream logs end up — every order,
# payment, inventory, and shipping log from every pod gets stored here.
#
# Before this, the ShopStream team had to SSH into individual pods and grep
# through local files. With Loki, they can search everything from Grafana.
# =============================================================================

set -euo pipefail

echo "--- Adding Grafana Helm repository ---"
helm repo add grafana https://grafana.github.io/helm-charts
helm repo update

echo "--- Installing Loki into the monitoring namespace ---"
helm upgrade --install loki grafana/loki \
  --namespace monitoring \
  --create-namespace \
  -f ../monitoring/loki-values.yaml \
  --wait

echo "--- Loki installed successfully! ---"
echo "ShopStream logs will be stored and indexed here."
