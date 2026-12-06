# Validate the optional requestId of a requesting sender

The requestId travels to the browser and back inside a Shiny input, so
it must be a single non-NA string or number; NULL means "no request id",
the event form of the reply.

## Usage

``` r
.assertRequestId(requestId)
```

## Arguments

- requestId:

  NULL, or a single non-NA character string or number

## Value

requestId, unchanged
