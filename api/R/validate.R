#' Request validation
#'
#' Validation happens before a job is ever queued, so a malformed request fails
#' in milliseconds with a precise message rather than after a seven-minute run.
#' Every failure returns a field name and a reason.

#' Raise a structured validation error
#' @param field offending field
#' @param reason human-readable explanation
#' @noRd
vstop <- function(field, reason) {
  structure(
    class = c("cdrpipe_validation_error", "error", "condition"),
    list(message = sprintf("%s: %s", field, reason), call = NULL,
         field = field, reason = reason)
  ) |> stop()
}

#' Validate a submitted disease signature
#'
#' Accepts either an explicit up/down split or a table of genes with
#' log-fold-changes, which is what most users will have to hand.
#'
#' @param body parsed request body
#' @param cfg configuration from [api_config()]
#' @return list with `genes` (character) and `logfc` (numeric), aligned
#' @export
validate_signature <- function(body, cfg) {
  sig <- body$signature
  if (is.null(sig)) vstop("signature", "required")

  # Form A: {"genes": [...], "logfc": [...]}
  if (!is.null(sig$genes)) {
    genes <- as.character(unlist(sig$genes, use.names = FALSE))
    if (is.null(sig$logfc)) vstop("signature.logfc", "required when 'genes' is given")
    logfc <- suppressWarnings(as.numeric(unlist(sig$logfc, use.names = FALSE)))
    if (length(genes) != length(logfc)) {
      vstop("signature", sprintf("genes and logfc differ in length (%d vs %d)",
                                 length(genes), length(logfc)))
    }
  # Form B: {"up": [...], "down": [...]}
  } else if (!is.null(sig$up) || !is.null(sig$down)) {
    up <- as.character(unlist(sig$up %||% character(0), use.names = FALSE))
    down <- as.character(unlist(sig$down %||% character(0), use.names = FALSE))
    genes <- c(up, down)
    logfc <- c(rep(1, length(up)), rep(-1, length(down)))
  } else {
    vstop("signature", "must provide either 'genes' with 'logfc', or 'up' and 'down'")
  }

  if (!length(genes)) vstop("signature", "contains no genes")
  if (length(genes) > cfg$max_genes) {
    vstop("signature", sprintf("%d genes exceeds the limit of %d", length(genes), cfg$max_genes))
  }
  if (anyNA(logfc)) vstop("signature.logfc", "contains non-numeric values")
  if (!any(is.finite(logfc))) vstop("signature.logfc", "contains no finite values")

  dup <- duplicated(genes)
  if (any(dup)) {
    # Keep the first occurrence; report rather than fail, since duplicated
    # symbols are common in user-supplied differential expression tables.
    genes <- genes[!dup]
    logfc <- logfc[!dup]
  }

  n_up <- sum(logfc > 0)
  n_down <- sum(logfc < 0)
  if (n_up < 2L || n_down < 2L) {
    vstop("signature", sprintf(
      paste0("needs at least 2 up- and 2 down-regulated genes after filtering ",
             "(got %d up, %d down); the connectivity statistic is defined as 0 ",
             "for a single matched gene"), n_up, n_down))
  }

  list(genes = genes, logfc = logfc, n_up = n_up, n_down = n_down,
       n_duplicates_dropped = sum(dup))
}

#' Validate analysis parameters, filling defaults
#' @param body parsed request body
#' @param cfg configuration from [api_config()]
#' @return list of validated parameters
#' @export
validate_params <- function(body, cfg) {
  p <- body$params %||% list()

  n_perm <- as.integer(p$permutations %||% cfg$default_permutations)
  if (is.na(n_perm) || n_perm < 100L) {
    vstop("params.permutations", "must be an integer >= 100")
  }
  if (n_perm > cfg$max_permutations) {
    vstop("params.permutations", sprintf("exceeds this server's limit of %d", cfg$max_permutations))
  }

  method <- as.character(p$method %||% cfg$default_method)
  if (!method %in% c("drug_level", "legacy")) {
    vstop("params.method",
          "must be 'drug_level' (per-drug significance, recommended) or 'legacy' (profile-level FDR, reproduces published results)")
  }

  q_thresh <- as.numeric(p$q_threshold %||% 0.05)
  if (is.na(q_thresh) || q_thresh <= 0 || q_thresh > 1) {
    vstop("params.q_threshold", "must be in (0, 1]")
  }

  logfc_cutoff <- as.numeric(p$logfc_cutoff %||% 0)
  if (is.na(logfc_cutoff) || logfc_cutoff < 0) {
    vstop("params.logfc_cutoff", "must be >= 0")
  }

  reversal_only <- isTRUE(p$reversal_only %||% TRUE)
  gpd_tail <- isTRUE(p$gpd_tail %||% TRUE)
  seed <- as.integer(p$seed %||% 123L)
  if (is.na(seed)) vstop("params.seed", "must be an integer")

  list(permutations = n_perm, method = method, q_threshold = q_thresh,
       logfc_cutoff = logfc_cutoff, reversal_only = reversal_only,
       gpd_tail = gpd_tail, seed = seed)
}

#' Warn when the permutation count cannot support the requested threshold
#'
#' Under drug-level statistics a p-value resting on the permutation floor is
#' multiplied by the Sidak correction across a drug's k profiles and then by the
#' Benjamini-Hochberg factor across drugs. For a resource with many profiles per
#' drug, a modest permutation count makes q < threshold unreachable, and the
#' caller would otherwise receive zero hits with no explanation.
#'
#' @param params validated parameters
#' @param ds dataset descriptor
#' @return NULL when adequate, otherwise a human-readable warning string
#' @export
permutation_adequacy <- function(params, ds) {
  if (!identical(params$method, "drug_level")) return(NULL)
  p_floor <- 1 / (params$permutations + 1)
  k <- ds$profiles_per_drug_median
  p_drug <- 1 - (1 - p_floor)^k
  q_best <- min(1, p_drug * ds$n_drugs)       # BH at rank 1
  if (q_best <= params$q_threshold) return(NULL)
  # Deliberately no "permutations required" figure here. The obvious estimate,
  # k * n_drugs / q_threshold, is the Bonferroni/rank-1 requirement, not the
  # Benjamini-Hochberg one: BH needs p <= q * r / n at some rank r, so when many
  # drugs share the floor the threshold is reachable with far fewer
  # permutations. Quoting the rank-1 number overstates the requirement by
  # orders of magnitude.
  sprintf(paste0("at %d permutations the smallest q attainable at rank 1 for %s is about %.3g, ",
                 "above the requested threshold of %g. Benjamini-Hochberg may still return hits, ",
                 "because its threshold relaxes with rank when many drugs share the permutation ",
                 "floor, and the generalised Pareto tail fit extrapolates below it. If few or no ",
                 "hits are returned, raise 'permutations'."),
          params$permutations, ds$id, q_best, params$q_threshold)
}

#' Validate the dataset selection
#' @param body parsed request body
#' @param cfg configuration from [api_config()]
#' @return dataset id
#' @export
validate_dataset <- function(body, cfg) {
  id <- body$dataset
  if (is.null(id)) vstop("dataset", sprintf("required; available: %s",
                                            paste(names(dataset_registry(cfg)), collapse = ", ")))
  id <- as.character(id)[1]
  dataset_get(cfg, id)  # raises if unknown or unavailable
  id
}

`%||%` <- function(a, b) if (is.null(a)) b else a
