# Tabix index for the custom-genome annotation (IGVS-20, GitHub #174).
#
# parseAndValidateGenomeSpec() takes genomeAnnotationIndex; igvShiny() serves
# an indexed annotation through serveLocalFile() (the tracks/ resource path
# ignores Range, and the tabix reader fetches only byte ranges), and the
# widget binding passes indexURL to the gff3 track.

library(testthat)
library(igvShiny)

idx_data_dir <- function() {
  system.file(package = "igvShiny", "extdata")
}

idx_local_opts <- function(with.annotation = TRUE, with.index = TRUE) {
  d <- idx_data_dir()
  anno <- if (!with.annotation) {
    NA
  } else if (with.index) {
    test_path("fixture.gff3.gz")
  } else {
    file.path(d, "ribosomal-RNA-gene.gff3")
  }
  idx <- if (with.index) test_path("fixture.gff3.gz.tbi") else NA
  parseAndValidateGenomeSpec(
    genomeName = "ribo",
    initialLocus = "all",
    stockGenome = FALSE,
    dataMode = "localFiles",
    fasta = file.path(d, "ribosomal-RNA-gene.fasta"),
    fastaIndex = file.path(d, "ribosomal-RNA-gene.fasta.fai"),
    genomeAnnotation = anno,
    genomeAnnotationIndex = idx
  )
}

test_that("genomeAnnotationIndex is validated and returned (#174)", {
  opts <- idx_local_opts()
  expect_true(opts$validated)
  expect_identical(opts$annotationIndex, test_path("fixture.gff3.gz.tbi"))

  # without an index the element is NA, not absent
  opts <- idx_local_opts(with.index = FALSE)
  expect_true(is.na(opts$annotationIndex))

  # stock genomes carry NA
  opts <- parseAndValidateGenomeSpec("hg38", "all")
  expect_true(is.na(opts$annotationIndex))

  # a non-existent index fails the same existence check as the other files
  expect_error({
    parseAndValidateGenomeSpec(
      genomeName = "ribo", initialLocus = "all", stockGenome = FALSE,
      dataMode = "localFiles",
      fasta = file.path(idx_data_dir(), "ribosomal-RNA-gene.fasta"),
      fastaIndex = file.path(idx_data_dir(),
                             "ribosomal-RNA-gene.fasta.fai"),
      genomeAnnotation = file.path(idx_data_dir(),
                                   "ribosomal-RNA-gene.gff3"),
      genomeAnnotationIndex = "/non/existent/genes.gff3.gz.tbi"
    )
  })

  # bad types are rejected by checkmate
  for (bad in list(42, c("a.tbi", "b.tbi"), "")) {
    expect_error(
      parseAndValidateGenomeSpec(
        genomeName = "ribo", initialLocus = "all", stockGenome = FALSE,
        dataMode = "localFiles",
        fasta = file.path(idx_data_dir(), "ribosomal-RNA-gene.fasta"),
        fastaIndex = file.path(idx_data_dir(),
                               "ribosomal-RNA-gene.fasta.fai"),
        genomeAnnotation = test_path("fixture.gff3.gz"),
        genomeAnnotationIndex = bad
      ),
      "Assertion on 'genomeAnnotationIndex' failed",
      info = toString(bad)
    )
  }
})

test_that("an index without genomeAnnotation is an error (#174)", {
  expect_error(idx_local_opts(with.annotation = FALSE),
               "genomeAnnotationIndex requires genomeAnnotation")
})

test_that("http mode checks the annotation index over HEAD (#174)", {
  urls <- c(fasta = "https://example.org/g.fa",
            fastaIndex = "https://example.org/g.fa.fai",
            genomeAnnotation = "https://example.org/g.gff3.gz",
            genomeAnnotationIndex = "https://example.org/g.gff3.gz.tbi")
  fake_head <- function(bad = "", status = 300L) {
    function(url, ...) {
      code <- if (url %in% bad) status else 200L
      structure(list(url = url, status_code = code), class = "response")
    }
  }
  spec <- function() {
    do.call(parseAndValidateGenomeSpec,
            c(list(genomeName = "remote", initialLocus = "all",
                   stockGenome = FALSE, dataMode = "http"),
              as.list(urls)))
  }
  local_mocked_bindings(HEAD = fake_head(), .package = "httr")
  opts <- spec()
  expect_true(opts$validated)
  expect_identical(opts$annotationIndex,
                   urls[["genomeAnnotationIndex"]])
  # the index is checked on its own, like every other resource
  local_mocked_bindings(
    HEAD = fake_head(urls[["genomeAnnotationIndex"]], 404L),
    .package = "httr")
  expect_error(spec())
})

