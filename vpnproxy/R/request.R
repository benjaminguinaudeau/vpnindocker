#' Make HTTP Request Through VPN Proxy
#'
#' Sends an HTTP request through the VPN container infrastructure,
#' optionally routing through a specified Mullvad SOCKS5 proxy.
#'
#' @param url Character. The URL to request.
#' @param method Character. HTTP method (GET, POST, PUT, DELETE, etc.).
#'   Default is "GET".
#' @param proxy Character. Proxy address to use (e.g., "us-nyc-wg-socks5-001.relays.mullvad.net:1080").
#'   If NULL, a random proxy from the cached list is selected.
#' @param container Character. Which VPN container to use: "nyc", "london", or "auto".
#'   "auto" randomly selects between available containers. Default is "auto".
#' @param body List or character. Request body for POST/PUT requests. Default is NULL.
#' @param headers Named list. Additional HTTP headers. Default is empty list.
#' @param timeout Numeric. Request timeout in seconds. Default is 60.
#' @param .api_port_nyc Numeric. Port for NYC API worker. Default is 8080.
#' @param .api_port_london Numeric. Port for London API worker. Default is 8081.
#'
#' @return A list with:
#'   \describe{
#'     \item{status}{HTTP status code}
#'     \item{body}{Response body as text}
#'     \item{headers}{Response headers as named list}
#'     \item{proxy_used}{The proxy that was used}
#'   }
#'
#' @export
#'
#' @examples
#' \dontrun{
#' # Simple GET request with random proxy
#' vpn_request("https://api.ipify.org")
#'
#' # Use specific proxy
#' vpn_request("https://example.com", proxy = "us-nyc-wg-socks5-001.relays.mullvad.net:1080")
#'
#' # POST request
#' vpn_request("https://httpbin.org/post", method = "POST", body = list(key = "value"))
#'
#' # Use specific VPN container
#' vpn_request("https://api.ipify.org", container = "london")
#' }
vpn_request <- function(url,
                        method = "GET",
                        proxy = NULL,
                        container = "auto",
                        body = NULL,
                        headers = list(),
                        timeout = 60,
                        .api_port_nyc = 8080,
                        .api_port_london = 8081) {

 # Select random proxy if not specified
  if (is.null(proxy)) {
    proxies <- get_proxies()
    if (nrow(proxies) == 0) {
      cli::cli_abort("No proxies available. Try running refresh_proxies().")
    }
    proxy <- sample(proxies$proxy, 1)
  }

  # Select API endpoint
  endpoint <- switch(
    container,
    "nyc" = paste0("http://localhost:", .api_port_nyc, "/request"),
    "london" = paste0("http://localhost:", .api_port_london, "/request"),
    "auto" = sample(c(
      paste0("http://localhost:", .api_port_nyc, "/request"),
      paste0("http://localhost:", .api_port_london, "/request")
    ), 1),
    cli::cli_abort("Invalid container: {container}. Use 'nyc', 'london', or 'auto'.")
  )

  # Build request payload
  payload <- list(
    url = url,
    method = toupper(method),
    proxy = proxy,
    timeout = timeout
  )

  if (!is.null(body)) {
    payload$body <- body
  }

  if (length(headers) > 0) {
    payload$headers <- headers
  }

  # Make request to API worker
  resp <- httr2::request(endpoint) |>
    httr2::req_body_json(payload) |>
    httr2::req_timeout(timeout + 10) |>
    httr2::req_perform()

  httr2::resp_body_json(resp)
}


#' GET Request Through VPN Proxy
#'
#' Convenience wrapper for `vpn_request()` with method = "GET".
#'
#' @inheritParams vpn_request
#' @param ... Additional arguments passed to `vpn_request()`.
#'
#' @return A list with status, body, headers, and proxy_used.
#'
#' @export
#'
#' @examples
#' \dontrun{
#' vpn_get("https://api.ipify.org")
#' vpn_get("https://example.com", proxy = "us-nyc-wg-socks5-001.relays.mullvad.net:1080")
#' }
vpn_get <- function(url, proxy = NULL, container = "auto", ...) {
  vpn_request(url = url, method = "GET", proxy = proxy, container = container, ...)
}


#' POST Request Through VPN Proxy
#'
#' Convenience wrapper for `vpn_request()` with method = "POST".
#'
#' @inheritParams vpn_request
#' @param ... Additional arguments passed to `vpn_request()`.
#'
#' @return A list with status, body, headers, and proxy_used.
#'
#' @export
#'
#' @examples
#' \dontrun{
#' vpn_post("https://httpbin.org/post", body = list(key = "value"))
#' }
vpn_post <- function(url, body = NULL, proxy = NULL, container = "auto", ...) {
  vpn_request(url = url, method = "POST", body = body, proxy = proxy, container = container, ...)
}


