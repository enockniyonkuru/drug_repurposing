#!/usr/bin/env Rscript
# Background worker. Run one or more of these alongside the API.
#   Rscript worker_main.R
API_DIR <- normalizePath(dirname(sub("^--file=", "", grep("^--file=", commandArgs(), value = TRUE)[1])))
for (f in list.files(file.path(API_DIR, "R"), pattern = "\\.R$", full.names = TRUE)) source(f)
cfg <- api_config()
message(sprintf("[worker] mode=%s ncores=%d state_dir=%s", cfg$worker_mode, cfg$job_ncores, cfg$state_dir))
worker_loop(cfg, API_DIR)
