# RAGFlow Podman Quadlet Deployment

This directory contains Podman Quadlet files for deploying RAGFlow with auto-update capability.

## Overview

RAGFlow is an open-source RAG (Retrieval-Augmented Generation) engine. This deployment uses Podman Quadlets to manage all services as systemd units with automatic updates.

## Architecture

```
┌─────────────────────────────────────────────────────────────────┐
│                     Podman Network: ragflow                      │
├─────────────────────────────────────────────────────────────────┤
│                                                                  │
│  ┌─────────────┐  ┌─────────────┐  ┌─────────────┐              │
│  │ Elasticsearch│  │    MySQL    │  │    Redis    │              │
│  │   :9200      │  │   :3306     │  │   :6379     │              │
│  └──────┬───────┘  └──────┬──────┘  └──────┬──────┘              │
│         │                 │                 │                     │
│         └─────────────────┼─────────────────┘                     │
│                           │                                       │
│                    ┌──────┴──────┐                                │
│                    │   RAGFlow   │                                │
│                    │   :80/:9380 │                                │
│                    └──────┬──────┘                                │
│                           │                                       │
│                    ┌──────┴──────┐                                │
│                    │    MinIO    │                                │
│                    │   :9000     │                                │
│                    └─────────────┘                                │
│                                                                  │
└─────────────────────────────────────────────────────────────────┘
```

## Files

| File | Description |
|------|-------------|
| `ragflow.network` | Podman network definition |
| `*.volume` | Volume definitions for persistent data |
| `ragflow-env.env` | Environment configuration file |
| `elasticsearch.container` | Elasticsearch container |
| `mysql.container` | MySQL container |
| `minio.container` | MinIO container |
| `redis.container` | Redis/Valkey container |
| `ragflow.container` | Main RAGFlow container |
| `podman-auto-update.timer` | Daily auto-update timer |
| `podman-auto-update.service` | Auto-update service |

## Prerequisites

- **Podman** 4.6+ (for Quadlet support)
- **systemd** (for service management)
- **8GB+ RAM** recommended for Elasticsearch
- **20GB+ disk space** for data volumes

### Check Podman Version

```bash
podman --version
# Should be 4.6.0 or higher
```

## Quick Start

### 1. Create Quadlet Directory

```bash
# User-level installation
mkdir -p ~/.config/containers/systemd

# Or system-wide installation (requires root)
sudo mkdir -p /etc/containers/systemd
```

### 2. Copy Quadlet Files

```bash
# Set destination based on your choice
DEST=~/.config/containers/systemd  # User-level
# DEST=/etc/containers/systemd     # System-wide

# Copy all files
cp ragflow.network "$DEST/"
cp *.volume "$DEST/"
cp ragflow-env.env "$DEST/"
cp *.container "$DEST/"
```

### 3. Configure Environment

Edit the environment file with secure passwords:

```bash
nano "$DEST/ragflow-env.env"
```

**IMPORTANT:** Change all default passwords:
- `ELASTIC_PASSWORD`
- `MYSQL_PASSWORD`
- `MINIO_PASSWORD`
- `REDIS_PASSWORD`

Generate secure passwords with:
```bash
openssl rand -hex 32
```

### 4. Reload systemd and Start Services

```bash
# User-level
systemctl --user daemon-reload
systemctl --user enable --now ragflow.container

# System-wide
sudo systemctl daemon-reload
sudo systemctl enable --now ragflow.container
```

### 5. Verify Deployment

```bash
# Check all containers are running
podman ps

# Check service status
systemctl --user status ragflow.container

# View logs
journalctl --user -u ragflow.container -f
```

## Access Points

| Service | URL | Description |
|---------|-----|-------------|
| RAGFlow Web | http://localhost:80 | Main web interface |
| RAGFlow API | http://localhost:9380 | API endpoint |
| MinIO Console | http://localhost:9001 | Object storage console |
| Elasticsearch | http://localhost:1200 | Search engine API |
| MySQL | localhost:5455 | Database (user: root) |

## Auto-Update Configuration

All containers are configured with `AutoUpdate=registry` which enables automatic updates.

### Enable Auto-Update Timer

