# Range request server support for igvShiny
# Enables HTTP 206 Partial Content streaming of local files directly from disk
# via ShinySession$registerDataObj(). A range is read into memory, a full
# file is streamed from disk by httpuv.

#' Internal HTTP Range request handler for local files
#'
#' @param filePath character, normalized path to existing local file
#' @param req environment, Rook request environment supplied by Shiny
#'
#' @return An \code{httpResponse} object (status 206 for Range requests, 200 otherwise)
#'
#' @keywords internal
.serveFileWithHttpRange <- function(filePath, req) {
  if (!file.exists(filePath)) {
    return(shiny::httpResponse(
      status = 404L,
      content_type = "text/plain",
      content = "File not found"
    ))
  }

  fileSize <- as.numeric(file.info(filePath)$size)
  rangeHeader <- req$HTTP_RANGE

  defaultHeaders <- list(
    "Accept-Ranges" = "bytes",
    "Access-Control-Allow-Origin" = "*"
  )

  # Full-file GET helper: 200 OK, streamed from disk by httpuv, which also
  # sets Content-Length. as.character(100000) is "1e+05", and a client reads
  # that as a body of one byte. (Shiny still sends "1e+05" for a HEAD request
  # and overwrites any value set here; igv.js sends none for these files.)
  serveFullFile <- function() {
    shiny::httpResponse(
      status = 200L,
      content_type = "application/octet-stream",
      content = list(file = filePath, owned = FALSE),
      headers = defaultHeaders
    )
  }

  # 416 Range Not Satisfiable helper
  rangeNotSatisfiable <- function() {
    shiny::httpResponse(
      status = 416L,
      content_type = "text/plain",
      content = "Requested Range Not Satisfiable",
      headers = list(
        "Content-Range" = sprintf("bytes */%s", format(fileSize, scientific = FALSE)),
        "Access-Control-Allow-Origin" = "*"
      )
    )
  }

  # Full-file GET (no Range header)
  if (is.null(rangeHeader) || !nzchar(rangeHeader)) {
    return(serveFullFile())
  }

  # RFC 7233 Section 4.3: If Range header contains multiple ranges (e.g. "bytes=0-1,3-4")
  # or does not start with "bytes=", ignore the Range header and return 200 OK.
  if (!grepl("^bytes=", rangeHeader) || grepl(",", rangeHeader)) {
    return(serveFullFile())
  }

  rangeVal <- sub("^bytes=", "", rangeHeader)

  # Check for suffix range: "bytes=-500" (last 500 bytes)
  if (grepl("^-([0-9]+)$", rangeVal)) {
    suffixLen <- suppressWarnings(as.numeric(sub("^-", "", rangeVal)))
    if (is.na(suffixLen) || suffixLen <= 0) {
      return(rangeNotSatisfiable())
    }
    start <- max(0, fileSize - suffixLen)
    end <- fileSize - 1
  } else if (grepl("^([0-9]+)-([0-9]*)$", rangeVal)) {
    # Standard range: "bytes=start-end" or "bytes=start-"
    parts <- regmatches(rangeVal, regexec("^([0-9]+)-([0-9]*)$", rangeVal))[[1]]
    start <- suppressWarnings(as.numeric(parts[2]))
    # end before start is an invalid spec (RFC 7233 2.1). igv.js sends one
    # when its BGZF cache asks for the tail past EOF of a small bam
    # ("bytes=76032-36160" for a 36 kB file); 416 aborts the track, while a
    # 200 is sliced to [start, ...) by igv.js, i.e. to nothing. The body is
    # left empty instead of the whole file, which could be gigabytes.
    if (nzchar(parts[3]) &&
        isTRUE(suppressWarnings(as.numeric(parts[3])) < start)) {
      return(shiny::httpResponse(
        status = 200L,
        content_type = "application/octet-stream",
        content = raw(0),
        headers = defaultHeaders
      ))
    }
    if (is.na(start) || start < 0 || start >= fileSize) {
      return(rangeNotSatisfiable())
    }
    if (nzchar(parts[3])) {
      end <- suppressWarnings(as.numeric(parts[3]))
      if (is.na(end)) end <- fileSize - 1
    } else {
      end <- fileSize - 1
    }
    end <- min(end, fileSize - 1)
  } else {
    # Malformed range header: per RFC 7233, ignore and serve 200 OK
    return(serveFullFile())
  }

  # "bytes=0-" asks for the whole file, and a range of 2 GB or more does not
  # fit in one readBin() call. A server may ignore Range (RFC 7233 3.1).
  lengthToRead <- end - start + 1
  if (identical(rangeVal, "0-") || lengthToRead > .Machine$integer.max) {
    return(serveFullFile())
  }
  lengthToRead <- as.integer(lengthToRead)

  con <- file(filePath, "rb")
  on.exit(close(con), add = TRUE)
  seek(con, where = start, origin = "start")
  bytes <- readBin(con, "raw", n = lengthToRead)

  headers <- defaultHeaders
  headers[["Content-Range"]] <- sprintf(
    "bytes %s-%s/%s",
    format(start, scientific = FALSE),
    format(end, scientific = FALSE),
    format(fileSize, scientific = FALSE)
  )
  headers[["Content-Length"]] <- as.character(lengthToRead)

  shiny::httpResponse(
    status = 206L,
    content_type = "application/octet-stream",
    content = bytes,
    headers = headers
  )
} # .serveFileWithHttpRange

