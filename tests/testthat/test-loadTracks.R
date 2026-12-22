library(testthat)
library(igvShiny)

# The track loaders are thin wrappers: they validate and reshape their inputs,
# then hand a payload to igv.js over session$sendCustomMessage(). These tests
# pin down that payload - the R/JS contract is exactly what broke in #36, #105
# and #116, and until now nothing checked it outside a real browser.

ELEMENT_ID <- "igvShiny_0"

bed_tbl <- function() {
  data.frame(
    chr = c("chr1", "chr1", "chr1"),
    start = c(7432, 7561, 7300),
    end = c(7503, 7580, 7350),
    value = c(0.5, 0.9, 0.1),
    stringsAsFactors = FALSE
  )
}

# igv.js sorts an alignment track from this object at load time. Each loader
# builds its own payload, so a dropped trackConfig is a per-loader regression.
sort_by_hp <- function() {
  list(chr = "chr1", position = 155160540, option = "TAG", tag = "HP",
       direction = "ASC")
}

test_that("loadBedTrack sends a bed file path and honours colour and height", {
  session <- fake_session()
  loadBedTrack(session, ELEMENT_ID, "bed", bed_tbl(),
               color = "blue", trackHeight = 77)

  msg <- last_message(session, "loadBedTrackFromFile")
  expect_equal(msg$elementID, ELEMENT_ID)
  expect_equal(msg$trackName, "bed")
  expect_equal(msg$color, "blue")
  expect_equal(msg$trackHeight, 77)
  expect_match(msg$bedFilepath, "^tracks/.*\\.bed$")
  expect_true(file.exists(file.path(get_tracks_dir(), basename(msg$bedFilepath))))
})

test_that("loadBedTrack deletes same-named tracks first, and can be told not to", {
  session <- fake_session()
  loadBedTrack(session, ELEMENT_ID, "bed", bed_tbl())
  expect_length(sent_messages(session, "removeTracksByName"), 1L)

  session <- fake_session()
  loadBedTrack(session, ELEMENT_ID, "bed", bed_tbl(),
               deleteTracksOfSameName = FALSE)
  expect_length(sent_messages(session, "removeTracksByName"), 0L)
})

test_that("loadBedTrack rejects a data.frame without chr/start/end", {
  session <- fake_session()
  tbl <- data.frame(a = "chr1", b = 1, c = 2, stringsAsFactors = FALSE)
  expect_error(loadBedTrack(session, ELEMENT_ID, "bad", tbl),
               "improper columns")
})

test_that("loadBedGraphTrack passes the autoscale settings through", {
  session <- fake_session()
  loadBedGraphTrack(session, ELEMENT_ID, "bedgraph", bed_tbl(),
                    autoscale = FALSE, min = 0, max = 10,
                    autoscaleGroup = 2)

  msg <- last_message(session, "loadBedGraphTrack")
  expect_false(msg$autoscale)
  expect_equal(msg$min, 0)
  expect_equal(msg$max, 10)
  expect_equal(msg$autoscaleGroup, 2)
})

test_that("loadBedGraphTrackFromURL forwards the url and autoscaleGroup (#105)", {
  session <- fake_session()
  url <- "https://example.org/data.bedGraph"
  loadBedGraphTrackFromURL(session, ELEMENT_ID, "remote", url,
                           autoscale = TRUE, autoscaleGroup = 1)

  msg <- last_message(session, "loadBedGraphTrackFromURL")
  expect_equal(msg$url, url)
  expect_true(msg$autoscale)
  expect_equal(msg$autoscaleGroup, 1)
})

test_that("loadSegTrack serialises the table as JSON", {
  session <- fake_session()
  tbl <- data.frame(
    chr = "chr1", start = 100, end = 200, value = 0.3,
    stringsAsFactors = FALSE
  )
  loadSegTrack(session, ELEMENT_ID, "seg", tbl)

  msg <- last_message(session, "loadSegTrack")
  expect_equal(msg$trackName, "seg")
  expect_match(as.character(msg$tbl), "chr1")
})

test_that("loadGwasTrack writes the table and sets the y-axis limits", {
  session <- fake_session()
  f <- system.file(package = "igvShiny", "extdata", "gwas.RData")
  tbl.gwas <- get(load(f))
  loadGwasTrack(session, ELEMENT_ID, "gwas", tbl.gwas, ymin = 1, ymax = 20)

  msg <- last_message(session, "loadGwasTrack")
  expect_match(msg$gwasDataFilepath, "^tracks/.*\\.gwas$")
  expect_equal(msg$min, 1)
  expect_equal(msg$max, 20)
  expect_false(msg$autoscale)
})

test_that("loadGwasTrack carries a column mapping and color table through", {
  session <- fake_session()
  f <- system.file(package = "igvShiny", "extdata", "gwas.RData")
  tbl.gwas <- get(load(f))
  columns <- list(chromosome = 3, position = 4, value = 10)
  colors <- list("19" = "purple", "*" = "gray")
  # the documented way for a loadGwasTrack caller to reach what GWASTrack takes
  # as arguments, so the allowlist and the loader have to agree
  loadGwasTrack(session, ELEMENT_ID, "gwas", tbl.gwas,
                trackConfig = list(columns = columns, colorTable = colors))

  msg <- last_message(session, "loadGwasTrack")
  expect_equal(msg$columns, columns)
  expect_equal(msg$colorTable, colors)
})

test_that("loadBamTrackFromURL sends both the bam and the index url", {
  session <- fake_session()
  loadBamTrackFromURL(session, ELEMENT_ID, "bam",
                      bamURL = "https://example.org/x.bam",
                      indexURL = "https://example.org/x.bam.bai",
                      displayMode = "SQUISHED", showAllBases = TRUE)

  msg <- last_message(session, "loadBamTrackFromURL")
  expect_equal(msg$bam, "https://example.org/x.bam")
  expect_equal(msg$index, "https://example.org/x.bam.bai")
  expect_equal(msg$displayMode, "SQUISHED")
  expect_true(msg$showAllBases)
})

