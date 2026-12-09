# load splice junctions counted from a loaded alignment track

draw the splice junctions in the reads of an alignment track already in
the browser (bam or cram), as desktop IGV does. Every `N` (skipped
region) in a read's CIGAR adds one read to the junction it spans; reads
with mapping quality `uniqueMappingQuality` or more count as uniquely
mapped, the rest as multi-mapped; 255 (mapping quality not available)
counts as multi-mapped too. The strand comes from the `XS` tag, "."
where reads have none. Pairs shown with `viewAsPairs` count each mate.

The counts cover the reads loaded for the current view, as in desktop
IGV, not the whole file, and they are recounted each time the alignment
track loads a new region, the view moves or the alignment track is
removed. Zoomed out past the alignment track's visibility window there
are no reads and so no junctions. They are counted from the reads igv.js
keeps after downsampling (`samplingDepth`), so in a dense window the
counts, and the read-count filters in `trackConfig`, see fewer reads
than the file has. The alignment track is looked up by name each time,
so reloading it under the same name keeps feeding this track.

## Usage

``` r
loadSpliceJunctionTrackFromAlignments(
  session,
  id,
  trackName,
  alignmentTrackName,
  uniqueMappingQuality = 10,
  trackHeight = 100,
  displayMode = "COLLAPSED",
  deleteTracksOfSameName = TRUE,
  trackConfig = list()
)
```

## Arguments

- session:

  an environment or list, provided and managed by shiny

- id:

  character string, the html element id of this widget instance

- trackName:

  character string, name of the junction track; must differ from
  `alignmentTrackName`

- alignmentTrackName:

  character string, name of the alignment track to count from; load it
  first

- uniqueMappingQuality:

  numeric, the lowest mapping quality counted as a uniquely mapped read;
  10 by default, as in desktop IGV

- trackHeight:

  an integer, 100 (pixels) by default

- displayMode:

  character, "COLLAPSED", "EXPANDED" or "SQUISHED"

- deleteTracksOfSameName:

  logical, default TRUE

- trackConfig:

  a named list of additional igv.js track configuration options; the
  junction filters and labels of `loadSpliceJunctionTrackFromURL` apply,
  e.g. `minUniquelyMappedReads`, `minTotalReads`,
  `minSplicedAlignmentOverhang`, `labelWith`. The track draws at every
  zoom level (`visibilityWindow` -1) and its height comes from
  `trackHeight`, so those two are not read from here.

## Value

nothing

## Examples

``` r
library(igvShiny)
demo_app_file <-
  system.file(package = "igvShiny", "showcase", "igvShinyDemo.R")
if (interactive()) {
  shiny::runApp(demo_app_file)
}
```
