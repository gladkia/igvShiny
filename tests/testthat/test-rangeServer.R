library(testthat)
library(igvShiny)

# a full file is streamed from disk by httpuv, which sets Content-Length;
# a file set as owned would be deleted after the response
expect_full_file <- function(resp, path) {
  expect_equal(resp$status, 200L)
  expect_identical(resp$content, list(file = path, owned = FALSE))
  expect_null(resp$headers[["Content-Length"]])
}

test_that(".serveFileWithHttpRange returns 404 for non-existent files", {
  req <- as.environment(list(REQUEST_METHOD = "GET", PATH_INFO = "/test"))
  resp <- igvShiny:::.serveFileWithHttpRange("/non/existent/file.bin", req)
  expect_equal(resp$status, 404L)
})

test_that(".serveFileWithHttpRange returns 200 for full-file requests", {
  tmp <- tempfile(fileext = ".bin")
  on.exit(unlink(tmp), add = TRUE)
  writeBin(as.raw(0:99), tmp)

  req <- as.environment(list(REQUEST_METHOD = "GET", PATH_INFO = "/test"))
  resp <- igvShiny:::.serveFileWithHttpRange(tmp, req)

  expect_equal(resp$status, 200L)
  expect_equal(resp$headers[["Accept-Ranges"]], "bytes")
  expect_full_file(resp, tmp)
})

test_that(".serveFileWithHttpRange returns 206 with correct byte slices", {
  tmp <- tempfile(fileext = ".bin")
  on.exit(unlink(tmp), add = TRUE)
  writeBin(as.raw(0:255), tmp)

  # Range: bytes=10-20 (11 bytes)
  req <- as.environment(list(
    REQUEST_METHOD = "GET",
    PATH_INFO = "/test",
    HTTP_RANGE = "bytes=10-20"
  ))
  resp <- igvShiny:::.serveFileWithHttpRange(tmp, req)

  expect_equal(resp$status, 206L)
  expect_equal(resp$headers[["Content-Range"]], "bytes 10-20/256")
  expect_equal(resp$headers[["Content-Length"]], "11")
  expect_equal(resp$headers[["Accept-Ranges"]], "bytes")
  expect_equal(as.integer(resp$content), 10:20)

  # Range: open-ended bytes=250-
  req2 <- as.environment(list(
    REQUEST_METHOD = "GET",
    PATH_INFO = "/test",
    HTTP_RANGE = "bytes=250-"
  ))
  resp2 <- igvShiny:::.serveFileWithHttpRange(tmp, req2)

  expect_equal(resp2$status, 206L)
  expect_equal(resp2$headers[["Content-Range"]], "bytes 250-255/256")
  expect_equal(resp2$headers[["Content-Length"]], "6")
  expect_equal(as.integer(resp2$content), 250:255)
})

test_that(".serveFileWithHttpRange returns 416 for unsatisfiable ranges", {
  tmp <- tempfile(fileext = ".bin")
  on.exit(unlink(tmp), add = TRUE)
  writeBin(as.raw(0:49), tmp)

  # Start beyond file size
  req1 <- as.environment(list(
    REQUEST_METHOD = "GET",
    HTTP_RANGE = "bytes=100-200"
  ))
  resp1 <- igvShiny:::.serveFileWithHttpRange(tmp, req1)
  expect_equal(resp1$status, 416L)

  # Suffix 0 is invalid
  req3 <- as.environment(list(
    REQUEST_METHOD = "GET",
    HTTP_RANGE = "bytes=-0"
  ))
  resp3 <- igvShiny:::.serveFileWithHttpRange(tmp, req3)
  expect_equal(resp3$status, 416L)
})

