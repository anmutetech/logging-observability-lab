#!/usr/bin/env bash
set -euo pipefail

###############################################################################
# install-grafana.sh — Install Grafana with a LoadBalancer service
###############################################################################

echo "==> Adding Grafana Helm chart repository..."
helm repo add grafana https://grafana.github.io/helm-charts

echo "==> Updating Helm repositories..."
helm repo update

echo "==> Installing Grafana..."
helm install grafana grafana/grafana \
  -n monitoring \
  --create-namespace \
  --set service.type=LoadBalancer \
  --set adminPassword=admin

echo "==> Waiting for Grafana pod to become ready (timeout 120s)..."
kubectl wait --for=condition=ready pod \
  -l app.kubernetes.io/name=grafana \
  -n monitoring \
  --timeout=120s

echo ""
echo "============================================="
echo "  Grafana installed successfully!"
echo "============================================="
echo ""
echo "Retrieve the Grafana LoadBalancer URL:"
echo "  kubectl get svc grafana -n monitoring -o jsonpath='{.status.loadBalancer.ingress[0].hostname}'"
echo ""
echo "Default credentials:"
echo "  Username: admin"
echo "  Password: admin"
echo ""
echo "NOTE: It may take 1-2 minutes for the AWS LoadBalancer DNS to become reachable."
