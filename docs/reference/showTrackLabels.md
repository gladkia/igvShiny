# show or hide the track name labels

Show (`newState` TRUE) or hide (FALSE) the name label igv.js draws in
the top left corner of every track viewport
(`browser.setTrackLabelVisibility()`).

## Usage

``` r
showTrackLabels(session, id, newState)

# S4 method for class 'ANY'
showTrackLabels(session, id, newState)
```

## Arguments

- session:

  an environment or list, provided and managed by shiny

- id:

  character string, the html element id of this widget instance

- newState:

  logical(1), TRUE to show the labels, FALSE to hide them

## Value

nothing

## Details

An S4 generic dispatching on `session`; the default method (signature
`"ANY"`) sends the message through a shiny session.

## Examples

``` r
if (interactive()) {
  # inside a shiny server function, with an igvShiny output "igvShiny_0":
  # showTrackLabels(session, "igvShiny_0", FALSE)
}
```
