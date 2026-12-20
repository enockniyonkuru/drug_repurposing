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
      # cmap_valid_instances.csv numbers its rows 1..6100, the same as
      # cmap_drug_experiments_new.csv, so the two join directly on `id`.
      valid_instances_id_base = 1L,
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
      # tahoe_valid_instances_OG_035.csv numbers its rows 0..56826, while
      # tahoe_drug_experiments_new.csv numbers the same 56,827 profiles
      # 1..56827. The offset is not cosmetic: joined on `id` as stored, every
      # valid/invalid flag lands on the neighbouring profile. See
      # dataset_valid_instances_path(), which renumbers before the join.
      valid_instances_id_base = 0L,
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

#' Resolve a dataset's valid-instances file onto its metadata's row numbering
#'
#' @details
#' CDRPipe filters profiles by joining the valid-instances table to the profile
#' metadata on `id` (`CDRPipe::DRP$annotate_and_filter`, then
#' `subset(valid == 1 & ...)`). That join is only meaningful when both files
#' number the same profiles the same way, and across the registered datasets
#' they do not:
#'
#' * CMap — metadata `id` 1..6100, valid instances `id` 1..6100. Aligned.
#' * Tahoe — metadata `id` 1..56827, valid instances `id` 0..56826. Offset by
#'   one, so joining the files as stored attaches each profile's valid/invalid
#'   flag to its neighbour and silently drops a row at each end.
#'
#' Each registry entry therefore declares the base its valid-instances file
#' uses, and this function renumbers the table onto the metadata's base before
#' CDRPipe ever sees it. Nothing is inferred from the data: a declared base that
#' does not in fact line up with the metadata is an error rather than a guess,
#' so a mis-declared file fails loudly at the start of a run.
#'
#' A file already on the metadata's base is returned as its own path, untouched.
#' Only when renumbering is needed is a corrected copy written, and the caller
#' owns that copy.
#'
#' @param ds dataset descriptor from [dataset_get()]
#' @param dir directory to write the renumbered copy into, when one is needed
#' @return path to a valid-instances file whose `id` column is on the same base
#'   as `ds$metadata`; equal to `ds$valid_instances` when no change was needed
#' @export
dataset_valid_instances_path <- function(ds, dir = tempdir()) {
  path <- ds$valid_instances
  if (is.null(path) || !nzchar(path) || !file.exists(path)) {
    stop(sprintf("dataset '%s' has no valid-instances file on this server", ds$id),
         call. = FALSE)
  }
  base <- ds$valid_instances_id_base
  if (!is.numeric(base) || length(base) != 1L || is.na(base)) {
    stop(sprintf(paste0("dataset '%s' registers a valid-instances file but does not declare ",
                        "valid_instances_id_base; refusing to guess how its rows are numbered"),
                 ds$id), call. = FALSE)
  }

  valid <- utils::read.csv(path, stringsAsFactors = FALSE)
  if (!"id" %in% names(valid)) {
    stop(sprintf("valid-instances file for dataset '%s' has no 'id' column: %s", ds$id, path),
         call. = FALSE)
  }
  if (!"valid" %in% names(valid)) {
    stop(sprintf("valid-instances file for dataset '%s' has no 'valid' column: %s", ds$id, path),
         call. = FALSE)
  }
  meta_ids <- utils::read.csv(ds$metadata, stringsAsFactors = FALSE)$id
  if (is.null(meta_ids)) {
    stop(sprintf("metadata for dataset '%s' has no 'id' column: %s", ds$id, ds$metadata),
         call. = FALSE)
  }

  shift <- as.integer(min(meta_ids, na.rm = TRUE)) - as.integer(base)
  if (shift != 0L) valid$id <- as.integer(valid$id) + shift

  # The declaration has to hold against the metadata, or the filter would again
  # be applied to the wrong profiles -- just with a different offset.
  orphans <- setdiff(valid$id, meta_ids)
  if (length(orphans)) {
    stop(sprintf(paste0("valid-instances file for dataset '%s' declares id base %d, but after ",
                        "renumbering %d of its %d rows name profiles absent from the metadata ",
                        "(for example id %s); the declared base is wrong"),
                 ds$id, as.integer(base), length(orphans), nrow(valid),
                 paste(utils::head(orphans, 3L), collapse = ", ")), call. = FALSE)
  }

  if (shift == 0L) return(path)

  # A unique name: in pool mode several sessions share a temporary directory,
  # and a fixed name would let one run delete the copy another is reading.
  out <- tempfile(pattern = sprintf("%s_valid_instances_aligned_", ds$id),
                  tmpdir = dir, fileext = ".csv")
  utils::write.csv(valid, out, row.names = FALSE)
  out
}