test_that("loadCramTrackFromURL sends both the cram and the index url", {
  session <- fake_session()
  loadCramTrackFromURL(session, ELEMENT_ID, "cram",
                       cramURL = "https://example.org/x.cram",
                       indexURL = "https://example.org/x.cram.crai")

  msg <- last_message(session, "loadCramTrackFromURL")
  expect_equal(msg$cram, "https://example.org/x.cram")
  expect_equal(msg$index, "https://example.org/x.cram.crai")
})

test_that("loadGFF3TrackFromURL forwards the colour mapping", {
  session <- fake_session()
  colorTable <- list(protein_coding = "red", lncRNA = "blue")
  loadGFF3TrackFromURL(session, ELEMENT_ID, "gff3",
                       gff3URL = "https://example.org/x.gff3",
                       indexURL = "https://example.org/x.gff3.tbi",
                       colorTable = colorTable,
                       colorByAttribute = "biotype",
                       displayMode = "EXPANDED",
                       visibilityWindow = 1000000)

  msg <- last_message(session, "loadGFF3TrackFromURL")
  expect_equal(msg$dataURL, "https://example.org/x.gff3")
  expect_equal(msg$indexURL, "https://example.org/x.gff3.tbi")
  expect_equal(msg$colorByAttribute, "biotype")
  expect_equal(msg$colorTable$protein_coding, "red")
  expect_equal(msg$visibilityWindow, 1000000)
})

test_that("loadGFF3TrackFromLocalData writes the file into the tracks dir", {
  session <- fake_session()
  f <- system.file(package = "igvShiny", "extdata", "GRCh38.94.NDUFS2.gff3")
  tbl.gff3 <- read.table(f, sep = "\t", header = FALSE, comment.char = "#",
                         quote = "", nrows = 50, stringsAsFactors = FALSE)
  loadGFF3TrackFromLocalData(session, ELEMENT_ID, "local gff3", tbl.gff3,
                             colorTable = list(exon = "red"),
                             colorByAttribute = "biotype",
                             displayMode = "EXPANDED",
                             visibilityWindow = 5000)

  msg <- last_message(session, "loadGFF3TrackFromLocalData")
  expect_match(msg$filePath, "^tracks/.*\\.gff3$")
  expect_true(file.exists(file.path(get_tracks_dir(), basename(msg$filePath))))
})

test_that("loadVcfTrack writes a vcf and points igv.js at it", {
  skip_if_not_installed("VariantAnnotation")
  session <- fake_session()
  f <- system.file(package = "igvShiny", "extdata", "chr19-cebpaRegion.vcf.gz")
  vcf <- VariantAnnotation::readVcf(f)
  loadVcfTrack(session, ELEMENT_ID, "vcf", vcf)

  msg <- last_message(session, "loadVcfTrack")
  expect_match(msg$vcfDataFilepath, "^tracks/.*\\.vcf$")
})

test_that("loadBamTrackFromLocalData serves the exported bam with Range (#216)", {
  skip_if_not_installed("GenomicAlignments")
  skip_if_not_installed("Rsamtools")
  skip_if_not_installed("rtracklayer")
  session <- fake_session()
  f <- system.file(package = "igvShiny", "extdata", "tumor.bam")
  ga <- GenomicAlignments::readGAlignments(f, use.names = TRUE)
  loadBamTrackFromLocalData(session, ELEMENT_ID, "local bam", ga,
                            trackConfig = list(sort = sort_by_hp()))

  # not tracks/, which answers a range request with the whole file
  expect_length(sent_messages(session, "loadBamTrackFromLocalData"), 0L)
  msg <- last_message(session, "loadBamTrackFromURL")
  expect_match(msg$bam, "^session/.*/dataobj/.*\\.bam")
  expect_match(msg$index, "^session/.*/dataobj/.*\\.bam\\.bai")
  expect_equal(msg$sort, sort_by_hp())
  served <- vapply(session$registeredDataObjs, `[[`, "", "data")
  expect_true(all(file.exists(served)))
  end_session(session)
  expect_false(any(file.exists(served)))
})

test_that("loadCramTrackFromLocalData serves the cram and its index (#102)", {
  session <- fake_session()
  cram <- tempfile(fileext = ".cram")
  writeBin(charToRaw("CRAM"), cram)
  writeBin(charToRaw("CRAI"), paste0(cram, ".crai"))
  loadCramTrackFromLocalData(session, ELEMENT_ID, "local cram", cram,
                             trackConfig = list(sort = sort_by_hp()))

  msg <- last_message(session, "loadCramTrackFromURL")
  expect_match(msg$cram, "^session/.*/dataobj/.*\\.cram")
  expect_match(msg$index, "^session/.*/dataobj/.*\\.crai")
  # Served directly via session$registerDataObj with Range support (no file copy)
  expect_true(any(grepl("\\.cram", names(session$registeredDataObjs))))
  expect_true(any(grepl("\\.crai", names(session$registeredDataObjs))))
  expect_equal(msg$sort, sort_by_hp())
})

test_that("loadCramTrackFromLocalData rejects a file that is not there (#102)", {
  session <- fake_session()
  cram <- tempfile(fileext = ".cram")
  writeBin(charToRaw("CRAM"), cram)

  expect_error(
    loadCramTrackFromLocalData(session, ELEMENT_ID, "gone",
                               tempfile(fileext = ".cram")))
  # a cram without its index is the likelier mistake, and igv.js needs both
  expect_error(
    loadCramTrackFromLocalData(session, ELEMENT_ID, "unindexed", cram))
  expect_length(sent_messages(session, "loadCramTrackFromURL"), 0L)
})

