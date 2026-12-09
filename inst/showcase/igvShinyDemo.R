# igvShiny — flagship demo: most of the API in one app
#
# This is also what the public Posit Connect deploy serves
# (demo/posit-connect/app.R runs this very file) and what
# tests/testthat/test-shinyApp.R drives, so the input ids are part of the
# contract: renaming one breaks a test and the live demo at the same time.
#
# In-memory *FromLocalData loaders (GenomicAlignments / VariantAnnotation) live
# in local-data.R to avoid heavy compiled Bioconductor dependencies on the cloud
# host. For local BAM files, loadBamTrackFromLocalFile() streams alignments
# directly from disk via HTTP 206 Partial Content (range requests) with zero
# R RAM overhead and no compiled Bioconductor dependencies. Everything below is
# either built from a data.frame, streamed locally via range requests, or fetched
# client-side by igv.js from a URL.

library(shiny)
library(bslib)
library(igvShiny)
library(htmlwidgets)

#----------------------------------------------------------------------------
# sample data
#----------------------------------------------------------------------------
f <- system.file(package = "igvShiny", "extdata", "gwas.RData")
stopifnot(file.exists(f))
tbl.gwas <- get(load(f))

tbl.bed5 <- data.frame(chr = c("chr1", "chr1", "chr1"),
                       start = c(7432951, 7437000, 7438000),
                       end   = c(7436000, 7437500, 7440000),
                       value = c(-2.239, 3.0, 0.5),
                       sampleID = c("sample1", "sample2", "sample3"),
                       stringsAsFactors = FALSE)

base.loc <- 161200000
tbl.bed9 <- data.frame(chrom = rep("chr1", 3),
                       start = c(base.loc, base.loc + 100, base.loc + 250),
                       end = c(base.loc + 50, base.loc + 120, base.loc + 290),
                       name = c("red", "green", "blue"),
                       score = c(0.35, 0.62, 0.88),
                       strand = c("+", "-", "+"),
                       thickStart = c(base.loc + 10, base.loc + 110, base.loc + 260),
                       thickEnd = c(base.loc + 20, base.loc + 130, base.loc + 280),
                       itemRgb = c("255,0,128", "0,255,0", "0,0,255"),
                       stringsAsFactors = FALSE)

#----------------------------------------------------------------------------
# ui
#----------------------------------------------------------------------------
# a full-width action button with a leading icon, styled consistently
demoButton <- function(id, label, icon_name, class = "btn-outline-primary") {
  actionButton(id, label, icon = icon(icon_name),
               class = paste("w-100 mb-2 text-start", class))
}

theme <- bs_theme(
  version = 5,
  primary = "#2c6faa",
  base_font = font_google("Inter", local = FALSE),
  heading_font = font_google("Inter", local = FALSE)
)

