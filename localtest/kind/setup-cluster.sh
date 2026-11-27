#!/bin/bash
set -e

CLUSTER_NAME="erick-dev-k8s"
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_FILE="$DIR/kind-config.yaml"

echo "=========================================================="
echo "🚀 Levantando clúster Kind con Ingress NGINX automático"
echo "=========================================================="

# 1. Verificar si el clúster ya existe
if kind get clusters | grep -q "^${CLUSTER_NAME}$"; then
  echo "ℹ️  El clúster '${CLUSTER_NAME}' ya existe."
else
  echo "📦 Creando clúster Kind '${CLUSTER_NAME}' desde $CONFIG_FILE..."
  kind create cluster --config "$CONFIG_FILE"
fi

# 2. Instalar el Ingress Controller oficial para Kind
echo "🌐 Instalando Ingress NGINX optimizado para Kind..."
kubectl apply -f https://raw.githubusercontent.com/kubernetes/ingress-nginx/main/deploy/static/provider/kind/deploy.yaml

# 3. Asegurar que el deployment tenga el nodeSelector apuntando al control-plane
echo "🎯 Asegurando que el Ingress Controller se enlace al control-plane (puerto 80)..."
kubectl patch deployment ingress-nginx-controller -n ingress-nginx \
  --patch '{"spec":{"template":{"spec":{"nodeSelector":{"ingress-ready":"true"}}}}}'

# 4. Esperar a que el Ingress Controller esté 100% listo
echo "⏳ Esperando a que el Ingress Controller esté en estado Ready..."
kubectl wait --namespace ingress-nginx \
  --for=condition=ready pod \
  --selector=app.kubernetes.io/component=controller \
  --timeout=90s

echo "=========================================================="
echo "✅ ¡Clúster y red listos para recibir tráfico en http://localhost!"
echo "=========================================================="