test_that(".serveFileWithHttpRange handles suffix ranges correctly", {
  tmp <- tempfile(fileext = ".bin")
  on.exit(unlink(tmp), add = TRUE)
  writeBin(as.raw(0:99), tmp) # 100 bytes

  # Range: bytes=-10 (last 10 bytes: 90-99)
  req <- as.environment(list(
    REQUEST_METHOD = "GET",
    HTTP_RANGE = "bytes=-10"
  ))
  resp <- igvShiny:::.serveFileWithHttpRange(tmp, req)
  expect_equal(resp$status, 206L)
  expect_equal(resp$headers[["Content-Range"]], "bytes 90-99/100")
  expect_equal(resp$headers[["Content-Length"]], "10")
  expect_equal(as.integer(resp$content), 90:99)

  # Range: bytes=-200 (suffix larger than file -> returns all 100 bytes)
  req2 <- as.environment(list(
    REQUEST_METHOD = "GET",
    HTTP_RANGE = "bytes=-200"
  ))
  resp2 <- igvShiny:::.serveFileWithHttpRange(tmp, req2)
  expect_equal(resp2$status, 206L)
  expect_equal(resp2$headers[["Content-Range"]], "bytes 0-99/100")
  expect_equal(resp2$headers[["Content-Length"]], "100")
  expect_equal(as.integer(resp2$content), 0:99)
})

test_that(".serveFileWithHttpRange ignores multiple or malformed ranges and returns 200", {
  tmp <- tempfile(fileext = ".bin")
  on.exit(unlink(tmp), add = TRUE)
  writeBin(as.raw(0:49), tmp)

  # Multiple ranges (unsupported per RFC 7233 Section 4.3 -> ignore and return 200)
  req_multi <- as.environment(list(
    REQUEST_METHOD = "GET",
    HTTP_RANGE = "bytes=0-10,20-30"
  ))
  resp_multi <- igvShiny:::.serveFileWithHttpRange(tmp, req_multi)
  expect_equal(resp_multi$status, 200L)
  expect_full_file(resp_multi, tmp)

  # Malformed range (ignore and return 200)
  req_malformed <- as.environment(list(
    REQUEST_METHOD = "GET",
    HTTP_RANGE = "bytes=abc-xyz"
  ))
  resp_malformed <- igvShiny:::.serveFileWithHttpRange(tmp, req_malformed)
  expect_equal(resp_malformed$status, 200L)
  expect_full_file(resp_malformed, tmp)
})

test_that(".serveFileWithHttpRange works on real BAM and BAI sample files", {
  bam_file <- system.file(package = "igvShiny", "extdata", "A_2_A24_02_01_01.nanopore.minimap.sorted.bam")
  bai_file <- paste0(bam_file, ".bai")
  skip_if_not(file.exists(bam_file) && file.exists(bai_file))

  # BAM header slice (first 64 KB)
  req_bam <- as.environment(list(
    REQUEST_METHOD = "GET",
    HTTP_RANGE = "bytes=0-65535"
  ))
  resp_bam <- igvShiny:::.serveFileWithHttpRange(bam_file, req_bam)
  expect_equal(resp_bam$status, 206L)
  expect_equal(length(resp_bam$content), 65536L)
  # Verify BGZF / gzip header magic bytes (0x1f, 0x8b)
  expect_equal(resp_bam$content[1], as.raw(0x1f))
  expect_equal(resp_bam$content[2], as.raw(0x8b))

  # BAI header slice (first 4 bytes: BAI\1)
  req_bai <- as.environment(list(
    REQUEST_METHOD = "GET",
    HTTP_RANGE = "bytes=0-3"
  ))
  resp_bai <- igvShiny:::.serveFileWithHttpRange(bai_file, req_bai)
  expect_equal(resp_bai$status, 206L)
  expect_equal(rawToChar(resp_bai$content), "BAI\001")
})

test_that("serveLocalFile registers file with session and returns valid relative URL", {
  tmp <- tempfile(fileext = ".bam")
  on.exit(unlink(tmp), add = TRUE)
  writeBin(as.raw(1:10), tmp)

  session <- fake_session()
  url <- serveLocalFile(session, tmp)

  expect_true(is.character(url))
  expect_match(url, sprintf("^session/%s/dataobj/", session$token))
  expect_match(url, basename(tmp))
  expect_true(length(session$registeredDataObjs) >= 1L)

  # Input validation
  expect_error(serveLocalFile(123, tmp))
  expect_error(serveLocalFile(session, "/non/existent/path.bam"))
})