test_that("the alignment loaders pass a sort-by-tag object through (#104)", {
  session <- fake_session()
  loadBamTrackFromURL(session, ELEMENT_ID, "bam",
                      "https://example.org/a.bam", "https://example.org/a.bai",
                      trackConfig = list(sort = sort_by_hp()))
  expect_equal(last_message(session, "loadBamTrackFromURL")$sort, sort_by_hp())

  session <- fake_session()
  loadCramTrackFromURL(session, ELEMENT_ID, "cram",
                       "https://example.org/a.cram",
                       "https://example.org/a.crai",
                       trackConfig = list(sort = sort_by_hp()))
  expect_equal(last_message(session, "loadCramTrackFromURL")$sort, sort_by_hp())
})

test_that("loadSpliceJunctionTrackFromURL sends the url and the junction knobs (#103)", {
  session <- fake_session()
  loadSpliceJunctionTrackFromURL(
    session, ELEMENT_ID, "junctions",
    "https://example.org/sampleA.SJ.out.bed",
    trackHeight = 140,
    trackConfig = list(minUniquelyMappedReads = 2,
                       thicknessBasedOn = "numReads",
                       colorBy = "isAnnotatedJunction",
                       labelWith = "totalReadCount",
                       hideMotifs = list("non-canonical"))
  )

  msg <- last_message(session, "loadSpliceJunctionTrackFromURL")
  expect_equal(msg$elementID, ELEMENT_ID)
  expect_equal(msg$url, "https://example.org/sampleA.SJ.out.bed")
  expect_equal(msg$trackHeight, 140)
  expect_equal(msg$displayMode, "COLLAPSED")
  # an empty indexURL is what tells the JS side to set indexed = false; igv.js
  # otherwise guesses url + ".tbi"
  expect_equal(msg$indexURL, "")
  expect_equal(msg$minUniquelyMappedReads, 2)
  expect_equal(msg$thicknessBasedOn, "numReads")
  expect_equal(msg$colorBy, "isAnnotatedJunction")
  expect_equal(msg$labelWith, "totalReadCount")
  expect_equal(msg$hideMotifs, list("non-canonical"))
})

test_that("loadSpliceJunctionTrackFromURL carries a tabix index when given one", {
  session <- fake_session()
  loadSpliceJunctionTrackFromURL(
    session, ELEMENT_ID, "junctions",
    "https://example.org/sampleA.SJ.out.bed.gz",
    indexURL = "https://example.org/sampleA.SJ.out.bed.gz.tbi",
    deleteTracksOfSameName = FALSE
  )

  msg <- last_message(session, "loadSpliceJunctionTrackFromURL")
  expect_equal(msg$indexURL, "https://example.org/sampleA.SJ.out.bed.gz.tbi")
  expect_length(sent_messages(session, "removeTracksByName"), 0L)
})

test_that("loadSpliceJunctionTrackFromURL treats an unusable indexURL as no index", {
  # NULL survives list() and reaches the browser as JSON null, where the
  # handler's message.indexURL.length throws and the track silently never
  # loads. Normalising in R keeps that off the wire.
  session <- fake_session()
  loadSpliceJunctionTrackFromURL(session, ELEMENT_ID, "j",
                                 "https://example.org/a.bed", indexURL = NULL)
  expect_equal(last_message(session, "loadSpliceJunctionTrackFromURL")$indexURL, "")

  session <- fake_session()
  expect_warning(
    loadSpliceJunctionTrackFromURL(session, ELEMENT_ID, "j",
                                   "https://example.org/a.bed",
                                   indexURL = c("a.tbi", "b.tbi")),
    "single character string"
  )
  expect_equal(last_message(session, "loadSpliceJunctionTrackFromURL")$indexURL, "")

  session <- fake_session()
  expect_warning(
    loadSpliceJunctionTrackFromURL(session, ELEMENT_ID, "j",
                                   "https://example.org/a.bed", indexURL = NA),
    "single character string"
  )
  expect_equal(last_message(session, "loadSpliceJunctionTrackFromURL")$indexURL, "")
})

test_that("the label options from the bundled example are not igv.js 3.x options", {
  # spliceJunctionTrack.html still sets labelUniqueReadCount and friends; the
  # library dropped them for labelWith/labelWithInParen, so allowlisting them
  # would have promised users something that draws nothing
  session <- fake_session()
  expect_warning(
    loadSpliceJunctionTrackFromURL(
      session, ELEMENT_ID, "junctions", "https://example.org/a.bed",
      trackConfig = list(labelUniqueReadCount = TRUE)
    ),
    "invalid or unsupported"
  )
  expect_null(last_message(session, "loadSpliceJunctionTrackFromURL")$labelUniqueReadCount)
})

junction_tbl <- function() {
  data.frame(
    chrom = c("U13369.1", "U13369.1"),
    start = c(7276, 7276),
    end = c(8225, 9540),
    motif = c("GT/AG", "CT/AC"),
    uniquely_mapped = c(117, 3),
    multi_mapped = c(6, 9),
    maximum_spliced_alignment_overhang = c(37, 12),
    annotated_junction = c(TRUE, FALSE),
    strand = c("+", "-"),
    stringsAsFactors = FALSE
  )
}

read_staged_bed <- function(msg) {
  path <- file.path(get_tracks_dir(), basename(msg$url))
  expect_true(file.exists(path))
  read.table(path, sep = "\t", header = FALSE, quote = "",
             stringsAsFactors = FALSE)
}

test_that("loadSpliceJunctionTrackFromLocalData serves a bed through the url handler (#103)", {
  session <- fake_session()
  loadSpliceJunctionTrackFromLocalData(session, ELEMENT_ID, "junctions",
                                       junction_tbl(), trackHeight = 140)

  msg <- last_message(session, "loadSpliceJunctionTrackFromURL")
  expect_equal(msg$elementID, ELEMENT_ID)
  expect_equal(msg$trackName, "junctions")
  expect_match(msg$url, "^tracks/.*\\.bed$")
  expect_equal(msg$indexURL, "")
  expect_equal(msg$trackHeight, 140)

  bed <- read_staged_bed(msg)
  expect_equal(NROW(bed), 2L)
  expect_equal(bed[[1]], c("U13369.1", "U13369.1"))
  expect_equal(bed[[2]], c(7276, 7276))
  expect_equal(bed[[6]], c("+", "-"))
})

