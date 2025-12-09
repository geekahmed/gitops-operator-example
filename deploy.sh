#!/bin/bash

set -e

# Configuration - Edit these variables
YOUR_USERNAME="${YOUR_USERNAME:-YOUR_USERNAME}"
YOUR_REPO="${YOUR_REPO:-YOUR_REPO}"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Build repository URL from variables or use command line argument
if [ -n "${1:-}" ]; then
    REPO_URL="$1"
else
    REPO_URL="https://github.com/${YOUR_USERNAME}/${YOUR_REPO}.git"
fi

echo -e "${GREEN}GitOps Operator Deployment Script${NC}"
echo "=================================="

# Check if using default values
if [ "$YOUR_USERNAME" == "YOUR_USERNAME" ] || [ "$YOUR_REPO" == "YOUR_REPO" ]; then
    if [ -z "${1:-}" ]; then
        echo -e "${YELLOW}Warning: Using default placeholder values.${NC}"
        echo "Please either:"
        echo "  1. Edit YOUR_USERNAME and YOUR_REPO variables at the top of this script, or"
        echo "  2. Pass the repository URL as an argument: ./deploy.sh <repo-url>"
        echo ""
    fi
fi

# Check if kubectl is available
if ! command -v kubectl &> /dev/null; then
    echo -e "${RED}Error: kubectl is not installed or not in PATH${NC}"
    exit 1
fi

# Check if docker is available
if ! command -v docker &> /dev/null; then
    echo -e "${RED}Error: docker is not installed or not in PATH${NC}"
    exit 1
fi

echo -e "${GREEN}Repository URL: ${REPO_URL}${NC}"
echo ""

# Create namespace
echo -e "${GREEN}Creating namespace...${NC}"
kubectl create namespace gitops-system --dry-run=client -o yaml | kubectl apply -f -

# Build Docker image
echo -e "${GREEN}Building Docker image...${NC}"
docker build -t gitops-operator:latest .

# Update deployment with repo URL
echo -e "${GREEN}Updating deployment with repo URL...${NC}"
sed "s|https://github.com/YOUR_USERNAME/YOUR_REPO.git|${REPO_URL}|g" deployment.yaml > deployment-temp.yaml

# Apply RBAC
echo -e "${GREEN}Applying RBAC resources...${NC}"
kubectl apply -f rbac.yaml

# Apply Deployment
echo -e "${GREEN}Applying Deployment...${NC}"
kubectl apply -f deployment-temp.yaml

# Cleanup temp file
rm -f deployment-temp.yaml

# Wait for deployment to be ready
echo -e "${GREEN}Waiting for deployment to be ready...${NC}"
if kubectl wait --for=condition=available --timeout=60s deployment/gitops-operator -n gitops-system 2>/dev/null; then
    echo -e "${GREEN}✓ Deployment is ready${NC}"
else
    echo -e "${YELLOW}Warning: Deployment may still be starting. Check with: kubectl get pods -n gitops-system${NC}"
fi

echo ""
echo -e "${GREEN}✓ GitOps Operator deployed successfully!${NC}"
echo ""
echo "To check logs:"
echo "  kubectl logs -f deployment/gitops-operator -n gitops-system"
echo ""
echo "To check status:"
echo "  kubectl get pods -n gitops-system"
echo ""
echo "To update the repository URL:"
echo "  kubectl set env deployment/gitops-operator REPO_URL=<new-repo-url> -n gitops-system"s