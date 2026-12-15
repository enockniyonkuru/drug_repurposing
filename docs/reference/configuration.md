# Configuration

`scripts/config.yml` controls every analysis parameter. It has two parts: an `execution` block
naming which profiles to run, and any number of named profiles.

## How profiles work

```yaml
MyProfileName:                       # profile identifier — you choose this
  paths:
    disease_file: "data/my_data.csv" # the actual input file
  params:
    logfc_cutoff: 1.0                # analysis parameters
```

Profile names are user-defined labels, not file names. They select which configuration to run and
they appear in the output folder name, so results stay traceable.

!!! warning "Relative paths resolve from config.yml"

    Paths are resolved from the directory containing `config.yml` — that is, `scripts/` — and
    **not** from your shell's working directory.

!!! note "Keep the `default` profile"

    The R `config` package requires a profile named `default`. Don't delete or repurpose it.
    To make your own, copy it, rename the copy, and point `execution.runall_profile` at the copy.

## Execution block

```yaml
execution:
  runall_profile: "CMAP_Acne_Standard"
  compare_profiles: ["CMAP_Acne_Lenient", "CMAP_Acne_Standard", "CMAP_Acne_Strict"]
```

| Key | Used by | Meaning |
|-----|---------|---------|
| `runall_profile` | `runall.R` | The single profile to run |
| `compare_profiles` | `compare_profiles.R` | The list of profiles to run and compare |

## Paths

| Key | Meaning |
|-----|---------|
| `signatures` | Drug signature matrix, `.RData` — **required** |
| `disease_file` | Your disease signature CSV (or use `disease_dir`) |
| `disease_dir` | Directory of disease CSVs, as an alternative to `disease_file` |
| `drug_meta` | Experiment metadata CSV |
| `drug_valid` | Curated valid instances CSV, or `null` |
| `out_dir` | Output root, relative to `scripts/` |

The pipeline refuses to start if `signatures` is missing, if neither `disease_file` nor
`disease_dir` is set, or if any configured path points at a file that isn't there.

## Core parameters

| Parameter | Type | Typical values | Description |
|-----------|------|----------------|-------------|
| `gene_key` | string | `"SYMBOL"`, `"ENSEMBL"` | Column holding gene identifiers |
| `logfc_cols_pref` | string | `"log2FC"`, `"fc_"` | Prefix shared by fold-change columns |
| `logfc_cutoff` | numeric | 0.5 – 2.0 | Absolute log2 fold-change threshold |
| `pval_key` | string/null | `"p_val_adj"`, `null` | P-value column; `null` skips p-value filtering |
| `pval_cutoff` | numeric | 0.01 – 0.1 | P-value threshold |
| `q_thresh` | numeric | 0.01 – 0.1 | FDR threshold for drug significance |
| `reversal_only` | boolean | `true`/`false` | Keep only signature-reversing drugs |
| `n_permutations` | integer | 1000, 10000, 100000 | Permutations for the null distribution |
| `ncores` | integer/null | 2, 4, 8, `null` | Workers for single-mode scoring |
| `seed` | integer | 123 | Random seed, for reproducibility |
| `mode` | string | `"single"`, `"sweep"` | Analysis mode |
| `gene_conversion_table` | string | `"data/gene_id_conversion_table.tsv"` | Gene ID mapping table |
| `combine_log2fc` | string | `"average"` | How to combine multiple fold-change columns |

### Percentile filtering

As an alternative to a fixed `logfc_cutoff`, keep the top N% of genes by absolute fold change:

```yaml
params:
  logfc_cutoff: null
  percentile_filtering:
    enabled: true
    threshold: 50   # keep the top 50%
```

## Sweep mode parameters

| Parameter | Type | Typical values | Description |
|-----------|------|----------------|-------------|
| `sweep_cutoffs` | array/null | `[0.5, 1.0, 1.5]` or `null` | Explicit cutoffs, or `null` to auto-generate |
| `sweep_auto_grid` | boolean | `true` | Derive the cutoff grid automatically |
| `sweep_step` | numeric | 0.1 – 0.5 | Step size when auto-generating |
| `sweep_min_frac` | numeric | 0.20 | Minimum fraction of genes to retain |
| `sweep_min_genes` | integer | 100 – 300 | Minimum genes per cutoff |
| `robust_rule` | string | `"all"`, `"k_of_n"` | Which hits to keep across cutoffs |
| `robust_k` | integer | 2 – 5 | Minimum cutoffs required, for `k_of_n` |
| `aggregate` | string | `"mean"`, `"median"` | How to aggregate scores across cutoffs |

## Worked examples

### CMap, single cutoff

```yaml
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
    pval_key: null
    pval_cutoff: 0.05
    q_thresh: 0.05
    reversal_only: true
    seed: 123
    mode: "single"
```

### Tahoe, percentile filtering

```yaml
TAHOE_Acne_Standard:
  paths:
    signatures: "data/drug_signatures/tahoe_signatures.RData"
    disease_file: "data/disease_signatures/acne_signature.csv"
    drug_meta: "data/drug_signatures/tahoe_drug_experiments_new.csv"
    drug_valid: null
    out_dir: "results"
  params:
    gene_key: "gene_symbol"
    logfc_cols_pref: "logfc_dz"
    logfc_cutoff: null
    percentile_filtering:
      enabled: true
      threshold: 50
    pval_key: null
    pval_cutoff: 0.05
    q_thresh: 0.05
    reversal_only: true
    seed: 123
    n_permutations: 100000
    mode: "single"
```

### Tahoe, fast verification run

```yaml
TAHOE_Acne_Standard_Smoke:
  paths:
    signatures: "data/drug_signatures/tahoe_signatures.RData"
    disease_file: "data/disease_signatures/acne_signature.csv"
    drug_meta: "data/drug_signatures/tahoe_drug_experiments_new.csv"
    drug_valid: null
    out_dir: "results"
  params:
    gene_key: "gene_symbol"
    logfc_cols_pref: "logfc_dz"
    logfc_cutoff: null
    percentile_filtering:
      enabled: true
      threshold: 50
    pval_key: null
    pval_cutoff: 0.05
    q_thresh: 0.05
    reversal_only: true
    seed: 123
    n_permutations: 1000
    ncores: 4
    mode: "single"
```

!!! note "Tahoe valid instances"

    The public Tahoe profiles run without a `drug_valid` filter. If you want one,
    `tahoe_valid_instances_OG_035.csv` is available from Box and can be added to a custom profile.

### Parameter sensitivity set

Three profiles differing only in `logfc_cutoff`, suitable for `compare_profiles.R`:

```yaml
execution:
  compare_profiles: ["CMAP_Acne_Lenient", "CMAP_Acne_Standard", "CMAP_Acne_Strict"]

CMAP_Acne_Lenient:
  params:
    logfc_cutoff: 0.033   # plus the same paths and other params as above

CMAP_Acne_Standard:
  params:
    logfc_cutoff: 0.055

CMAP_Acne_Strict:
  params:
    logfc_cutoff: 0.066
```

## Effective configuration

Every run writes a `config_effective.yml` into its output folder, recording the profile name,
resolved paths and parameters actually used. Keep it with your results — it is the record of what
produced them.
