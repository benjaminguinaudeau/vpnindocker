#' Null Coalescing Operator
#'
#' Returns the left-hand side if it's not NULL, otherwise the right-hand side.
#'
#' @param x Left-hand side value
#' @param y Right-hand side value (default)
#'
#' @return x if not NULL, otherwise y
#'
#' @keywords internal
`%||%` <- function(x, y) {
  if (is.null(x)) y else x
}


#' Package Environment
#'
#' Internal environment for storing package state.
#'
#' @keywords internal
.vpnproxy_env <- new.env(parent = emptyenv())
