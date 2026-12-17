#' Configuration for the CDRPipe API
#'
#' Every setting is overridable by environment variable so that the same image
#' runs unchanged on a laptop, a lab server or a cloud instance. The hosting
#' target is deliberately not baked in: see `worker_mode` below.

#' Read an environment variable with a typed default
#'
#' @param name environment variable name
#' @param default value used when the variable is unset or empty
#' @param type one of "character", "integer", "numeric", "logical"
#' @return the coerced value
env_get <- function(name, default, type = c("character", "integer", "numeric", "logical")) {
  type <- match.arg(type)
  raw <- Sys.getenv(name, unset = NA_character_)
  if (is.na(raw) || !nzchar(raw)) return(default)
  switch(type,
    character = raw,
    integer   = as.integer(raw),
    numeric   = as.numeric(raw),
    logical   = tolower(raw) %in% c("1", "true", "yes", "on")
  )
}

#' Default root for the data files
#'
#' @details
#' The API ships inside the drug_repurposing repository, one level below its
#' root, so the signature matrices are expected at `../scripts/data` — the
#' location the installation guide tells users to unpack the Box archive into.
#' This is resolved relative to the API directory rather than the working
#' directory, so the server behaves the same however it is launched. It falls
#' back to a relative path when `API_DIR` is unset (under `testthat`, or in the
#' container, where `CDRPIPE_DATA_ROOT` is set explicitly).
#'
#' @return absolute path to the data root
default_data_root <- function() {
  if (exists("API_DIR", envir = globalenv())) {
    p <- file.path(get("API_DIR", envir = globalenv()), "..", "scripts", "data")
    if (dir.exists(p)) return(normalizePath(p, mustWork = FALSE))
  }
  normalizePath(file.path("..", "scripts", "data"), mustWork = FALSE)
}

#' Default directory for the job database and job results
#'
#' @details
#' The API process and the worker processes coordinate only through this
#' directory, so the default must resolve to the same path in every process.
#' `tempdir()` does not: R creates a fresh per-session temporary directory, so
#' using it would hand the API and the worker separate SQLite databases, and
#' submitted jobs would sit in `queued` forever while the worker polled an empty
#' queue of its own. `tools::R_user_dir()` is stable across processes, scoped to
#' the user on every platform, and needs no new dependency.
#'
#' @return absolute path to the state directory
default_state_dir <- function() {
  file.path(tools::R_user_dir("cdrpipe-api", which = "cache"), "state")
}

#' Assemble the API configuration
#'
#' @details
#' `worker_mode` is the one setting that depends on where the API is hosted, and
#' it is a runtime choice rather than an architectural one:
#'
#' * `"pool"` — a fixed set of persistent R sessions, each holding a dataset's
#'   perturbation matrix in memory. First request pays the load cost, every
#'   later request does not. Appropriate for a dedicated server. Memory cost is
#'   roughly `pool_size * matrix_size`, and the Tahoe-100M matrix is ~2.9 GB.
#' * `"spawn"` — a fresh R process per job, loading only what that job needs and
#'   releasing it on completion. Idle memory is near zero, but every job pays
#'   the matrix load. Appropriate for shared or autoscaled infrastructure.
#'
#' Start with `"spawn"` when capacity is unknown; move to `"pool"` once the host
#' is chosen and its memory is known.
#'
#' @return a named list of settings
#' @export
api_config <- function() {
  cfg <- list(
    # --- data ---------------------------------------------------------------
    data_root   = env_get("CDRPIPE_DATA_ROOT", default_data_root()),
    gene_table  = env_get("CDRPIPE_GENE_TABLE", ""),

    # --- execution ----------------------------------------------------------
    worker_mode = env_get("CDRPIPE_WORKER_MODE", "spawn"),
    pool_size   = env_get("CDRPIPE_POOL_SIZE", 1L, "integer"),
    job_ncores  = env_get("CDRPIPE_JOB_NCORES", 4L, "integer"),
    max_queued  = env_get("CDRPIPE_MAX_QUEUED", 50L, "integer"),
    job_timeout = env_get("CDRPIPE_JOB_TIMEOUT_SEC", 7200L, "integer"),

    # --- analysis defaults --------------------------------------------------
    # 10,000 is the default because the GPD tail fit reproduces the
    # 100,000-permutation result to within 1-3% (median Jaccard 0.97) at about
    # 2.4x the speed. Callers may raise it; see validate_params().
    default_permutations = env_get("CDRPIPE_DEFAULT_PERMUTATIONS", 10000L, "integer"),
    max_permutations     = env_get("CDRPIPE_MAX_PERMUTATIONS", 100000L, "integer"),
    default_method       = env_get("CDRPIPE_DEFAULT_METHOD", "drug_level"),

    # --- storage ------------------------------------------------------------
    # NOT tempdir(): R gives every process its own, so an API and a worker
    # started without CDRPIPE_STATE_DIR would each get a private job database
    # and never see the other's work -- jobs would queue forever with no error.
    # R_user_dir() is stable across processes and per-user on every platform.
    state_dir   = env_get("CDRPIPE_STATE_DIR", default_state_dir()),

    # --- http ---------------------------------------------------------------
    host        = env_get("CDRPIPE_HOST", "127.0.0.1"),
    port        = env_get("CDRPIPE_PORT", 8000L, "integer"),
    require_key = env_get("CDRPIPE_REQUIRE_API_KEY", FALSE, "logical"),
    api_keys    = env_get("CDRPIPE_API_KEYS", ""),
    max_genes   = env_get("CDRPIPE_MAX_GENES", 50000L, "integer"),
    page_size   = env_get("CDRPIPE_PAGE_SIZE", 1000L, "integer"),
    max_page    = env_get("CDRPIPE_MAX_PAGE_SIZE", 10000L, "integer")
  )

  if (!cfg$worker_mode %in% c("pool", "spawn")) {
    stop("CDRPIPE_WORKER_MODE must be 'pool' or 'spawn', got: ", cfg$worker_mode)
  }
  cfg$jobs_dir <- file.path(cfg$state_dir, "jobs")
  cfg$db_path  <- file.path(cfg$state_dir, "jobs.sqlite")
  dir.create(cfg$jobs_dir, recursive = TRUE, showWarnings = FALSE)
  cfg
}

#' Split the configured API keys into a character vector
#' @param cfg configuration from [api_config()]
#' @return character vector of accepted keys (empty when auth is disabled)
#' @export
api_key_set <- function(cfg) {
  if (!nzchar(cfg$api_keys)) return(character(0))
  trimws(strsplit(cfg$api_keys, ",", fixed = TRUE)[[1]])
}
