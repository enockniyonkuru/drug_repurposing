#' Analysis engine — the only module that calls CDRPipe
#'
#' This is deliberately thin. All scoring, permutation and FDR logic lives in
#' the CDRPipe R package, which remains the single scientific implementation.
#' Nothing here reimplements the method; it prepares inputs, calls CDRPipe, and
#' applies the drug-level correction on top of CDRPipe's per-profile output.

#' Load a perturbation matrix
#'
#' @param ds dataset descriptor from [dataset_get()]
#' @return the signature matrix as stored by CDRPipe
#' @export
engine_load_matrix <- function(ds) {
  e <- new.env(parent = emptyenv())
  load(ds$signatures, envir = e)
  nm <- ls(e)
  if (!length(nm)) stop("signature file contained no objects: ", ds$signatures)
  get(nm[1], envir = e)
}

#' Fit a generalised Pareto distribution by probability-weighted moments
#'
#' Used to retain resolution below the permutation floor. Follows Knijnenburg
#' et al., Bioinformatics 2009. Only applied in the fitted tail.
#'
#' @param x positive exceedances over a threshold
#' @return list with shape `xi` and scale `beta`
#' @noRd
gpd_pwm <- function(x) {
  x <- sort(x); n <- length(x)
  a0 <- mean(x)
  a1 <- mean(x * (n - seq_len(n)) / (n - 1))
  k <- a0 / (a0 - 2 * a1) - 2
  list(xi = -k, beta = 2 * a0 * a1 / (a0 - 2 * a1))
}

#' Generalised Pareto survival function
#' @noRd
gpd_sf <- function(y, xi, beta) {
  if (abs(xi) < 1e-8) return(exp(-y / beta))
  z <- 1 + xi * y / beta; z[z < 0] <- 0
  z^(-1 / xi)
}

#' Two-sided empirical p-values with an optional GPD tail
#'
#' Matches CDRPipe's two-sided definition on the absolute score. The GPD
#' extension matters when a p-value would otherwise rest on the permutation
#' floor, which is common once a Sidak correction multiplies it by k.
#'
#' @param abs_obs absolute observed scores
#' @param abs_null absolute null scores
#' @param use_gpd whether to extrapolate in the tail
#' @param n_exc number of exceedances used for the fit
#' @return numeric vector of p-values
#' @noRd
empirical_p <- function(abs_obs, abs_null, use_gpd = TRUE, n_exc = NULL) {
  N <- length(abs_null)
  # Scale the exceedance count to the sample. A fixed 250 silently disables the
  # fit for small permutation counts, which is exactly when the floor binds
  # hardest and the extrapolation matters most.
  if (is.null(n_exc)) n_exc <- max(50L, min(250L, as.integer(floor(N * 0.05))))
  p <- vapply(abs_obs, function(v) sum(abs_null >= v), numeric(1)) / N
  if (use_gpd && N >= 4L * n_exc) {
    s <- sort(abs_null, decreasing = TRUE)
    thr <- s[n_exc]
    fit <- try(gpd_pwm(s[seq_len(n_exc)] - thr), silent = TRUE)
    if (!inherits(fit, "try-error") && is.finite(fit$beta) && fit$beta > 0) {
      hi <- abs_obs > thr
      if (any(hi)) p[hi] <- (n_exc / N) * gpd_sf(abs_obs[hi] - thr, fit$xi, fit$beta)
    }
  }
  p[p <= 0] <- 1 / (N + 1)   # Phipson & Smyth floor
  pmin(p, 1)
}

