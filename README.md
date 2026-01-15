# VPN in Docker with R API

Route HTTP requests through Mullvad VPN SOCKS5 proxies using Docker containers and a tidy R interface. Includes JavaScript rendering support for sites like Google Search.

## Architecture

```
                         R Package (vpnproxy)
              get_proxies() | vpn_request() | vpn_render()
                              |
              +---------------+---------------+
              |                               |
              v                               v
    +-------------------+           +-------------------+
    |  VPN NYC (:8080)  |           | VPN London (:8081)|
    |  gluetun + Flask  |           |  gluetun + Flask  |
    |  + Playwright     |           |  + Playwright     |
    |        |          |           |        |          |
    |   SOCKS5 Proxies  |           |   SOCKS5 Proxies  |
    |  (10.124.x.x)     |           |  (10.124.x.x)     |
    +-------------------+           +-------------------+
              |                               |
              +---------- Internet -----------+
```

**Key Features:**
- Two VPN containers (NYC + London) provide geographic redundancy
- 500+ Mullvad SOCKS5 proxies accessible from within VPN tunnels
- JavaScript rendering via Playwright (headless Chromium) for JS-heavy sites
- R package with tidy API for making proxied requests
- Host connectivity remains unaffected

## Quick Start

### 1. Prerequisites

- Docker and Docker Compose
- Mullvad VPN account
- R with devtools

### 2. Setup WireGuard Keys

```bash
# Generate and register WireGuard keys with Mullvad
./setup-keys.sh
```

This creates a `.env` file with your WireGuard credentials.

### 3. Start VPN Containers

```bash
docker compose up -d
```

Verify containers are healthy:

```bash
curl http://localhost:8080/health
curl http://localhost:8081/health
```

### 4. Install R Package

```r
# Install from local source
devtools::install("vpnproxy")

# Or load for development
devtools::load_all("vpnproxy")
```

### 5. Use the API

```r
library(vpnproxy)

# Check VPN status
vpn_status()
#> # A tibble: 2 x 5
#>   container status vpn_ip          mullvad                              error
#>   <chr>     <chr>  <chr>           <chr>                                <chr>
#> 1 nyc       ok     146.70.166.148  You are connected to Mullvad (ser... NA
#> 2 london    ok     185.195.232.133 You are connected to Mullvad (ser... NA

# Get available proxies (500+ from 50 countries)
proxies <- get_proxies()

# Make request through random proxy
result <- vpn_get("https://api.ipify.org")
result$body
#> "45.134.140.130"

# Use specific country proxy
us_proxy <- get_random_proxy(country = "USA")
vpn_get("https://api.ipify.org", proxy = us_proxy)
```

### 6. JavaScript Rendering (for Google, etc.)

For sites that require JavaScript (like Google Search), use `vpn_render()`:

```r
# Render page with JavaScript execution
result <- vpn_render(
  "https://www.google.com/search?q=food+near+me",
  proxy = get_random_proxy(country = "USA")
)

# Returns fully rendered HTML (~1MB for Google)
nchar(result$body)
#> [1] 1353520

# Extract search results
titles <- regmatches(result$body,
  gregexpr('<h3[^>]*>([^<]+)</h3>', result$body, perl = TRUE))[[1]]
```

## Project Structure

```
vpnindocker/
├── docker-compose.yml      # Container orchestration
├── setup-keys.sh           # WireGuard key generation
├── api-worker/             # Python Flask API + Playwright
│   ├── Dockerfile
│   ├── app.py
│   └── requirements.txt
├── vpnproxy/               # R package
│   ├── DESCRIPTION
│   ├── R/
│   │   ├── proxies.R       # get_proxies(), get_random_proxy()
│   │   ├── request.R       # vpn_request(), vpn_get(), vpn_render()
│   │   └── status.R        # vpn_status()
│   └── man/
└── examples/               # Usage examples
    └── test_vpn_proxy.Rmd  # Test notebook with Google search demo
```

## API Endpoints

The Flask API workers expose these endpoints:

| Endpoint | Method | Description |
|----------|--------|-------------|
| `/health` | GET | VPN status and exit IP |
| `/request` | POST | Execute proxied HTTP request |
| `/render` | POST | Render page with JavaScript (Playwright) |
| `/batch` | POST | Execute multiple requests |

### Example API Calls

**Simple HTTP request:**
```bash
curl -X POST http://localhost:8080/request \
  -H "Content-Type: application/json" \
  -d '{
    "url": "https://api.ipify.org",
    "proxy": "10.124.0.36:1080"
  }'
```

**JavaScript-rendered page:**
```bash
curl -X POST http://localhost:8080/render \
  -H "Content-Type: application/json" \
  -d '{
    "url": "https://www.google.com/search?q=test",
    "proxy": "10.124.1.94:1080",
    "timeout": 60000
  }'
```

## R Package Functions

| Function | Description |
|----------|-------------|
| `vpn_status()` | Check VPN container health |
| `vpn_is_running()` | Quick health check (logical) |
| `get_proxies()` | Get tibble of 500+ Mullvad SOCKS5 proxies |
| `get_random_proxy()` | Get random proxy, optionally filtered by country/city |
| `vpn_request()` | Make HTTP request through VPN proxy |
| `vpn_get()` | GET request (convenience wrapper) |
| `vpn_post()` | POST request (convenience wrapper) |
| `vpn_render()` | Render page with JavaScript execution |
| `vpn_batch()` | Execute multiple requests |

## Proxy List

Proxies are fetched from the [mullvad-socks-list](https://github.com/maximko/mullvad-socks-list) repository which maintains a daily-updated list of Mullvad SOCKS5 proxy internal IPs.

```r
# All proxies
get_proxies()
#> # A tibble: 523 x 6
#>    proxy             hostname      country city     ipv4            provider
#>    <chr>             <chr>         <chr>   <chr>    <chr>           <chr>
#>  1 10.124.2.66:1080  al-tia-wg-003 Albania Tirana   103.124.165.130 ...

# Filter by country
get_proxies(country = "USA")
#> # A tibble: 195 x 6

# Filter by city
get_proxies(city = "London")
#> # A tibble: 15 x 6
```

## Troubleshooting

### Containers not starting

```bash
# Check logs
docker compose logs vpn-nyc
docker compose logs vpn-london

# Verify .env file exists
cat .env
```

### Proxy connection errors

Ensure you're using internal IPs (10.124.x.x), not hostnames. The SOCKS5 hostnames don't resolve within the VPN tunnel.

### Slow responses

The request path is: R → Flask API → VPN tunnel → SOCKS5 proxy → Internet. Some latency is expected, especially for JavaScript rendering (~10-15 seconds for Google).

### Google CAPTCHA

If Google shows CAPTCHAs, the anti-detection measures may need adjustment. The current implementation masks the webdriver property and uses realistic browser profiles.

## License

MIT
