# GitOps Operator (Bash-based)

A simple GitOps operator written in Bash that clones a GitHub repository, discovers Kubernetes manifest files, and applies them to your cluster.

## Overview

This operator:
- Periodically clones a GitHub repository
- Discovers all YAML manifest files (`.yaml` and `.yml`)
- Applies them to your Kubernetes cluster using `kubectl`
- Runs continuously, syncing at a configurable interval

## Prerequisites

- Kubernetes cluster (tested with ORB Stack)
- `kubectl` configured to access your cluster
- `docker` installed
- `git` installed (for building the image)

## Quick Start

1. **Make the scripts executable:**
   ```bash
   chmod +x gitops-operator.sh deploy.sh
   ```

2. **Deploy the operator:**
   ```bash
   ./deploy.sh https://github.com/your-username/your-repo.git
   ```

That's it! The operator will start syncing your repository.

## Manual Deployment

If you prefer to deploy manually:

1. **Create the namespace:**
   ```bash
   kubectl create namespace gitops-system
   ```

2. **Build the Docker image:**
   ```bash
   docker build -t gitops-operator:latest .
   ```

3. **Load image into ORB Stack:**
   ```bash
   docker save gitops-operator:latest | orbctl image load -
   ```
   Or for Kind:
   ```bash
   kind load docker-image gitops-operator:latest
   ```

4. **Update `deployment.yaml`** with your repository URL in the `REPO_URL` environment variable

5. **Apply RBAC and Deployment:**
   ```bash
   kubectl apply -f rbac.yaml
   kubectl apply -f deployment.yaml
   ```

## Configuration

The operator uses environment variables for configuration:

- `REPO_URL`: GitHub repository URL (required)
- `SYNC_INTERVAL`: Sync interval in seconds (default: 60)
- `NAMESPACE`: Default namespace for resources (default: default)

You can update these after deployment:
```bash
kubectl set env deployment/gitops-operator REPO_URL=https://github.com/user/new-repo.git -n gitops-system
kubectl set env deployment/gitops-operator SYNC_INTERVAL=120 -n gitops-system
```

## Repository Structure

Your GitHub repository should contain Kubernetes manifest files (`.yaml` or `.yml`). The operator will:

- Recursively search for all YAML files
- Skip `.git` directory
- Apply resources to the namespace specified in the manifest, or use the default namespace

Example repository structure:
```
my-gitops-repo/
├── deployments/
│   └── app.yaml
├── services/
│   └── app-service.yaml
└── configmaps/
    └── app-config.yaml
```

## Monitoring

Check the operator logs:
```bash
kubectl logs -f deployment/gitops-operator -n gitops-system
```

Check pod status:
```bash
kubectl get pods -n gitops-system
```

View pod details:
```bash
kubectl describe pod -l app=gitops-operator -n gitops-system
```

## RBAC

The operator uses a ServiceAccount with a ClusterRole that grants:
- Full access to all resources across all namespaces
- The ability to create, update, patch, and delete resources

**Note:** For production use, you may want to restrict the RBAC permissions to specific resources and namespaces.

## Troubleshooting

### Image Pull Errors
If you're using ORB Stack, make sure to load the image:
```bash
docker save gitops-operator:latest | orbctl image load -
```

### Permission Errors
Check that the ServiceAccount and ClusterRoleBinding are correctly applied:
```bash
kubectl get sa,clusterrole,clusterrolebinding -n gitops-system
```

### Git Clone Errors
Ensure the repository is publicly accessible, or configure SSH keys/secrets for private repositories.

### Pod Not Starting
Check pod events:
```bash
kubectl describe pod -l app=gitops-operator -n gitops-system
```

### Testing Locally
You can test the operator script locally (requires kubectl access):
```bash
export REPO_URL=https://github.com/your-username/your-repo.git
export SYNC_INTERVAL=30
export NAMESPACE=default
./gitops-operator.sh
```

## How It Works

1. The operator runs as a Deployment in the `gitops-system` namespace
2. Every `SYNC_INTERVAL` seconds, it:
   - Clones the specified GitHub repository
   - Finds all `.yaml` and `.yml` files
   - Applies each file using `kubectl apply`
3. The operator logs all operations for monitoring

## Files

- `gitops-operator.sh` - Main operator script
- `Dockerfile` - Container image definition
- `rbac.yaml` - ServiceAccount, ClusterRole, and ClusterRoleBinding
- `deployment.yaml` - Kubernetes Deployment manifest
- `deploy.sh` - Deployment automation script
- `README.md` - This file

## License

This is a simple educational example for YouTube tutorials.