#' Run one analysis end to end
#'
#' @param ds dataset descriptor
#' @param sig list with `genes` and `logfc`
#' @param params validated parameters
#' @param ncores worker count passed to CDRPipe
#' @param matrix_cache optional pre-loaded matrix (pool mode)
#' @param progress callback taking a single stage string
#' @return list with `drugs` (data frame) and summary counts
#' @export
engine_run <- function(ds, sig, params, ncores = 4L, matrix_cache = NULL,
                       progress = function(stage) invisible(NULL)) {
  stopifnot(requireNamespace("CDRPipe", quietly = TRUE))

  progress("loading_matrix")
  mat <- matrix_cache %||% engine_load_matrix(ds)

  # CDRPipe's DRP expects the disease signature on disk; write the validated
  # signature to a temporary file rather than reshaping the package's contract.
  progress("preparing_signature")
  tmp <- tempfile(fileext = ".csv")
  on.exit(unlink(tmp), add = TRUE)
  utils::write.csv(
    data.frame(SYMBOL = sig$genes, logfc_dz = sig$logfc),
    tmp, row.names = FALSE, quote = FALSE)

  # The valid-instances tables are not all numbered like their metadata (Tahoe's
  # starts at 0, its metadata at 1), and CDRPipe joins the two on `id`. Resolve
  # the file onto the metadata's numbering first, or the filter would mark the
  # wrong profiles. See dataset_valid_instances_path().
  valid_path <- if (isTRUE(params$apply_valid_filter)) {
    p <- dataset_valid_instances_path(ds)
    # A renumbered copy is ours to clean up; the registry's own file is not.
    if (!identical(p, ds$valid_instances)) on.exit(unlink(p), add = TRUE)
    p
  } else {
    NULL
  }

  drp <- CDRPipe::DRP$new(
    signatures_rdata   = ds$signatures,
    disease_path       = tmp,
    cmap_meta_path     = ds$metadata,
    cmap_valid_path    = valid_path,
    out_dir            = tempdir(),
    gene_key           = "SYMBOL",
    logfc_cols_pref    = "logfc_dz",
    logfc_cutoff       = params$logfc_cutoff,
    pval_key           = NULL,
    q_thresh           = params$q_threshold,
    reversal_only      = params$reversal_only,
    seed               = params$seed,
    verbose            = FALSE,
    analysis_id        = ds$id,
    mode               = "single",
    n_permutations     = params$permutations,
    gene_conversion_table = ds$gene_table,
    ncores             = ncores
  )
  # Reuse the already-loaded matrix instead of making DRP read it again.
  drp$cmap_signatures <- mat

  progress("scoring")
  drp$load_disease()
  drp$clean_signature()
  drp$score()

  drugs <- drp$drugs
  nulls <- drp$rand_scores
  progress("annotating")

  meta <- utils::read.csv(ds$metadata, stringsAsFactors = FALSE)[, c("id", "name")]
  dv <- merge(drugs, meta, by.x = "exp_id", by.y = "id", all.x = TRUE)
  dv <- dv[!is.na(dv$name) & nzchar(dv$name), , drop = FALSE]

  if (identical(params$method, "legacy")) {
    # Published behaviour: FDR at profile level, then reduce to one profile
    # per drug. Retained for reproducibility of the paper's numbers.
    keep <- dv$q < params$q_threshold
    if (isTRUE(params$reversal_only)) keep <- keep & dv$cmap_score < 0
    hits <- dv[keep, , drop = FALSE]
    hits <- hits[order(hits$cmap_score), ]
    hits <- hits[!duplicated(hits$name), , drop = FALSE]
    out <- data.frame(
      drug = hits$name, score = hits$cmap_score, p = hits$p, q = hits$q,
      n_profiles = NA_integer_, stringsAsFactors = FALSE)
  } else {
    # Drug-level: reduce first, then correct for selection across k profiles.
    progress("drug_level_correction")
    agg_min <- stats::aggregate(cmap_score ~ name, dv, min)
    agg_k   <- stats::aggregate(exp_id ~ name, dv, length)
    names(agg_k)[2] <- "k"
    g <- merge(agg_min, agg_k, by = "name")
    g$p_single <- empirical_p(abs(g$cmap_score), abs(nulls), use_gpd = params$gpd_tail)
    g$p_drug   <- 1 - (1 - g$p_single)^g$k          # Sidak over k profiles
    g$q_drug   <- stats::p.adjust(g$p_drug, method = "BH")
    keep <- g$q_drug < params$q_threshold
    if (isTRUE(params$reversal_only)) keep <- keep & g$cmap_score < 0
    g <- g[keep, , drop = FALSE]
    g <- g[order(g$q_drug, g$cmap_score), ]
    out <- data.frame(
      drug = g$name, score = g$cmap_score, p = g$p_drug, q = g$q_drug,
      n_profiles = g$k, stringsAsFactors = FALSE)
  }

  list(
    drugs      = out,
    n_profiles = nrow(dv),
    n_hits     = nrow(out),
    n_perm     = length(nulls),
    method     = params$method
  )
}

`%||%` <- function(a, b) if (is.null(a)) b else a
