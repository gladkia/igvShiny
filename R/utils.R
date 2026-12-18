#' get_tracks_dir
#
#' Get the directory where tracks are stored. The directory can be defined
#' with environmental variable.
#' If not defined the default is a directory called "tracks" in the temp
#' directory.
#
#' We need a local directory to write files - for instance,
#' a vcf file representing a genomic region of interest.
#' We then tell shiny about that directory, so that shiny's built-in http server
#' can serve up files we write there, ultimately consumed by igv.js
#'
#' @param env_var The name of the environmental variable to use.
#'
#' @return string with the path to the tracks directory.
#'
#' @examples
#' gtd <- get_tracks_dir(env_var = "TRACKS_DIR")
#'
#' @keywords utils
#' @export
get_tracks_dir <- function(env_var = "TRACKS_DIR") {
  checkmate::assert_string(env_var)
  default_dir <- file.path(tempdir(), "tracks")
  tracks_dir <- Sys.getenv(env_var, default_dir)

  checkmate::assert_access(dirname(tracks_dir), "rw")

  if (!dir.exists(tracks_dir)) {
    dir.create(tracks_dir, recursive = TRUE)
  }
  tracks_dir
} # get_tracks_dir
#-------------------------------------------------------------------------------
#' Get the tracks directory and make sure shiny serves that very directory
#'
#' @description The "tracks" resource path is registered once, when the package
#' is loaded. The default directory lives under \code{tempdir()}, which is not
#' guaranteed to stay put for the life of the process: when it moves, files are
#' written to the new directory while shiny still serves the old one, and igv.js
#' gets a 404 for a file that exists on disk. Re-registering the path before
#' each write keeps the served directory and the written directory the same.
#'
#' @return string with the path to the tracks directory.
#'
#' @keywords internal
.tracksDir <- function() {
  tracks_dir <- get_tracks_dir()
  # resourcePaths() is an atomic vector, so [["tracks"]] errors when the path is
  # not registered yet - which is the case the first time this runs (.onLoad)
  registered <- shiny::resourcePaths()
  served <- if ("tracks" %in% names(registered)) {
    registered[["tracks"]]
  } else {
    NULL
  }

  # normalizePath so that /var/... and its /private/var/... realpath (macOS)
  # do not look like two different directories
  canonical <- function(path) {
    normalizePath(path, winslash = "/", mustWork = FALSE)
  }

  if (is.null(served) || !identical(canonical(served), canonical(tracks_dir))) {
    if (!is.null(served)) {
      shiny::removeResourcePath("tracks")
    }
    shiny::addResourcePath("tracks", tracks_dir)
  }

  tracks_dir
} # .tracksDir
#-------------------------------------------------------------------------------
#' Name a file in the served tracks directory, and have it removed with the
#' session that asked for it
#'
#' @description Loaders write a file per track load and nothing ever removes
#' it. In an interactive session that is harmless - the default directory sits
#' under \code{tempdir()} and goes with the process - but a deployed app keeps
#' one R process across many user sessions, and \code{TRACKS_DIR} may point
#' outside \code{tempdir()} altogether, where nothing removes the files at all.
#' Alignment loads make it concrete: a bam export or a cram copy is gigabytes.
#'
#' The paths handed out to one session are collected in that session's
#' \code{userData}, and the first call registers a single
#' \code{session$onSessionEnded()} hook to unlink the set. Assignment goes
#' through a local binding to the \code{userData} environment on purpose:
#' \code{session$userData$x <- value} would call the assignment method of a
#' module's session proxy, which refuses to be written to.
#'
#' @param session a shiny session object
#' @param ext character string, the extension of the served file
#'
#' @return string with the path to the file
#'
#' @keywords internal
.trackFile <- function(session, ext) {
  .registerTrackFile(session, tempfile(tmpdir = .tracksDir(), fileext = ext))
} # .trackFile
#-------------------------------------------------------------------------------
#' Have a path removed when the session ends
#'
#' @description The companion of \code{.trackFile}, for the files a loader does
#' not name itself: \code{rtracklayer::export(format = "BAM")} writes an index
#' next to the bam it was given, and that index is served and leaks the same
#' way. The path need not exist yet, or ever - \code{unlink()} does not mind.
#'
#' @param session a shiny session object
#' @param path character string, the path to remove when the session ends
#'
#' @return the path, unchanged
#'
#' @keywords internal
.registerTrackFile <- function(session, path) {
  # a stub session (some downstream tests) has nothing to hang a hook on, and
  # a leaked file beats a loader that errors
  if (!is.function(session$onSessionEnded)) {
    return(path)
  }

  registry <- session$userData$igvShinyTrackFiles
  if (is.null(registry)) {
    registry <- new.env(parent = emptyenv())
    registry$paths <- character(0)
    user_data <- session$userData
    user_data$igvShinyTrackFiles <- registry
    session$onSessionEnded(function() unlink(registry$paths))
  }
  registry$paths <- c(registry$paths, path)

  path
} # .registerTrackFile
#-------------------------------------------------------------------------------
#' Make a file on disk reachable by igv.js
#'
#' @description Files igv.js reads by url have to sit in the directory shiny
#' serves as "tracks". Alignment files run to gigabytes, so the file is linked
#' rather than copied where the filesystem allows it (windows, and any mount
#' refusing links, falls back to a copy). The name is randomized: two loaders
#' may be handed same-named files from different directories.
#'
#' @param session a shiny session object; the staged file is removed when that
#' session ends
#' @param path character string, an existing file
#' @param ext character string, the extension of the served file
#'
#' @return string with the path to the file, relative to the shiny app
#'
#' @keywords internal
.stageTrackFile <- function(session, path, ext) {
  dest <- .trackFile(session, ext)
  ok <- suppressWarnings(file.symlink(normalizePath(path), dest))
  if (!ok) {
    ok <- file.copy(path, dest)
  }
  if (!ok) {
    stop(sprintf("igvShiny: could not stage '%s' for serving", path))
  }
  file.path("tracks", basename(dest))
} # .stageTrackFile

# TRUE when a HEAD request on url ends in a 2xx response. httr::http_error()
# only flags >= 400, so a final 3xx (a redirect without a Location httr can
# follow) used to pass as a reachable genome or GWAS file. Connection
# failures (DNS, refused proxy) still signal, as with http_error().
.urlResolves <- function(url) {
  httr::status_code(httr::HEAD(url)) %/% 100L == 2L
} # .urlResolves
#-------------------------------------------------------------------------------
#' Make character columns safe for a tab-separated file
#'
#' @description The loaders write their tables with
#' \code{write.table(sep = "\t", quote = FALSE)}: a tab inside a character
#' cell shifts the following columns and a newline or carriage return
#' splits one record into two, silently corrupting what igv.js draws
#' (IGVS-58). Replace each such character with a single space, on a copy.
#' Factor columns are written as text too, so they become character;
#' numeric and logical columns are returned untouched.
#'
#' @param tbl data.frame about to be written as a tab-separated table
#'
#' @return a copy of the data.frame with tabs, newlines and carriage
#' returns in character and factor columns replaced by spaces
#'
#' @noRd
.sanitizeTabularFields <- function(tbl) {
  checkmate::assert_class(tbl, "data.frame")

  textual <- vapply(
    tbl, function(x) is.character(x) || is.factor(x), logical(1)
  )
  for (column in which(textual)) {
    tbl[[column]] <- gsub("[\t\r\n]", " ", as.character(tbl[[column]]))
  }
  tbl
} # .sanitizeTabularFields
