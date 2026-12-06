# The six M2 stage 5 senders are S4 generics on session, like the region and
# track functions before them, so igvR can add methods for its own class.
# The default "ANY" method sends the message a browser-free test can inspect.

test_that("the six M2 functions are S4 generics with an ANY method", {
  for (f in c("getTrackNames", "zoomIn", "zoomOut", "setTrackHeight",
              "showTrackLabels", "saveToSVG")) {
    expect_true(methods::isGeneric(f, where = asNamespace("igvShiny")))
    expect_true(methods::existsMethod(f, "ANY",
                                      where = asNamespace("igvShiny")))
  }
  expect_named(formals(getTrackNames), c("session", "id", "requestId"))
  expect_named(formals(zoomIn), c("session", "id"))
  expect_named(formals(zoomOut), c("session", "id"))
  expect_named(formals(setTrackHeight),
               c("session", "id", "trackName", "newHeight"))
  expect_named(formals(showTrackLabels), c("session", "id", "newState"))
  expect_named(formals(saveToSVG), c("session", "id", "requestId"))
})

test_that("the senders send the right message", {
  session <- fake_session()
  getTrackNames(session, "igvShiny_0")
  expect_equal(last_message(session, "getTrackNames"),
               list(elementID = "igvShiny_0"))
  getTrackNames(session, "igvShiny_0", requestId = 17)
  expect_equal(last_message(session, "getTrackNames"),
               list(elementID = "igvShiny_0", requestId = 17))
  getTrackNames(session, "igvShiny_0", requestId = "req-1")
  expect_equal(last_message(session, "getTrackNames"),
               list(elementID = "igvShiny_0", requestId = "req-1"))

  zoomIn(session, "igvShiny_0")
  expect_equal(last_message(session, "zoomIn"),
               list(elementID = "igvShiny_0"))
  zoomOut(session, "igvShiny_0")
  expect_equal(last_message(session, "zoomOut"),
               list(elementID = "igvShiny_0"))

  setTrackHeight(session, "igvShiny_0", "my track", 150)
  expect_equal(last_message(session, "setTrackHeight"),
               list(elementID = "igvShiny_0", trackName = "my track",
                    newHeight = 150))

  showTrackLabels(session, "igvShiny_0", FALSE)
  expect_equal(last_message(session, "showTrackLabels"),
               list(elementID = "igvShiny_0", newState = FALSE))
  showTrackLabels(session, "igvShiny_0", TRUE)
  expect_equal(last_message(session, "showTrackLabels"),
               list(elementID = "igvShiny_0", newState = TRUE))

  saveToSVG(session, "igvShiny_0")
  expect_equal(last_message(session, "saveToSVG"),
               list(elementID = "igvShiny_0"))
  saveToSVG(session, "igvShiny_0", requestId = "svg-9")
  expect_equal(last_message(session, "saveToSVG"),
               list(elementID = "igvShiny_0", requestId = "svg-9"))
  end_session(session)
})

test_that("argument validation rejects bad input before anything is sent", {
  session <- fake_session()
  expect_error(getTrackNames(session, 42))
  expect_error(getTrackNames(session, "igvShiny_0", requestId = TRUE))
  expect_error(getTrackNames(session, "igvShiny_0", requestId = NA))
  expect_error(getTrackNames(session, "igvShiny_0", requestId = c(1, 2)))
  expect_error(getTrackNames(session, "igvShiny_0", requestId = NA_real_))

  expect_error(zoomIn(session, NULL))
  expect_error(zoomOut(session, c("a", "b")))

  expect_error(setTrackHeight(session, "igvShiny_0", "", 100))
  expect_error(setTrackHeight(session, "igvShiny_0", NA_character_, 100))
  expect_error(setTrackHeight(session, "igvShiny_0", c("a", "b"), 100))
  expect_error(setTrackHeight(session, "igvShiny_0", "t", 0))
  expect_error(setTrackHeight(session, "igvShiny_0", "t", -5))
  expect_error(setTrackHeight(session, "igvShiny_0", "t", NA_real_))
  expect_error(setTrackHeight(session, "igvShiny_0", "t", Inf))
  expect_error(setTrackHeight(session, "igvShiny_0", "t", "100"))
  expect_error(setTrackHeight(session, "igvShiny_0", "t", c(50, 60)))

  expect_error(showTrackLabels(session, "igvShiny_0", NA))
  expect_error(showTrackLabels(session, "igvShiny_0", c(TRUE, FALSE)))
  expect_error(showTrackLabels(session, "igvShiny_0", "TRUE"))
  expect_error(showTrackLabels(session, "igvShiny_0", 1))

  expect_error(saveToSVG(session, "igvShiny_0", requestId = list(1)))
  expect_error(saveToSVG(session, "igvShiny_0", requestId = Inf))
  expect_length(sent_messages(session), 0L)
  end_session(session)
})