test_that("the junction attributes reach the bed name column igv.js parses (#103)", {
  session <- fake_session()
  loadSpliceJunctionTrackFromLocalData(session, ELEMENT_ID, "j",
                                       junction_tbl())
  bed <- read_staged_bed(last_message(session, "loadSpliceJunctionTrackFromURL"))

  expect_equal(
    bed[[4]][1],
    paste0("motif=GT/AG;uniquely_mapped=117;multi_mapped=6;",
           "maximum_spliced_alignment_overhang=37;annotated_junction=true")
  )
  # igv.js compares annotated_junction against "true"/"false"; R's own TRUE
  # would match neither and both hide options would let the junction through
  expect_match(bed[[4]][2], "annotated_junction=false", fixed = TRUE)
  # score stands in for the uniquely mapped count, which is what sizes the arcs
  expect_equal(bed[[5]], c(117, 3))
})

test_that("a single junction attribute still parses as an attribute (#103)", {
  # the bed decoder reads column 4 as attributes only when it holds both "="
  # and ";", so one pair on its own would arrive as a plain label
  session <- fake_session()
  tbl <- junction_tbl()[, c("chrom", "start", "end", "motif")]
  loadSpliceJunctionTrackFromLocalData(session, ELEMENT_ID, "j", tbl)
  bed <- read_staged_bed(last_message(session, "loadSpliceJunctionTrackFromURL"))

  expect_equal(bed[[4]], c("motif=GT/AG;", "motif=CT/AC;"))
  expect_equal(bed[[5]], c(1000, 1000))
  expect_equal(bed[[6]], c(".", "."))
})

test_that("a packed name column is written through untouched (#103)", {
  session <- fake_session()
  tbl <- data.frame(chrom = "chr1", start = 100, end = 200,
                    name = "motif=GT/AG;uniquely_mapped=9", score = 9,
                    stringsAsFactors = FALSE)
  loadSpliceJunctionTrackFromLocalData(session, ELEMENT_ID, "j", tbl)
  bed <- read_staged_bed(last_message(session, "loadSpliceJunctionTrackFromURL"))

  expect_equal(bed[[4]], "motif=GT/AG;uniquely_mapped=9")
  expect_equal(bed[[5]], 9)
})

test_that("loadSpliceJunctionTrackFromLocalData rejects a table without chrom/start/end", {
  session <- fake_session()
  tbl <- data.frame(a = "chr1", b = 1, c = 2, stringsAsFactors = FALSE)
  expect_error(loadSpliceJunctionTrackFromLocalData(session, ELEMENT_ID, "j", tbl),
               "improper columns")
})

test_that("the navigation and removal helpers send their own messages", {
  session <- fake_session()
  showGenomicRegion(session, ELEMENT_ID, "chr1:1-1000")
  expect_equal(last_message(session, "showGenomicRegion")$region, "chr1:1-1000")

  getGenomicRegion(session, ELEMENT_ID)
  expect_equal(last_message(session, "getGenomicRegion")$elementID, ELEMENT_ID)

  removeTracksByName(session, ELEMENT_ID, c("a", "b"))
  expect_equal(last_message(session, "removeTracksByName")$trackNames, c("a", "b"))

  removeUserAddedTracks(session, ELEMENT_ID)
  expect_gt(length(sent_messages(session, "removeTracksByName")), 1L)
})

test_that("seg and gwas loaders reject bad input before removing a track", {
  session <- fake_session()
  id <- "igvShiny_0"
  expect_error(loadSegTrack(session, id, "seg", "not a table"),
               "data.frame")
  expect_error(loadGwasTrack(session, id, "gwas", list(chr = "chr1")),
               "data.frame")
  # nothing reached the browser, so a track of the same name is still there
  expect_length(sent_messages(session), 0L)
  expect_false(any(c("seg", "gwas") %in% igvShiny:::state[["userAddedTracks"]]))
  end_session(session)
})

# every loader builds and validates its payload before removing the track it
# replaces, so bad input leaves the old track in place
expect_no_removal <- function(expr) {
  session <- fake_session()
  on.exit(end_session(session))
  expect_error(expr(session, "igvShiny_0"))
  expect_length(sent_messages(session, "removeTracksByName"), 0L)
}

test_that("annotation and quantitative loaders reject before removing", {
  bad <- data.frame(a = "x", stringsAsFactors = FALSE)
  expect_no_removal(function(s, id) {
    loadBedTrack(s, id, "t", bad)
  })
  expect_no_removal(function(s, id) {
    loadBedGraphTrack(s, id, "t", bad, autoscale = TRUE)
  })
  expect_no_removal(function(s, id) {
    loadBedGraphTrackFromURL(s, id, "t", url = 1)
  })
})

test_that("vcf loader rejects before removing", {
  skip_if_not_installed("VariantAnnotation")
  expect_no_removal(function(s, id) {
    loadVcfTrack(s, id, "t", vcfData = "not-a-vcf",
                 validateReference = FALSE)
  })
})

test_that("alignment loaders reject before removing", {
  expect_no_removal(function(s, id) {
    loadBamTrackFromURL(s, id, "t", 1, 2)
  })
  expect_no_removal(function(s, id) {
    loadCramTrackFromURL(s, id, "t", 1, 2)
  })
  expect_no_removal(function(s, id) {
    loadCramTrackFromLocalData(s, id, "t", tempfile(fileext = ".cram"),
                               validateReference = FALSE)
  })
  skip_if_not_installed("rtracklayer")
  skip_if_not_installed("Rsamtools")
  expect_no_removal(function(s, id) {
    loadBamTrackFromLocalData(s, id, "t", "not-alignments",
                              validateReference = FALSE)
  })
  expect_no_removal(function(s, id) {
    loadBamTrackFromLocalFile(s, id, "t", tempfile(fileext = ".bam"),
                              validateReference = FALSE)
  })
})