ui <- page_sidebar(
  title = "igvShiny — interactive genome browser",
  theme = theme,
  fillable = TRUE,

  sidebar = sidebar(
    width = 300,
    title = "Controls",

    # keep the search box always visible above the accordion
    div(
      class = "mb-3",
      textInput("roi", label = "Search locus / gene",
                placeholder = "e.g. MEF2C or chr1:7,426,231-7,453,241"),
      actionButton("searchButton", "Search", icon = icon("magnifying-glass"),
                   class = "btn-primary w-100 mb-2"),
      checkboxInput("offlineMode", "Offline mode (SARS-CoV-2)", value = FALSE)
    ),

    accordion(
      open = c("Sample-data tracks", "Tracks from URL"),

      accordion_panel(
        "Sample-data tracks", icon = icon("table"),
        demoButton("addBedTrackButton", "BED", "align-left"),
        demoButton("addBedGraphTrackButton", "BedGraph", "chart-area"),
        demoButton("addBedGraphWithAltColorTrackButton", "BedGraph (AltColor)", "palette"),
        demoButton("addBed9TrackButton", "bed9", "grip-lines"),
        demoButton("addGwasTrackButton", "GWAS", "chart-column"),
        demoButton("addGwasCustomTrackButton", "GWAS (columns + colors)", "palette"),
        demoButton("addBamFileStreamButton", "BAM (Local File Stream)", "dna")
      ),

      accordion_panel(
        "Tracks from URL", icon = icon("cloud-arrow-down"),
        demoButton("addBedGraphTrackFromURLButton", "BedGraph (URL)", "chart-area", "btn-outline-secondary"),
        demoButton("addBamViaHttpButton", "BAM (URL)", "dna", "btn-outline-secondary"),
        demoButton("addCramViaHttpButton", "CRAM (URL)", "dna", "btn-outline-secondary"),
        demoButton("addSpliceJunctionTrackButton", "Splice junctions (URL)", "bezier-curve", "btn-outline-secondary"),
        demoButton("addJunctionsFromReadsButton", "Junctions from reads (URL)", "bezier-curve", "btn-outline-secondary")
      ),

      accordion_panel(
        "Region tools", icon = icon("location-crosshairs"),
        demoButton("getChromLocButton", "Get region", "crosshairs", "btn-outline-dark"),
        demoButton("clearChromLocButton", "Clear region", "eraser", "btn-outline-dark"),
        div(class = "small text-muted mt-1 mb-1", "Current region:"),
        div(class = "border rounded p-2 small bg-body-tertiary font-monospace",
            textOutput("chromLocDisplay"))
      ),

      accordion_panel(
        "Remove tracks", icon = icon("trash-can"),
        textInput("trackNameToRemove", label = NULL, value = "bed5",
                  placeholder = "track name"),
        demoButton("removeTrackByNameButton", "Remove by name", "eraser", "btn-outline-danger"),
        demoButton("removeUserTracksButton", "Remove all user tracks", "trash-can", "btn-outline-danger")
      )
    ),

    # footer: quick links back to the project
    tags$div(
      class = "mt-auto pt-2 small",
      tags$a(href = "https://github.com/gladkia/igvShiny", target = "_blank",
             class = "link-secondary text-decoration-none me-3",
             icon("github"), " GitHub"),
      tags$a(href = "https://gladkia.github.io/igvShiny/", target = "_blank",
             class = "link-secondary text-decoration-none",
             icon("book"), " Docs"),
      # the Connect deploy pins igvShiny to one commit, so this app can run
      # against an older package than the source tree - print which one
      tags$div(class = "text-muted mt-1 font-monospace",
               sprintf("igvShiny %s", utils::packageVersion("igvShiny")))
    )
  ),

  card(
    full_screen = TRUE,
    card_header(
      class = "d-flex align-items-center gap-2",
      icon("dna"), "Genome viewer",
      uiOutput("genomeBadge", inline = TRUE, class = "ms-auto")
    ),
    card_body(
      class = "p-0",
      igvShinyOutput("igvShiny_0", height = "100%")
    )
  )
)