# counter behind serveLocalFile() data object names
.serveCounter <- new.env(parent = emptyenv())
.serveCounter$n <- 0L

#' Serve a local file via HTTP Range Requests from the Shiny session
#'
#' Registers a local file with the active Shiny session so that \code{igv.js}
#' can stream chunks of the file using HTTP 206 Partial Content requests.
#' This allows random-access binary formats (such as BAM, BAI, CRAM, CRAI,
#' BigWig, and Tabix-indexed files) of arbitrary size to be viewed in \code{igvShiny}
#' without loading them into R memory or copying them to temporary directories.
#'
#' The returned URL is relative to the Shiny application root and is routed
#' through the same HTTP port as the Shiny session, ensuring compatibility
#' with Posit Connect, shinyapps.io, reverse proxies, and local development.
#'
#' @param session Shiny session object (must be an active Shiny session)
#' @param filePath character string, path to an existing, readable local file
#'
#' @return A character string containing the relative URL to access the file
#'   from the browser (e.g. \code{"session/<token>/dataobj/<filename>?..."})
#'
#' @examples
#' \dontrun{
#' # Inside a Shiny server function:
#' server <- function(input, output, session) {
#'   bam_url <- serveLocalFile(session, "data/sample.bam")
#'   bai_url <- serveLocalFile(session, "data/sample.bam.bai")
#'
#'   tracks <- list(
#'     list(
#'       name = "Sample BAM",
#'       type = "alignment",
#'       format = "bam",
#'       url = bam_url,
#'       indexURL = bai_url
#'     )
#'   )
#'   output$igv <- renderIgvShiny({
#'     igvShiny(genomeOptions, tracks = tracks)
#'   })
#' }
#' }
#'
#' @export
#' @keywords utils
serveLocalFile <- function(session, filePath) {
  checkmate::assert_multi_class(
    session, c("ShinySession", "session_proxy", "environment")
  )
  checkmate::assert_file_exists(filePath, access = "r")

  normPath <- normalizePath(filePath, winslash = "/", mustWork = TRUE)
  filename <- basename(normPath)

  # A unique identifier preserving the filename and extension. A counter,
  # not R's RNG: drawing would shift the stream of a user's set.seed()
  # (igvR#74)
  .serveCounter$n <- .serveCounter$n + 1L
  dataObjName <- paste0(
    substr(utils::packageVersion("igvShiny"), 1, 4),
    "_",
    sprintf("%08x", .serveCounter$n),
    "_",
    filename
  )

  url <- session$registerDataObj(
    name = dataObjName,
    data = normPath,
    filterFunc = .serveFileWithHttpRange
  )

  url
} # serveLocalFile