test_that("igvShiny serves an indexed annotation via serveLocalFile (#174)", {
  session <- fake_session()
  session$ns <- function(id) id
  widget <- shiny::withReactiveDomain(session, igvShiny(idx_local_opts()))

  # both files must go through the Range-capable handler: the tabix reader
  # fetches byte ranges only, and tracks/ answers with the whole file
  expect_match(widget$x$annotation, "^session/.*/dataobj/")
  expect_match(widget$x$annotationIndex, "^session/.*/dataobj/")
  expect_match(widget$x$annotation, "fixture\\.gff3\\.gz\\?")
  expect_match(widget$x$annotationIndex, "fixture\\.gff3\\.gz\\.tbi\\?")

  anno <- Filter(function(o) grepl("\\.gff3\\.gz$", o$name),
                 session$registeredDataObjs)[[1]]
  res <- anno$filterFunc(anno$data, list(HTTP_RANGE = "bytes=0-9"))
  expect_equal(res$status, 206L)
  expect_length(res$content, 10L)
})

test_that("igvShiny keeps an unindexed annotation on the tracks path (#174)", {
  session <- fake_session()
  session$ns <- function(id) id
  widget <- shiny::withReactiveDomain(
    session, igvShiny(idx_local_opts(with.index = FALSE)))

  expect_match(widget$x$annotation, "^tracks/")
  expect_true(is.na(widget$x$annotationIndex))
  expect_true(file.exists(file.path(get_tracks_dir(),
                                    basename(widget$x$annotation))))
})

# tracks/ answers a Range request with the whole file, so an index would make
# igv.js read wrong bytes; the bgzipped gff3 fetched whole is still correct
test_that("igvShiny drops the index without a session (#174)", {
  expect_null(shiny::getDefaultReactiveDomain())
  widget <- igvShiny(idx_local_opts())

  expect_match(widget$x$annotation, "^tracks/")
  expect_true(is.na(widget$x$annotationIndex))
  expect_true(file.exists(file.path(get_tracks_dir(),
                                    basename(widget$x$annotation))))
})

test_that("options lists without annotationIndex still work (#174)", {
  opts <- idx_local_opts(with.index = FALSE)
  opts$annotationIndex <- NULL
  session <- fake_session()
  session$ns <- function(id) id
  widget <- shiny::withReactiveDomain(session, igvShiny(opts))
  expect_s3_class(widget, "htmlwidget")
  expect_match(widget$x$annotation, "^tracks/")
  expect_true(is.na(widget$x$annotationIndex))
})

test_that("the annotation track config reaches igv.js with indexURL (#174)", {
  res <- run_js_scenario("annotation-index", "annotationIndex")
  base <- "http://127.0.0.1:1234/"

  # localFiles: both urls built from the app base url, query preserved
  local <- res$localIndexed$tracks[[1]]
  expect_identical(local$url, paste0(base, "tracks/genes.gff3.gz"))
  expect_identical(local$indexURL,
                   paste0(base, "tracks/genes.gff3.gz.tbi"))
  # served urls keep their own query string
  served <- res$localServed$tracks[[1]]
  expect_identical(
    served$indexURL,
    paste0(base, "session/tok/dataobj/genes.gff3.gz.tbi?w=0&nonce=2"))

  # http: urls untouched
  remote <- res$httpIndexed$tracks[[1]]
  expect_identical(remote$url, "https://example.org/genes.gff3.gz")
  expect_identical(remote$indexURL,
                   "https://example.org/genes.gff3.gz.tbi")

  # without an index the config is exactly what it was before #174
  expected.keys <- c("type", "format", "name", "height", "order", "url")
  for (key in c("localPlain", "httpPlain", "localLegacy")) {
    track <- res[[key]]$tracks[[1]]
    expect_identical(names(track), expected.keys, info = key)
  }
})

test_that("the real bundled igv.js reads bgzipped gff3 via tabix (#174)", {
  skip_if_not(nzchar(Sys.which("node")), "Node.js not available")
  lib <- Sys.glob(file.path(system.file("htmlwidgets", "lib",
                                        package = "igvShiny"),
                            "igv-*.min.js"))
  expect_length(lib, 1L)
  helper <- test_path("helper-igv-tabix.js")
  out <- system2(
    Sys.which("node"),
    args = c(shQuote(helper), shQuote(lib),
             shQuote(test_path("fixture.gff3.gz")),
             shQuote(test_path("fixture.gff3.gz.tbi"))),
    stdout = TRUE, stderr = TRUE)
  status <- attr(out, "status")
  if (!is.null(status) && status != 0L) {
    fail(paste(out, collapse = "\n"))
  }
  res <- jsonlite::fromJSON(paste(out, collapse = "\n"),
                            simplifyVector = FALSE)
  expect_true(res$indexed)
  expect_true(res$tabix)
  # the query overlaps geneB only. geneA shares the first BGZF block with
  # the gff3 header the reader always fetches, so it may come along; geneC
  # sits in a block of its own and must NOT be fetched - that is the whole
  # point of the index
  genes <- vapply(res$features, `[[`, character(1), "name")
  expect_true("geneB" %in% genes)
  expect_false("geneC" %in% genes)
  geneB <- res$features[[which(genes == "geneB")]]
  expect_identical(geneB$chr, "chr1")
  expect_equal(geneB$start, 4999)
  expect_equal(geneB$end, 5200)
  # every data-file fetch is a Range request: an index is useless behind a
  # server that answers with the whole file (the tracks/ resource path)
  expect_true(res$allDataRanged)
  expect_gt(res$dataRequests, 0L)
})
