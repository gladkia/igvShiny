# Changelog

## igvShiny 1.11.25 - 2026-12-26

- Fix getGenomicRegion() answering with the gene name in a widget that
  starts at a gene and has not moved yet \## igvShiny 1.11.24 -
  2026-12-23
- Fix serveLocalFile() sending one byte of a file whose size R prints as
  1e+05, and failing on ranges above 2 GB
- Avoid reading the whole file into memory when serveLocalFile() is
  asked for all of it \## igvShiny 1.11.23 - 2026-12-22
- Fix one gwas or gff3 row without a position hiding a tenth of the
  track around it
- Fix splice junctions with a missing score losing their strand
- Fix missing names and strands in bedpe and gff3 tracks being shown as
  NA \## igvShiny 1.11.22 - 2026-12-22
- Fix bed features with a missing score losing strand and exons, and a
  missing name being drawn as NA \## igvShiny 1.11.21 - 2026-12-18
- Support a tabix index for the gff3 annotation of a custom genome:
  genomeAnnotationIndex \## igvShiny 1.11.20 - 2026-12-18
- Fix tabs and newlines in names shifting columns or splitting records
  in track files igvShiny writes
- Use %09, %0A and %0D for tabs and newlines in GFF3 attributes so that
  distinct values stay distinct \## igvShiny 1.11.19 - 2026-12-12
- Fix names with spaces being cut, with score and strand lost, in bed
  and local splice junction tracks
- Fix loadSpliceJunctionTrackFromLocalData drawing no arcs for junctions
  with a plain name or none \## igvShiny 1.11.18 - 2026-12-12
- Support url VariantTrack objects in loadTrack: a remote vcf and its
  index are read by igv.js directly \## igvShiny 1.11.17 - 2026-12-12
- Drop the randomcoloR dependency: random track colors now come from a
  fixed 24-color palette \## igvShiny 1.11.16 - 2026-12-09
- Fix local bam tracks failing with 416 on zoom: answer an
  end-before-start Range with an empty 200 \## igvShiny 1.11.15 -
  2026-12-09
- Fix showGenomicRegion calls in a row landing out of order: each search
  now waits for the previous one \## igvShiny 1.11.13 - 2026-12-09
- Fix zoomIn/zoomOut sent right after showGenomicRegion: they now wait
  for its search to land \## igvShiny 1.11.12 - 2026-12-09
- Fix quantitative tracks ignoring autoscale = FALSE, min and max:
  autoscaleGroup -1 reached igv.js \## igvShiny 1.11.11 - 2026-12-09
