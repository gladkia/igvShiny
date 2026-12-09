# Build the payload of a splice junction track counted from alignments

The browser-free half of `loadSpliceJunctionTrackFromAlignments`:
returns the message body the handler of that name in igvShiny.js reads.
Nothing is written, so `files` is empty.

## Usage

``` r
.alignmentJunctionTrackPayload(
  trackName,
  alignmentTrackName,
  uniqueMappingQuality = 10,
  trackHeight = 100,
  displayMode = "COLLAPSED",
  trackConfig = list()
)
```

## Arguments

- trackName:

  character string

- alignmentTrackName:

  character string, the alignment track to count

- uniqueMappingQuality:

  numeric, lowest MAPQ counted as unique

- trackHeight:

  an integer, 100 (pixels) by default

- displayMode:

  character, "COLLAPSED", "EXPANDED" or "SQUISHED"

- trackConfig:

  a named list of additional igv.js track configuration options, merged
  onto the defaults

## Value

a list with `config`, the message body without `elementID`, and `files`,
`character(0)`
