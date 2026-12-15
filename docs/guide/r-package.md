# R Package

The command-line workflow gives you full control over every parameter, writes persistent output to
disk, and is the right choice for long runs, batch processing and HPC.

Two entry points live in `scripts/`, and both resolve their own location — you can run them from
the repository root or from inside `scripts/`.

```bash
Rscript scripts/runall.R           # one profile
Rscript scripts/compare_profiles.R # several profiles, compared
```

Results are written under `scripts/results/`.

## Single analysis, single cutoff

`runall.R` runs the one profile named by `execution.runall_profile` in `scripts/config.yml`. It:

- loads that profile and resolves paths relative to `scripts/config.yml`
- creates a timestamped output folder under `scripts/results/`
- runs the `DRP` pipeline
- writes plots, result tables, `config_effective.yml` and `sessionInfo.txt`

A representative profile:

```yaml
execution:
  runall_profile: "CMAP_Acne_Standard"

CMAP_Acne_Standard:
  paths:
    signatures: "data/drug_signatures/cmap_signatures.RData"
    disease_file: "data/disease_signatures/acne_signature.csv"
    drug_meta: "data/drug_signatures/cmap_drug_experiments_new.csv"
    drug_valid: "data/drug_signatures/cmap_valid_instances.csv"
    out_dir: "results"
  params:
    gene_key: "gene_symbol"
    logfc_cols_pref: "logfc_dz"
    logfc_cutoff: 0.055
    q_thresh: 0.05
    reversal_only: true
    n_permutations: 100000
    mode: "single"
```

Output:

```text
scripts/results/CMAP_Acne_Standard_<YYYYMMDD-HHMMSS>/
├── acne_signature_results.RData
├── acne_signature_hits_logFC_0.055_q<0.05.csv
├── acne_signature_random_scores_logFC_0.055.RData
├── img/
│   ├── cmap_score.jpg
│   └── acne_signature_heatmap_cmap_hits.jpg
├── config_effective.yml
└── sessionInfo.txt
```

## Single analysis, sweep mode

Sweep mode tests many fold-change thresholds and keeps the drugs that hold up across them, which
reduces the influence of any single arbitrary cutoff.

```yaml
execution:
  runall_profile: "MyAnalysis_SweepMode"

MyAnalysis_SweepMode:
  paths:
    signatures: "data/drug_signatures/cmap_signatures.RData"
    disease_file: "data/disease_signatures/my_disease_data.csv"
    drug_meta: "data/drug_signatures/cmap_drug_experiments_new.csv"
    drug_valid: "data/drug_signatures/cmap_valid_instances.csv"
    out_dir: "results"
  params:
    gene_key: "SYMBOL"
    logfc_cols_pref: "log2FC"
    mode: "sweep"              # enable sweep mode
    sweep_cutoffs: null        # auto-derive the cutoff grid
    sweep_auto_grid: true
    sweep_step: 0.1            # spacing between cutoffs
    sweep_min_frac: 0.20       # keep at least 20% of genes
    sweep_min_genes: 200       # and at least 200 genes
    robust_rule: "k_of_n"      # filtering rule
    robust_k: 2                # must appear at ≥2 cutoffs
    aggregate: "median"        # score aggregation
    q_thresh: 0.05
    reversal_only: true
    seed: 123
    combine_log2fc: "average"
```

Run it with the same command:

```bash
Rscript scripts/runall.R
```

Key sweep parameters:

| Parameter | Description | Typical value |
|-----------|-------------|---------------|
| `sweep_step` | Spacing between cutoffs | 0.1 |
| `sweep_min_genes` | Minimum genes per cutoff | 200 |
| `robust_rule` | `"all"` or `"k_of_n"` | `"k_of_n"` |
| `robust_k` | Minimum cutoffs a drug must appear at | 2 |
| `aggregate` | `"mean"`, `"median"` or `"weighted_mean"` | `"median"` |