- Add a showcase button that counts PTPRC splice junctions from a
  long-read RNA-seq bam
  ([\#149](https://github.com/gladkia/igvShiny/issues/149))
- Fix the showcase junction labels: igv.js reads labelWith
  “uniqueReadCount”, not “uniquelyMapped” \## igvShiny 1.11.10 -
  2026-12-09
- Add loadSpliceJunctionTrackFromAlignments: splice junctions counted
  from the reads of an alignment track
  ([\#149](https://github.com/gladkia/igvShiny/issues/149))
- Update the junction counts whenever the alignment track loads a new
  region; MAPQ under 10 counts as multi-mapped \## igvShiny 1.11.9 -
  2026-12-09
- Move the gwas and http-genome demos, vignette and examples off the
  dead gladki.pl host
  ([\#191](https://github.com/gladkia/igvShiny/issues/191))
- Use the igv.js GWAS Catalog sample for the remote gwas track and its
  columns 12, 13 and 28
- Switch the http-mode ribosomal genome to inst/extdata on
  raw.githubusercontent.com at a pinned commit

## igvShiny 1.11.8 - 2026-12-08

- Fix loadBamTrackFromLocalData and GenomicAlignmentTrack to serve the
  bam with HTTP Range, not from tracks/
  ([\#216](https://github.com/gladkia/igvShiny/issues/216))
- Allow a module session_proxy in loadBamTrackFromLocalFile
- Avoid R’s RNG in serveLocalFile names, so a user’s set.seed() stream
  stays intact (igvR#74)

## igvShiny 1.11.7 - 2026-12-07

- Add setTrackClickFunction to replace the feature-click popover with a
  caller-supplied JavaScript function
- Expose the trackclick return-value contract: undefined or true keeps
  the default popover, a string is its HTML

## igvShiny 1.11.6 - 2026-12-06

- Fix URL checks in parseAndValidateGenomeSpec and GWASTrack to require
  a 2xx response, not just a status below 400

## igvShiny 1.11.5 - 2026-12-06

- Add getTrackNames and saveToSVG with requestId replies on
  trackNamesReply. and svgReply.
- Add zoomIn, zoomOut, setTrackHeight and showTrackLabels as S4 generics
  on session, with JS handlers
- Ensure track reads and height changes wait for pending loads in the
  per-browser track queue

## igvShiny 1.11.4 - 2026-12-06

- Fix duplicate tracks after back-to-back same-name loads: track loads
  and removals run in order per widget
  ([\#208](https://github.com/gladkia/igvShiny/issues/208))

## igvShiny 1.11.3 - 2026-12-06

- Add requestId to getGenomicRegion: fresh reply on
  currentGenomicRegionReply. after pending searches

## igvShiny 1.11.2 - 2026-12-04

- Fix currentGenomicRegion not firing when showGenomicRegion gets a
  comma-free chr:start-end region

## igvShiny 1.11.1 - 2026-12-04

- Fix gDRstyle devel lints: mark internal helpers
  [@keywords](https://github.com/keywords) internal, export documented
  S4 methods
- Switch macOS and Windows CI to Bioconductor release 3.24 with R 4.6,
  keeping devel on ubuntu
  ([\#124](https://github.com/gladkia/igvShiny/issues/124))

## igvShiny 1.9.53

- Fix local-file track urls on addresses with a query string: strip it
  for every loader, not just bed/bedpe
  ([\#88](https://github.com/gladkia/igvShiny/issues/88))
- Fix get_css_genomes() raising on a failed registry connection instead
  of falling back to the built-in genome list
  ([\#182](https://github.com/gladkia/igvShiny/issues/182))

## igvShiny 1.9.52

- Add S4 Track classes ported from igvR and loadTrack(), which also
  loads a plain igv.js track config list
  ([\#111](https://github.com/gladkia/igvShiny/issues/111))
- Refactor every track loader into a pure payload builder and a thin
  sender, unit-tested without a browser
- Add a bedpe track handler and make getGenomicRegion,
  showGenomicRegion, removeTracksByName S4 generics

## igvShiny 1.9.51

- Fix demo BED and bedGraph tables that named chromosome 1 as ‘1’ on
  hg38, tripping the reference check

## igvShiny 1.9.50

- Fix pending-message queue lifecycle across re-render, widget
  replacement, and failed start
  ([\#189](https://github.com/gladkia/igvShiny/issues/189))
- Fix error banner escaping for genomeName and error message
  ([\#189](https://github.com/gladkia/igvShiny/issues/189))
- Add Node.js runtime test harness for widget lifecycle and error
  handling ([\#189](https://github.com/gladkia/igvShiny/issues/189))

## igvShiny 1.9.49

- Fix track loaders dropped when called before the igv browser is ready
  ([\#185](https://github.com/gladkia/igvShiny/issues/185))

## igvShiny 1.9.48

- Fix custom local genomes behind remote servers by serving the fasta
  and index with HTTP Range support
  ([\#183](https://github.com/gladkia/igvShiny/issues/183))
- Allow serveLocalFile() to accept a Shiny module session proxy

## igvShiny 1.9.47

- Handle remote genome host outages gracefully in igv.js with in-widget
  error banner and igvError Shiny event
  ([\#182](https://github.com/gladkia/igvShiny/issues/182))
- Clean shadowRoot and dispose previous browser instances on re-render
  to prevent stacked duplicate viewers
  ([\#182](https://github.com/gladkia/igvShiny/issues/182))
- Discard and dispose superseded async browser initializations via
  render generation tracking
  ([\#182](https://github.com/gladkia/igvShiny/issues/182))
- Add zero-network offline demo mode (SARS-CoV-2) to the flagship
  showcase app using bundled data

## igvShiny 1.9.46

- Add trackHeight parameter and coverageTrackHeight/showCoverage options
  for alignment tracks
  ([\#174](https://github.com/gladkia/igvShiny/issues/174))

## igvShiny 1.9.45

- Add pre-flight reference compatibility check with warnings and toasts
  for BAM, CRAM, VCF, and BED tracks
  ([\#179](https://github.com/gladkia/igvShiny/issues/179))
- Add checkReferenceCompatibility for offline validation of contig
  naming, assemblies, and coordinate bounds
  ([\#179](https://github.com/gladkia/igvShiny/issues/179))

## igvShiny 1.9.44

- Add HTTP Range Request streaming for local BAM and CRAM tracks
  ([\#174](https://github.com/gladkia/igvShiny/issues/174))
- Add serveLocalFile and loadBamTrackFromLocalFile for zero-RAM local
  alignment streaming
  ([\#174](https://github.com/gladkia/igvShiny/issues/174))
- Add BAM local file stream to the flagship demo and update local-data
  demo
- Update inst/extdata/tumor.bam to a GRCh38 alignment sample for clean
  demo rendering

## igvShiny 1.9.43

- Remove the track files a session wrote when that session ends
  ([\#152](https://github.com/gladkia/igvShiny/issues/152))

## igvShiny 1.9.42

- Switch the hg19 and hg38 assets to igv.org, off a hgdownload host
  answering in tens of seconds
  ([\#167](https://github.com/gladkia/igvShiny/issues/167))
- Use the tabix-indexed RefSeq annotation, so startup reads the locus
  rather than the whole genome
  ([\#167](https://github.com/gladkia/igvShiny/issues/167))
- Fix the demo BAM track, which drew GRCh37 reads against the hg38
  reference ([\#168](https://github.com/gladkia/igvShiny/issues/168))

## igvShiny 1.9.41

- Split the demo apps so each covers one feature in under sixty lines,
  adding gff3.R and junctions.R
  ([\#64](https://github.com/gladkia/igvShiny/issues/64))
- Move the showcase app to inst/showcase, leaving inst/demos for the
  focused examples
  ([\#64](https://github.com/gladkia/igvShiny/issues/64))
- Drop the makefile targets naming demo files removed in
  [\#156](https://github.com/gladkia/igvShiny/issues/156)

## igvShiny 1.9.40

- Switch the custom genome example to the sarsGenome files the package
  ships, keeping R CMD check offline
- Wrap the remote GWAS example in donttest, since the GWASTrack
  constructor checks that the url resolves

## igvShiny 1.9.39

- Prevent the getting-started vignette from reaching gladki.pl while the
  package builds
  ([\#158](https://github.com/gladkia/igvShiny/issues/158))

## igvShiny 1.9.38

- Add loadSpliceJunctionTrackFromLocalData, writing junctions held in R
  as the bed igv.js reads
  ([\#103](https://github.com/gladkia/igvShiny/issues/103))
- Support merged tracks in the startup track list, drawing junction arcs
  over a coverage track
  ([\#103](https://github.com/gladkia/igvShiny/issues/103))
- Extend the track option allowlist with alpha, the blend a merged track
  hands its members
  ([\#103](https://github.com/gladkia/igvShiny/issues/103))

## igvShiny 1.9.37

- Add the Track options reference vignette, covering every track type
  and its options
- Replace the overview vignette, whose content the two remaining
  vignettes already held
- Move the http custom genome example into the getting started vignette

## igvShiny 1.9.36

- Remove 14 track options igv.js never reads, which reached the browser
  and were ignored
  ([\#159](https://github.com/gladkia/igvShiny/issues/159))
- Add negColorScale and posColorScale, the gradients seg tracks read
  ([\#159](https://github.com/gladkia/igvShiny/issues/159))
- Add a test holding the option allowlist to the bundled igv.js build
  ([\#159](https://github.com/gladkia/igvShiny/issues/159))

## igvShiny 1.9.35

- Rewrite the demo apps on bslib, replacing 15 legacy apps with 7
  single-topic ones
  ([\#64](https://github.com/gladkia/igvShiny/issues/64))
- Remove the forked Connect app, which now runs the package demo itself
  ([\#64](https://github.com/gladkia/igvShiny/issues/64))
- Extend the flagship demo with the splice junction and
  removeTracksByName calls
  ([\#64](https://github.com/gladkia/igvShiny/issues/64))

## igvShiny 1.9.34

- Rename the tair10 gene track to the registry name, breaking
  removeTracksByName on the old label
  ([\#143](https://github.com/gladkia/igvShiny/issues/143))

## igvShiny 1.9.33

- Fix the off-by-one start in currentGenomicRegion, closing its round
  trip through showGenomicRegion
  ([\#126](https://github.com/gladkia/igvShiny/issues/126))

## igvShiny 1.9.32

- Add loadSpliceJunctionTrackFromURL, drawing STAR splice junctions from
  a bed file ([\#103](https://github.com/gladkia/igvShiny/issues/103))
- Extend the track option allowlist with the igv.js splice junction
  filters and labels
  ([\#103](https://github.com/gladkia/igvShiny/issues/103))
- Fix the dead asset URLs in the bundled igv.js examples, and scan that
  directory ([\#103](https://github.com/gladkia/igvShiny/issues/103))

## igvShiny 1.9.31

- Add loadCramTrackFromLocalData, serving a cram file and its index to
  igv.js ([\#102](https://github.com/gladkia/igvShiny/issues/102))
- Extend the loader tests with the local cram payload and the staged
  files

## igvShiny 1.9.30

- Allow alignment tracks to sort their reads by a bam tag through
  trackConfig ([\#104](https://github.com/gladkia/igvShiny/issues/104))
- Add a test pinning the sort object sent to igv.js

## igvShiny 1.9.29

- Resolve tair10 through the igv.js registry, dropping the self-hosted
  fasta ([\#143](https://github.com/gladkia/igvShiny/issues/143))
- Read the rhos sequence and genes from the UCSC assembly hub instead of
  gladki.pl ([\#143](https://github.com/gladkia/igvShiny/issues/143))
- Remove the hg19 Gencode v18 track, whose s3 bucket answers 403
  ([\#143](https://github.com/gladkia/igvShiny/issues/143))

## igvShiny 1.9.28

- Fix a second igvShiny widget staying silent at a locus another one
  already reports
  ([\#126](https://github.com/gladkia/igvShiny/issues/126))
- Add a headless test moving two widgets on one page to the same region

## igvShiny 1.9.27

- Remove the mm10 and danRer11 reference workaround, unneeded with
  igv.js 3.x ([\#107](https://github.com/gladkia/igvShiny/issues/107))
- Drop four unused igv.js builds and the unreferenced stylesheet from
  the package
- Read the genome registry igv.js 3.x uses and document the UCSC
  dependency it carries

## igvShiny 1.9.26

- Update the Connect Cloud manifest, which pinned a commit older than
  the demo
- Expose the installed igvShiny version in the demo sidebar

## igvShiny 1.9.25

- Allow a gwas column mapping through trackConfig, for loadGwasTrack
  callers
- Extend the Connect Cloud demo with a gwas track using custom columns
  and colors

## igvShiny 1.9.24

- Send the gwas column mapping to igv.js, so any data frame layout works
  ([\#32](https://github.com/gladkia/igvShiny/issues/32))
- Support a chromosomeColorMap argument coloring gwas points per
  chromosome ([\#46](https://github.com/gladkia/igvShiny/issues/46))
- Prevent out-of-range gwas column numbers from yielding a silently
  empty track

## igvShiny 1.9.23

- Restore the full three-system matrix on every pull request
- Remove the full-ci label, redundant once macOS and Windows finish in
  minutes
- Correct the macOS libxml2 config path, wrong since the runners moved
  to arm64

## igvShiny 1.9.22

- Reduce the pull request matrix to Linux, running macOS and Windows on
  master and nightly
- Enable a full-ci label to force the whole matrix on a pull request

## igvShiny 1.9.21

- Bump the GitHub Actions used in CI to their current major versions
- Replace the mutable `upload-artifact@master` reference with a released
  version

## igvShiny 1.9.20

- Fix
  [`getGenomicRegion()`](https://gladkia.github.io/igvShiny/reference/showGenomicRegion.md)
  in a shiny module whose id is not `igv`

## igvShiny 1.9.19

- Reduce bioconductor.org round trips in CI and cancel superseded pull
  request runs
- Disable the BiocCheck deprecation lookup, the last CI step reaching
  bioconductor.org
- Prevent the macOS and Windows jobs from rebuilding every package on
  each run

## igvShiny 1.9.17

- Enforce green CI on macOS and Windows by dropping the allow-failure
  matrix flags

## igvShiny 1.9.16

- Add a getting-started vignette covering the widget, track loaders,
  navigation and modules

## igvShiny 1.9.15

- Fix the 404 on locally written tracks when the tracks directory moves

## igvShiny 1.9.14

- Allow
  [`igvShiny()`](https://gladkia.github.io/igvShiny/reference/igvShiny.md)
  to build outside a shiny session, for scripts and vignettes

## igvShiny 1.9.13

- Prevent NA or empty names in `trackConfig`, warning instead of
  erroring
- Enforce a non-empty scalar string for the startup track `url`

## igvShiny 1.9.12

- Add unit tests for the track loaders, driven by a fake Shiny session
  (M3)
- Replace the gladki.pl test fixtures with a local httpuv static server
- Extend test coverage from 16% to 92% (M3)

## igvShiny 1.9.11

- Enable the covr coverage step on every Linux CI build (M3)
- Add `covr` to Suggests

## igvShiny 1.9.10

- Wrap the 25 over-long lines in `R/igvShiny.R` at 80 characters
  (BiocCheck)
- Move [`paste()`](https://rdrr.io/r/base/paste.html) out of
  [`warning()`](https://rdrr.io/r/base/warning.html) calls, keeping the
  message text unchanged
- Exclude local `*.BiocCheck/` output folders from git

## igvShiny 1.9.9

- Bump the bundled igv.js from 2.13.1 to 3.8.4 (minified) and update the
  `locuschange` handler for the 3.x event payload — it now reads the
  locus from the `referenceFrameList` and keeps the whole-genome “all”
  view working ([\#116](https://github.com/gladkia/igvShiny/issues/116))

## igvShiny 1.9.8

- Add labels to all vignette code chunks (BiocCheck)
- Add the R Consortium `fnd` (funder) role to `Authors@R` — the ISC
  grant funding this work (BiocCheck)

## igvShiny 1.9.7

- Add a public, clickable demo app deployed on Posit Connect Cloud, plus
  the repository’s first `README`
  ([\#117](https://github.com/gladkia/igvShiny/issues/117),
  [\#118](https://github.com/gladkia/igvShiny/issues/118))
- Add a modern `bslib` (Bootstrap 5) UI to the Connect demo — grouped
  controls, themed layout, IGV viewer in a full-screen-able card
  ([\#119](https://github.com/gladkia/igvShiny/issues/119))

## igvShiny 1.9.6

- docs: credit past contributors in `DESCRIPTION` — Carolina Heimann,
  Steffen Klasberg, Vincent Carey, Parv Sachdeva and Mateusz Gladki are
  now listed as `ctb`

## igvShiny 1.9.5

- fix: pass `tracks` startup option through to igv.js
  ([\#36](https://github.com/gladkia/igvShiny/issues/36), thanks
  [@M4teuszzGl4dki](https://github.com/M4teuszzGl4dki))

## igvShiny 1.9.4

- fix: pass `autoscaleGroup` through in `loadBedGraphTrackFromURL`
  ([\#105](https://github.com/gladkia/igvShiny/issues/105), thanks
  [@M4teuszzGl4dki](https://github.com/M4teuszzGl4dki))
- fix: support string-based `autoscaleGroup` values in both bedGraph
  handlers

## igvShiny 1.9.3

- ci: fix Windows/macOS CI failures (install pkgload alongside pkgdown)
- ci: add automated push to Bioconductor devel on merge to master

## igvShiny 1.9.2

- fix(ci): add testthat to Suggests field in DESCRIPTION to fix warning

## igvShiny 1.9.1

- fix(ci): remove missing test_igvShiny_package.R from Collate field to
  fix build error

## igvShiny 1.9.0

- Version bump due to Bioconductor 3.23 devel synchronization.

## igvShiny 1.5.2 - 2025-09-02

- support passing additional track options to igv.js

## igvShiny 1.5.1 - 2025-09-01

- migrate from RUnit to testthat

## igvShiny 1.1.5 - 2024-08-29

- fix issue with loading bed files when app is run with query strings

## igvShiny 1.1.4 - 2024-08-25

- switch from Rcurl::url.exists to httr::http_error (Windows
  compatibility)

## igvShiny 1.1.3 - 2024-08-25

- stop using Amazon S3 URLs by default

## igvShiny 1.1.2 - 2024-08-16

- fix issue with VCF files

## igvShiny 1.1.1 - 2024-08-10

- fix issue with custom files not working properly

## igvShiny 1.0.0 - 2024-08-10

- sync with Bioconductor (3_19 release)

## igvShiny 0.99.7 - 2024-04-23

- change file links from igv-data.systemsbiology.net to gladki.pl/igvr

## igvShiny 0.99.6 - 2024-03-16

- add shinytest2 for igvShinyDemo-GFF3.R

## igvShiny 0.99.5 - 2024-03-14

- fix issues with GFF3 data
  - make igvShiny demo app for GFF3 working
  - update trackName of GFF3 (from URL)
  - udpate path to local GFF3

## igvShiny 0.99.4 - 2024-02-28

- add pkgdown content

## igvShiny 0.99.3 - 2024-02-16

- fix bug in function loadBamTrackFromLocalData
- improvge way of loading BAM files - show mismatches

## igvShiny 0.99.2 - 2024-02-09

- fix some Bioconductor NOTEs

## igvShiny 0.99.1 - 2024-02-05

- fix some Bioconductor NOTEs

## igvShiny 0.99.0 - 2024-02-04

- make the first Bioconductor release
