FROM alpine:latest

# Install required tools
RUN apk add --no-cache \
    git \
    curl \
    bash \
    ca-certificates

# Install kubectl
RUN curl -LO "https://dl.k8s.io/release/$(curl -L -s https://dl.k8s.io/release/stable.txt)/bin/linux/amd64/kubectl" && \
    chmod +x kubectl && \
    mv kubectl /usr/local/bin/

# Copy operator script
COPY gitops-operator.sh /app/gitops-operator.sh
RUN chmod +x /app/gitops-operator.sh

WORKDIR /app

# Run as non-root user
RUN addgroup -S appgroup && adduser -S appuser -G appgroup
USER appuser

ENTRYPOINT ["/bin/bash", "/app/gitops-operator.sh"]

