# zoom the browser in or out

Calls igv.js `browser.zoomIn()` / `browser.zoomOut()` on the current
view, which act on every reference frame of a multi-locus view. How far
one step zooms, and where zooming stops (the smallest and largest
window), is igv.js behaviour, not checked here.

## Usage

``` r
zoomIn(session, id)

# S4 method for class 'ANY'
zoomIn(session, id)

zoomOut(session, id)

# S4 method for class 'ANY'
zoomOut(session, id)
```

## Arguments

- session:

  an environment or list, provided and managed by shiny

- id:

  character string, the html element id of this widget instance

## Value

nothing

## Details

S4 generics dispatching on `session`; the default methods (signature
`"ANY"`) send the message through a shiny session.

## Examples

``` r
if (interactive()) {
  # inside a shiny server function, with an igvShiny output "igvShiny_0":
  # zoomIn(session, "igvShiny_0")
  # zoomOut(session, "igvShiny_0")
}
```