test_that("gff3 and splice junction loaders reject before removing", {
  expect_no_removal(function(s, id) {
    loadGFF3TrackFromURL(s, id, "t", 1, "x.tbi", colorTable = list(),
                         colorByAttribute = "biotype")
  })
  expect_no_removal(function(s, id) {
    loadGFF3TrackFromLocalData(s, id, "t", "not a table", colorTable = list(),
                               colorByAttribute = "biotype")
  })
  bad <- data.frame(a = "chr1", b = 1, c = 2, stringsAsFactors = FALSE)
  expect_no_removal(function(s, id) {
    loadSpliceJunctionTrackFromLocalData(s, id, "t", bad)
  })
  expect_no_removal(function(s, id) {
    loadSpliceJunctionTrackFromURL(s, id, "t", url = 1)
  })
})

test_that("loadTrack builds the payload before removing", {
  # no Track that passes validity makes its builder fail, so fail it here
  local_mocked_bindings(.trackPayload = function(...) {
    stop("bad payload")
  }, .package = "igvShiny")
  track <- DataFrameAnnotationTrack("t", data.frame(
    chrom = "chr1", start = 1, end = 2, stringsAsFactors = FALSE))
  expect_no_removal(function(s, id) {
    loadTrack(s, id, track, validateReference = FALSE)
  })
})

test_that("loadSpliceJunctionTrackFromAlignments names the alignment track (#149)", {
  session <- fake_session()
  loadSpliceJunctionTrackFromAlignments(
    session, ELEMENT_ID, "junctions", "bam",
    trackConfig = list(minUniquelyMappedReads = 2, labelWith = "uniqueReadCount")
  )
  msg <- last_message(session, "loadSpliceJunctionTrackFromAlignments")
  expect_equal(msg$elementID, ELEMENT_ID)
  expect_equal(msg$trackName, "junctions")
  expect_equal(msg$alignmentTrackName, "bam")
  expect_equal(msg$uniqueMappingQuality, 10)
  expect_equal(msg$displayMode, "COLLAPSED")
  expect_equal(msg$minUniquelyMappedReads, 2)
  expect_equal(msg$labelWith, "uniqueReadCount")
})

test_that("loadSpliceJunctionTrackFromAlignments rejects bad arguments (#149)", {
  session <- fake_session()
  expect_error(loadSpliceJunctionTrackFromAlignments(session, ELEMENT_ID, "j", ""))
  expect_error(loadSpliceJunctionTrackFromAlignments(session, ELEMENT_ID, "j", "bam",
                                                     uniqueMappingQuality = 300))
  expect_error(loadSpliceJunctionTrackFromAlignments(session, ELEMENT_ID, "j", "bam",
                                                     displayMode = "FULL"))
  expect_length(sent_messages(session, "loadSpliceJunctionTrackFromAlignments"), 0L)
})

test_that("junctions are counted from the loaded alignments and follow reloads (#149)", {
  skip_if_not(nzchar(Sys.which("node")), "Node.js not available")
  binding <- system.file("htmlwidgets", "igvShiny.js", package = "igvShiny")
  harness <- test_path("helper-js-harness.js")
  out <- system2(Sys.which("node"),
                 args = c(shQuote(harness), shQuote(binding),
                          "junctions-from-alignments"),
                 stdout = TRUE)
  res <- jsonlite::fromJSON(paste(out, collapse = "\n"),
                            simplifyVector = FALSE)$junctions
  cfg <- res$initial[[1]]
  expect_identical(cfg$type, "junction")
  expect_identical(cfg$visibilityWindow, -1L)
  expect_false(any(c("alignmentTrackName", "uniqueMappingQuality",
                     "elementID") %in% names(cfg)))
  expect_identical(cfg$minUniquelyMappedReads, 2L)
  counts <- vapply(cfg$features, function(f) {
    paste(f$start, f$end, f$strand, f$attributes$uniquely_mapped,
          f$attributes$multi_mapped)
  }, "")
  # MAPQ 0 and 255 count as multi-mapped, the D gap is no junction, the
  # strand is the XS tag or ".", a read seen by two viewports counts once,
  # records sharing name and start on another chromosome or with another
  # CIGAR both count, two alike records in one viewport (read groups) both
  # count, a pair counts through its two mates, and alike reads of two read
  # groups held by different viewports both count, also when a name or a
  # read group holds what a delimited key would use as a separator
  expect_identical(counts, c("1000 1500 . 5 0", "2000 2300 . 3 2",
                             "3000 3100 - 1 0", "1000 1500 . 1 0",
                             "1000 1400 . 1 0", "7060 7160 . 2 0",
                             "6060 6110 . 1 0", "6460 6510 . 1 0",
                             "8060 8160 . 2 0", "9060 9160 . 2 0"))
  chroms <- vapply(cfg$features, function(f) f$chr, "")
  expect_identical(chroms[4], "other")
  # another track's load is ignored; the alignment track's recounts
  expect_identical(res$updatesAfterOther, 0L)
  expect_identical(res$afterRefresh, list("1000-1500", "8060-8160", "9060-9160"))
  # past the source's visibility window nothing is counted, one locus back
  # in range counts again, and a removed source leaves no junctions
  expect_length(res$zoomedOut, 0L)
  expect_identical(res$oneLocus, list("1000-1500", "8060-8160", "9060-9160"))
  expect_length(res$sourceRemoved, 0L)
  # removing the junction track detaches all three listeners, after the
  # dispatch so later trackremoved observers still run
  expect_identical(res$offsDuringDispatch, 0L)
  expect_identical(res$offs, list("featuresloaded", "locuschange", "trackremoved"))
  # a source gone while the junction track loaded leaves no arcs, and a
  # junction track removed while loading gets no listeners
  gone <- res$sourceGoneWhileLoading
  expect_gt(gone$initial, 0L)
  expect_identical(gone$updates, 1L)
  expect_identical(gone$features, 0L)
  expect_identical(gone$config, 0L)
  expect_identical(res$listenersForGone, 0L)
  expect_identical(res$updatesAfterRemoval, 0L)
  # the track config follows the recount, so a saved session has the arcs shown
  expect_identical(res$sessionFeatures, 0L)
  # an unknown alignment track loads nothing and says so
  expect_identical(res$configsAfterMissing, 2L)
  expect_true(res$missingWarned)
})