test_that("a method for a new S4 class dispatches; the default still works", {
  methods::setClass("dummyIgvM2", representation(calls = "environment"),
                    where = globalenv())
  on.exit(methods::removeClass("dummyIgvM2", where = globalenv()), add = TRUE)
  methods::setMethod("getTrackNames", "dummyIgvM2",
                     function(session, id, requestId = NULL) c("a", "b"),
                     where = globalenv())
  methods::setMethod("zoomIn", "dummyIgvM2",
                     function(session, id) "dummy-zoom-in",
                     where = globalenv())
  methods::setMethod("zoomOut", "dummyIgvM2",
                     function(session, id) "dummy-zoom-out",
                     where = globalenv())
  methods::setMethod("setTrackHeight", "dummyIgvM2",
                     function(session, id, trackName, newHeight) {
                       assign("height", newHeight, envir = session@calls)
                       "dummy-height"
                     }, where = globalenv())
  methods::setMethod("showTrackLabels", "dummyIgvM2",
                     function(session, id, newState) "dummy-labels",
                     where = globalenv())
  methods::setMethod("saveToSVG", "dummyIgvM2",
                     function(session, id, requestId = NULL) "<svg/>",
                     where = globalenv())
  on.exit({
    for (f in c("getTrackNames", "zoomIn", "zoomOut", "setTrackHeight",
                "showTrackLabels", "saveToSVG")) {
      methods::removeMethod(f, "dummyIgvM2", where = globalenv())
    }
  }, add = TRUE, after = FALSE)

  igv <- methods::new("dummyIgvM2", calls = new.env())
  expect_identical(getTrackNames(igv), c("a", "b"))
  expect_identical(zoomIn(igv), "dummy-zoom-in")
  expect_identical(zoomOut(igv), "dummy-zoom-out")
  expect_identical(setTrackHeight(igv, "w", "t", 120), "dummy-height")
  expect_identical(get("height", envir = igv@calls), 120)
  expect_identical(showTrackLabels(igv, "w", TRUE), "dummy-labels")
  expect_identical(saveToSVG(igv), "<svg/>")

  # the default method is untouched for a session
  session <- fake_session()
  getTrackNames(session, "igvShiny_0", requestId = 5)
  expect_equal(last_message(session, "getTrackNames"),
               list(elementID = "igvShiny_0", requestId = 5))
  end_session(session)
})

test_that("the default methods work through a module's session_proxy", {
  module <- function(id) {
    shiny::moduleServer(id, function(input, output, session) {
      getTrackNames(session, session$ns("igvShiny_0"), requestId = 1)
      zoomIn(session, session$ns("igvShiny_0"))
      zoomOut(session, session$ns("igvShiny_0"))
      setTrackHeight(session, session$ns("igvShiny_0"), "t", 90)
      showTrackLabels(session, session$ns("igvShiny_0"), TRUE)
      saveToSVG(session, session$ns("igvShiny_0"))
    })
  }
  shiny::testServer(module, args = list(id = "mod"), {
    expect_s3_class(session, "session_proxy")
    for (f in c("getTrackNames", "zoomIn", "zoomOut", "setTrackHeight",
                "showTrackLabels", "saveToSVG")) {
      defined <- methods::selectMethod(f, class(session))@defined
      expect_identical(as.character(defined), "ANY")
    }
    expect_no_error(getTrackNames(session, session$ns("igvShiny_0")))
    expect_no_error(zoomIn(session, session$ns("igvShiny_0")))
    expect_no_error(zoomOut(session, session$ns("igvShiny_0")))
    expect_no_error(
      setTrackHeight(session, session$ns("igvShiny_0"), "t", 90))
    expect_no_error(showTrackLabels(session, session$ns("igvShiny_0"), FALSE))
    expect_no_error(saveToSVG(session, session$ns("igvShiny_0"),
                              requestId = "s"))
  })
})

