#!/bin/bash
# test-vpn.sh - Test VPN tunnels and verify isolation
set -e

echo "=== VPN Tunnel Test ==="
echo ""

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

pass() { echo -e "${GREEN}[PASS]${NC} $1"; }
fail() { echo -e "${RED}[FAIL]${NC} $1"; }
info() { echo -e "${YELLOW}[INFO]${NC} $1"; }

# Check if containers are running
if ! docker compose ps --status running | grep -q vpn-nyc; then
    fail "vpn-nyc container is not running"
    echo "Run: docker compose up -d"
    exit 1
fi

if ! docker compose ps --status running | grep -q vpn-london; then
    fail "vpn-london container is not running"
    echo "Run: docker compose up -d"
    exit 1
fi

echo "1. Getting IP addresses..."
echo ""

# Get host IP (try multiple services for reliability)
info "Fetching host IP..."
HOST_IP=$(curl -sL --max-time 10 https://api.ipify.org 2>/dev/null || \
          curl -sL --max-time 10 https://icanhazip.com 2>/dev/null || \
          echo "FAILED")
echo "   Host IP: $HOST_IP"

# Get NYC container IP
info "Fetching NYC container IP..."
NYC_IP=$(docker compose exec -T test-nyc curl -sL --max-time 10 https://api.ipify.org 2>/dev/null || echo "FAILED")
echo "   NYC IP:  $NYC_IP"

# Get London container IP
info "Fetching London container IP..."
LONDON_IP=$(docker compose exec -T test-london curl -sL --max-time 10 https://api.ipify.org 2>/dev/null || echo "FAILED")
echo "   London IP: $LONDON_IP"

echo ""
echo "2. Verifying Mullvad connection..."
echo ""

# Check Mullvad connection for NYC (use HTTPS and follow redirects)
info "Checking NYC Mullvad status..."
NYC_STATUS=$(docker compose exec -T test-nyc curl -sL --max-time 10 https://am.i.mullvad.net/connected 2>/dev/null || echo "Not connected")
echo "   NYC: $NYC_STATUS"

# Check Mullvad connection for London
info "Checking London Mullvad status..."
LONDON_STATUS=$(docker compose exec -T test-london curl -sL --max-time 10 https://am.i.mullvad.net/connected 2>/dev/null || echo "Not connected")
echo "   London: $LONDON_STATUS"

echo ""
echo "3. Running verification tests..."
echo ""

TESTS_PASSED=0
TESTS_TOTAL=5

# Test 1: Host IP retrieved
if [[ "$HOST_IP" != "FAILED" && -n "$HOST_IP" ]]; then
    pass "Host IP retrieved: $HOST_IP"
    ((TESTS_PASSED++))
else
    fail "Could not retrieve host IP"
fi

# Test 2: NYC IP retrieved and different from host
if [[ "$NYC_IP" != "FAILED" && -n "$NYC_IP" && "$NYC_IP" != "$HOST_IP" ]]; then
    pass "NYC tunnel active (IP: $NYC_IP, different from host)"
    ((TESTS_PASSED++))
else
    fail "NYC tunnel not working or same as host IP"
fi

# Test 3: London IP retrieved and different from host
if [[ "$LONDON_IP" != "FAILED" && -n "$LONDON_IP" && "$LONDON_IP" != "$HOST_IP" ]]; then
    pass "London tunnel active (IP: $LONDON_IP, different from host)"
    ((TESTS_PASSED++))
else
    fail "London tunnel not working or same as host IP"
fi

# Test 4: NYC and London have different IPs
if [[ "$NYC_IP" != "$LONDON_IP" && "$NYC_IP" != "FAILED" && "$LONDON_IP" != "FAILED" ]]; then
    pass "NYC and London using different exit IPs"
    ((TESTS_PASSED++))
else
    fail "NYC and London have the same exit IP"
fi

# Test 5: Both connected to Mullvad
if [[ "$NYC_STATUS" == *"connected to Mullvad"* && "$LONDON_STATUS" == *"connected to Mullvad"* ]]; then
    pass "Both containers connected to Mullvad"
    ((TESTS_PASSED++))
else
    fail "One or both containers not connected to Mullvad"
fi

echo ""
echo "=== Results: $TESTS_PASSED/$TESTS_TOTAL tests passed ==="

if [[ $TESTS_PASSED -eq $TESTS_TOTAL ]]; then
    echo -e "${GREEN}All tests passed! VPN tunnels are working correctly.${NC}"
    exit 0
else
    echo -e "${RED}Some tests failed. Check the output above.${NC}"
    exit 1
fi
