# getGenomicRegion, showGenomicRegion and removeTracksByName are S4 generics so
# that a package building on igvShiny (igvR) can add methods for its own class
# without masking these functions. The default "ANY" method must keep every
# existing (session, id, ...) call working.

test_that("the three region/track functions are S4 generics", {
  for (f in c("getGenomicRegion", "showGenomicRegion",
              "removeTracksByName")) {
    expect_true(methods::isGeneric(f, where = asNamespace("igvShiny")))
    expect_true(methods::existsMethod(f, "ANY",
                                      where = asNamespace("igvShiny")))
  }
  expect_named(formals(showGenomicRegion), c("session", "id", "region"))
  expect_named(formals(getGenomicRegion), c("session", "id"))
  expect_named(formals(removeTracksByName), c("session", "id", "trackNames"))
})

test_that("a method for a new S4 class dispatches; the default still works", {
  methods::setClass("dummyIgv", representation(calls = "environment"),
                    where = globalenv())
  on.exit(methods::removeClass("dummyIgv", where = globalenv()), add = TRUE)
  methods::setMethod("showGenomicRegion", "dummyIgv",
                     function(session, id, region) {
                       assign("region", id, envir = session@calls)
                       "dummy-show"
                     }, where = globalenv())
  methods::setMethod("getGenomicRegion", "dummyIgv",
                     function(session, id) "chr1:1-100", where = globalenv())
  methods::setMethod("removeTracksByName", "dummyIgv",
                     function(session, id, trackNames) "dummy-remove",
                     where = globalenv())
  on.exit({
    for (f in c("showGenomicRegion", "getGenomicRegion",
                "removeTracksByName")) {
      methods::removeMethod(f, "dummyIgv", where = globalenv())
    }
  }, add = TRUE, after = FALSE)

  # igvR-style calls: (igv, region) and (igv, trackNames)
  igv <- methods::new("dummyIgv", calls = new.env())
  expect_identical(showGenomicRegion(igv, "MEF2C"), "dummy-show")
  expect_identical(get("region", envir = igv@calls), "MEF2C")
  expect_identical(getGenomicRegion(igv), "chr1:1-100")
  expect_identical(removeTracksByName(igv, c("a", "b")), "dummy-remove")

  # the default method is untouched for a session
  session <- fake_session()
  showGenomicRegion(session, id = "igvShiny_0", "chr1:1-1000")
  expect_equal(last_message(session, "showGenomicRegion"),
               list(region = "chr1:1-1000", elementID = "igvShiny_0"))
  getGenomicRegion(session, id = "igvShiny_0")
  expect_equal(last_message(session, "getGenomicRegion"),
               list(elementID = "igvShiny_0"))
  removeTracksByName(session, id = "igvShiny_0", trackNames = "x")
  expect_equal(last_message(session, "removeTracksByName"),
               list(trackNames = "x", elementID = "igvShiny_0"))
})

test_that("the default methods work through a module's session_proxy", {
  module <- function(id) {
    shiny::moduleServer(id, function(input, output, session) {
      showGenomicRegion(session, id = session$ns("igvShiny_0"), "NDUFS2")
      getGenomicRegion(session, id = session$ns("igvShiny_0"))
      removeTracksByName(session, session$ns("igvShiny_0"), c("t1", "t2"))
    })
  }
  shiny::testServer(module, args = list(id = "mod"), {
    expect_s3_class(session, "session_proxy")
    # dispatch only: MockShinySession's own sendCustomMessage is used, so the
    # test does not depend on whether its bindings can be overridden
    for (f in c("showGenomicRegion", "getGenomicRegion",
                "removeTracksByName")) {
      defined <- methods::selectMethod(f, class(session))@defined
      expect_identical(as.character(defined), "ANY")
    }
    expect_no_error(
      showGenomicRegion(session, id = session$ns("igvShiny_0"), "MEF2C"))
    expect_no_error(getGenomicRegion(session, id = session$ns("igvShiny_0")))
    expect_no_error(removeTracksByName(session, session$ns("igvShiny_0"), "t3"))
  })
})

