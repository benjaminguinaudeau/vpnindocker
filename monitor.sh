#!/bin/bash
# monitor.sh - Continuous monitoring of VPN tunnels
set -e

# Default refresh interval (seconds)
INTERVAL=${1:-10}

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

clear_screen() {
    printf "\033c"
}

print_header() {
    echo -e "${BLUE}╔══════════════════════════════════════════════════════════╗${NC}"
    echo -e "${BLUE}║${NC}           VPN Tunnel Monitor (refresh: ${INTERVAL}s)            ${BLUE}║${NC}"
    echo -e "${BLUE}╚══════════════════════════════════════════════════════════╝${NC}"
    echo ""
}

get_status() {
    local container=$1
    local status=$(docker compose ps --status running 2>/dev/null | grep "$container" | wc -l | tr -d ' ')
    if [[ "$status" == "1" ]]; then
        echo -e "${GREEN}RUNNING${NC}"
    else
        echo -e "${RED}STOPPED${NC}"
    fi
}

get_ip() {
    local container=$1
    docker compose exec -T "$container" curl -sL --max-time 5 https://api.ipify.org 2>/dev/null || echo "N/A"
}

get_mullvad_status() {
    local container=$1
    local result=$(docker compose exec -T "$container" curl -sL --max-time 5 https://am.i.mullvad.net/connected 2>/dev/null || echo "Not connected")
    if [[ "$result" == *"connected to Mullvad"* ]]; then
        echo -e "${GREEN}Connected${NC}"
    else
        echo -e "${RED}Not connected${NC}"
    fi
}

print_tunnel_info() {
    local name=$1
    local vpn_container=$2
    local test_container=$3

    echo -e "${YELLOW}━━━ $name Tunnel ━━━${NC}"
    echo -e "  Container: $(get_status $vpn_container)"

    if docker compose ps --status running 2>/dev/null | grep -q "$test_container"; then
        echo -e "  Exit IP:   $(get_ip $test_container)"
        echo -e "  Mullvad:   $(get_mullvad_status $test_container)"
    else
        echo -e "  Exit IP:   ${RED}Container not running${NC}"
        echo -e "  Mullvad:   ${RED}N/A${NC}"
    fi
    echo ""
}

# Main loop
while true; do
    clear_screen
    print_header

    echo -e "${YELLOW}Host:${NC}"
    HOST_IP=$(curl -sL --max-time 5 https://api.ipify.org 2>/dev/null || echo "N/A")
    echo -e "  IP: $HOST_IP"
    echo ""

    print_tunnel_info "NYC" "vpn-nyc" "test-nyc"
    print_tunnel_info "London" "vpn-london" "test-london"

    echo -e "${BLUE}Press Ctrl+C to exit${NC}"
    echo -e "Last updated: $(date '+%Y-%m-%d %H:%M:%S')"

    sleep "$INTERVAL"
done