test_that("junction counts follow the MAPQ threshold and report the overhang (#149)", {
  skip_if_not(nzchar(Sys.which("node")), "Node.js not available")
  binding <- system.file("htmlwidgets", "igvShiny.js", package = "igvShiny")
  harness <- test_path("helper-js-harness.js")
  out <- system2(Sys.which("node"),
                 args = c(shQuote(harness), shQuote(binding), "junction-threshold"),
                 stdout = TRUE)
  res <- jsonlite::fromJSON(paste(out, collapse = "\n"))$junctionThreshold
  # columns: start end uniquely_mapped multi_mapped overhang. MAPQ 10 is
  # unique at threshold 10 and 9 is not; at threshold 30 only MAPQ 30 is.
  # The overhang is the largest shorter flank; a soft clip is no flank
  expect_identical(res[1, ], c("1000 1100 2 1 60", "2000 2100 2 0 30",
                               "3000 3100 1 0 30", "4000 4100 1 0 0"))
  expect_identical(res[2, ], c("1000 1100 1 2 60", "2000 2100 2 0 30",
                               "3000 3100 1 0 30", "4000 4100 1 0 0"))
})

test_that("a junction track cannot take its alignment track's name (#149)", {
  session <- fake_session()
  expect_error(loadSpliceJunctionTrackFromAlignments(session, ELEMENT_ID, "bam", "bam"),
               "must differ")
  # rejected before removeTracksByName could delete the source
  expect_length(sent_messages(session), 0L)
})

# igv.js splits bed lines at any whitespace unless told otherwise
# (config.delimiter || /\s+/ in igv-3.8.4.min.js), so a name with spaces
# loses its tail and score/strand shift into the wrong columns
test_that("the bed handler decodes names with spaces whole (real igv.js)", {
  res <- run_js_scenario("bed-delimiter", "bedDelimiter")
  expect_identical(res$configs[[1]]$delimiter, "\t")
  feat <- res$bedFeatures[[1]]
  expect_identical(feat$name, "gene A")
  expect_identical(feat$score, 500L)
  expect_identical(feat$strand, "+")
  expect_identical(feat$start, 100L)
  expect_identical(feat$end, 200L)
})

test_that("local junction beds keep spaced names; user urls stay flexible", {
  res <- run_js_scenario("bed-delimiter", "bedDelimiter")
  expect_identical(res$configs[[2]]$delimiter, "\t")
  feat <- res$junctionLocalFeatures[[1]]
  # .labelPlainJunctions() writes this form; the renderer needs attributes
  expect_identical(feat$attributes, list(label = "50% a=b; one"))
  expect_identical(res$junctionLocalFeatures[[2]]$attributes$label, "_")
  expect_identical(feat$score, 12L)
  expect_identical(feat$strand, "-")
  # a user-supplied url may be space-separated: no delimiter is forced
  expect_null(res$configs[[3]]$delimiter)
  feat <- res$junctionRemoteSpaceFeatures[[1]]
  expect_identical(feat$name, "juncRemote")
  expect_identical(feat$score, 12L)
  expect_identical(feat$strand, "-")
})

test_that("local junction loader sends a tab delimiter, url loader none", {
  session <- fake_session()
  tbl <- junction_tbl()
  tbl$name <- c("junction one", "junction two")
  loadSpliceJunctionTrackFromLocalData(session, ELEMENT_ID, "j", tbl)
  msg <- last_message(session, "loadSpliceJunctionTrackFromURL")
  expect_identical(msg$delimiter, "\t")
  # the written file keeps the spaced name whole in its tab-separated column
  bed <- read_staged_bed(msg)
  expect_identical(bed[[4]], c("label=junction one;", "label=junction two;"))

  loadSpliceJunctionTrackFromURL(session, ELEMENT_ID, "ju",
                                 "https://example.org/a.bed")
  msg <- last_message(session, "loadSpliceJunctionTrackFromURL")
  expect_null(msg$delimiter)
  end_session(session)
})

test_that("plain junction names become labels, packed ones stay", {
  packed <- "motif=GT/AG;uniquely_mapped=7"
  expect_identical(
    igvShiny:::.labelPlainJunctions(c(packed, "j1", NA, ".",
                                      "", "a;b", "a=b", "9%")),
    c(packed, "label=j1;", "label=_;", "label=_;", "label=_;",
      "label=a%3Bb;", "label=a%3Db;", "label=9%25;")
  )
  # a table with coordinates only: the renderer fails on a bare "."
  session <- fake_session()
  loadSpliceJunctionTrackFromLocalData(
    session, ELEMENT_ID, "bare",
    data.frame(chrom = "chr1", start = 100, end = 200)
  )
  msg <- last_message(session, "loadSpliceJunctionTrackFromURL")
  expect_identical(read_staged_bed(msg)[[4]], "label=_;")
  end_session(session)
})