test_that("getGenomicRegion with a requestId answers once, fresh, on its own input", {
  skip_if_not(nzchar(Sys.which("node")), "Node.js not available")
  binding <- system.file("htmlwidgets", "igvShiny.js", package = "igvShiny")
  harness <- test_path("helper-js-harness.js")
  out <- system2(Sys.which("node"),
                 args = c(shQuote(harness), shQuote(binding), "region-request"),
                 stdout = TRUE)
  res <- jsonlite::fromJSON(paste(out, collapse = "\n"),
                            simplifyVector = FALSE)$regionRequest
  replies <- function(x) {
    Filter(function(i) i$key == "currentGenomicRegionReply.igv1", x)
  }
  # a request sent before the browser exists is queued, not answered with
  # an undefined region
  expect_identical(res$beforeReady, 0L)
  first <- replies(res$first)
  expect_length(first, 1L)
  expect_identical(first[[1]]$value,
                   list(requestId = 1L, region = "chr1:100-200"))
  # no reply while a search issued before the request is still running,
  # then the region the search landed on, not the cached one
  expect_identical(res$duringSearch, 0L)
  expect_length(res$second, 1L)
  expect_identical(res$second[[1]]$value,
                   list(requestId = 2L, region = "chr2:10-60"))
  # a failing search issued after a slow one does not end the wait early
  expect_identical(res$afterFailedSearch, 0L)
  # queued behind the failed search, then re-rendered away: never sent
  expect_false(res$oldSearchStarted)
  expect_length(res$third, 1L)
  expect_identical(res$third[[1]]$value,
                   list(requestId = 3L, region = "chr3:1-100"))
  # re-rendered while waiting: no reply from the old browser; the new one
  # answers as soon as it is ready, even with the old search still pending,
  # and the late old search adds no second reply
  expect_identical(res$duringRerender, 0L)
  expect_length(res$fourth, 1L)
  expect_identical(res$fourth[[1]]$value,
                   list(requestId = 4L, region = "chr7:1-50"))
  expect_identical(res$fourthAfterOld, 1L)
  # two re-renders in a row: answered by the browser that finally comes up
  expect_length(res$fifth, 1L)
  expect_identical(res$fifth[[1]]$value,
                   list(requestId = 5L, region = "chr8:1-80"))
  # element replaced by one whose browser is already ready and idle: the
  # waiting request is answered by it at once, never by the detached one
  expect_identical(lapply(res$detached, `[[`, "value"),
                   list(list(requestId = 6L, region = "chr9:1-90")))
  expect_identical(lapply(res$sixth, `[[`, "value"),
                   list(list(requestId = 7L, region = "chr9:1-90")))
  # without a requestId: the region on screen on currentGenomicRegion.<id>,
  # not the initialLocus kept until the first move
  expect_identical(res$legacy[[1]]$key, "currentGenomicRegion.igv1")
  expect_identical(res$legacy[[1]]$value, "chr8:1-80")
  # ... and it counts as reported: a quick return to the previous region
  # still emits that region
  expect_identical(vapply(res$backAgain, `[[`, character(1), "value"),
                   c("chr2:1-10", "chr1:1-10"))
  # a debounced locuschange of a re-rendered browser reports nothing
  expect_identical(vapply(res$afterRerender, `[[`, character(1), "value"),
                   "chr3:1-10")
})

test_that("a getGenomicRegion request replayed at handler registration is answered", {
  skip_if_not(nzchar(Sys.which("node")), "Node.js not available")
  binding <- system.file("htmlwidgets", "igvShiny.js", package = "igvShiny")
  harness <- test_path("helper-js-harness.js")
  out <- system2(Sys.which("node"),
                 args = c(shQuote(harness), shQuote(binding),
                          "early-region-request"),
                 stdout = TRUE)
  res <- jsonlite::fromJSON(paste(out, collapse = "\n"),
                            simplifyVector = FALSE)$earlyRegionRequest
  expect_identical(res$status, "ready")
  expect_identical(lapply(res$replies, `[[`, "value"),
                   list(list(requestId = 1L, region = "chr1:10-20")))
})

test_that("a zoom right after showGenomicRegion waits for the search", {
  skip_if_not(nzchar(Sys.which("node")), "Node.js not available")
  binding <- system.file("htmlwidgets", "igvShiny.js", package = "igvShiny")
  harness <- test_path("helper-js-harness.js")
  out <- system2(Sys.which("node"),
                 args = c(shQuote(harness), shQuote(binding),
                          "zoom-after-search"),
                 stdout = TRUE)
  res <- jsonlite::fromJSON(paste(out, collapse = "\n"),
                            simplifyVector = FALSE)$zoomAfterSearch
  # no search pending: the zoom runs at once
  expect_identical(unlist(res$idle), "zoomIn")
  # igvR sends both back to back: the zoom must not run before the search
  # lands, or the search undoes it
  expect_identical(unlist(res$beforeSearch), "zoomIn")
  expect_identical(unlist(res$after), c("zoomIn", "search APOE", "zoomOut"))
  expect_true(res$zoomReturnsNothing)
  # the region reply comes after the zoom, not after the search alone
  expect_length(res$replies, 1L)
  expect_identical(res$replies[[1]]$value$region, "chr19:1-2000")
})

test_that("showGenomicRegion calls in a row land in the order sent", {
  skip_if_not(nzchar(Sys.which("node")), "Node.js not available")
  binding <- system.file("htmlwidgets", "igvShiny.js", package = "igvShiny")
  harness <- test_path("helper-js-harness.js")
  out <- system2(Sys.which("node"),
                 args = c(shQuote(harness), shQuote(binding), "search-order"),
                 stdout = TRUE)
  res <- jsonlite::fromJSON(paste(out, collapse = "\n"),
                            simplifyVector = FALSE)$searchOrder
  # the second search must not start while the first is in flight: igv.js
  # moves to whichever search lands last, so a slow first one undid the
  # second (igvR's vcfDemo stayed on all of chr22)
  expect_identical(unlist(res$beforeFirst), "start chr22")
  expect_identical(unlist(res$afterFirst),
                   c("start chr22", "end chr22",
                     "start chr22:50301422-50312106"))
  expect_identical(unlist(res$after)[4], "end chr22:50301422-50312106")
  expect_true(res$returnsNothing)
})