#' Batch VPN Requests
#'
#' Execute multiple requests through the VPN, optionally in parallel.
#'
#' @param requests A list of request specifications. Each element should be
#'   a list with at least `url`, and optionally `method`, `proxy`, `body`, `headers`.
#' @param container Character. Which VPN container to use. Default is "auto".
#' @param .progress Logical. Show progress bar. Default is TRUE.
#'
#' @return A list of response objects.
#'
#' @export
#'
#' @examples
#' \dontrun{
#' requests <- list(
#'   list(url = "https://api.ipify.org"),
#'   list(url = "https://httpbin.org/get"),
#'   list(url = "https://example.com")
#' )
#' vpn_batch(requests)
#' }
vpn_batch <- function(requests, container = "auto", .progress = TRUE) {
  n <- length(requests)
  results <- vector("list", n)

  for (i in seq_len(n)) {
    req <- requests[[i]]
    results[[i]] <- vpn_request(
      url = req$url,
      method = req$method %||% "GET",
      proxy = req$proxy,
      body = req$body,
      headers = req$headers %||% list(),
      container = container
    )
    if (.progress) {
      cat("\rProcessing requests:", i, "/", n)
    }
  }

  if (.progress) cat("\n")

  results
}


#' Render Page with JavaScript Execution
#'
#' Fetches a URL and executes JavaScript using a headless browser (Playwright/Chromium).
#' This is useful for sites like Google Search that require JavaScript to render content.
#'
#' @param url Character. The URL to render.
#' @param proxy Character. Proxy address to use. If NULL, a random proxy is selected.
#' @param container Character. Which VPN container to use: "nyc", "london", or "auto".
#' @param wait_selector Character. Optional CSS selector to wait for before capturing HTML.
#' @param timeout Numeric. Request timeout in milliseconds. Default is 30000 (30 seconds).
#' @param user_agent Character. Browser user agent string. Default is Chrome.
#' @param .api_port_nyc Numeric. Port for NYC API worker. Default is 8080.
#' @param .api_port_london Numeric. Port for London API worker. Default is 8081.
#'
#' @return A list with:
#'   \describe{
#'     \item{status}{HTTP status code}
#'     \item{body}{Rendered HTML content}
#'     \item{proxy_used}{The proxy that was used}
#'   }
#'
#' @export
#'
#' @examples
#' \dontrun{
#' # Render Google Search results (requires JavaScript)
#' result <- vpn_render("https://www.google.com/search?q=weather")
#'
#' # Render with specific proxy and wait for results
#' result <- vpn_render(
#'   "https://www.google.com/search?q=food+near+me",
#'   proxy = get_random_proxy(country = "USA"),
#'   wait_selector = ".g"
#' )
#' }
vpn_render <- function(url,
                       proxy = NULL,
                       container = "auto",
                       wait_selector = NULL,
                       timeout = 30000,
                       user_agent = NULL,
                       .api_port_nyc = 8080,
                       .api_port_london = 8081) {

  # Select random proxy if not specified
  if (is.null(proxy)) {
    proxies <- get_proxies()
    if (nrow(proxies) == 0) {
      cli::cli_abort("No proxies available. Try running refresh_proxies().")
    }
    proxy <- sample(proxies$proxy, 1)
  }

  # Select API endpoint
  endpoint <- switch(
    container,
    "nyc" = paste0("http://localhost:", .api_port_nyc, "/render"),
    "london" = paste0("http://localhost:", .api_port_london, "/render"),
    "auto" = sample(c(
      paste0("http://localhost:", .api_port_nyc, "/render"),
      paste0("http://localhost:", .api_port_london, "/render")
    ), 1),
    cli::cli_abort("Invalid container: {container}. Use 'nyc', 'london', or 'auto'.")
  )

  # Build request payload
  payload <- list(
    url = url,
    proxy = proxy,
    timeout = timeout
  )

  if (!is.null(wait_selector)) {
    payload$wait_selector <- wait_selector
  }

  if (!is.null(user_agent)) {
    payload$user_agent <- user_agent
  }

  # Make request to API worker (longer timeout for browser rendering)
  resp <- httr2::request(endpoint) |>
    httr2::req_body_json(payload) |>
    httr2::req_timeout(timeout / 1000 + 60) |>
    httr2::req_perform()

  httr2::resp_body_json(resp)
}
