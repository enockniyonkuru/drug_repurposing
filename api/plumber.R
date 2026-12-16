#* @apiTitle CDRPipe API
#* @apiDescription Programmatic access to the CDRPipe transcriptional drug-repurposing
#*   engine. Submit a disease signature, choose a perturbation resource, and retrieve
#*   ranked drug candidates with empirical significance estimates.
#*
#*   Analyses run as background jobs because a single disease scored against
#*   Tahoe-100M takes minutes, well beyond any HTTP timeout. Submit with
#*   `POST /jobs`, poll `GET /jobs/{id}`, then fetch `GET /jobs/{id}/results`.
#*
#*   All scoring is performed by the CDRPipe R package, which is the single
#*   scientific implementation. This API does not reimplement the method.
#* @apiVersion 0.1.0
#* @apiContact list(name = "CDRPipe", url = "https://github.com/enockniyonkuru/drug_repurposing")
#* @apiLicense list(name = "MIT")

API_DIR <- normalizePath(dirname(sys.frame(1)$ofile %||% "."), mustWork = FALSE)
for (f in list.files(file.path(API_DIR, "R"), pattern = "\\.R$", full.names = TRUE)) {
  source(f, local = FALSE)
}
CFG <- api_config()

#* Reject requests without a valid API key, when keys are configured
#* @filter auth
function(req, res) {
  keys <- api_key_set(CFG)
  if (!CFG$require_key || !length(keys)) return(plumber::forward())
  supplied <- req$HTTP_X_API_KEY %||% ""
  if (!nzchar(supplied) || !supplied %in% keys) {
    res$status <- 401
    return(list(error = "unauthorized",
                detail = "supply a valid key in the X-API-Key header"))
  }
  req$api_key <- supplied
  plumber::forward()
}

#* Liveness and capacity check
#* @get /health
#* @serializer unboxedJSON
function() {
  q <- jobs_list(CFG, state = "queued", limit = 1000L)
  r <- jobs_list(CFG, state = "running", limit = 1000L)
  list(
    status      = "ok",
    version     = "0.1.0",
    cdrpipe     = as.character(utils::packageVersion("CDRPipe")),
    worker_mode = CFG$worker_mode,
    queued      = nrow(q),
    running     = nrow(r),
    queue_limit = CFG$max_queued
  )
}

#* Perturbation resources available on this server
#* @get /datasets
#* @serializer unboxedJSON
function() {
  list(datasets = datasets_public(CFG))
}

#* Submit an analysis
#*
#* Body: `dataset` (string), `signature` (either `genes` + `logfc`, or `up` + `down`),
#* and optional `params`.
#*
#* `params.method` selects the statistics: `drug_level` (default) assesses
#* significance per drug, applying a Sidak correction across each drug's
#* profiles before Benjamini-Hochberg control across drugs. `legacy` reproduces
#* the published behaviour, applying FDR per profile and deduplicating after.
#*
#* @post /jobs
#* @serializer unboxedJSON
function(req, res) {
  body <- req$body
  if (is.null(body) || !length(body)) {
    res$status <- 400
    return(list(error = "validation_failed", detail = "request body is empty or not JSON"))
  }
  dataset <- validate_dataset(body, CFG)
  params  <- validate_params(body, CFG)
  sig     <- validate_signature(body, CFG)

  id <- jobs_create(CFG, dataset, params, sig, req$api_key %||% NA_character_)
  # The signature travels via disk, not the database: it can be large and is
  # of no use to queries.
  saveRDS(sig, file.path(CFG$jobs_dir, paste0(id, ".signature.rds")))

  res$status <- 202
  res$setHeader("Location", paste0("/jobs/", id))
  out <- list(job_id = id, state = "queued", poll = paste0("/jobs/", id))
  adequacy <- permutation_adequacy(params, dataset_get(CFG, dataset))
  if (!is.null(adequacy)) out$warning <- adequacy
  if (sig$n_duplicates_dropped > 0) {
    out$note <- sprintf("%d duplicate gene identifiers were dropped, first occurrence kept",
                        sig$n_duplicates_dropped)
  }
  out
}