#----------------------------------------------------------------------------
# server
#----------------------------------------------------------------------------
server <- function(input, output, session) {

  observeEvent(input$searchButton, {
    searchString <- isolate(input$roi)
    if (nchar(searchString) > 0)
      showGenomicRegion(session, id = "igvShiny_0", searchString)
  })

  observeEvent(input$addBedTrackButton, {
    showGenomicRegion(session, id = "igvShiny_0", "chr1:7,426,231-7,453,241")
    loadBedTrack(session, id = "igvShiny_0", trackName = "bed5", tbl = tbl.bed5)
  })

  observeEvent(input$addBed9TrackButton, {
    showGenomicRegion(session, id = "igvShiny_0", "chr1:161,199,757-161,201,277")
    loadBedTrack(session, id = "igvShiny_0", trackName = "bed9", tbl = tbl.bed9)
  })

  observeEvent(input$addBedGraphTrackButton, {
    showGenomicRegion(session, id = "igvShiny_0", "chr1:7,426,231-7,453,241")
    loadBedGraphTrack(session, id = "igvShiny_0", trackName = "wig/bedGraph/local",
                      tbl = tbl.bed5, color = "blue", autoscale = TRUE)
  })

  observeEvent(input$addBedGraphWithAltColorTrackButton, {
    showGenomicRegion(session, id = "igvShiny_0", "chr1:7,426,231-7,453,241")
    loadBedGraphTrack(session, id = "igvShiny_0", trackName = "wig/bedGraph/local/alt",
                      tbl = tbl.bed5, color = "blue",
                      trackConfig = list(altColor = "red"), autoscale = TRUE)
  })

  observeEvent(input$addBedGraphTrackFromURLButton, {
    showGenomicRegion(session, id = "igvShiny_0", "chr1:154,946,914-155,080,475")
    url <- "https://www.encodeproject.org/files/ENCFF356YES/@@download/ENCFF356YES.bigWig"
    loadBedGraphTrackFromURL(session, id = "igvShiny_0", trackName = "bedGraph/remote",
                             url = url, color = "brown",
                             trackHeight = 50, autoscale = TRUE)
  })

  observeEvent(input$addGwasTrackButton, {
    showGenomicRegion(session, id = "igvShiny_0", "chr19:45,248,108-45,564,645")
    loadGwasTrack(session, id = "igvShiny_0", trackName = "gwas", tbl.gwas = tbl.gwas,
                  deleteTracksOfSameName = FALSE)
  })

  observeEvent(input$addGwasCustomTrackButton, {
    # headers igv.js has no chance of guessing: the same table draws an empty
    # track unless the column numbers are spelled out
    tbl <- tbl.gwas
    names(tbl)[c(3, 4, 10)] <- c("chromosome_label", "bp_location", "significance")
    showGenomicRegion(session, id = "igvShiny_0", "chr19:45,248,108-45,564,645")
    track <- GWASTrack("gwas, custom columns", tbl,
                       chrom.col = 3, pos.col = 4, pval.col = 10,
                       trackHeight = 200,
                       chromosomeColorMap = list("19" = "purple", "*" = "gray"))
    display(track, session, id = "igvShiny_0", deleteTracksOfSameName = FALSE)
  })

  observeEvent(input$addBamFileStreamButton, {
    showGenomicRegion(session, id = "igvShiny_0", "chr21:26,000,000-26,004,000")
    bamFile <- system.file(package = "igvShiny", "extdata", "tumor.bam")
    loadBamTrackFromLocalFile(session, id = "igvShiny_0", trackName = "tumor.bam",
                              bamFile = bamFile)
  })

  observeEvent(input$addBamViaHttpButton, {
    # the browser runs on hg38, so the reads have to be aligned to hg38 too.
    # This used to point at a 1000 Genomes phase 3 bam, which is GRCh37: the
    # track loaded, and every read came up a wall of mismatches, because it was
    # being drawn against the wrong reference (spotted on the 2026-08 LinkedIn
    # post). NA19240 below is the igv.js structural-variant tutorial sample,
    # aligned to hg38
    showGenomicRegion(session, id = "igvShiny_0", "chr21:26,000,000-26,004,000")
    url <- paste0("https://raw.githubusercontent.com/igvteam/igv-data/",
                  "main/data/tutorials/svs/NA19240.bam")
    loadBamTrackFromURL(session, id = "igvShiny_0", trackName = "NA19240.bam",
                        bamURL = url, indexURL = sprintf("%s.bai", url))
  })

  observeEvent(input$addCramViaHttpButton, {
    showGenomicRegion(session, id = "igvShiny_0", "chr5:88,733,959-88,761,606")
    url <- paste0("https://s3.amazonaws.com/1000genomes/1000G_2504_high_coverage/",
                  "additional_698_related/data/ERR3989250/HG04160.final.cram")
    loadCramTrackFromURL(session, id = "igvShiny_0", trackName = "CRAM",
                         cramURL = url, indexURL = sprintf("%s.crai", url))
  })

  observeEvent(input$addSpliceJunctionTrackButton, {
    # junctions read as arcs only against the coverage they were spliced out
    # of, so load the sample's bigWig underneath: that pairing is what a
    # sashimi plot shows, and igv.js has no sashimi of its own
    showGenomicRegion(session, id = "igvShiny_0", "chr15:92,835,700-93,031,800")
    base.url <- paste0("https://raw.githubusercontent.com/igvteam/igv-data/",
                       "main/data/test/splice_junctions")
    stem <- "splice_junction_track_test_cases_sampleA.chr15-92835700-93031800"
    loadBedGraphTrackFromURL(session, id = "igvShiny_0", trackName = "sampleA coverage",
                             url = sprintf("%s/%s.bigWig", base.url, stem),
                             color = "gray", trackHeight = 60, autoscale = TRUE)
    loadSpliceJunctionTrackFromURL(
      session, id = "igvShiny_0", trackName = "sampleA junctions",
      url = sprintf("%s/%s.SJ.out.bed.gz", base.url, stem),
      indexURL = sprintf("%s/%s.SJ.out.bed.gz.tbi", base.url, stem),
      trackConfig = list(colorBy = "motif", labelWith = "uniqueReadCount"))
  })

  observeEvent(input$addJunctionsFromReadsButton, {
    # no junction file here: the arcs are counted from the reads igv.js has
    # loaded, and recounted as the view moves. Long-read RNA-seq of PTPRC,
    # aligned to hg38; 30 kb is the bam's visibility window, so the view is 20 kb
    showGenomicRegion(session, id = "igvShiny_0", "chr1:198,695,000-198,715,000")
    url <- paste0("https://raw.githubusercontent.com/igvteam/igv-data/main/",
                  "data/test/bam/long_read_trasncriptomics/ptprc.bam")
    loadBamTrackFromURL(session, id = "igvShiny_0", trackName = "PTPRC reads",
                        bamURL = url, indexURL = sprintf("%s.bai", url),
                        displayMode = "SQUISHED")
    loadSpliceJunctionTrackFromAlignments(
      session, id = "igvShiny_0", trackName = "PTPRC junctions",
      alignmentTrackName = "PTPRC reads",
      trackConfig = list(minUniquelyMappedReads = 2))
  })

  observeEvent(input$removeTrackByNameButton, {
    name <- isolate(input$trackNameToRemove)
    if (nchar(name) > 0)
      removeTracksByName(session, id = "igvShiny_0", trackNames = name)
  })

  observeEvent(input$removeUserTracksButton, {
    removeUserAddedTracks(session, id = "igvShiny_0")
  })

  observeEvent(input[["igv-trackClick"]], {
    x <- input[["igv-trackClick"]]
    tbl <- data.frame(name = as.character(x)[grep("name", names(x))],
                      value = as.character(x)[grep("value", names(x))],
                      stringsAsFactors = FALSE)
    showModal(modalDialog(HTML(renderTable(tbl)()), easyClose = TRUE))
  })

  observeEvent(input$getChromLocButton, {
    getGenomicRegion(session, id = "igvShiny_0")
  })

  # one output, fed by a reactiveVal: assigning output$… inside an observer
  # re-registers the output on every event
  chromLoc <- reactiveVal(" ")
  output$chromLocDisplay <- renderText(chromLoc())

  observeEvent(input$clearChromLocButton, chromLoc(" "))

  observeEvent(input[[sprintf("currentGenomicRegion.%s", "igvShiny_0")]], {
    chromLoc(input[[sprintf("currentGenomicRegion.%s", "igvShiny_0")]])
  })

  output$genomeBadge <- renderUI({
    if (isTRUE(input$offlineMode)) {
      tags$span(class = "badge text-bg-success ms-auto", "SARS-CoV-2 (offline)")
    } else {
      tags$span(class = "badge text-bg-light ms-auto", "hg38")
    }
  })

  output$igvShiny_0 <- renderIgvShiny({
    if (isTRUE(input$offlineMode)) {
      data.directory <- system.file(package = "igvShiny", "extdata", "sarsGenome")
      fasta.file <- file.path(data.directory, "Sars_cov_2.ASM985889v3.dna.toplevel.fa")
      fastaIndex.file <- file.path(data.directory, "Sars_cov_2.ASM985889v3.dna.toplevel.fa.fai")
      annotation.file <- file.path(data.directory, "Sars_cov_2.ASM985889v3.101.gff3")
      genomeOptions <- parseAndValidateGenomeSpec(
        genomeName = "SARS-CoV-2",
        initialLocus = "all",
        stockGenome = FALSE,
        dataMode = "localFiles",
        fasta = fasta.file,
        fastaIndex = fastaIndex.file,
        genomeAnnotation = annotation.file
      )
      igvShiny(genomeOptions, displayMode = "SQUISHED", tracks = list())
    } else {
      genomeOptions <- parseAndValidateGenomeSpec(
        genomeName = "hg38", initialLocus = "chr1:6,575,383-8,304,088")
      igvShiny(genomeOptions, displayMode = "SQUISHED", tracks = list())
    }
  })

  observeEvent(input$igvError, {
    err <- input$igvError
    genomeName <- if (!is.null(err$genome)) err$genome else "hg38"
    showNotification(
      tags$div(
        tags$b("Remote genome server unavailable"),
        tags$p(
          sprintf("Failed to connect to the external host for %s. Switch on 'Offline mode (SARS-CoV-2)' in the sidebar to run without external network access.",
                  genomeName),
          class = "mb-0 mt-1"
        )
      ),
      type = "warning",
      duration = 15,
      id = "igv_error_notification"
    )
  })

} # server

shinyApp(ui = ui, server = server)
