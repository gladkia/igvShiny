# list the names of the tracks a browser displays

Ask the browser for its track names, in display order (top to bottom).
Only named tracks are listed: the ideogram and the ruler, which have no
name, are left out. igv.js has no getTrackNames; the list is built from
the browser's track views. The request runs after pending track loads
and removals, so getTrackNames right after loadTrack lists the new
track.

## Usage

``` r
getTrackNames(session, id, requestId = NULL)

# S4 method for class 'ANY'
getTrackNames(session, id, requestId = NULL)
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

nothing; the names arrive on the reply input

## Details

An S4 generic dispatching on `session`; the default method (signature
`"ANY"`) sends the message through a shiny session, so packages building
on igvShiny can add methods for their own classes.

The answer arrives as a Shiny input. With a `requestId`, the reply is
`list(requestId = <the id>, trackNames = <character vector>)` on
`input$trackNamesReply.<id>` (module-scoped name also set), so a
blocking caller can match the reply to its request. With `requestId`
NULL, the reply is the character vector of names on
`input$trackNames.<id>`, an event an app can
[`observeEvent()`](https://rdrr.io/pkg/shiny/man/observeEvent.html) -
there is no id to echo.

## Examples

``` r
if (interactive()) {
  # inside a shiny server function, with an igvShiny output "igvShiny_0":
  # getTrackNames(session, "igvShiny_0")
  # observeEvent(input[["trackNames.igvShiny_0"]], {
  #   print(input[["trackNames.igvShiny_0"]])
  # })
}
```
