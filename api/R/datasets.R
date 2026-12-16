#' Perturbation dataset registry
#'
#' One place that knows which perturbation resources exist, where their files
#' live and what they cost to load. Adding a resource means adding an entry
#' here; nothing else in the API needs to change.

#' Registry of available perturbation datasets
#'
#' @param cfg configuration from [api_config()]
#' @return named list of dataset descriptors
#' @export
dataset_registry <- function(cfg) {
  sig_dir <- file.path(cfg$data_root, "drug_signatures")
  gene_tbl <- if (nzchar(cfg$gene_table)) {
    cfg$gene_table
  } else {
    file.path(cfg$data_root, "gene_id_conversion_table.tsv")
  }

  list(
    cmap = list(
      id            = "cmap",
      name          = "Connectivity Map (CMap)",
      technology    = "microarray",
      signatures    = file.path(sig_dir, "cmap_signatures.RData"),
      metadata      = file.path(sig_dir, "cmap_drug_experiments_new.csv"),
      valid_instances = file.path(sig_dir, "cmap_valid_instances.csv"),
      gene_table    = gene_tbl,
      n_profiles    = 6100L,
      n_drugs       = 1309L,
      profiles_per_drug_median = 4L,
      approx_load_mb = 244L,
      # The published CREEDS benchmark did NOT apply the instance filter; the
      # default here matches that so API results are comparable to the paper.
      apply_valid_filter_default = FALSE
    ),
    tahoe = list(
      id            = "tahoe",
      name          = "Tahoe-100M (pseudo-bulk)",
      technology    = "single-cell RNA-seq, pseudo-bulk aggregated",
      signatures    = file.path(sig_dir, "tahoe_signatures.RData"),
      metadata      = file.path(sig_dir, "tahoe_drug_experiments_new.csv"),
      valid_instances = file.path(sig_dir, "tahoe_valid_instances_OG_035.csv"),
      gene_table    = gene_tbl,
      n_profiles    = 56827L,
      n_drugs       = 379L,
      profiles_per_drug_median = 150L,
      approx_load_mb = 3165L,
      apply_valid_filter_default = FALSE
    )
  )
}

#' Public, serialisable view of the dataset registry
#'
#' Strips filesystem paths so the API never leaks server layout to clients.
#'
#' @param cfg configuration from [api_config()]
#' @return list suitable for JSON serialisation
#' @export
datasets_public <- function(cfg) {
  reg <- dataset_registry(cfg)
  unname(lapply(reg, function(d) {
    list(
      id          = d$id,
      name        = d$name,
      technology  = d$technology,
      n_profiles  = d$n_profiles,
      n_drugs     = d$n_drugs,
      profiles_per_drug_median = d$profiles_per_drug_median,
      available   = file.exists(d$signatures) && file.exists(d$metadata)
    )
  }))
}

#' Resolve a dataset id, with a clear error for unknown ids
#' @param cfg configuration from [api_config()]
#' @param id dataset identifier
#' @return the dataset descriptor
#' @export
dataset_get <- function(cfg, id) {
  reg <- dataset_registry(cfg)
  if (!is.character(id) || length(id) != 1L || !id %in% names(reg)) {
    stop(sprintf("unknown dataset '%s'; available: %s",
                 paste(id, collapse = ","), paste(names(reg), collapse = ", ")),
         call. = FALSE)
  }
  d <- reg[[id]]
  missing <- c(
    if (!file.exists(d$signatures)) "signature matrix",
    if (!file.exists(d$metadata)) "profile metadata"
  )
  if (length(missing)) {
    stop(sprintf("dataset '%s' is registered but its %s is not present on this server",
                 id, paste(missing, collapse = " and ")), call. = FALSE)
  }
  d
}
