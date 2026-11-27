#!/bin/bash
set -e

CLUSTER_NAME="erick-dev-k8s"
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$DIR/.."

echo "=========================================================="
echo "📦 Compilando, cargando y desplegando servicios en Kind"
echo "=========================================================="

# 1. Compilar imagen de desarrollo del Frontend
echo "🔨 Compilando imagen Frontend (:dev)..."
docker build -f "$ROOT_DIR/app/frontend/Dockerfile.dev" -t app-frontend:dev "$ROOT_DIR/app/frontend"

# 2. Compilar imagen del Backend
echo "🔨 Compilando imagen Backend (:latest)..."
docker build -t app-backend:latest "$ROOT_DIR/app/backend"

# 3. Cargar imágenes en Kind
echo "🚚 Cargando imágenes a Kind ($CLUSTER_NAME)..."
kind load docker-image app-frontend:dev --name "$CLUSTER_NAME"
kind load docker-image app-backend:latest --name "$CLUSTER_NAME"

# 4. Asegurar Secret de Supabase si existe archivo .env
if [ -f "$ROOT_DIR/app/.env" ]; then
  echo "🔐 Sincronizando secret de Supabase..."
  kubectl create secret generic supabase-secret \
    --from-literal=VITE_SUPABASE_URL="$(grep VITE_SUPABASE_URL "$ROOT_DIR/app/.env" | cut -d '=' -f2-)" \
    --from-literal=VITE_SUPABASE_ANON_KEY="$(grep VITE_SUPABASE_ANON_KEY "$ROOT_DIR/app/.env" | cut -d '=' -f2-)" \
    --from-literal=SUPABASE_SERVICE_ROLE_KEY="$(grep SUPABASE_SERVICE_ROLE_KEY "$ROOT_DIR/app/.env" | cut -d '=' -f2-)" \
    --from-literal=JWT_SECRET="$(grep JWT_SECRET "$ROOT_DIR/app/.env" | cut -d '=' -f2-)" \
    --dry-run=client -o yaml | kubectl apply -f -
fi

# 5. Aplicar manifiestos
echo "🚀 Aplicando manifiestos de Kubernetes..."
kubectl apply -f "$DIR/backend.yml"
kubectl apply -f "$DIR/frontend.yml"
kubectl apply -f "$DIR/ingress.yml"

echo "⏳ Esperando a que los pods estén listos..."
kubectl rollout status deployment/recipe-backend-deployment
kubectl rollout status deployment/recipe-frontend-deployment

echo "=========================================================="
echo "🎉 ¡Todo desplegado con éxito!"
echo "👉 Abre en tu navegador: http://localhost"
echo "👉 API Health check:    http://localhost/health"
echo "=========================================================="
