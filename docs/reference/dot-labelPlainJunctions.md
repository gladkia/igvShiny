# Turn plain junction names into the label attribute

igv.js parses the bed name into attributes only when it holds a "=" and
a ";" past its first character, and its junction renderer fails on a
feature without attributes: nothing of the track is drawn. Packed names
are returned as they are, a plain name becomes the `label` the renderer
prints, and a missing one a blank label.

## Usage

``` r
.labelPlainJunctions(name)
```

## Arguments

- name:

  character vector, the bed name column

## Value

character vector of the same length
