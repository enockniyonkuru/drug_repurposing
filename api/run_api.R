#!/usr/bin/env Rscript
# Start the HTTP API. Swagger UI is served at /__docs__/
API_DIR <- normalizePath(dirname(sub("^--file=", "", grep("^--file=", commandArgs(), value = TRUE)[1])))
for (f in list.files(file.path(API_DIR, "R"), pattern = "\\.R$", full.names = TRUE)) source(f)
cfg <- api_config()
message(sprintf("[api] http://%s:%d  (docs at /__docs__/)", cfg$host, cfg$port))
# Printed so that an API/worker state_dir mismatch is visible at startup rather
# than showing up as jobs that stay queued forever.
message(sprintf("[api] state_dir=%s", cfg$state_dir))
pr <- plumber::pr(file.path(API_DIR, "plumber.R"))

# Validation failures are client errors. A plumber filter cannot catch them,
# because forward() returns control to the router rather than running the
# endpoint inline, so the handler's condition escapes the filter. The router's
# own error hook is the correct place.
pr <- plumber::pr_set_error(pr, function(req, res, err) {
  if (inherits(err, "cdrpipe_validation_error")) {
    res$status <- 400
    return(list(error = "validation_failed", field = err$field, detail = err$reason))
  }
  msg <- conditionMessage(err)
  if (grepl("^unknown dataset|is registered but its|queue is full", msg)) {
    res$status <- if (grepl("queue is full", msg)) 503 else 400
    return(list(error = "bad_request", detail = msg))
  }
  res$status <- 500
  message(sprintf("[api] unhandled error: %s", msg))
  list(error = "internal_error", detail = msg)
})

plumber::pr_run(pr, host = cfg$host, port = cfg$port)
