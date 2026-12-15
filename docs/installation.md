# Installation

Setting up CDRPipe takes three steps: install the software, download the drug signature data, and
install the R package.

## Software requirements

**Required**

- R ≥ 4.2
- RStudio (recommended) or VS Code with the R extension

**R packages** — installed automatically with CDRPipe: `R6`, `dplyr`, `config`, `docopt`, `qvalue`,
`pbapply`, `tidyr`, `tibble`, `gprofiler2`.

!!! note "qvalue comes from Bioconductor"

    If `qvalue` is not picked up automatically, install it first:

    ```r
    install.packages("BiocManager")
    BiocManager::install("qvalue")
    ```

**Optional, for visualizations**

```r
install.packages(c("pheatmap", "UpSetR", "gplots"))
```

## Step 1 — Clone the repository

```bash
git clone https://github.com/enockniyonkuru/drug_repurposing.git
cd drug_repurposing
```

## Step 2 — Download the data files

The drug signature databases are too large for GitHub and are distributed separately.

[:material-download: Download data files from Box](https://ucsf.box.com/s/m54ipylmdytjsqmlp7axnabvjh2q8lwl){ .md-button .md-button--primary }

### What to download

=== "For every analysis"

    | File | Size | Goes in |
    |------|------|---------|
    | `gene_id_conversion_table.tsv` | 4.5 MB | `scripts/data/` |

    Every profile in `scripts/config.yml` references this file through the
    `gene_conversion_table` parameter. Without it the pipeline stops with a
    *"points to a missing gene_conversion_table"* error.

    Note the location: it goes in `scripts/data/`, **not** in `drug_signatures/`.

=== "For CMap"

    | File | Size | Required |
    |------|------|----------|
    | `cmap_signatures.RData` | 232 MB | Yes — reference signature matrix |
    | `cmap_drug_experiments_new.csv` | 831 KB | Yes — experiment metadata |
    | `cmap_valid_instances.csv` | 41 KB | Optional — curated valid instances |

    All go in `scripts/data/drug_signatures/`.

=== "For Tahoe"

    | File | Size | Required |
    |------|------|----------|
    | `tahoe_signatures.parquet` | 5.1 GB | Source matrix, converted locally |
    | `convert_parquet_to_rdata.R` | 4 KB | Conversion helper script |
    | `tahoe_signatures.RData` | 3.2 GB | What the pipeline reads — build it or download it |
    | `tahoe_drug_experiments_new.csv` | 4.1 MB | Yes — experiment metadata |
    | `tahoe_valid_instances_OG_035.csv` | 2.8 MB | Optional — curated valid instances |

    All go in `scripts/data/drug_signatures/`.

### Directory layout

```text
scripts/
├── data/
│   ├── drug_signatures/
│   │   ├── cmap_signatures.RData            # CMap (232 MB)
│   │   ├── cmap_drug_experiments_new.csv
│   │   ├── cmap_valid_instances.csv         # optional
│   │   ├── convert_parquet_to_rdata.R       # Tahoe setup
│   │   ├── tahoe_signatures.parquet         # Tahoe source
│   │   ├── tahoe_signatures.RData           # Tahoe, read by the pipeline
│   │   ├── tahoe_drug_experiments_new.csv
│   │   └── tahoe_valid_instances_OG_035.csv # optional
│   ├── disease_signatures/
│   │   ├── acne_signature.csv               # shipped examples
│   │   ├── arthritis_signature.csv
│   │   └── glaucoma_signature.csv
│   └── gene_id_conversion_table.tsv         # required, note the location
└── results/                                 # generated output (gitignored)
```

Create the directories if they do not exist:

```bash
mkdir -p scripts/data/drug_signatures
mkdir -p scripts/data/disease_signatures
```

### Building the Tahoe RData file

The pipeline reads `tahoe_signatures.RData`. Box offers it as a direct 3.2 GB download; otherwise
build it from the parquet source:

```bash
cd scripts/data/drug_signatures
Rscript convert_parquet_to_rdata.R tahoe_signatures.parquet \
  -o tahoe_signatures.RData --object-name tahoe_signatures --force
cd ../../..
```

Conversion needs the `arrow` package (`install.packages("arrow")`).

Verify the result loads, running from the repository root:

```bash
Rscript -e 'e <- new.env(); load("scripts/data/drug_signatures/tahoe_signatures.RData", envir=e); obj <- get(ls(e)[1], envir=e); cat("class:", class(obj), "\n"); cat("dim:", paste(dim(obj), collapse=" x "), "\n"); print(head(obj[, 1:10]))'
```

You should see a preview with no `NA` values, similar to:

```text
class: data.frame
dim: 22168 x 56828
  V1    V2    V3    V4    V5    V6    V7    V8    V9   V10
1  1 16540  3291 18302 11965  2035  1954 17745  1875  9212
2  2  3587  3788 17564   628 13006 15845 10754  4091  5094
3  3 13572 15901 16376 14958  8502 16275 13944 16754 16163
```

### Verify your data directory

```bash
ls -lh scripts/data/drug_signatures/
ls -lh scripts/data/disease_signatures/
ls -lh scripts/data/gene_id_conversion_table.tsv
```

## Step 3 — Install the CDRPipe package

Run in R, with the working directory set to the repository root:

```r
setwd("/path/to/drug_repurposing")

install.packages("devtools", repos = "https://cloud.r-project.org")
devtools::install("CDRPipe")
```

## Step 4 — Verify the installation

```r
library(CDRPipe)
?run_dr   # should display help
```

The package's main entry points are `DRP$new()`, `DRA$new()`, `run_dr()`, `load_dr_config()` and
`dr_cli()`.

A fuller check, run from the repository root:

```bash
Rscript scripts/ci/check_cdrpipe.R
```

This runs the package test suite followed by `R CMD check`.

## Your own disease data

Place your disease gene expression CSVs in `scripts/data/disease_signatures/`. Each file needs a
gene identifier column and at least one log fold-change column — see
[Data Formats](reference/data-formats.md).

Three example signatures ship with the repository (acne, arthritis and glaucoma), so you can run a
complete analysis before supplying your own data.

## Next steps

- [Run an analysis from R](guide/r-package.md)
- [Use the Shiny app](guide/shiny-app.md)