# IGVS-58: a tab in a name shifted score and strand a column right, a
# newline split one record in two; the real bundled igv.js parser must see
# one feature per row with score and strand from the right columns
test_that("bed names with tab or newline stay one feature (real igv.js)", {
  skip_if_not(nzchar(Sys.which("node")), "Node.js not available")
  tbl <- data.frame(
    chrom = rep("chr1", 4),
    start = c(100, 300, 500, 700),
    end = c(200, 400, 600, 800),
    name = c("a\tb", "c\nd", "e\rf", "plain"),
    score = c(500, 400, 300, 200),
    strand = c("+", "-", "+", "-"),
    stringsAsFactors = FALSE
  )
  path <- tempfile(fileext = ".bed")
  on.exit(unlink(path))
  payload <- igvShiny:::.bedTrackPayload("bed", tbl, path)
  # the caller's data.frame must come back untouched
  expect_identical(tbl$name, c("a\tb", "c\nd", "e\rf", "plain"))

  binding <- system.file("htmlwidgets", "igvShiny.js", package = "igvShiny")
  out <- system2(Sys.which("node"),
                 args = c(shQuote(test_path("helper-js-harness.js")),
                          shQuote(binding), "bed-delimiter", shQuote(path)),
                 stdout = TRUE, stderr = TRUE)
  status <- attr(out, "status")
  if (!is.null(status) && status != 0L) {
    fail(paste(c("harness failed:", out), collapse = "\n"))
  }
  res <- jsonlite::fromJSON(paste(out, collapse = "\n"),
                            simplifyVector = FALSE)$bedDelimiter
  feat <- res$bedHostileFeatures
  expect_length(feat, NROW(tbl))
  expect_identical(vapply(feat, function(f) f$name, character(1)),
                   c("a b", "c d", "e f", "plain"))
  expect_identical(vapply(feat, function(f) f$score, numeric(1)),
                   c(500, 400, 300, 200))
  expect_identical(vapply(feat, function(f) f$strand, character(1)),
                   c("+", "-", "+", "-"))
})

# IGVS-37: write.table's default na = "NA" put the text NA in the score and
# name columns. igv.js stops reading a bed line at a non-numeric score, so
# strand and the BED12 blocks were lost; a missing name was labelled "NA".
# The writer sends "." instead, which the parser reads as score 0 and an
# empty name. Decoded with the real bundled parser, as above.
decode_written_bed <- function(path) {
  binding <- system.file("htmlwidgets", "igvShiny.js", package = "igvShiny")
  out <- system2(Sys.which("node"),
                 args = c(shQuote(test_path("helper-js-harness.js")),
                          shQuote(binding), "bed-delimiter", shQuote(path)),
                 stdout = TRUE, stderr = TRUE)
  status <- attr(out, "status")
  if (!is.null(status) && status != 0L) {
    fail(paste(c("harness failed:", out), collapse = "\n"))
  }
  jsonlite::fromJSON(paste(out, collapse = "\n"),
                     simplifyVector = FALSE)$bedDelimiter$bedHostileFeatures
}

test_that("a bed feature with NA score keeps strand and exons (real igv.js)", {
  skip_if_not(nzchar(Sys.which("node")), "Node.js not available")
  tbl <- data.frame(
    chr = "chr1", start = 100, end = 400, name = "tx",
    score = NA_real_, strand = "+", thickStart = 100, thickEnd = 400,
    itemRgb = "0", blockCount = 2L, blockSizes = "50,60",
    blockStarts = "0,240", stringsAsFactors = FALSE
  )
  path <- tempfile(fileext = ".bed")
  on.exit(unlink(path))
  igvShiny:::.bedTrackPayload("bed", tbl, path)
  feat <- decode_written_bed(path)[[1]]
  expect_identical(feat$score, 0L)
  expect_identical(feat$strand, "+")
  expect_length(feat$exons, 2L)
  expect_identical(feat$exons[[1]]$start, 100L)
  expect_identical(feat$exons[[2]]$start, 340L)
})

test_that("a bed feature with NA name decodes with an empty name", {
  skip_if_not(nzchar(Sys.which("node")), "Node.js not available")
  tbl <- data.frame(
    chr = "chr1", start = 100, end = 200, name = NA_character_,
    score = 5, strand = "-", stringsAsFactors = FALSE
  )
  path <- tempfile(fileext = ".bed")
  on.exit(unlink(path))
  igvShiny:::.bedTrackPayload("bed", tbl, path)
  feat <- decode_written_bed(path)[[1]]
  expect_identical(feat$name, "")
  expect_identical(feat$score, 5L)
  expect_identical(feat$strand, "-")
})

test_that("loadBedTrack sends a feature with NA name and score whole", {
  skip_if_not(nzchar(Sys.which("node")), "Node.js not available")
  session <- fake_session()
  tbl <- data.frame(
    chrom = "chr1", start = 100, end = 200, name = NA_character_,
    score = NA_real_, strand = "+", stringsAsFactors = FALSE
  )
  loadBedTrack(session, ELEMENT_ID, "na", tbl, validateReference = FALSE)
  msg <- last_message(session, "loadBedTrackFromFile")
  path <- file.path(get_tracks_dir(), basename(msg$bedFilepath))
  feat <- decode_written_bed(path)[[1]]
  expect_identical(feat$name, "")
  expect_identical(feat$score, 0L)
  expect_identical(feat$strand, "+")
  end_session(session)
})

# IGVS-37: NA in the other text tracks. Each file is decoded with the parser
# igv.js uses for its format; "visible" counts what the igv.js feature index
# hands to the renderer, which is where a NaN coordinate loses its neighbours.
decode_written_track <- function(path, config) {
  skip_if_not(nzchar(Sys.which("node")), "Node.js not available")
  igv <- system.file("htmlwidgets", "lib", "igv-3.8.4.min.js",
                     package = "igvShiny")
  config_json <- as.character(jsonlite::toJSON(config, auto_unbox = TRUE))
  # through a file: on Windows system2(stdout = TRUE) breaks a long line
  json <- tempfile(fileext = ".json")
  on.exit(unlink(json))
  status <- system2(Sys.which("node"),
                    args = shQuote(c(test_path("helper-igv-decode.js"), igv,
                                     config_json, path)),
                    stdout = json)
  expect_identical(status, 0L)
  jsonlite::fromJSON(json, simplifyVector = FALSE)
}

