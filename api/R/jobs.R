#' Job store backed by SQLite
#'
#' A job outlives the HTTP request that created it, so its state has to survive
#' a client disconnect and an API restart. SQLite is sufficient for a single
#' host and keeps the deployment to one file; swap this module for Redis or
#' Postgres if the API is ever scaled across machines.

JOB_STATES <- c("queued", "running", "succeeded", "failed", "cancelled")

#' Open the job database, creating the schema on first use
#' @param cfg configuration from [api_config()]
#' @return a DBI connection
#' @export
jobs_connect <- function(cfg) {
  con <- DBI::dbConnect(RSQLite::SQLite(), cfg$db_path)
  DBI::dbExecute(con, "PRAGMA journal_mode = WAL")
  DBI::dbExecute(con, "PRAGMA busy_timeout = 5000")
  DBI::dbExecute(con, "
    CREATE TABLE IF NOT EXISTS jobs (
      id            TEXT PRIMARY KEY,
      state         TEXT NOT NULL,
      dataset       TEXT NOT NULL,
      params_json   TEXT NOT NULL,
      n_genes       INTEGER,
      n_up          INTEGER,
      n_down        INTEGER,
      created_at    TEXT NOT NULL,
      started_at    TEXT,
      finished_at   TEXT,
      stage         TEXT,
      error         TEXT,
      result_path   TEXT,
      n_profiles    INTEGER,
      n_hits        INTEGER,
      api_key       TEXT
    )")
  DBI::dbExecute(con, "CREATE INDEX IF NOT EXISTS idx_jobs_state ON jobs(state)")
  con
}

#' Generate an opaque job identifier
#' @return a 32-character hexadecimal string
#' @noRd
job_new_id <- function() {
  paste0(sprintf("%08x", sample.int(.Machine$integer.max, 4L, replace = TRUE)), collapse = "")
}

#' Current UTC timestamp in ISO-8601
#' @noRd
now_iso <- function() format(as.POSIXct(Sys.time(), tz = "UTC"), "%Y-%m-%dT%H:%M:%SZ")

#' Insert a new job in the queued state
#'
#' @param cfg configuration from [api_config()]
#' @param dataset dataset id
#' @param params validated parameter list
#' @param sig validated signature
#' @param api_key optional caller identity, for per-key quotas
#' @return the new job id
#' @export
jobs_create <- function(cfg, dataset, params, sig, api_key = NA_character_) {
  con <- jobs_connect(cfg); on.exit(DBI::dbDisconnect(con))
  queued <- DBI::dbGetQuery(con, "SELECT COUNT(*) AS n FROM jobs WHERE state IN ('queued','running')")$n
  if (queued >= cfg$max_queued) {
    stop(sprintf("server queue is full (%d jobs); retry later", queued), call. = FALSE)
  }
  id <- job_new_id()
  DBI::dbExecute(con,
    "INSERT INTO jobs (id, state, dataset, params_json, n_genes, n_up, n_down, created_at, stage, api_key)
     VALUES (?,?,?,?,?,?,?,?,?,?)",
    params = list(id, "queued", dataset, jsonlite::toJSON(params, auto_unbox = TRUE),
                  length(sig$genes), sig$n_up, sig$n_down, now_iso(), "queued", api_key))
  id
}

#' Fetch one job
#' @param cfg configuration from [api_config()]
#' @param id job id
#' @return a one-row data frame, or NULL when absent
#' @export
jobs_get <- function(cfg, id) {
  con <- jobs_connect(cfg); on.exit(DBI::dbDisconnect(con))
  r <- DBI::dbGetQuery(con, "SELECT * FROM jobs WHERE id = ?", params = list(id))
  if (!nrow(r)) NULL else r
}

#' Update mutable fields of a job
#' @param cfg configuration from [api_config()]
#' @param id job id
#' @param ... named fields to set
#' @return invisibly, the number of rows changed
#' @export
jobs_update <- function(cfg, id, ...) {
  fields <- list(...)
  if (!length(fields)) return(invisible(0L))
  allowed <- c("state", "started_at", "finished_at", "stage", "error",
               "result_path", "n_profiles", "n_hits")
  bad <- setdiff(names(fields), allowed)
  if (length(bad)) stop("cannot update field(s): ", paste(bad, collapse = ", "))
  con <- jobs_connect(cfg); on.exit(DBI::dbDisconnect(con))
  sql <- sprintf("UPDATE jobs SET %s WHERE id = ?",
                 paste(sprintf("%s = ?", names(fields)), collapse = ", "))
  invisible(DBI::dbExecute(con, sql, params = c(unname(fields), list(id))))
}

#' Claim the oldest queued job, atomically
#'
#' Returns NULL when the queue is empty. The update is guarded on the current
#' state so two workers cannot claim the same job.
#'
#' @param cfg configuration from [api_config()]
#' @return a one-row data frame or NULL
#' @export
jobs_claim_next <- function(cfg) {
  con <- jobs_connect(cfg); on.exit(DBI::dbDisconnect(con))
  DBI::dbBegin(con)
  r <- DBI::dbGetQuery(con,
    "SELECT * FROM jobs WHERE state = 'queued' ORDER BY created_at LIMIT 1")
  if (!nrow(r)) { DBI::dbCommit(con); return(NULL) }
  changed <- DBI::dbExecute(con,
    "UPDATE jobs SET state='running', started_at=?, stage='starting'
     WHERE id = ? AND state = 'queued'",
    params = list(now_iso(), r$id[1]))
  DBI::dbCommit(con)
  if (changed == 0L) return(NULL)  # lost the race
  r
}

#' List jobs, most recent first
#' @param cfg configuration from [api_config()]
#' @param state optional state filter
#' @param limit maximum rows
#' @return data frame
#' @export
jobs_list <- function(cfg, state = NULL, limit = 50L) {
  con <- jobs_connect(cfg); on.exit(DBI::dbDisconnect(con))
  if (is.null(state)) {
    DBI::dbGetQuery(con, "SELECT * FROM jobs ORDER BY created_at DESC LIMIT ?",
                    params = list(as.integer(limit)))
  } else {
    DBI::dbGetQuery(con, "SELECT * FROM jobs WHERE state = ? ORDER BY created_at DESC LIMIT ?",
                    params = list(state, as.integer(limit)))
  }
}

#' Public representation of a job for JSON responses
#' @param row a one-row job data frame
#' @return list suitable for serialisation
#' @export
job_public <- function(row) {
  nn <- function(x) if (is.null(x) || length(x) == 0 || is.na(x)) NULL else unname(x)
  # Drop NULL entries: unboxedJSON renders a NULL element as {}, which reads as
  # an empty object rather than an absent field.
  drop_null <- function(x) x[!vapply(x, is.null, logical(1))]
  drop_null(list(
    id         = row$id[1],
    state      = row$state[1],
    dataset    = row$dataset[1],
    stage      = nn(row$stage[1]),
    params     = jsonlite::fromJSON(row$params_json[1]),
    signature  = list(n_genes = nn(row$n_genes[1]), n_up = nn(row$n_up[1]), n_down = nn(row$n_down[1])),
    created_at = row$created_at[1],
    started_at = nn(row$started_at[1]),
    finished_at = nn(row$finished_at[1]),
    n_profiles = nn(row$n_profiles[1]),
    n_hits     = nn(row$n_hits[1]),
    error      = nn(row$error[1])
  ))
}
