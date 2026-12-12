# Build the payload of a variant track read by url

The url half of the VariantTrack payload builder: returns an igv.js
track configuration for the `loadTrackConfig` handler in igvShiny.js,
like `.configListTrackPayload` does for a config list. Nothing is
written, so `files` is empty. An empty `indexURL` is left out of the
config: igv.js then loads the whole vcf file at once.

## Usage

``` r
.vcfUrlTrackPayload(trackName, vcfURL, indexURL, trackConfig = list())
```

## Arguments

- trackName:

  character string

- vcfURL:

  character string, url of the vcf file

- indexURL:

  character string, url of its tabix index, or "" for none

- trackConfig:

  a named list of additional igv.js track configuration options, merged
  onto the defaults

## Value

a list with `config`, the message body without `elementID`, and `files`,
`character(0)`
