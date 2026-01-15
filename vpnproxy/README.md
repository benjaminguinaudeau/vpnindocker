# vpnproxy

Make HTTP requests through Mullvad VPN SOCKS5 proxies with a tidy R interface.

## Installation

```r
# Install from local source
devtools::install("path/to/vpnproxy")

# Or for development
devtools::load_all("path/to/vpnproxy")
```

**Requirements:** Docker containers must be running (see main project README).

## Functions

### Proxy Management

| Function | Description |
|----------|-------------|
| `get_proxies()` | Get tibble of 500+ Mullvad SOCKS5 proxies |
| `get_random_proxy()` | Get random proxy address(es) |
| `refresh_proxies()` | Force refresh proxy list from GitHub |

### HTTP Requests

| Function | Description |
|----------|-------------|
| `vpn_request()` | Make HTTP request through VPN proxy |
| `vpn_get()` | GET request (convenience wrapper) |
| `vpn_post()` | POST request (convenience wrapper) |
| `vpn_batch()` | Execute multiple requests with progress |

### Status

| Function | Description |
|----------|-------------|
| `vpn_status()` | Check VPN container health |
| `vpn_status_summary()` | Print formatted status |
| `vpn_is_running()` | Quick health check (logical) |
| `vpn_containers()` | Get names of healthy containers |

## Usage

### Check Status

```r
library(vpnproxy)

vpn_status()
#> # A tibble: 2 x 5
#>   container status vpn_ip          mullvad                              error
#>   <chr>     <chr>  <chr>           <chr>                                <chr>
#> 1 nyc       ok     146.70.166.148  You are connected to Mullvad (ser... NA
#> 2 london    ok     185.195.232.133 You are connected to Mullvad (ser... NA
```

### Get Proxies

```r
# All proxies
proxies <- get_proxies()
proxies
#> # A tibble: 523 x 6
#>    proxy             hostname      country city         ipv4            provider
#>    <chr>             <chr>         <chr>   <chr>        <chr>           <chr>
#>  1 10.124.2.66:1080  al-tia-wg-003 Albania Tirana       103.124.165.130 ...
#>  2 10.124.2.67:1080  al-tia-wg-004 Albania Tirana       103.124.165.191 ...

# Filter by country
get_proxies(country = "USA")
#> # A tibble: 195 x 6

# Filter by city
get_proxies(city = "London")
#> # A tibble: 15 x 6

# Random proxy
get_random_proxy()
#> [1] "10.124.1.145:1080"

# Multiple random proxies from US
get_random_proxy(country = "USA", n = 5)
#> [1] "10.124.1.233:1080" "10.124.0.79:1080" ...
```

### Make Requests

```r
# Simple GET through random proxy
result <- vpn_get("https://api.ipify.org")
result$body
#> [1] "45.134.140.130"

# Use specific proxy
us_proxy <- get_random_proxy(country = "USA")
result <- vpn_get("https://api.ipify.org", proxy = us_proxy)

# Use specific VPN container
result <- vpn_get("https://example.com", container = "london")

# POST request
result <- vpn_post(
  "https://httpbin.org/post",
  body = list(key = "value")
)

# Full control
result <- vpn_request(
 url = "https://example.com",
  method = "GET",
  proxy = "10.124.0.36:1080",
  container = "nyc",
  headers = list(`User-Agent` = "MyApp/1.0"),
  timeout = 30
)
```
### Response Structure

All request functions return a list:

```r
result <- vpn_get("https://api.ipify.org")
names(result)
#> [1] "status" "body" "headers" "proxy_used"

result$status      # HTTP status code (200)
result$body        # Response body as text
result$headers     # Response headers as list
result$proxy_used  # Proxy that was used
```

### Batch Requests

```r
requests <- list(
  list(url = "https://api.ipify.org"),
  list(url = "https://httpbin.org/get"),
  list(url = "https://example.com")
)

results <- vpn_batch(requests)
#> Processing requests ■■■■■■■■■■■■■■■■ 100%
```

## Countries & Cities

Available locations (as of Jan 2026):

**50 countries** including: USA (195 proxies), UK (15), Germany, France, Netherlands, Japan, Australia, Canada, and more.

**US cities:** Atlanta, Boston, Chicago, Dallas, Denver, Houston, Los Angeles, Miami, New York, Phoenix, Seattle, San Jose, Washington DC, and more.

```r
# See all countries
unique(get_proxies()$country)

# See US cities
get_proxies(country = "USA") |>
  dplyr::distinct(city)
```

## Dependencies

- httr2, jsonlite, tibble, dplyr, stringr, cli, rappdirs