#* Job status
#* @param id job identifier
#* @get /jobs/<id>
#* @serializer unboxedJSON
function(id, res) {
  row <- jobs_get(CFG, id)
  if (is.null(row)) { res$status <- 404; return(list(error = "not_found", detail = "no such job")) }
  job_public(row)
}

#* Recent jobs
#* @param state optional filter: queued, running, succeeded, failed, cancelled
#* @param limit maximum rows, default 50
#* @get /jobs
#* @serializer unboxedJSON
function(state = NULL, limit = 50) {
  limit <- min(as.integer(limit), 500L)
  rows <- jobs_list(CFG, state = state, limit = limit)
  if (!nrow(rows)) return(list(jobs = list(), count = 0))
  list(jobs = lapply(seq_len(nrow(rows)), function(i) job_public(rows[i, , drop = FALSE])),
       count = nrow(rows))
}

#* Ranked drug candidates for a completed job
#*
#* Returns JSON by default, paginated. Pass `format=csv` or `format=parquet`
#* to download the full table, which is the sensible route for a Tahoe-100M
#* result of tens of thousands of rows.
#*
#* @param id job identifier
#* @param offset first row, default 0
#* @param limit rows per page
#* @param format json, csv or parquet
#* @get /jobs/<id>/results
function(id, res, offset = 0, limit = 0, format = "json") {
  row <- jobs_get(CFG, id)
  if (is.null(row)) { res$status <- 404; return(list(error = "not_found")) }
  state <- row$state[1]
  if (!identical(state, "succeeded")) {
    res$status <- 409
    return(list(error = "not_ready", state = state,
                detail = if (identical(state, "failed")) row$error[1]
                         else "results are available once the job has succeeded"))
  }
  path <- row$result_path[1]
  if (is.na(path) || !file.exists(path)) {
    res$status <- 410
    return(list(error = "gone", detail = "result file is no longer on this server"))
  }

  if (format %in% c("csv", "parquet")) {
    ext <- tools::file_ext(path)
    if (!identical(ext, format)) {
      drugs <- worker_read_results(path)
      tmp <- tempfile(fileext = paste0(".", format))
      if (identical(format, "csv")) utils::write.csv(drugs, tmp, row.names = FALSE)
      else arrow::write_parquet(drugs, tmp)
      path <- tmp
    }
    res$setHeader("Content-Disposition",
                  sprintf('attachment; filename="cdrpipe_%s.%s"', id, format))
    res$setHeader("Content-Type", if (identical(format, "csv")) "text/csv"
                  else "application/vnd.apache.parquet")
    res$body <- readBin(path, "raw", file.info(path)$size)
    return(res)
  }

  drugs <- worker_read_results(path)
  total <- nrow(drugs)
  offset <- max(0L, as.integer(offset))
  limit <- as.integer(limit); if (is.na(limit) || limit <= 0) limit <- CFG$page_size
  limit <- min(limit, CFG$max_page)
  sel <- if (offset >= total) drugs[0, , drop = FALSE]
         else drugs[seq(offset + 1L, min(offset + limit, total)), , drop = FALSE]
  # Serialised by hand: this endpoint also returns binary downloads, so it
  # cannot declare the unboxedJSON serializer, and the default would render
  # every scalar as a one-element array.
  res$setHeader("Content-Type", "application/json")
  res$body <- jsonlite::toJSON(list(
    job_id = id,
    method = jsonlite::fromJSON(row$params_json[1])$method,
    total  = total,
    offset = offset,
    limit  = limit,
    returned = nrow(sel),
    results = sel
  ), auto_unbox = TRUE, dataframe = "rows", na = "null", digits = 12)
  res
}

#* Cancel a queued job
#* @param id job identifier
#* @delete /jobs/<id>
#* @serializer unboxedJSON
function(id, res) {
  row <- jobs_get(CFG, id)
  if (is.null(row)) { res$status <- 404; return(list(error = "not_found")) }
  if (!row$state[1] %in% c("queued", "running")) {
    res$status <- 409
    return(list(error = "not_cancellable", state = row$state[1]))
  }
  jobs_update(CFG, id, state = "cancelled", finished_at = now_iso(), stage = "cancelled")
  list(job_id = id, state = "cancelled")
}

`%||%` <- function(a, b) if (is.null(a)) b else a
