# CDRPipe: Drug Repurposing R Package

**CDRPipe** is an R package for drug repurposing analysis using disease gene expression signatures and drug perturbation databases such as Connectivity Map (CMap) and TAHOE. It provides a reproducible workflow for preprocessing signatures, computing reversal scores, filtering hits, and generating analysis outputs and plots.

## Table of Contents

1. [Package Overview](#1-package-overview)
2. [Installation](#2-installation)
3. [Quick Start](#3-quick-start)
4. [Core Functions](#4-core-functions)
5. [Complete Workflow](#5-complete-workflow)
6. [Visualization Functions](#6-visualization-functions)
7. [Configuration and Pipeline](#7-configuration-and-pipeline)
8. [Data Requirements](#8-data-requirements)
9. [Examples](#9-examples)
10. [Package Information](#10-package-information)

---

## 1. Package Overview

### 1.1 Features

**Data Processing:**
- Clean and filter differential expression (DEG) tables with two methods:
  - **Fixed cutoff**: Traditional |logFC| > threshold filtering
  - **Percentile-based (NEW)**: Data-adaptive filtering keeping top N% of genes
- Map gene symbols to Entrez IDs using g:Profiler
- Generate null score distributions using random gene sets
- Compute connectivity (reversal) scores against drug signature databases (CMap and TAHOE)
- Calculate statistical significance (p-values and q-values)

**Analysis and Visualization:**
- Plot histograms of reversal score distributions
- Filter valid drug instances using CMap experiment metadata
- Create disease-drug connectivity heatmaps
- Summarize overlaps across multiple datasets
- Generate UpSet plots and intersection analyses
- Export annotated results to CSV and Excel formats

**Percentile-Based Gene Filtering (NEW):**
- Automatically adapts filtering threshold to gene expression distribution
- Formula: `quantile(abs(logFC), (100-threshold)/100)`
- Supports both single and sweep mode analyses
- Both "average" and "each" logFC combination methods

### 1.2 Package Structure

```
CDRPipe/
├── DESCRIPTION              # Package metadata and dependencies
├── NAMESPACE               # Exported functions and imports
├── LICENSE                 # MIT license
├── README.md              # This file
├── R/                     # Core package functions
│   ├── processing.R       # Data processing functions
│   ├── analysis.R         # Analysis and visualization functions
│   ├── pipeline_processing.R  # Processing pipeline (DRP class)
│   ├── pipeline_analysis.R    # Analysis pipeline (DRA class)
│   ├── io_config.R        # I/O and configuration utilities
│   ├── cli.R              # Command line interface
│   ├── plot_sweep_legacy.R    # Legacy sweep mode plotting
│   └── zzz-imports.R      # Package imports
├── man/                   # Function documentation (auto-generated)
└── renv/                  # R environment management
```

---

## 2. Installation

### 2.1 Install from GitHub

```r
# Install remotes if needed
if (!requireNamespace("remotes", quietly = TRUE)) install.packages("remotes")

# Install the package from this repository
remotes::install_github("enockniyonkuru/drug_repurposing", subdir = "CDRPipe")

library(CDRPipe)
```

### 2.2 Install from a Local Checkout

```r
# Install from a local clone of the repository
install.packages("path/to/drug_repurposing/CDRPipe", repos = NULL, type = "source")
```

### 2.3 Development Workflow

For package development, prefer loading the package with `devtools::load_all()`
instead of sourcing package files manually:

```r
if (!requireNamespace("devtools", quietly = TRUE)) install.packages("devtools")
devtools::load_all("CDRPipe")
```

### 2.4 Command Line Usage

The package ships an executable wrapper at `exec/drpipe`. After installation,
locate and run it with:

```r
cli <- system.file("exec", "drpipe", package = "CDRPipe")
system2("Rscript", c(cli, "--help"))
```

### 2.5 Primary Entry Points

The main exported interfaces are:

- `library(CDRPipe)`
- `DRP$new(...)`
- `DRA$new(...)`
- `run_dr(...)`
- `load_dr_config(...)`
- `dr_cli()`

For local verification from the repository root:

```bash
Rscript scripts/ci/check_cdrpipe.R
```

---

## 3. Quick Start

### 3.1 Basic Workflow

```r
library(CDRPipe)

# 1. Load CMap signatures
load("path/to/cmap_signatures.RData")

# 2. Clean disease signature
disease_clean <- clean_table(
  your_disease_data,
  gene_key = "SYMBOL",
  logFC_key = "log2FC",
  logFC_cutoff = 1,
  db_gene_list = cmap_signatures$V1
)

# 3. Separate up/down genes
genes_up <- disease_clean$GeneID[disease_clean$logFC > 0]
genes_down <- disease_clean$GeneID[disease_clean$logFC < 0]

# 4. Compute scores
rand_scores <- random_score(cmap_signatures, length(genes_up), length(genes_down))
disease_scores <- query_score(cmap_signatures, genes_up, genes_down)
results <- query(rand_scores, disease_scores, subset_comparison_id = "MyDisease")

# 5. Visualize
pl_hist_revsc(list(MyDisease = results))
```

### 3.2 Complete Pipeline

```r
# Run a complete single-analysis pipeline
run_dr(
  signatures_rdata = "path/to/cmap_signatures.RData",
  disease_path = "path/to/disease_signature.csv",
  out_dir = "results",
  verbose = TRUE,
  make_plots = TRUE
)
```

---

## 4. Core Functions

### 4.1 Data Processing Functions

#### `clean_table()`
Cleans and filters differential expression tables.

```r
clean_table(
  x,                    # Input data frame
  gene_key = "SYMBOL",  # Gene symbol column name
  logFC_key = "log2FC", # Log fold-change column name
  logFC_cutoff = 1,     # Minimum absolute log FC
  pval_key = NULL,      # P-value column (optional)
  pval_cutoff = 0.05,   # P-value threshold
  db_gene_list          # Reference gene universe
)
```

#### `DRP$new()` - R6 Class Constructor with Percentile Filtering Support

Creates a drug repurposing pipeline instance with optional percentile-based gene filtering.

```r
DRP$new(
  signatures_rdata,              # Path to drug signatures RData file
  disease_path,                  # Path to disease signature file(s)
  disease_pattern = NULL,        # File name pattern to match disease files
  cmap_meta_path = NULL,         # Path to CMap metadata CSV
  cmap_valid_path = NULL,        # Path to CMap valid instances CSV
  logfc_cutoff = 1,              # Fixed logFC threshold (percentile disabled)
  percentile_filtering = NULL,   # NEW: list(enabled=T/F, threshold=numeric)
  verbose = TRUE,                # Print progress messages
  # ... other parameters
)
```

**Gene Filtering Methods:**

1. **Fixed Cutoff** (default):
   ```r
   # Keep genes with |logFC| > 1
   DRP$new(..., logfc_cutoff = 1, 
     percentile_filtering = list(enabled = FALSE, threshold = NULL))
   ```

2. **Percentile-Based (NEW)**:
   ```r
   # Keep top 50% of genes by |logFC|
   DRP$new(..., logfc_cutoff = NULL,
     percentile_filtering = list(enabled = TRUE, threshold = 50))
   ```
   - Calculates: `quantile(abs(logFC), (100-threshold)/100)`
   - Adapts automatically to gene distribution
   - When enabled, `logfc_cutoff` is ignored

**Example (Acne, 373 raw genes):**
- Fixed logFC=0.033: ~165 genes
- 50th percentile (top 50%): ~187 genes
- 75th percentile (top 25%): ~93 genes
- 90th percentile (top 10%): ~37 genes

#### `random_score()`
Generates null distribution of connectivity scores.

```r
random_score(
  cmap_signatures,      # CMap signature matrix
  n_up,                 # Number of up-regulated genes
  n_down,               # Number of down-regulated genes
  N_PERMUTATIONS = 1e5, # Number of permutations
  seed = 123            # Random seed
)
```

#### `query_score()`
Computes connectivity scores for disease signature.

```r
query_score(
  cmap_signatures,      # CMap signature matrix
  dz_genes_up,          # Up-regulated gene vector
  dz_genes_down         # Down-regulated gene vector
)
```

#### `query()`
Assembles results with statistical significance.

```r
query(
  rand_cmap_scores,     # Null distribution
  dz_cmap_scores,       # Observed scores
  subset_comparison_id  # Dataset identifier
)
```

### 4.2 Scoring Functions

#### `cmap_score()`
Computes connectivity score between disease and drug signatures.

```r
cmap_score(
  sig_up,               # Up-regulated genes data frame
  sig_down,             # Down-regulated genes data frame
  drug_signature,       # Drug signature with ranks
  scale = FALSE         # Whether to scale scores
)
```

---

## 5. Complete Workflow

### 5.1 Step-by-Step Analysis

```r
library(CDRPipe)

# Step 1: Load data
load("cmap_signatures.RData")
disease_data <- read.csv("disease_signature.csv")

# Step 2: Process disease signature
disease_clean <- clean_table(
  disease_data,
  gene_key = "SYMBOL",
  logFC_key = "log2FC",
  logFC_cutoff = 1,
  pval_key = "p_val_adj",
  pval_cutoff = 0.05,
  db_gene_list = cmap_signatures$V1
)

# Step 3: Separate gene sets
genes_up <- disease_clean$GeneID[disease_clean$logFC > 0]
genes_down <- disease_clean$GeneID[disease_clean$logFC < 0]

# Step 4: Generate null distribution
rand_scores <- random_score(
  cmap_signatures, 
  length(genes_up), 
  length(genes_down),
  N_PERMUTATIONS = 1000000,
  seed = 123
)

# Step 5: Compute connectivity scores
disease_scores <- query_score(cmap_signatures, genes_up, genes_down)

# Step 6: Calculate significance
results <- query(rand_scores, disease_scores, subset_comparison_id = "MyDisease")

# Step 7: Filter valid hits
cmap_experiments <- read.csv("cmap_drug_experiments_new.csv")
valid_instances <- read.csv("cmap_valid_instances.csv")
cmap_exp_valid <- merge(cmap_experiments, valid_instances, by = "id")
valid_hits <- valid_instance(results, cmap_exp_valid)
```

### 5.2 Using Configuration Files

```r
# Load configuration
cfg <- load_dr_config(profile = "default", config_file = "config.yml")

# Run pipeline with configuration
run_dr(
  signatures_rdata = cfg$paths$signatures,
  disease_path = cfg$paths$disease_file,
  cmap_meta_path = cfg$paths$cmap_meta,
  cmap_valid_path = cfg$paths$cmap_valid,
  out_dir = cfg$paths$out_dir,
  gene_key = cfg$params$gene_key,
  logfc_cols_pref = cfg$params$logfc_cols_pref,
  logfc_cutoff = cfg$params$logfc_cutoff,
  q_thresh = cfg$params$q_thresh,
  reversal_only = cfg$params$reversal_only,
  seed = cfg$params$seed
)
```

---

## 6. Visualization Functions

### 6.1 Score Distribution Plots

```r
# Histogram of reversal scores
pl_hist_revsc(list(Dataset1 = results1, Dataset2 = results2))

# CMap score plots
pl_cmap_score(results, title = "Connectivity Scores")
```

### 6.2 Heatmaps

```r
# Prepare heatmap data
heatmap_data <- prepare_heatmap(results_list, cmap_exp_valid)

# Generate heatmap
pl_heatmap(heatmap_data, title = "Drug-Disease Connectivity")
```

### 6.3 Overlap Analysis

```r
# Overlap plots
pl_overlap(combined_results)

# UpSet plots for intersections
upset_data <- prepare_upset_drug(results_list, cmap_exp_valid)
pl_upset(upset_data)
```

---

## 7. Configuration and Pipeline

The package-level configuration helper is `load_dr_config()`. It resolves
profiles from a YAML file and supports the environment variables
`DRPIPE_CONFIG` and `DRPIPE_PROFILE`.

### 7.1 Configuration File Format

Create a YAML configuration file with CMap or TAHOE:

**CMap Analysis:**
```yaml
default:
  paths:
    signatures: "data/drug_signatures/cmap_signatures.RData"
    disease_file: "data/disease_signatures/my_disease.csv"
    drug_meta: "data/drug_signatures/cmap_drug_experiments_new.csv"
    drug_valid: "data/drug_signatures/cmap_valid_instances.csv"
    out_dir: "results"
  params:
    gene_key: "SYMBOL"
    logfc_cols_pref: "log2FC"
    logfc_cutoff: 1
    pval_key: null
    q_thresh: 0.05
    reversal_only: true
    seed: 123
    mode: "single"
```

**TAHOE Analysis:**
```yaml
my_tahoe_profile:
  paths:
    signatures: "data/drug_signatures/tahoe_signatures.RData"
    disease_file: "data/disease_signatures/my_disease.csv"
    drug_meta: "data/drug_signatures/tahoe_drug_experiments_new.csv"
    drug_valid: "data/drug_signatures/tahoe_valid_instances.csv"
    out_dir: "results"
  params:
    gene_key: "SYMBOL"
    logfc_cols_pref: "log2FC"
    logfc_cutoff: 1
    pval_key: null
    q_thresh: 0.05
    reversal_only: true
    seed: 123
    mode: "single"
```

### 7.2 Pipeline Functions

```r
# Complete processing pipeline
run_dr(
  signatures_rdata = cfg$paths$signatures,
  disease_path = cfg$paths$disease_file,
  out_dir = cfg$paths$out_dir
)

# Complete analysis pipeline
analyze_runs(
  results_dir = cfg$paths$out_dir,
  analysis_dir = file.path(cfg$paths$out_dir, "analysis"),
  cmap_meta_path = cfg$paths$drug_meta,
  cmap_valid_path = cfg$paths$drug_valid,
  cmap_signatures_path = cfg$paths$signatures
)
```

---

## 8. Data Requirements

### 8.1 Input Data Formats

**Disease Signature (CSV):**
```csv
SYMBOL,log2FC,p_val_adj
TP53,2.5,0.001
BRCA1,-1.8,0.01
MYC,3.2,0.0001
```

**Drug Signatures (RData):**
- CMap: `data/drug_signatures/cmap_signatures.RData` (232 MB)
- TAHOE: `data/drug_signatures/tahoe_signatures.RData` (2.9 GB)
- Matrix with genes as rows, experiments as columns
- Entrez gene IDs as row identifiers

**Drug Metadata (CSV):**
- CMap: `data/drug_signatures/cmap_drug_experiments_new.csv` (831 KB)
- TAHOE: `data/drug_signatures/tahoe_drug_experiments_new.csv` (4.1 MB)
- Contains experiment annotations, drug names, cell lines, and experimental conditions

**Drug Valid Instances (CSV, optional):**
- CMap: `data/drug_signatures/cmap_valid_instances.csv` (41 KB)
- TAHOE: `data/drug_signatures/tahoe_valid_instances.csv`
- Curated valid instances with DrugBank IDs and validation flags

### 8.2 Output Formats

**Statistical Results:**
- RData files with complete results
- CSV files with filtered hits
- Excel files with annotations

**Visualizations:**
- PDF plots (histograms, heatmaps, overlaps)
- PNG figures for presentations

---

## 9. Examples

### 9.1 Fibroid Analysis Example

```r
library(CDRPipe)

# Load fibroid dataset
fibroid_data <- read.csv("CoreFibroidSignature_All_Datasets.csv")

# Process with specific parameters
fibroid_clean <- clean_table(
  fibroid_data,
  gene_key = "SYMBOL",
  logFC_key = "log2FC",
  logFC_cutoff = 1,
  pval_key = "p_val_adj",
  db_gene_list = cmap_signatures$V1
)

# Continue with standard workflow...
```

### 9.2 Multiple Dataset Analysis

```r
# Analyze multiple datasets
datasets <- c("dataset1.csv", "dataset2.csv", "dataset3.csv")

results_list <- lapply(datasets, function(file) {
  data <- read.csv(file)
  # Process each dataset...
})

# Compare results across datasets
pl_overlap(do.call(rbind, results_list))
```

---

## 10. Package Information

### 10.1 System Requirements

- **R** (≥ 4.2)
- **Operating System**: Windows, macOS, Linux
- **Memory**: Minimum 8GB RAM recommended for large datasets
- **Storage**: Sufficient space for CMap data (~2-5GB)

### 10.2 Dependencies

**Required packages:**
- dplyr, tidyr, tibble (data manipulation)
- gprofiler2 (gene mapping)
- pbapply (progress bars)
- qvalue (multiple testing correction)
- pheatmap (heatmaps)
- UpSetR, grid, gplots (visualizations)
- reshape2 (data reshaping)

**Optional packages:**
- writexl (Excel export)
- yaml (configuration files)

### 10.3 Citation

If you use CDRPipe in your research, please cite:

> Niyonkuru E, Khan U, Tang X, Almonte L, Chun E, Ametepe B, Pereda Serras C, Oskotsky B, Gaudilliere B, Stevenson DK, Neely J, Giudice LC, Oskotsky T, Sirota M. **Integrating single-cell and bulk transcriptomic perturbation resources reveals complementary therapeutic spaces for drug repurposing.** *bioRxiv* 2026.07.17.739227 (2026). doi: [10.64898/2026.07.17.739227](https://doi.org/10.64898/2026.07.17.739227)

Read the preprint: [bioRxiv](https://www.biorxiv.org/content/10.64898/2026.07.17.739227v1) | [PubMed Central (PMC13419695)](https://pmc.ncbi.nlm.nih.gov/articles/PMC13419695/)

### 10.4 Authors

- **Enock Niyonkuru** - *Author, Maintainer* - [enock.niyonkuru@ucsf.edu](mailto:enock.niyonkuru@ucsf.edu)
- **Xinyu Tang** - *Author* - [Xinyu.Tang@ucsf.edu](mailto:Xinyu.Tang@ucsf.edu)
- **Umair Khan** - *Author* - [Umair.Khan@ucsf.edu](mailto:Umair.Khan@ucsf.edu)
- **Tomiko Oskotsky** - *Author* - [Tomiko.Oskotsky@ucsf.edu](mailto:Tomiko.Oskotsky@ucsf.edu)
- **Marina Sirota** - *Author* - [Marina.Sirota@ucsf.edu](mailto:Marina.Sirota@ucsf.edu)


### 10.5 License

This package is licensed under the MIT License. See the [LICENSE](LICENSE) file for details.

### 10.6 Support

- **Documentation**: Use `?function_name` for function help
- **Vignettes**: `browseVignettes("CDRPipe")`
- **Issues**: Report bugs and feature requests on GitHub
- **Contact**: Email the maintainer for support

### 10.7 Version Information

- **Current Version**: 0.2.1
- **R Version Required**: ≥ 4.2
- **Last Updated**: 2026

---

## Getting Help

For detailed function documentation:
```r
# View function help
?clean_table
?query_score
?pl_heatmap

# Browse all package documentation
help(package = "CDRPipe")

# View package vignettes
browseVignettes("CDRPipe")