```bash
# User-level
systemctl --user enable --now podman-auto-update.timer

# System-wide
sudo systemctl enable --now podman-auto-update.timer
```

### Manual Update

```bash
# Update all containers
podman auto-update

# Update specific container
podman auto-update ragflow
```

### Check Update Status

```bash
journalctl -u podman-auto-update.service
```

## Service Management

### Start Services

```bash
# Start all services
systemctl --user start ragflow.container

# Start individual services
systemctl --user start elasticsearch.container
systemctl --user start mysql.container
systemctl --user start redis.container
systemctl --user start minio.container
```

### Stop Services

```bash
# Stop all services
systemctl --user stop ragflow.container
```

### View Logs

```bash
# RAGFlow logs
journalctl --user -u ragflow.container -f

# All services
journalctl --user -u elasticsearch.container -u mysql.container -u redis.container -u minio.container -f
```

### Restart Services

```bash
systemctl --user restart ragflow.container
```

## Data Volumes

All data is stored in named volumes managed by Podman:

| Volume | Purpose |
|--------|---------|
| `esdata01` | Elasticsearch indices and data |
| `mysql_data` | MySQL databases |
| `minio_data` | MinIO object storage |
| `redis_data` | Redis persistence |
| `ragflow-logs` | RAGFlow application logs |

### Backup Volumes

```bash
# List volumes
podman volume ls

# Backup a volume
podman run --rm -v esdata01:/data -v $(pwd):/backup alpine tar czf /backup/esdata01-backup.tar.gz -C /data .
```

### Restore Volumes

```bash
# Restore a volume
podman run --rm -v esdata01:/data -v $(pwd):/backup alpine tar xzf /backup/esdata01-backup.tar.gz -C /data
```

## Troubleshooting

### Container Fails to Start

```bash
# Check logs
journalctl --user -u ragflow.container -n 100

# Check container status
podman inspect ragflow

# Check health status
podman inspect ragflow | jq '.[0].State.Health'
```

### Elasticsearch Memory Issues

Edit `elasticsearch.container` and adjust:
```ini
MemoryLimit=16G  # Increase from 8G
```

### Network Connectivity Issues

```bash
# Inspect network
podman network inspect ragflow

# Recreate network
podman network rm ragflow
systemctl --user daemon-reload
```

### Volume Permission Issues

```bash
# Fix permissions (run as root if needed)
podman unshare chown -R 1000:1000 ~/.local/share/containers/storage/volumes/esdata01/_data
```

### Reset Everything

```bash
# Stop all services
systemctl --user stop ragflow.container

# Remove containers
podman rm -f ragflow ragflow-elasticsearch ragflow-mysql ragflow-minio ragflow-redis

# Remove volumes (WARNING: destroys all data)
podman volume rm esdata01 mysql_data minio_data redis_data ragflow-logs

# Remove network
podman network rm ragflow

# Reload systemd
systemctl --user daemon-reload
```

## Security Recommendations

1. **Change all default passwords** in `ragflow-env.env`
2. **Use secrets management** for production:
   ```bash
   podman secret create mysql_password ./mysql_password.txt
   ```
3. **Limit port exposure** - only expose necessary ports
4. **Use TLS/SSL** for production deployments
5. **Regular backups** of volumes and databases
6. **Monitor logs** for suspicious activity
7. **Run as non-root user** when possible

## Upgrading

### Upgrade RAGFlow Version

1. Edit `ragflow-env.env`:
   ```bash
   RAGFLOW_IMAGE=infiniflow/ragflow:v0.25.0  # New version
   ```

2. Pull new image and restart:
   ```bash
   podman pull infiniflow/ragflow:v0.25.0
   systemctl --user restart ragflow.container
   ```

### Upgrade All Containers

```bash
podman auto-update
```

## Additional Resources

- [RAGFlow Documentation](https://ragflow.io/docs)
- [Podman Quadlet Documentation](https://docs.podman.io/en/latest/markdown/podman-systemd.unit.5.html)
- [Podman Auto-Update](https://docs.podman.io/en/latest/markdown/podman-auto-update.1.html)

## License

RAGFlow is licensed under the Apache License 2.0. See [LICENSE](https://github.com/infiniflow/ragflow/blob/main/LICENSE) for details.