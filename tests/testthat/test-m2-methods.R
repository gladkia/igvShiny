# The M2 senders (stage 5 and the stage 6a track-click hook) are S4 generics
# on session, like the region and track functions before them, so igvR can
# add methods for its own class. The default "ANY" method sends the message
# a browser-free test can inspect.

test_that("the M2 functions are S4 generics with an ANY method", {
  for (f in c("getTrackNames", "zoomIn", "zoomOut", "setTrackHeight",
              "showTrackLabels", "saveToSVG", "setTrackClickFunction")) {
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
  expect_named(formals(setTrackClickFunction),
               c("session", "id", "javascriptFunction"))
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

  setTrackClickFunction(session, "igvShiny_0",
                        list(arguments = "track, popoverData",
                             body = "return false;"))
  expect_equal(last_message(session, "setTrackClickFunction"),
               list(elementID = "igvShiny_0",
                    arguments = "track, popoverData",
                    body = "return false;"))
  # the list names may come in any order
  setTrackClickFunction(session, "igvShiny_0",
                        list(body = "return true;",
                             arguments = "track, popoverData"))
  expect_equal(last_message(session, "setTrackClickFunction"),
               list(elementID = "igvShiny_0",
                    arguments = "track, popoverData",
                    body = "return true;"))
  # NULL removes the function: nulls on the wire
  setTrackClickFunction(session, "igvShiny_0", NULL)
  expect_equal(last_message(session, "setTrackClickFunction"),
               list(elementID = "igvShiny_0", arguments = NULL, body = NULL))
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

  # missing body
  expect_error(setTrackClickFunction(session, "igvShiny_0",
                                     list(arguments = "track")))
  # an extra name
  expect_error(setTrackClickFunction(session, "igvShiny_0",
                                     list(arguments = "a", body = "b",
                                          extra = "c")))
  # a non-string body
  expect_error(setTrackClickFunction(session, "igvShiny_0",
                                     list(arguments = "a", body = 42)))
  # NA
  expect_error(setTrackClickFunction(session, "igvShiny_0",
                                     list(arguments = "a",
                                          body = NA_character_)))
  expect_error(setTrackClickFunction(session, "igvShiny_0",
                                     list(arguments = NA_character_,
                                          body = "return false;")))
  # an empty body would compile to a silent no-op
  expect_error(setTrackClickFunction(session, "igvShiny_0",
                                     list(arguments = "a", body = "")))
  # an unnamed list
  expect_error(setTrackClickFunction(session, "igvShiny_0",
                                     list("a", "b")))
  # wrong names
  expect_error(setTrackClickFunction(session, "igvShiny_0",
                                     list(args = "a", body = "b")))
  # not a list at all
  expect_error(setTrackClickFunction(session, "igvShiny_0", "return false;"))
  # a missing id
  expect_error(setTrackClickFunction(session,
                                     javascriptFunction = NULL))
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
  methods::setMethod("setTrackClickFunction", "dummyIgvM2",
                     function(session, id, javascriptFunction) "dummy-click",
                     where = globalenv())
  on.exit({
    for (f in c("getTrackNames", "zoomIn", "zoomOut", "setTrackHeight",
                "showTrackLabels", "saveToSVG", "setTrackClickFunction")) {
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
  expect_identical(setTrackClickFunction(igv, "w", NULL), "dummy-click")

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
      setTrackClickFunction(session, session$ns("igvShiny_0"), NULL)
    })
  }
  shiny::testServer(module, args = list(id = "mod"), {
    expect_s3_class(session, "session_proxy")
    for (f in c("getTrackNames", "zoomIn", "zoomOut", "setTrackHeight",
                "showTrackLabels", "saveToSVG", "setTrackClickFunction")) {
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
    expect_no_error(setTrackClickFunction(session, session$ns("igvShiny_0"),
                                          NULL))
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

test_that("the trackclick hook decides the popover and survives a re-render", {
  skip_if_not(nzchar(Sys.which("node")), "Node.js not available")
  binding <- system.file("htmlwidgets", "igvShiny.js", package = "igvShiny")
  harness <- test_path("helper-js-harness.js")
  out <- system2(Sys.which("node"),
                 args = c(shQuote(harness), shQuote(binding), "track-click"),
                 stdout = TRUE)
  res <- jsonlite::fromJSON(paste(out, collapse = "\n"),
                            simplifyVector = FALSE)$trackClick

  # sent before the browser is ready: applied to the container at once
  expect_true(res$storedBeforeReady)
  expect_identical(res$storedAfterReady, "function")
  expect_identical(res$queuedResult, "queued:genes")

  # no function: undefined (default popover), both trackClick inputs set
  expect_identical(res$nullResult, "undefined")
  expect_identical(lapply(res$nullInputs, `[[`, "key"),
                   list("trackClick", "trackClick"))
  expect_identical(res$nullInputs[[1]]$value,
                   list(list(name = "score", value = 42L)))

  # a string return becomes the popover HTML; the inputs still fire
  expect_identical(res$stringResult, "<b>x</b>")
  expect_identical(lapply(res$stringInputs, `[[`, "key"),
                   list("trackClick", "trackClick"))
  # false suppresses the popover
  expect_false(res$falseResult)

  # a function that throws: default popover, one console.error
  expect_identical(res$throwResult, "undefined")
  expect_length(res$throwErrors, 1L)
  expect_match(res$throwErrors[[1]], "trackClick function failed",
               fixed = TRUE)

  # a body with a syntax error: stored null, default popover, one
  # console.error at compile time
  expect_identical(res$syntaxStored, "null")
  expect_identical(res$syntaxResult, "undefined")
  expect_length(res$syntaxErrors, 1L)
  expect_match(res$syntaxErrors[[1]], "setTrackClickFunction", fixed = TRUE)

  # a re-render of the same container keeps the function
  expect_identical(res$rerenderResult, "kept")
  # a NULL message removes it: back to the default popover
  expect_identical(res$removedStored, "null")
  expect_identical(res$removedResult, "undefined")
  # a NULL reset sent between two overlapping re-renders is not dropped
  expect_identical(res$resetAcrossRendersResult, "undefined")
  # a message for a container that does not exist yet still applies
  expect_identical(res$lateResult, "late")
  # sent before the container exists, then a NULL reset: the reset wins
  expect_identical(res$earlyThenResetResult, "undefined")
  # sent before the container exists, then two overlapping renders: kept
  expect_identical(res$earlyTwoRendersResult, "twice")
  # element ids are plain keys: "__proto__" does not break "name"
  expect_identical(res$protoKeyResult, "named")

  # Shiny never gets a promise from the handler
  expect_true(res$returnsUndefined)
})