test_that("loadBamTrackFromLocalFile sends loadBamTrackFromURL custom message", {
  bam_file <- system.file(package = "igvShiny", "extdata", "A_2_A24_02_01_01.nanopore.minimap.sorted.bam")
  bai_file <- paste0(bam_file, ".bai")
  skip_if_not(file.exists(bam_file) && file.exists(bai_file))

  session <- fake_session()

  loadBamTrackFromLocalFile(
    session = session,
    id = "igvTest",
    trackName = "Nanopore Reads",
    bamFile = bam_file,
    indexFile = bai_file,
    displayMode = "SQUISHED"
  )

  msg <- last_message(session, "loadBamTrackFromURL")
  expect_equal(msg$elementID, "igvTest")
  expect_equal(msg$trackName, "Nanopore Reads")
  expect_equal(msg$displayMode, "SQUISHED")
  expect_match(msg$bam, sprintf("^session/%s/dataobj/", session$token))
  expect_match(msg$index, sprintf("^session/%s/dataobj/", session$token))
})

test_that("loadBamTrackFromLocalData delegates character BAM path to loadBamTrackFromLocalFile", {
  bam_file <- system.file(package = "igvShiny", "extdata", "A_2_A24_02_01_01.nanopore.minimap.sorted.bam")
  bai_file <- paste0(bam_file, ".bai")
  skip_if_not(file.exists(bam_file) && file.exists(bai_file))

  session <- fake_session()

  loadBamTrackFromLocalData(
    session = session,
    id = "igvTest",
    trackName = "Nanopore Delegated",
    data = bam_file,
    displayMode = "COLLAPSED"
  )

  msg <- last_message(session, "loadBamTrackFromURL")
  expect_equal(msg$elementID, "igvTest")
  expect_equal(msg$trackName, "Nanopore Delegated")
  expect_equal(msg$displayMode, "COLLAPSED")
  expect_match(msg$bam, sprintf("^session/%s/dataobj/", session$token))
})

test_that("loadCramTrackFromLocalData uses serveLocalFile with Range support", {
  tmp_cram <- tempfile(fileext = ".cram")
  tmp_crai <- tempfile(fileext = ".crai")
  on.exit(unlink(c(tmp_cram, tmp_crai)), add = TRUE)
  writeBin(as.raw(1:10), tmp_cram)
  writeBin(as.raw(1:10), tmp_crai)

  session <- fake_session()

  loadCramTrackFromLocalData(
    session = session,
    id = "igvCram",
    trackName = "Local CRAM",
    cramFile = tmp_cram,
    indexFile = tmp_crai
  )

  msg <- last_message(session, "loadCramTrackFromURL")
  expect_equal(msg$elementID, "igvCram")
  expect_equal(msg$trackName, "Local CRAM")
  expect_match(msg$cram, sprintf("^session/%s/dataobj/", session$token))
  expect_match(msg$index, sprintf("^session/%s/dataobj/", session$token))
})

test_that(".sanitizeTracks normalises 'index' to 'indexURL'", {
  tracks <- list(
    list(
      name = "Test BAM",
      type = "alignment",
      format = "bam",
      url = "http://example.com/test.bam",
      index = "http://example.com/test.bam.bai"
    )
  )

  sanitized <- igvShiny:::.sanitizeTracks(tracks)
  expect_equal(length(sanitized), 1L)
  expect_equal(sanitized[[1]]$url, "http://example.com/test.bam")
  expect_equal(sanitized[[1]]$indexURL, "http://example.com/test.bam.bai")
  expect_null(sanitized[[1]][["index"]])
  expect_false("index" %in% names(sanitized[[1]]))
})