!!! tip "Sweep runs are slow"

    A sweep repeats the whole scoring procedure at every cutoff. Expect up to an hour on a laptop.

## Comparative analysis

`compare_profiles.R` runs every profile listed in `execution.compare_profiles`, then builds a
comparison report and shared plots.

```yaml
execution:
  compare_profiles: ["CMAP_Acne_Lenient", "CMAP_Acne_Standard", "CMAP_Acne_Strict"]
```

```bash
Rscript scripts/compare_profiles.R
```

It runs each profile in sequence, reusing the same config parsing as `runall.R`, then collects the
hit tables and writes:

```text
scripts/results/profile_comparison/<YYYYMMDD-HHMMSS>/
├── <profile>_hits.csv
├── combined_profile_hits.csv
├── profile_summary_stats.csv
├── profile_comparison_report.md
└── img/
    ├── profile_comparison_score_dist.jpg
    ├── profile_overlap_heatmap.jpg
    ├── profile_overlap_atleast2.jpg
    └── profile_upset.jpg
```

Use it two ways:

- **Parameter sensitivity** — same disease data, different cutoffs. Shows which hits are robust.
- **Cross-dataset** — different diseases, same parameters. Finds drugs with broad potential.

## Shipped example profiles

These profiles work from a fresh checkout once the data is downloaded:

| Profile | Database | Notes |
|---------|----------|-------|
| `CMAP_Acne_Lenient` | CMap | `logfc_cutoff: 0.033` |
| `CMAP_Acne_Standard` | CMap | `logfc_cutoff: 0.055` |
| `CMAP_Acne_Strict` | CMap | `logfc_cutoff: 0.066` |
| `TAHOE_Acne_Standard` | Tahoe | Full run, `n_permutations: 100000` |
| `TAHOE_Acne_Standard_Smoke` | Tahoe | Verification run, `n_permutations: 1000`, `ncores: 4` |

Equivalent profiles exist for the arthritis and glaucoma example signatures.

`TAHOE_Acne_Standard_Smoke` is the best first Tahoe run: it confirms the workflow works end to end
before you commit to a much heavier analysis.

## Permutations and parallel scoring

Single-mode runs support `params$ncores` for the two heavy scoring steps, `random_score()`
(null-score generation) and `query_score()` (observed scores). It also drives the progress bars.

```yaml
TAHOE_Acne_Standard_Smoke:
  params:
    ncores: 4
    n_permutations: 1000
```

Guidance:

- `n_permutations: 100000` for final and publication-quality runs
- `10000` for intermediate validation
- `1000` for smoke tests and wiring checks

Lower permutation counts run faster but reduce p-value resolution, which can change which hits
survive an FDR threshold near the cutoff.

`ncores` matters most for large profiles such as Tahoe. Parallel single-mode scoring activates only
when `ncores > 1`, and the current implementation targets Unix-like systems (macOS and Linux).

## Utility scripts

**Standardize a disease CSV's columns**

```bash
Rscript scripts/preprocess_disease_file.R input.csv output.csv
```

**Run package tests plus `R CMD check`**

```bash
Rscript scripts/ci/check_cdrpipe.R
```

## Package API

For the function-level API — `DRP`, `DRA`, `run_dr()`, scoring helpers and plotting functions —
see [CDRPipe/README.md](https://github.com/enockniyonkuru/drug_repurposing/blob/main/CDRPipe/README.md)
in the repository, or the R help pages:

```r
library(CDRPipe)
?run_dr
?DRP
```

## Advanced threshold tuning

For guidance on tuning disease and drug signature thresholds, creating valid instances, and running
manuscript batch analyses, see the
[cdrpipe-comparative-analysis repository](https://github.com/enockniyonkuru/cdrpipe-comparative-analysis).
It covers correlation-based quality control for valid instances, stage-by-stage signature
filtering, and batch processing of the 233 CREEDS diseases.

Valid-instance correlation thresholds used there: **CMap r = 0.15**, **Tahoe r = 0.35**.
