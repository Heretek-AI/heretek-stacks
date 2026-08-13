#!/bin/bash
# RAGFlow Podman Quadlet Installation Script
# This script installs all Quadlet files for RAGFlow deployment

set -e

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Default installation directory (user-level)
DEST_DIR="${DEST_DIR:-$HOME/.config/containers/systemd}"
SYSTEM_WIDE=false

# Parse arguments
while [[ $# -gt 0 ]]; do
    case $1 in
        --system)
            DEST_DIR="/etc/containers/systemd"
            SYSTEM_WIDE=true
            shift
            ;;
        --help)
            echo "Usage: $0 [OPTIONS]"
            echo ""
            echo "Options:"
            echo "  --system    Install system-wide (requires root)"
            echo "  --help      Show this help message"
            echo ""
            echo "Default installation is user-level at: ~/.config/containers/systemd"
            exit 0
            ;;
        *)
            echo -e "${RED}Unknown option: $1${NC}"
            exit 1
            ;;
    esac
done

echo -e "${GREEN}=== RAGFlow Podman Quadlet Installer ===${NC}"
echo ""

# Check Podman version
echo -e "${YELLOW}Checking Podman version...${NC}"
if ! command -v podman &> /dev/null; then
    echo -e "${RED}Error: Podman is not installed.${NC}"
    echo "Please install Podman 4.6+ first."
    exit 1
fi

PODMAN_VERSION=$(podman --version | awk '{print $3}')
PODMAN_MAJOR=$(echo "$PODMAN_VERSION" | cut -d. -f1)
PODMAN_MINOR=$(echo "$PODMAN_VERSION" | cut -d. -f2)

if [ "$PODMAN_MAJOR" -lt 4 ] || { [ "$PODMAN_MAJOR" -eq 4 ] && [ "$PODMAN_MINOR" -lt 6 ]; }; then
    echo -e "${RED}Error: Podman version $PODMAN_VERSION is too old.${NC}"
    echo "Podman 4.6+ is required for Quadlet support."
    exit 1
fi
echo -e "${GREEN}✓ Podman $PODMAN_VERSION detected${NC}"

# Create destination directory
echo -e "${YELLOW}Creating installation directory...${NC}"
if [ "$SYSTEM_WIDE" = true ]; then
    sudo mkdir -p "$DEST_DIR"
else
    mkdir -p "$DEST_DIR"
fi
echo -e "${GREEN}✓ Directory created: $DEST_DIR${NC}"

# Get script directory
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Copy Quadlet files
echo -e "${YELLOW}Copying Quadlet files...${NC}"
FILES=(
    "ragflow.network"
    "esdata01.volume"
    "mysql_data.volume"
    "minio_data.volume"
    "redis_data.volume"
    "ragflow-logs.volume"
    "ragflow-env.env"
    "elasticsearch.container"
    "mysql.container"
    "minio.container"
    "redis.container"
    "ragflow.container"
)

for FILE in "${FILES[@]}"; do
    if [ -f "$SCRIPT_DIR/$FILE" ]; then
        if [ "$SYSTEM_WIDE" = true ]; then
            sudo cp "$SCRIPT_DIR/$FILE" "$DEST_DIR/"
        else
            cp "$SCRIPT_DIR/$FILE" "$DEST_DIR/"
        fi
        echo -e "${GREEN}✓ $FILE${NC}"
    else
        echo -e "${RED}✗ Missing: $FILE${NC}"
    fi
done

# Copy auto-update timer and service
echo -e "${YELLOW}Copying auto-update files...${NC}"
TIMER_DIR="$HOME/.config/systemd/user"
if [ "$SYSTEM_WIDE" = true ]; then
    TIMER_DIR="/etc/systemd/system"
fi

mkdir -p "$TIMER_DIR"

if [ -f "$SCRIPT_DIR/podman-auto-update.timer" ]; then
    if [ "$SYSTEM_WIDE" = true ]; then
        sudo cp "$SCRIPT_DIR/podman-auto-update.timer" "$TIMER_DIR/"
        sudo cp "$SCRIPT_DIR/podman-auto-update.service" "$TIMER_DIR/"
    else
        cp "$SCRIPT_DIR/podman-auto-update.timer" "$TIMER_DIR/"
        cp "$SCRIPT_DIR/podman-auto-update.service" "$TIMER_DIR/"
    fi
    echo -e "${GREEN}✓ Auto-update timer and service installed${NC}"
fi

# Prompt for password changes
echo ""
echo -e "${YELLOW}=== SECURITY WARNING ===${NC}"
echo -e "${RED}Default passwords are set in ragflow-env.env${NC}"
echo -e "${RED}You MUST change these for production!${NC}"
echo ""
echo "Passwords to change:"
echo "  - ELASTIC_PASSWORD"
echo "  - MYSQL_PASSWORD"
echo "  - MINIO_PASSWORD"
echo "  - REDIS_PASSWORD"
echo ""
echo "Generate secure passwords with: openssl rand -hex 32"
echo ""

read -p "Do you want to edit the environment file now? [y/N] " -n 1 -r
echo
if [[ $REPLY =~ ^[Yy]$ ]]; then
    EDITOR="${EDITOR:-nano}"
    if [ "$SYSTEM_WIDE" = true ]; then
        sudo $EDITOR "$DEST_DIR/ragflow-env.env"
    else
        $EDITOR "$DEST_DIR/ragflow-env.env"
    fi
fi

# Reload systemd
echo -e "${YELLOW}Reloading systemd daemon...${NC}"
if [ "$SYSTEM_WIDE" = true ]; then
    sudo systemctl daemon-reload
else
    systemctl --user daemon-reload
fi
echo -e "${GREEN}✓ Systemd reloaded${NC}"

# Enable auto-update timer
echo -e "${YELLOW}Enabling auto-update timer...${NC}"
if [ "$SYSTEM_WIDE" = true ]; then
    sudo systemctl enable --now podman-auto-update.timer
else
    systemctl --user enable --now podman-auto-update.timer
fi
echo -e "${GREEN}✓ Auto-update timer enabled${NC}"

# Final instructions
echo ""
echo -e "${GREEN}=== Installation Complete ===${NC}"
echo ""
echo "To start RAGFlow:"
if [ "$SYSTEM_WIDE" = true ]; then
    echo "  sudo systemctl enable --now ragflow.container"
    echo ""
    echo "To check status:"
    echo "  sudo systemctl status ragflow.container"
    echo ""
    echo "To view logs:"
    echo "  sudo journalctl -u ragflow.container -f"
else
    echo "  systemctl --user enable --now ragflow.container"
    echo ""
    echo "To check status:"
    echo "  systemctl --user status ragflow.container"
    echo ""
    echo "To view logs:"
    echo "  journalctl --user -u ragflow.container -f"
fi
echo ""
echo "Access RAGFlow at: http://localhost:80"
echo "Access MinIO Console at: http://localhost:9001"
echo ""
echo -e "${YELLOW}Don't forget to change default passwords!${NC}"