test_that("loadBamTrackFromLocalFile forwards trackHeight and alignment trackConfig (#174)", {
  bam_file <- system.file(package = "igvShiny", "extdata", "A_2_A24_02_01_01.nanopore.minimap.sorted.bam")
  bai_file <- paste0(bam_file, ".bai")
  skip_if_not(file.exists(bam_file) && file.exists(bai_file))

  session <- fake_session()

  # 1. explicit trackHeight argument
  loadBamTrackFromLocalFile(
    session = session,
    id = "igvTest",
    trackName = "Nanopore Height Arg",
    bamFile = bam_file,
    indexFile = bai_file,
    trackHeight = 100
  )
  msg <- last_message(session, "loadBamTrackFromURL")
  expect_equal(msg$height, 100)

  # 2. trackHeight inside trackConfig (aliased to height)
  loadBamTrackFromLocalFile(
    session = session,
    id = "igvTest",
    trackName = "Nanopore Config TrackHeight",
    bamFile = bam_file,
    indexFile = bai_file,
    trackConfig = list(trackHeight = 120)
  )
  msg <- last_message(session, "loadBamTrackFromURL")
  expect_equal(msg$height, 120)

  # 3. trackHeight combined with alignment coverage options
  loadBamTrackFromLocalFile(
    session = session,
    id = "igvTest",
    trackName = "Nanopore Combined",
    bamFile = bam_file,
    indexFile = bai_file,
    trackHeight = 60,
    trackConfig = list(
      coverageTrackHeight = 20,
      showCoverage = TRUE,
      showAlignments = TRUE,
      squishedRowHeight = 4
    )
  )
  msg <- last_message(session, "loadBamTrackFromURL")
  expect_equal(msg$height, 60)
  expect_equal(msg$coverageTrackHeight, 20)
  expect_true(msg$showCoverage)
  expect_true(msg$showAlignments)
  expect_equal(msg$squishedRowHeight, 4)
})

test_that("loadCramTrackFromLocalData forwards trackHeight (#174)", {
  tmp_cram <- tempfile(fileext = ".cram")
  tmp_crai <- tempfile(fileext = ".crai")
  on.exit(unlink(c(tmp_cram, tmp_crai)), add = TRUE)
  writeBin(as.raw(1:10), tmp_cram)
  writeBin(as.raw(1:10), tmp_crai)

  session <- fake_session()

  loadCramTrackFromLocalData(
    session = session,
    id = "igvCram",
    trackName = "Local CRAM",
    cramFile = tmp_cram,
    indexFile = tmp_crai,
    trackHeight = 90
  )

  msg <- last_message(session, "loadCramTrackFromURL")
  expect_equal(msg$height, 90)
})

test_that(
  "alignment loaders preserve positional argument compatibility (#174, #181)",
  {
    bam_file <- system.file(
      package = "igvShiny", "extdata",
      "A_2_A24_02_01_01.nanopore.minimap.sorted.bam"
    )
    bai_file <- paste0(bam_file, ".bai")
    skip_if_not(file.exists(bam_file) && file.exists(bai_file))

    tmp_cram <- tempfile(fileext = ".cram")
    tmp_crai <- tempfile(fileext = ".crai")
    on.exit(unlink(c(tmp_cram, tmp_crai)), add = TRUE)
    writeBin(as.raw(seq_len(10)), tmp_cram)
    writeBin(as.raw(seq_len(10)), tmp_crai)

    session <- fake_session()

    # 1. loadCramTrackFromLocalData:
    # (session, id, trackName, cramFile, indexFile, deleteTracksOfSameName,
    #  trackConfig, validateReference)
    loadCramTrackFromLocalData(
      session, "igv", "cram_pos", tmp_cram, tmp_crai,
      TRUE, list(height = 80), FALSE
    )
    msg <- last_message(session, "loadCramTrackFromURL")
    expect_equal(msg$height, 80)

    # 2. loadCramTrackFromLocalFile alias:
    loadCramTrackFromLocalFile(
      session, "igv", "cram_alias_pos", tmp_cram, tmp_crai,
      TRUE, list(height = 82), FALSE
    )
    msg <- last_message(session, "loadCramTrackFromURL")
    expect_equal(msg$height, 82)

    # 3. loadBamTrackFromLocalFile:
    # (session, id, trackName, bamFile, indexFile, deleteTracksOfSameName,
    #  displayMode, trackConfig, validateReference)
    loadBamTrackFromLocalFile(
      session, "igv", "bam_pos", bam_file, bai_file,
      TRUE, "SQUISHED", list(height = 85), FALSE
    )
    msg <- last_message(session, "loadBamTrackFromURL")
    expect_equal(msg$height, 85)
    expect_equal(msg$displayMode, "SQUISHED")

    # 4. loadBamTrackFromLocalData delegating with file path:
    # (session, id, trackName, data, deleteTracksOfSameName, displayMode,
    #  trackConfig, validateReference)
    loadBamTrackFromLocalData(
      session, "igv", "bam_data_pos", bam_file,
      TRUE, "COLLAPSED", list(height = 95), FALSE
    )
    msg <- last_message(session, "loadBamTrackFromURL")
    expect_equal(msg$height, 95)
    expect_equal(msg$displayMode, "COLLAPSED")

    # 5. loadBamTrackFromURL:
    # (session, id, trackName, bamURL, indexURL, deleteTracksOfSameName,
    #  displayMode, showAllBases, trackConfig)
    loadBamTrackFromURL(
      session, "igv", "bam_url_pos",
      "https://example.com/test.bam", "https://example.com/test.bai",
      TRUE, "EXPANDED", TRUE, list(height = 110)
    )
    msg <- last_message(session, "loadBamTrackFromURL")
    expect_equal(msg$height, 110)
    expect_true(msg$showAllBases)

    # 6. loadCramTrackFromURL:
    # (session, id, trackName, cramURL, indexURL, deleteTracksOfSameName,
    #  trackConfig)
    loadCramTrackFromURL(
      session, "igv", "cram_url_pos",
      "https://example.com/test.cram", "https://example.com/test.crai",
      TRUE, list(height = 115)
    )
    msg <- last_message(session, "loadCramTrackFromURL")
    expect_equal(msg$height, 115)
  }
)

