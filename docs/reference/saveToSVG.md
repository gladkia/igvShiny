# export the current browser view as an SVG string

Ask the browser to render its current view with `browser.toSVG()` and
send the SVG back as a string. Nothing is written to disk on the R side;
saving the string to a file is the caller's job.

## Usage

``` r
saveToSVG(session, id, requestId = NULL)

# S4 method for class 'ANY'
saveToSVG(session, id, requestId = NULL)
```

## Arguments

- session:

  an environment or list, provided and managed by shiny

- id:

  character string, the html element id of this widget instance

- requestId:

  NULL (default), or a single non-NA string or number identifying the
  request

## Value

nothing; the SVG string arrives on the reply input

## Details

An S4 generic dispatching on `session`; the default method (signature
`"ANY"`) sends the message through a shiny session.

The SVG arrives as a Shiny input. With a `requestId`, the reply is
`list(requestId = <the id>, svg = <string>)` on `input$svgReply.<id>`
(module-scoped name also set), so a blocking caller can match the reply
to its request. With `requestId` NULL, the reply is the SVG string on
`input$svg.<id>`, an event an app can
[`observeEvent()`](https://rdrr.io/pkg/shiny/man/observeEvent.html) -
there is no id to echo.

## Examples

``` r
if (interactive()) {
  # inside a shiny server function, with an igvShiny output "igvShiny_0":
  # saveToSVG(session, "igvShiny_0")
  # observeEvent(input[["svg.igvShiny_0"]], {
  #   writeLines(input[["svg.igvShiny_0"]], "view.svg")
  # })
}
```
