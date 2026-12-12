# Run one scenario of helper-js-harness.js against the installed widget
# binding and return its parsed JSON result. Skips when node is missing.
run_js_scenario <- function(scenario, key, simplify = FALSE) {
  testthat::skip_if_not(nzchar(Sys.which("node")), "Node.js not available")
  binding <- system.file("htmlwidgets", "igvShiny.js", package = "igvShiny")
  harness <- testthat::test_path("helper-js-harness.js")
  out <- system2(Sys.which("node"),
                 args = c(shQuote(harness), shQuote(binding), scenario),
                 stdout = TRUE, stderr = TRUE)
  status <- attr(out, "status")
  if (!is.null(status) && status != 0L) {
    testthat::fail(paste(c("harness scenario failed:", out), collapse = "\n"))
  }
  jsonlite::fromJSON(paste(out, collapse = "\n"),
                     simplifyVector = simplify)[[key]]
}