gwas_tbl <- function(n = 200) {
  data.frame(SNP = paste0("rs", seq_len(n)), CHR = "chr1",
             BP = 1000 + 10 * seq_len(n), P = 1e-5)
}

test_that("a gwas row without a position hides no other row (real igv.js)", {
  tbl <- gwas_tbl()
  tbl$BP[50] <- NA
  tbl$P[60] <- NA
  path <- tempfile(fileext = ".gwas")
  on.exit(unlink(path))

  igvShiny:::.gwasTrackPayload("g", tbl, path)
  res <- decode_written_track(path, list(format = "gwas"))
  expect_length(res$features, 199L)
  expect_identical(res$visible, 199L)
  # NaN (null in JSON), which igv.js skips; 0 would break autoscaling
  expect_null(res$features[[59]]$value)

  # unrecognized headers, located by the columns option
  names(tbl) <- c("a", "b", "c", "d")
  tbl <- tbl[c("a", "d", "b", "c")]
  columns <- list(chromosome = 3, position = 4, value = 2)
  igvShiny:::.gwasTrackPayload("g", tbl, path,
                               trackConfig = list(columns = columns))
  res <- decode_written_track(path, list(format = "gwas", columns = columns))
  expect_identical(res$visible, 199L)
})

test_that("GWASTrack leaves out a row without a position", {
  tbl <- gwas_tbl()
  tbl$BP[50] <- NA
  track <- GWASTrack("g", tbl, chrom.col = 2, pos.col = 3, pval.col = 4)
  path <- file.path(get_tracks_dir(), basename(getUrl(track)))
  on.exit(unlink(path))
  res <- decode_written_track(path, list(format = "gwas"))
  expect_identical(res$visible, 199L)
})

test_that("gwas position column is found the way igv.js finds it", {
  find <- igvShiny:::.gwasPositionColumn
  expect_identical(find(gwas_tbl()), 3L)
  expect_identical(find(data.frame(CHR_POS = 1, x = 1, Pos = 1)), 3L)
  expect_identical(find(data.frame(bp = 1, x = 1, y = 1)), 1L)
  expect_identical(find(data.frame(x = 1, y = 1, z = 1, w = 1)), 3L)
  expect_identical(find(gwas_tbl(), list(position = 2)), 2L)
})

test_that("gff3 NA reads as a missing value and hides no row (real igv.js)", {
  n <- 200
  tbl <- data.frame(
    seqid = "chr1", source = "s", type = "region",
    start = 1000 + 10 * seq_len(n), end = 1005 + 10 * seq_len(n),
    score = NA_real_, strand = NA_character_, phase = NA_integer_,
    attributes = paste0("ID=r", seq_len(n))
  )
  tbl$end[50] <- NA
  tbl$start[70] <- NA
  path <- tempfile(fileext = ".gff3")
  on.exit(unlink(path))
  igvShiny:::.gff3TrackPayload("a", tbl, path, colorTable = list(),
                               colorByAttribute = "", displayMode = "EXPANDED",
                               visibilityWindow = 1e6)
  res <- decode_written_track(path, list(format = "gff3"))
  expect_identical(res$visible, 198L)
  # the first feature is the header line, as before
  feat <- res$features[[2]]
  expect_false("score" %in% names(feat))
  expect_identical(feat$strand, ".")
  expect_identical(feat$phase, ".")
})

test_that("bedpe NA name and strand are missing, scores survive", {
  tbl <- data.frame(
    chrom1 = "chr1", start1 = c(1, 5), end1 = c(2, 6),
    chrom2 = "chr1", start2 = c(50, 70), end2 = c(60, 80),
    name = c(NA, "b"), score = c(NA, 700),
    strand1 = c(NA, "+"), strand2 = c(NA, "-")
  )
  path <- tempfile(fileext = ".bedpe")
  on.exit(unlink(path))
  igvShiny:::.bedpeTrackPayload("p", tbl, path)
  feat <- decode_written_track(path, list(format = "bedpe"))$features
  expect_false(any(c("name", "strand1", "strand2") %in% names(feat[[1]])))
  expect_identical(feat[[2]]$name, "b")
  expect_identical(feat[[2]]$score, 700L)

  # numeric names with the first score missing: igv.js must not take the
  # names for the scores
  tbl$name <- c("11", "12")
  igvShiny:::.bedpeTrackPayload("p", tbl, path)
  feat <- decode_written_track(path, list(format = "bedpe"))$features
  expect_identical(feat[[2]]$name, "12")
  expect_identical(feat[[2]]$score, 700L)

  # a decimal score is written with "." whatever the OutDec option says
  tbl$score <- c(NA, 0.5)
  old <- options(OutDec = ",")
  on.exit(options(old), add = TRUE)
  igvShiny:::.bedpeTrackPayload("p", tbl, path)
  options(old)
  feat <- decode_written_track(path, list(format = "bedpe"))$features
  expect_identical(feat[[2]]$score, 0.5)
})

test_that("a splice junction with NA score or strand keeps the rest", {
  tbl <- data.frame(
    chrom = "chr1", start = c(10, 30), end = c(20, 40), name = c("x", "y"),
    score = c(NA, 5), strand = c("-", NA)
  )
  path <- tempfile(fileext = ".bed")
  on.exit(unlink(path))
  igvShiny:::.spliceJunctionTrackPayload("j", tbl, path)
  feat <- decode_written_track(path, list(format = "bed",
                                          delimiter = "\t"))$features
  expect_identical(feat[[1]]$strand, "-")
  expect_identical(feat[[2]]$strand, ".")
  expect_identical(feat[[2]]$score, 5L)
})