test_that("the JS handlers wait for loads, echo requestId, and never throw", {
  skip_if_not(nzchar(Sys.which("node")), "Node.js not available")
  binding <- system.file("htmlwidgets", "igvShiny.js", package = "igvShiny")
  harness <- test_path("helper-js-harness.js")
  out <- system2(Sys.which("node"),
                 args = c(shQuote(harness), shQuote(binding), "m2-methods"),
                 stdout = TRUE)
  res <- jsonlite::fromJSON(paste(out, collapse = "\n"),
                            simplifyVector = FALSE)$m2Methods

  # requests sent before the browser exists are queued, not answered early
  expect_identical(res$beforeReady, 0L)
  expect_identical(lapply(res$earlyReplies, `[[`, "key"),
                   list("trackNamesReply.igv1", "svgReply.igv1"))
  expect_identical(res$earlyReplies[[1]]$value,
                   list(requestId = "names0", trackNames = list()))
  expect_identical(res$earlyReplies[[2]]$value$requestId, 90L)

  # getTrackNames / setTrackHeight / saveToSVG behind a pending load: no
  # reply while it runs, then the reply lists the new track and the height
  # was applied to it
  expect_length(res$duringLoad, 0L)
  # replies come in request order: names 1 and svg 2 before the later
  # load, names 4 after it
  reply_keys <- c("trackNamesReply.igv1", "svgReply.igv1")
  replies <- Filter(function(i) i$key %in% reply_keys, res$afterLoad)
  expect_identical(lapply(replies, function(i) i$value$requestId),
                   list(1L, 2L, 4L))
  # the ideogram (no name) and the ruler ("") are not listed
  names_replies <- Filter(function(i) i$key == "trackNamesReply.igv1",
                          res$afterLoad)
  expect_identical(lapply(names_replies, `[[`, "value"),
                   list(list(requestId = 1L, trackNames = list("genes")),
                        list(requestId = 4L,
                             trackNames = list("genes", "late"))))
  # forced: the track's minHeight (200) would otherwise win over 150
  expect_identical(res$heightsAfterLoad, list(150L))
  svg_reply <- Filter(function(i) i$key == "svgReply.igv1",
                      res$afterLoad)[[1]]$value
  expect_identical(svg_reply, list(requestId = 2L, svg = res$svgString))

  # unknown track name: console warning, no exception, no height change
  expect_false(res$unknownThrew)
  expect_length(res$unknownWarnings, 1L)
  expect_match(res$unknownWarnings[[1]], "no track named 'nope'", fixed = TRUE)
  expect_identical(res$heightsAfterUnknown, list(150L))

  # requestId NULL: the event form on the plain input, no id echoed
  expect_identical(lapply(res$eventForm, `[[`, "key"),
                   list("trackNames.igv1", "svg.igv1"))
  expect_identical(res$eventForm[[1]]$value, list("genes", "late"))
  expect_identical(res$eventForm[[2]]$value, res$svgString)

  # module namespace: plain and module-scoped reply inputs both set
  expect_identical(lapply(res$moduleReplies, `[[`, "key"),
                   list("trackNamesReply.igv1", "mod-trackNamesReply.igv1"))

  # a toSVG failure still answers, with svg null
  expect_identical(res$failedSvg[[1]]$value,
                   list(requestId = 3L, svg = NULL))

  expect_identical(res$zoomCalls, list("in", "out"))
  expect_identical(res$labelStates, list(FALSE, TRUE))
  expect_identical(res$labelControlStates, list(FALSE, TRUE))
  expect_true(res$doShowTrackLabels)

  # Shiny's dispatcher awaits a returned promise: every handler must give
  # it undefined, on every path
  expect_true(res$returnsUndefined)
})