test_that(
  "alignment loaders reject non-finite or invalid trackHeight (#174, #181)",
  {
    bam_file <- system.file(
      package = "igvShiny", "extdata",
      "A_2_A24_02_01_01.nanopore.minimap.sorted.bam"
    )
    bai_file <- paste0(bam_file, ".bai")
    skip_if_not(file.exists(bam_file) && file.exists(bai_file))

    tmp_cram <- tempfile(fileext = ".cram")
    tmp_crai <- tempfile(fileext = ".crai")
    on.exit(unlink(c(tmp_cram, tmp_crai)), add = TRUE)
    writeBin(as.raw(seq_len(10)), tmp_cram)
    writeBin(as.raw(seq_len(10)), tmp_crai)

    session <- fake_session()

    # Inf must be rejected (finite = TRUE)
    expect_error(
      loadBamTrackFromURL(
        session, "igv", "b1",
        "https://example.com/a.bam", "https://example.com/a.bai",
        trackHeight = Inf
      ),
      "finite"
    )
    expect_error(
      loadBamTrackFromLocalFile(
        session, "igv", "b2", bam_file, bai_file,
        trackHeight = Inf
      ),
      "finite"
    )
    expect_error(
      loadBamTrackFromLocalData(
        session, "igv", "b3", bam_file,
        trackHeight = Inf
      ),
      "finite"
    )
    expect_error(
      loadCramTrackFromURL(
        session, "igv", "c1",
        "https://example.com/a.cram", "https://example.com/a.crai",
        trackHeight = Inf
      ),
      "finite"
    )
    expect_error(
      loadCramTrackFromLocalData(
        session, "igv", "c2", tmp_cram, tmp_crai,
        trackHeight = Inf
      ),
      "finite"
    )

    # Non-positive or non-number values must be rejected
    expect_error(
      loadBamTrackFromURL(
        session, "igv", "b4",
        "https://example.com/a.bam", "https://example.com/a.bai",
        trackHeight = 0
      ),
      ">= 1"
    )
    expect_error(
      loadBamTrackFromURL(
        session, "igv", "b5",
        "https://example.com/a.bam", "https://example.com/a.bai",
        trackHeight = -10
      ),
      ">= 1"
    )
    expect_error(
      loadBamTrackFromURL(
        session, "igv", "b6",
        "https://example.com/a.bam", "https://example.com/a.bai",
        trackHeight = "100"
      ),
      "number"
    )
  }
)

