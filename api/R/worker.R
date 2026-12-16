#' Background job execution
#'
#' Jobs run in separate R processes, never in the API process, so a seven-minute
#' analysis cannot block request handling and a crash in CDRPipe cannot take the
#' server down with it.
#'
#' Two execution modes, selected by `CDRPIPE_WORKER_MODE`:
#'
#' * `spawn` — one fresh process per job. Idle memory near zero; each job pays
#'   the matrix load.
#' * `pool` — persistent sessions, one per dataset, each holding its matrix in
#'   memory. First job pays the load; later jobs do not.
#'
#' The mode exists because the hosting target is a deployment decision, not an
#' architectural one. Nothing else in the codebase depends on which is used.

#' Write a job's results to disk
#'
#' Parquet when arrow is available, CSV otherwise. Results are written to a
#' file rather than held in memory because a Tahoe-100M run can return tens of
#' thousands of rows and several clients may poll concurrently.
#'
#' @param cfg configuration from [api_config()]
#' @param id job id
#' @param drugs result data frame
#' @return path written
#' @export
worker_write_results <- function(cfg, id, drugs) {
  if (requireNamespace("arrow", quietly = TRUE)) {
    path <- file.path(cfg$jobs_dir, paste0(id, ".parquet"))
    arrow::write_parquet(drugs, path)
  } else {
    path <- file.path(cfg$jobs_dir, paste0(id, ".csv"))
    utils::write.csv(drugs, path, row.names = FALSE)
  }
  path
}

#' Read a job's results back
#' @param path path recorded on the job row
#' @return data frame
#' @export
worker_read_results <- function(path) {
  if (grepl("\\.parquet$", path)) {
    as.data.frame(arrow::read_parquet(path))
  } else {
    utils::read.csv(path, stringsAsFactors = FALSE)
  }
}

#' Build the expression a worker process evaluates for one job
#' @noRd
worker_payload <- function(api_dir, cfg, ds_id, sig, params, ncores) {
  function(api_dir, cfg, ds_id, sig, params, ncores) {
    for (f in list.files(file.path(api_dir, "R"), pattern = "\\.R$", full.names = TRUE)) {
      source(f, local = FALSE)
    }
    ds <- dataset_get(cfg, ds_id)
    engine_run(ds, sig, params, ncores = ncores)
  }
}

#' Execute a single claimed job to completion
#'
#' @param cfg configuration from [api_config()]
#' @param job one-row job data frame from [jobs_claim_next()]
#' @param api_dir root of the API source tree
#' @param sessions environment holding pooled sessions (pool mode only)
#' @return invisibly, the final state
#' @export
worker_execute <- function(cfg, job, api_dir, sessions = NULL) {
  id <- job$id[1]
  params <- jsonlite::fromJSON(job$params_json[1])
  sig <- readRDS(file.path(cfg$jobs_dir, paste0(id, ".signature.rds")))

  res <- tryCatch({
    jobs_update(cfg, id, stage = "running")
    if (identical(cfg$worker_mode, "pool") && !is.null(sessions)) {
      s <- pool_session(cfg, sessions, job$dataset[1], api_dir)
      s$run(worker_payload(), args = list(api_dir, cfg, job$dataset[1], sig, params, cfg$job_ncores))
    } else {
      callr::r(worker_payload(),
               args = list(api_dir, cfg, job$dataset[1], sig, params, cfg$job_ncores),
               timeout = cfg$job_timeout)
    }
  }, error = function(e) e)

  if (inherits(res, "error")) {
    jobs_update(cfg, id, state = "failed", finished_at = now_iso(),
                stage = "failed", error = conditionMessage(res))
    return(invisible("failed"))
  }

  path <- worker_write_results(cfg, id, res$drugs)
  jobs_update(cfg, id, state = "succeeded", finished_at = now_iso(), stage = "complete",
              result_path = path, n_profiles = res$n_profiles, n_hits = res$n_hits)
  invisible("succeeded")
}

#' Get or create a pooled session for a dataset, with its matrix preloaded
#' @noRd
pool_session <- function(cfg, sessions, ds_id, api_dir) {
  key <- paste0("ds_", ds_id)
  s <- sessions[[key]]
  if (!is.null(s) && s$get_state() != "finished") return(s)
  s <- callr::r_session$new()
  sessions[[key]] <- s
  s
}

#' Poll the queue and run jobs until stopped
#'
#' Intended to be launched as its own process; see `worker_main.R`.
#'
#' @param cfg configuration from [api_config()]
#' @param api_dir root of the API source tree
#' @param poll_seconds idle sleep between queue checks
#' @param once run a single pass and return, for tests
#' @return invisible NULL
#' @export
worker_loop <- function(cfg, api_dir, poll_seconds = 2, once = FALSE) {
  sessions <- new.env(parent = emptyenv())
  repeat {
    job <- jobs_claim_next(cfg)
    if (is.null(job)) {
      if (once) break
      Sys.sleep(poll_seconds)
      next
    }
    message(sprintf("[worker] running job %s (%s)", job$id[1], job$dataset[1]))
    worker_execute(cfg, job, api_dir, sessions)
    if (once) break
  }
  invisible(NULL)
}
