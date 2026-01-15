#' Get Mullvad SOCKS5 Proxy List
#'
#' Fetches and returns the list of available Mullvad SOCKS5 proxies.
#' The list is cached locally and can be refreshed on demand.
#'
#' @param refresh Logical. If TRUE, fetches a fresh list from GitHub.
#'   Default is FALSE (uses cached list if available).
#' @param country Optional character vector of country names to filter by
#'   (e.g., "United States", "United Kingdom"). If NULL, returns all proxies.
#' @param city Optional character vector of city names to filter by
#'   (e.g., "New York", "London"). If NULL, returns all proxies.
#'
#' @return A tibble with columns:
#'   \describe{
#'     \item{proxy}{Full proxy address (internal_ip:1080)}
#'     \item{hostname}{Server hostname}
#'     \item{country}{Country name}
#'     \item{city}{City name}
#'     \item{ipv4}{Public exit IPv4 address}
#'     \item{provider}{Hosting provider}
#'   }
#'
#' @export
#'
#' @examples
#' \dontrun{
#' # Get all proxies
#' get_proxies()
#'
#' # Get US proxies only
#' get_proxies(country = "United States")
#'
#' # Get NYC proxies
#' get_proxies(city = "New York")
#'
#' # Force refresh from GitHub
#' get_proxies(refresh = TRUE)
#' }
get_proxies <- function(refresh = FALSE, country = NULL, city = NULL) {
  cache_file <- get_cache_path()

  if (!refresh && file.exists(cache_file)) {
    proxies <- jsonlite::fromJSON(cache_file)
    proxies <- tibble::as_tibble(proxies)
  } else {
    proxies <- fetch_proxies_from_github()
    save_proxies_cache(proxies)
  }

  # Apply filters
  if (!is.null(country)) {
    country_filter <- tolower(country)
    proxies <- proxies[tolower(proxies$country) %in% country_filter, ]
  }

  if (!is.null(city)) {
    city_filter <- tolower(city)
    proxies <- proxies[tolower(proxies$city) %in% city_filter, ]
  }

  proxies
}


#' Refresh Proxy List
#'
#' Forces a refresh of the proxy list from GitHub.
#'
#' @return A tibble of proxies (same as `get_proxies(refresh = TRUE)`)
#'
#' @export
#'
#' @examples
#' \dontrun{
#' refresh_proxies()
#' }
refresh_proxies <- function() {
  get_proxies(refresh = TRUE)
}


#' Fetch Proxies from GitHub
#'
#' Internal function to fetch the pre-resolved proxy list from
#' the maximko/mullvad-socks-list GitHub repository.
#'
#' @return A tibble of proxies
#'
#' @keywords internal
fetch_proxies_from_github <- function() {
 cli::cli_alert_info("Fetching proxy list from GitHub...")

  url <- "https://raw.githubusercontent.com/maximko/mullvad-socks-list/list/mullvad-socks-list.txt"

  # Fetch the text file
  resp <- httr2::request(url) |>
    httr2::req_timeout(30) |>
    httr2::req_perform()

  content <- httr2::resp_body_string(resp)
  lines <- strsplit(content, "\n")[[1]]

  # Skip header lines (first 3 lines)
  data_lines <- lines[4:length(lines)]
  data_lines <- data_lines[nchar(trimws(data_lines)) > 0]

  # Parse each line using regex to extract IP addresses and hostname
  proxies_list <- lapply(data_lines, function(line) {
    # Extract SOCKS5 IP (10.124.x.x pattern)
    socks5_match <- regmatches(line, regexpr("10\\.124\\.[0-9]+\\.[0-9]+", line))
    if (length(socks5_match) == 0) return(NULL)

    # Extract public IPv4 (first non-10.x.x.x IP)
    ipv4_matches <- regmatches(line, gregexpr("[0-9]+\\.[0-9]+\\.[0-9]+\\.[0-9]+", line))[[1]]
    ipv4 <- ipv4_matches[!grepl("^10\\.", ipv4_matches)][1]

    # Extract hostname (pattern like xx-xxx-wg-xxx at end)
    hostname_match <- regmatches(line, regexpr("[a-z]{2}-[a-z]{3}-wg-[0-9]+", line))
    if (length(hostname_match) == 0) return(NULL)

    # Extract country and city (between flag emoji and socks5 IP)
    # Remove emoji and extract text before the IP
    text_before_ip <- sub("10\\.124.*", "", line)
    text_before_ip <- gsub("[^\x20-\x7E]", " ", text_before_ip)  # Remove non-ASCII
    text_parts <- trimws(strsplit(trimws(text_before_ip), "\\s{2,}")[[1]])
    text_parts <- text_parts[nchar(text_parts) > 0]

    country <- if (length(text_parts) >= 1) text_parts[1] else NA
    city <- if (length(text_parts) >= 2) text_parts[2] else NA

    # Extract provider (word before the checkmarks at end)
    # Pattern: provider name followed by checkmark/cross
    provider_match <- regmatches(line, regexpr("[A-Za-z0-9]+(?=\\s+[✔❌])", line, perl = TRUE))
    provider <- if (length(provider_match) > 0) provider_match[1] else NA

    list(
      socks5_ip = socks5_match,
      ipv4 = ipv4,
      hostname = hostname_match,
      country = country,
      city = city,
      provider = provider
    )
  })

  # Remove NULLs
  proxies_list <- proxies_list[!vapply(proxies_list, is.null, logical(1))]

  proxies <- tibble::tibble(
    proxy = paste0(vapply(proxies_list, function(x) x$socks5_ip, character(1)), ":1080"),
    hostname = vapply(proxies_list, function(x) x$hostname, character(1)),
    country = vapply(proxies_list, function(x) x$country, character(1)),
    city = vapply(proxies_list, function(x) x$city, character(1)),
    ipv4 = vapply(proxies_list, function(x) x$ipv4, character(1)),
    provider = vapply(proxies_list, function(x) x$provider %||% NA_character_, character(1))
  )

  cli::cli_alert_success("Fetched {nrow(proxies)} active proxies")

  proxies
}


#' Get Cache File Path
#'
#' Returns the path to the proxy cache file.
#'
#' @return Character string path
#'
#' @keywords internal
get_cache_path <- function() {
  cache_dir <- rappdirs::user_cache_dir("vpnproxy")
  if (!dir.exists(cache_dir)) {
    dir.create(cache_dir, recursive = TRUE)
  }
  file.path(cache_dir, "proxies.json")
}


#' Save Proxies to Cache
#'
#' Saves the proxy list to the cache file.
#'
#' @param proxies A tibble of proxies
#'
#' @keywords internal
save_proxies_cache <- function(proxies) {
  cache_file <- get_cache_path()
  jsonlite::write_json(proxies, cache_file, pretty = TRUE)
}


#' Get Random Proxy
#'
#' Returns a random proxy from the list, optionally filtered by country/city.
#'
#' @inheritParams get_proxies
#' @param n Number of random proxies to return. Default is 1.
#'
#' @return Character vector of proxy addresses.
#'
#' @export
#'
#' @examples
#' \dontrun{
#' # Get one random proxy
#' get_random_proxy()
#'
#' # Get 5 random US proxies
#' get_random_proxy(country = "United States", n = 5)
#' }
get_random_proxy <- function(country = NULL, city = NULL, n = 1) {
  proxies <- get_proxies(country = country, city = city)

  if (nrow(proxies) == 0) {
    cli::cli_abort("No proxies match the specified criteria.")
  }

  sample(proxies$proxy, min(n, nrow(proxies)))
}