test_that("serveLocalFile accepts a module session proxy", {
  tmp <- tempfile(fileext = ".bam")
  writeBin(as.raw(1:10), tmp)
  on.exit(unlink(tmp), add = TRUE)

  shiny::testServer(function(input, output, session) {
    shiny::moduleServer("m", function(input, output, session) {
      expect_s3_class(session, "session_proxy")
      # MockShinySession$registerDataObj returns NULL; the point is the guard
      expect_no_error(serveLocalFile(session, tmp))
    })
  }, {})
})

test_that("loadBamTrackFromLocalFile accepts a module session proxy", {
  bam <- system.file(package = "igvShiny", "extdata", "tumor.bam")
  # MockShinySession$registerDataObj returns NULL, which the URL loader
  # rejects; stub the URL so the loader's own session guard is what's tested
  local_mocked_bindings(serveLocalFile = function(session, path) {
    file.path("session", "x", "dataobj", basename(path))
  })
  shiny::testServer(function(input, output, session) {
    shiny::moduleServer("m", function(input, output, session) {
      expect_s3_class(session, "session_proxy")
      expect_no_error(loadBamTrackFromLocalFile(
        session, session$ns("igv"), "bam", bam,
        validateReference = FALSE
      ))
    })
  }, {})
})

test_that("serveLocalFile leaves the user's RNG stream untouched (igvR#74)", {
  f <- tempfile(fileext = ".bam")
  on.exit(unlink(f), add = TRUE)
  writeBin(as.raw(1:10), f)
  session <- fake_session()
  set.seed(1)
  expected <- runif(3)
  set.seed(1)
  u1 <- serveLocalFile(session, f)
  u2 <- serveLocalFile(session, f)
  expect_identical(runif(3), expected)
  # two registrations of one file still get distinct names
  expect_false(identical(u1, u2))
})

test_that(".serveFileWithHttpRange answers end-before-start with an empty 200", {
  tmp <- tempfile(fileext = ".bin")
  on.exit(unlink(tmp), add = TRUE)
  writeBin(as.raw(0:49), tmp)

  # what igv.js sends for the tail past EOF of a small bam: start beyond
  # the file, end clamped to it
  for (range in c("bytes=30-20", "bytes=76032-49")) {
    req <- as.environment(list(REQUEST_METHOD = "GET", HTTP_RANGE = range))
    resp <- igvShiny:::.serveFileWithHttpRange(tmp, req)
    expect_equal(resp$status, 200L)
    expect_length(resp$content, 0L)
  }
})

test_that(".serveFileWithHttpRange streams a whole-file range from disk", {
  tmp <- tempfile(fileext = ".bin")
  on.exit(unlink(tmp), add = TRUE)
  writeBin(as.raw(0:99), tmp)

  req <- as.environment(list(REQUEST_METHOD = "GET", HTTP_RANGE = "bytes=0-"))
  expect_full_file(igvShiny:::.serveFileWithHttpRange(tmp, req), tmp)
})

test_that(".serveFileWithHttpRange handles files and ranges above 2 GB", {
  # sparse on Linux and macOS; Windows would write 3 GB of zeros
  skip_on_os("windows")
  tmp <- tempfile(fileext = ".bin")
  on.exit(unlink(tmp), add = TRUE)
  file.create(tmp)
  con <- file(tmp, "r+b")
  seek(con, where = 3e9 - 1, origin = "start", rw = "write")
  writeBin(as.raw(7), con)
  close(con)
  expect_equal(file.size(tmp), 3e9)

  # too long for one readBin() call: the whole file, not an error
  for (range in c("bytes=5-", "bytes=0-2999999999", "bytes=-2500000000")) {
    req <- as.environment(list(REQUEST_METHOD = "GET", HTTP_RANGE = range))
    expect_full_file(igvShiny:::.serveFileWithHttpRange(tmp, req), tmp)
  }

  req <- as.environment(list(REQUEST_METHOD = "GET",
                             HTTP_RANGE = "bytes=2999999998-"))
  resp <- igvShiny:::.serveFileWithHttpRange(tmp, req)
  expect_equal(resp$status, 206L)
  expect_equal(resp$headers[["Content-Range"]],
               "bytes 2999999998-2999999999/3000000000")
  expect_equal(resp$content, as.raw(c(0, 7)))
})
