#!/bin/bash

set -uo pipefail

# Colors for output
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m' # No Color

# Configuration
REPO_URL="${REPO_URL:-}"
SYNC_INTERVAL="${SYNC_INTERVAL:-60}"
NAMESPACE="${NAMESPACE:-default}"
TEMP_DIR="/tmp/gitops-operator"

# Logging function
log() {
    echo -e "${GREEN}[$(date +'%Y-%m-%d %H:%M:%S')]${NC} $1"
}

error() {
    echo -e "${RED}[ERROR]${NC} $1" >&2
}

# Check required environment variables
if [ -z "$REPO_URL" ]; then
    error "REPO_URL environment variable is required"
    exit 1
fi

log "GitOps Operator starting..."
log "Repository: $REPO_URL"
log "Sync Interval: ${SYNC_INTERVAL} seconds"
log "Namespace: $NAMESPACE"

# Sync function
sync_repo() {
    log "Starting sync..."
    
    # Create temp directory
    mkdir -p "$TEMP_DIR"
    local original_dir=$(pwd)
    cd "$TEMP_DIR" || return 1
    
    # Remove old repo if exists
    rm -rf repo
    
    # Clone repository
    log "Cloning repository..."
    if ! git clone --depth 1 "$REPO_URL" repo 2>&1; then
        error "Failed to clone repository"
        cd "$original_dir" || true
        return 1
    fi
    
    cd repo || {
        error "Failed to enter repo directory"
        cd "$original_dir" || true
        return 1
    }
    
    # Find all YAML files
    log "Discovering Kubernetes manifests..."
    mapfile -t yaml_files < <(find . -type f \( -name "*.yaml" -o -name "*.yml" \) ! -path "./.git/*" ! -path "./.git" 2>/dev/null || true)
    
    if [ ${#yaml_files[@]} -eq 0 ]; then
        log "No YAML files found in repository"
        return 0
    fi
    
    log "Found ${#yaml_files[@]} YAML file(s)"
    
    # Track ConfigMaps that were applied
    declare -A updated_configmaps
    
    # Apply each YAML file
    for file in "${yaml_files[@]}"; do
        if [ -n "$file" ] && [ -f "$file" ]; then
            log "Applying: $file"
            
            # Check if this file contains a ConfigMap
            if grep -q "^kind: ConfigMap" "$file" 2>/dev/null || grep -q "^kind:.*ConfigMap" "$file" 2>/dev/null; then
                # Extract ConfigMap name and namespace
                configmap_name=$(grep -A 5 "^kind: ConfigMap" "$file" | grep "^  name:" | head -1 | awk '{print $2}' | tr -d '"' || grep -A 5 "^kind:.*ConfigMap" "$file" | grep "name:" | head -1 | awk '{print $2}' | tr -d '"')
                configmap_namespace=$(grep -A 10 "^kind: ConfigMap" "$file" | grep "^  namespace:" | head -1 | awk '{print $2}' | tr -d '"' || echo "$NAMESPACE")
                
                if [ -n "$configmap_name" ]; then
                    # Check if ConfigMap exists and get its current resourceVersion
                    current_version=$(kubectl get configmap "$configmap_name" -n "$configmap_namespace" -o jsonpath='{.metadata.resourceVersion}' 2>/dev/null || echo "")
                    
                    # Apply the manifest
                    apply_output=$(kubectl apply -f "$file" 2>&1)
                    apply_status=$?
                    
                    if [ $apply_status -eq 0 ]; then
                        log "✓ Successfully applied: $file"
                        
                        # Check if ConfigMap was actually updated
                        new_version=$(kubectl get configmap "$configmap_name" -n "$configmap_namespace" -o jsonpath='{.metadata.resourceVersion}' 2>/dev/null || echo "")
                        
                        if [ -n "$current_version" ] && [ "$current_version" != "$new_version" ]; then
                            log "  → ConfigMap '$configmap_name' was updated (version: $current_version → $new_version)"
                            updated_configmaps["${configmap_namespace}/${configmap_name}"]=1
                        elif [ -z "$current_version" ]; then
                            log "  → ConfigMap '$configmap_name' was created"
                            updated_configmaps["${configmap_namespace}/${configmap_name}"]=1
                        fi
                    else
                        error "Failed to apply: $file"
                        echo "$apply_output" >&2
                    fi
                else
                    # Apply normally if we can't extract ConfigMap name
                    if kubectl apply -f "$file" 2>&1; then
                        log "✓ Successfully applied: $file"
                    else
                        error "Failed to apply: $file"
                    fi
                fi
            else
                # Apply non-ConfigMap resources normally
                if kubectl apply -f "$file" 2>&1; then
                    log "✓ Successfully applied: $file"
                else
                    error "Failed to apply: $file"
                fi
            fi
        fi
    done
    
    # Restart deployments that reference updated ConfigMaps
    if [ ${#updated_configmaps[@]} -gt 0 ]; then
        log "Checking for deployments that reference updated ConfigMaps..."
        
        # Track deployments we've already restarted to avoid duplicates
        declare -A restarted_deployments
        
        for configmap_key in "${!updated_configmaps[@]}"; do
            IFS='/' read -r configmap_namespace configmap_name <<< "$configmap_key"
            
            log "Finding deployments referencing ConfigMap '$configmap_name' in namespace '$configmap_namespace'..."
            
            # Get all deployments across all namespaces
            # We check all namespaces because deployments can reference ConfigMaps from other namespaces
            deployment_list=$(kubectl get deployments --all-namespaces -o jsonpath='{range .items[*]}{.metadata.namespace}{"/"}{.metadata.name}{"\n"}{end}' 2>/dev/null || echo "")
            
            if [ -z "$deployment_list" ]; then
                log "  No deployments found"
                continue
            fi
            
            while IFS= read -r dep_full_name; do
                if [ -z "$dep_full_name" ]; then
                    continue
                fi
                
                # Skip if already restarted
                if [ -n "${restarted_deployments["$dep_full_name"]:-}" ]; then
                    continue
                fi
                
                IFS='/' read -r dep_namespace dep_name <<< "$dep_full_name"
                
                # Get deployment and check if it references the ConfigMap
                # Check volumes for ConfigMap references
                volume_configmaps=$(kubectl get deployment "$dep_name" -n "$dep_namespace" \
                    -o jsonpath='{.spec.template.spec.volumes[*].configMap.name}' 2>/dev/null || echo "")
                
                # Check envFrom for ConfigMap references
                envfrom_configmaps=$(kubectl get deployment "$dep_name" -n "$dep_namespace" \
                    -o jsonpath='{range .spec.template.spec.containers[*]}{range .envFrom[*]}{.configMapRef.name}{" "}{end}{end}' 2>/dev/null || echo "")
                
                # Combine and check if our ConfigMap is referenced
                all_refs="${volume_configmaps} ${envfrom_configmaps}"
                references_configmap="no"
                
                # Check if configmap_name appears in the references
                for ref in $all_refs; do
                    if [ "$ref" == "$configmap_name" ]; then
                        references_configmap="yes"
                        break
                    fi
                done
                
                if [ "$references_configmap" == "yes" ]; then
                    log "  → Restarting deployment '$dep_name' in namespace '$dep_namespace' (references ConfigMap '$configmap_name')"
                    if kubectl rollout restart deployment/"$dep_name" -n "$dep_namespace" 2>&1 >/dev/null; then
                        log "    ✓ Successfully triggered rollout restart"
                        restarted_deployments["$dep_full_name"]=1
                    else
                        error "    Failed to restart deployment '$dep_name'"
                    fi
                fi
            done <<< "$deployment_list"
        done
    fi
    
    log "Sync completed"
    cd "$original_dir" || true
}

# Initial sync
sync_repo

# Continuous sync loop
while true; do
    sleep "$SYNC_INTERVAL"
    sync_repo
done

