# Data Formats

## Disease signature CSV

This is the file you supply. It describes how gene expression changes in your disease.

**Required columns**

- A gene identifier column, for example `SYMBOL` or `ENSEMBL`
- One or more fold-change columns sharing a common prefix

**Example**

| SYMBOL | log2FC_1 | log2FC_2 | p_val_adj |
|--------|----------|----------|-----------|
| TP53   | 2.5      | 2.3      | 0.001     |
| BRCA1  | -1.8     | -2.1     | 0.005     |
| MYC    | 3.2      | 3.0      | 0.0001    |

**Notes**

- Multiple fold-change columns are combined, averaged by default (`combine_log2fc`)
- P-value columns are optional — set `pval_key: null` if you have none
- The file **must** have column headers in the first row

!!! warning "Missing headers is the most common setup error"

    Check with:

    ```r
    colnames(read.csv("scripts/data/disease_signatures/your_file.csv", nrows = 5))
    ```

    If you see `V1`, `V2`, `V3`, your file has no header row.

Tell the pipeline which columns to use through `gene_key` and `logfc_cols_pref` in your profile.
If your columns need rearranging first, `scripts/preprocess_disease_file.R` can standardize them.

### Shipped examples

Three disease signatures ship with the repository, in `scripts/data/disease_signatures/`:

| File | Condition |
|------|-----------|
| `acne_signature.csv` | Acne |
| `arthritis_signature.csv` | Arthritis |
| `glaucoma_signature.csv` | Glaucoma |

They use `gene_key: "gene_symbol"` and `logfc_cols_pref: "logfc_dz"`.

## Drug signature reference files

These are downloaded from Box — see [Installation](../installation.md).

### CMap

| File | Contents |
|------|----------|
| `cmap_signatures.RData` | Signature matrix: genes as rows, experiments as columns |
| `cmap_drug_experiments_new.csv` | Experiment metadata — drug names, cell lines, conditions |
| `cmap_valid_instances.csv` | Curated valid instances with DrugBank IDs and validation flags (optional but recommended) |

### Tahoe

| File | Contents |
|------|----------|
| `tahoe_signatures.parquet` | Source matrix downloaded from Box |
| `convert_parquet_to_rdata.R` | Helper that converts the parquet into the expected `.RData` |
| `tahoe_signatures.RData` | Signature matrix the pipeline reads: genes as rows, experiments as columns |
| `tahoe_drug_experiments_new.csv` | Experiment metadata — drug names, cell lines, conditions |
| `tahoe_valid_instances_OG_035.csv` | Curated valid instances (optional) |

### Gene conversion table

`gene_id_conversion_table.tsv` maps between Ensembl IDs, gene symbols, Entrez IDs, HGNC IDs and
miRBase IDs. Every shipped profile references it, and it belongs in `scripts/data/` — one level
above `drug_signatures/`.

## Output files

### Single analysis

```text
scripts/results/<ProfileName>_<YYYYMMDD-HHMMSS>/
├── <dataset>_results.RData          # full result object
├── <dataset>_hits_*.csv             # ranked significant drugs
├── <dataset>_random_scores_*.RData  # null distribution
├── img/                             # plots
├── config_effective.yml             # exact configuration used
└── sessionInfo.txt                  # R session provenance
```

### Comparative analysis

```text
scripts/results/profile_comparison/<YYYYMMDD-HHMMSS>/
├── <profile>_hits.csv
├── combined_profile_hits.csv
├── profile_summary_stats.csv
├── profile_comparison_report.md
└── img/
```

### Hit table columns

| Column | Meaning |
|--------|---------|
| `exp_id` | Experiment identifier in the drug database |
| `cmap_score` | Connectivity score; negative means the drug reverses the disease signature |
| `p` | Permutation p-value |
| `q` | FDR-corrected q-value |
| `name` | Drug name |
| `concentration`, `duration`, `cell_line` | Experimental conditions |
| `DrugBank.ID` | DrugBank identifier, where available |
| `subset_comparison_id` | Which profile produced the row |

Rank candidates by `cmap_score` ascending — the most negative scores are the strongest reversals —
and filter on `q` for significance.
