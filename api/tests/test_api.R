# Fast tests: validation and the job store. No perturbation matrix required.
API_DIR <- normalizePath(file.path(dirname(sub("^--file=", "", grep("^--file=", commandArgs(), value=TRUE)[1])), ".."))
for (f in list.files(file.path(API_DIR, "R"), pattern="\\.R$", full.names=TRUE)) source(f)

Sys.setenv(CDRPIPE_STATE_DIR = file.path(tempdir(), paste0("cdrpipe-test-", Sys.getpid())))
cfg <- api_config()
pass <- 0L; fail <- 0L
ok <- function(label, expr) {
  r <- tryCatch(isTRUE(expr), error = function(e) paste("ERROR:", conditionMessage(e)))
  if (isTRUE(r)) { pass <<- pass + 1L; cat(sprintf("  ok   %s\n", label)) }
  else { fail <<- fail + 1L; cat(sprintf("  FAIL %s  (%s)\n", label, r)) }
}
err_field <- function(expr) tryCatch({ expr; NA_character_ }, cdrpipe_validation_error = function(e) e$field)

cat("validate_signature\n")
ok("accepts genes+logfc", {
  s <- validate_signature(list(signature=list(genes=c("A","B","C","D"), logfc=c(1,2,-1,-2))), cfg)
  s$n_up == 2 && s$n_down == 2
})
ok("accepts up/down form", {
  s <- validate_signature(list(signature=list(up=c("A","B"), down=c("C","D"))), cfg)
  s$n_up == 2 && s$n_down == 2
})
ok("rejects missing signature", identical(err_field(validate_signature(list(), cfg)), "signature"))
ok("rejects length mismatch",
   identical(err_field(validate_signature(list(signature=list(genes=c("A","B"), logfc=c(1))), cfg)), "signature"))
ok("rejects non-numeric logfc",
   identical(err_field(validate_signature(list(signature=list(genes=c("A","B","C","D"), logfc=c("x","y","z","w"))), cfg)), "signature.logfc"))
ok("rejects too few up genes",
   identical(err_field(validate_signature(list(signature=list(up=c("A"), down=c("C","D"))), cfg)), "signature"))
ok("drops duplicate genes", {
  s <- validate_signature(list(signature=list(genes=c("A","A","B","C","D"), logfc=c(1,1,2,-1,-2))), cfg)
  s$n_duplicates_dropped == 1 && length(s$genes) == 4
})

cat("validate_params\n")
ok("defaults to 10000 permutations", validate_params(list(), cfg)$permutations == 10000L)
ok("defaults to drug_level",         validate_params(list(), cfg)$method == "drug_level")
ok("rejects unknown method",
   identical(err_field(validate_params(list(params=list(method="bogus")), cfg)), "params.method"))
ok("rejects tiny permutation count",
   identical(err_field(validate_params(list(params=list(permutations=5)), cfg)), "params.permutations"))
ok("rejects permutations over cap",
   identical(err_field(validate_params(list(params=list(permutations=1e9)), cfg)), "params.permutations"))
ok("rejects q outside (0,1]",
   identical(err_field(validate_params(list(params=list(q_threshold=1.5)), cfg)), "params.q_threshold"))
ok("accepts legacy method", validate_params(list(params=list(method="legacy")), cfg)$method == "legacy")

cat("config\n")
# The API and the worker are separate processes that coordinate only through
# state_dir. A per-process default (tempdir()) gives each its own job database,
# so submitted jobs stay queued forever with no error reported anywhere. Assert
# the default is process-stable, which is the property that bug violated.
ok("default state_dir is not inside tempdir()", {
  withr_unset <- Sys.getenv("CDRPIPE_STATE_DIR", unset = NA)
  Sys.unsetenv("CDRPIPE_STATE_DIR")
  d <- api_config()$state_dir
  if (!is.na(withr_unset)) Sys.setenv(CDRPIPE_STATE_DIR = withr_unset)
  !startsWith(normalizePath(d, mustWork = FALSE), normalizePath(tempdir(), mustWork = FALSE))
})
ok("default state_dir agrees with a separate R process", {
  mine <- default_state_dir()
  code <- sprintf(
    'for (f in list.files("%s", pattern="[.]R$", full.names=TRUE)) source(f); cat(default_state_dir())',
    file.path(API_DIR, "R"))
  theirs <- system2("Rscript", c("-e", shQuote(code)), stdout = TRUE, stderr = FALSE)
  identical(mine, paste(theirs, collapse = ""))
})

cat("datasets\n")
ok("registry lists cmap and tahoe", all(c("cmap","tahoe") %in% names(dataset_registry(cfg))))
ok("public view hides paths", {
  d <- datasets_public(cfg)[[1]]
  !any(grepl("signatures|metadata|gene_table", names(d)))
})
ok("unknown dataset raises", inherits(tryCatch(dataset_get(cfg,"nope"), error=function(e) e), "error"))

cat("job store\n")
sig <- validate_signature(list(signature=list(up=c("A","B"), down=c("C","D"))), cfg)
prm <- validate_params(list(), cfg)
id  <- jobs_create(cfg, "cmap", prm, sig)
ok("create returns an id", is.character(id) && nchar(id) == 32)
ok("job starts queued", jobs_get(cfg, id)$state[1] == "queued")
ok("claim moves to running", { j <- jobs_claim_next(cfg); !is.null(j) && j$id[1] == id &&
                                 jobs_get(cfg, id)$state[1] == "running" })
ok("empty queue claims nothing", is.null(jobs_claim_next(cfg)))
ok("update sets terminal state", { jobs_update(cfg, id, state="succeeded", n_hits=7L)
                                   r <- jobs_get(cfg, id); r$state[1]=="succeeded" && r$n_hits[1]==7L })
ok("rejects unknown field", inherits(tryCatch(jobs_update(cfg, id, nope=1), error=function(e) e), "error"))
ok("public view carries params", { p <- job_public(jobs_get(cfg,id)); p$params$method == "drug_level" })
ok("missing job returns NULL", is.null(jobs_get(cfg, "doesnotexist")))

cat(sprintf("\n%d passed, %d failed\n", pass, fail))
quit(status = if (fail > 0) 1 else 0)
