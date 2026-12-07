# replace the igv.js feature-click popover with a JavaScript function

Supply a JavaScript function, as text, that igvShiny calls when a track
feature is clicked. Its return value decides the popover: `undefined` or
`true` keeps the igv.js default popover, a string becomes the popover
HTML, anything else (e.g. `false`) shows no popover. `NULL` removes the
function and restores the default.

## Usage

``` r
setTrackClickFunction(session, id, javascriptFunction)

# S4 method for class 'ANY'
setTrackClickFunction(session, id, javascriptFunction)
```

## Arguments

- session:

  an environment or list, provided and managed by shiny

- id:

  character string, the html element id of this widget instance

- javascriptFunction:

  NULL, or a list with exactly the names `arguments` and `body` (any
  order), each a single non-NA string (`body` non-empty), compiled in
  the page with `new Function(arguments, body)`, e.g.
  `list(arguments = "track, popoverData", body = "return false;")`

## Value

nothing

## Details

An S4 generic dispatching on `session`; the default method (signature
`"ANY"`) sends the message through a shiny session.

The function's return value decides the popover: `undefined` or `true`
shows the igv.js default popover, a string is used as the popover HTML,
anything else (e.g. `false`) suppresses the popover.

The function runs in the page with the page's privileges, like
[`htmlwidgets::JS()`](https://rdrr.io/pkg/htmlwidgets/man/JS.html): its
body must come from the app author and never be built from end-user
input. Compiling it with `new Function` needs a Content-Security-Policy
that allows `unsafe-eval`. The function is stored per widget id in the
page, so it survives a re-render of the same widget, and the last call
always wins, also when it is sent before the widget is drawn. An error
thrown inside it is logged to the browser console and the default
popover is shown.

## Examples

``` r
if (interactive()) {
  # inside a shiny server function, with an igvShiny output "igvShiny_0":
  # setTrackClickFunction(session, "igvShiny_0",
  #                       list(arguments = "track, popoverData",
  #                            body = "return '<b>' + track.name + '</b>';"))
  # back to the default popover:
  # setTrackClickFunction(session, "igvShiny_0", NULL)
}
```
