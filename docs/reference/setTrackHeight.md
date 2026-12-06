# set the height of the named track(s)

Set the height, in pixels, of every track the browser displays under
`trackName`. The change runs after pending track loads and removals, so
a height set right after loadTrack applies to the new track. An unknown
name is a no-op with a console warning in the browser, not an error.

## Usage

``` r
setTrackHeight(session, id, trackName, newHeight)

# S4 method for class 'ANY'
setTrackHeight(session, id, trackName, newHeight)
```

## Arguments

- session:

  an environment or list, provided and managed by shiny

- id:

  character string, the html element id of this widget instance

- trackName:

  character string, the display name of the track(s)

- newHeight:

  numeric, a positive finite number of pixels

## Value

nothing

## Details

An S4 generic dispatching on `session`; the default method (signature
`"ANY"`) sends the message through a shiny session.

## Examples

``` r
if (interactive()) {
  # inside a shiny server function, with an igvShiny output "igvShiny_0":
  # setTrackHeight(session, "igvShiny_0", "my track", 150)
}
```
