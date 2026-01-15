#' Check VPN Container Status
#'
#' Checks the health status of the VPN API worker containers.
#'
#' @param containers Character vector of containers to check.
#'   Default is c("nyc", "london").
#' @param .api_port_nyc Numeric. Port for NYC API worker. Default is 8080.
#' @param .api_port_london Numeric. Port for London API worker. Default is 8081.
#'
#' @return A tibble with columns:
#'   \describe{
#'     \item{container}{Container name}
#'     \item{status}{Status ("ok" or "error")}
#'     \item{vpn_ip}{VPN exit IP address}
#'     \item{mullvad}{Mullvad connection status}
#'     \item{error}{Error message if status is "error"}
#'   }
#'
#' @export
#'
#' @examples
#' \dontrun{
#' vpn_status()
#' vpn_status("nyc")
#' }
vpn_status <- function(containers = c("nyc", "london"),
                       .api_port_nyc = 8080,
                       .api_port_london = 8081) {

  check_container <- function(name) {
    endpoint <- switch(
      name,
      "nyc" = paste0("http://localhost:", .api_port_nyc, "/health"),
      "london" = paste0("http://localhost:", .api_port_london, "/health")
    )

    tryCatch({
      resp <- httr2::request(endpoint) |>
        httr2::req_timeout(10) |>
        httr2::req_perform()

      data <- httr2::resp_body_json(resp)

      tibble::tibble(
        container = name,
        status = data$status %||% "unknown",
        vpn_ip = data$vpn_ip %||% NA_character_,
        mullvad = data$mullvad %||% NA_character_,
        error = NA_character_
      )
    }, error = function(e) {
      tibble::tibble(
        container = name,
        status = "error",
        vpn_ip = NA_character_,
        mullvad = NA_character_,
        error = conditionMessage(e)
      )
    })
  }

  results <- lapply(containers, check_container)
  dplyr::bind_rows(results)
}


#' Print VPN Status Summary
#'
#' Prints a formatted summary of VPN container status.
#'
#' @param containers Character vector of containers to check.
#'   Default is c("nyc", "london").
#'
#' @return Invisibly returns the status tibble.
#'
#' @export
#'
#' @examples
#' \dontrun{
#' vpn_status_summary()
#' }
vpn_status_summary <- function(containers = c("nyc", "london")) {
  status <- vpn_status(containers)

  cli::cli_h1("VPN Container Status")

  for (i in seq_len(nrow(status))) {
    row <- status[i, ]

    if (row$status == "ok") {
      cli::cli_alert_success("{row$container}: {row$vpn_ip}")
      cli::cli_text("  {.field Mullvad}: {row$mullvad}")
    } else {
      cli::cli_alert_danger("{row$container}: {row$error}")
    }
  }

  invisible(status)
}


#' Check if VPN Infrastructure is Running
#'
#' Quick check to see if at least one VPN container is available.
#'
#' @return Logical. TRUE if at least one container is healthy.
#'
#' @export
#'
#' @examples
#' \dontrun{
#' if (vpn_is_running()) {
#'   vpn_get("https://api.ipify.org")
#' }
#' }
vpn_is_running <- function() {
  status <- vpn_status()
  any(status$status == "ok")
}


#' Get Available VPN Containers
#'
#' Returns the names of currently healthy VPN containers.
#'
#' @return Character vector of container names that are healthy.
#'
#' @export
#'
#' @examples
#' \dontrun{
#' vpn_containers()
#' }
vpn_containers <- function() {
  status <- vpn_status()
  status$container[status$status == "ok"]
}
