# Shiny App

The Shiny app is an interactive interface for running and visualizing CDRPipe analyses without
editing scripts or YAML by hand.

A hosted instance runs at [www.cdrpipe.org](https://www.cdrpipe.org). You can also run it locally.

## When to use which interface

=== "Use the app for"

    - A graphical interface for a single analysis
    - Quick parameter exploration
    - Profile-based runs without editing YAML
    - Interactive result browsing and plots
    - Showing results to collaborators

=== "Use the terminal for"

    - Persistent outputs on disk
    - Long Tahoe or batch runs
    - Several profiles in sequence
    - Easier reproducibility and sharing

## Launching locally

From the repository root:

```bash
Rscript shiny_app/run.R
```

Or from R:

```r
shiny::runApp("shiny_app")
```

The launcher checks dependencies, verifies the key files under `scripts/data/`, and starts the app.
It opens in your browser, typically at `http://127.0.0.1:XXXX`.

### Dependencies

`CDRPipe`, `shiny`, `shinydashboard`, `fresh`, `shinyWidgets`, `shinycssloaders`, `shinyjs`, `DT`,
`plotly`, `tidyverse`, `yaml`.

Check them with:

```bash
Rscript shiny_app/check_packages.R
```

The app also expects the repository structure to stay intact, in particular `scripts/config.yml`,
`scripts/data/disease_signatures/` and `scripts/data/drug_signatures/`.

## Single analysis

**1 — Select analysis type.** Choose **Single Analysis**.

**2 — Upload data.** Either upload your disease signature CSV, or load one of the bundled examples
(acne, arthritis, glaucoma).

```csv
SYMBOL,log2FC_1,log2FC_2,p_val_adj
TP53,2.5,2.3,0.001
BRCA1,-1.8,-2.1,0.005
```

**3 — Configure parameters.**

| Control | Meaning |
|---------|---------|
| Gene Column | Column holding gene identifiers, e.g. `SYMBOL` |
| Log2FC Prefix | Prefix shared by the fold-change columns, e.g. `log2FC` |
| Log2FC Cutoff | Fold-change threshold |
| Q-value Threshold | FDR threshold for calling a drug significant |

For single-cutoff mode, leave **Enable Sweep Mode** unchecked. For sweep mode, check it and set the
step size, minimum genes, robust rule, robust K and aggregation method.

**4 — Run.** Click **Run Analysis** and watch the progress bar.

**5 — View results.** An interactive table with sorting, filtering and search, plus bar charts,
histograms and volcano plots. Export to CSV from the same screen.

## Comparative analysis

**1 — Select analysis type.** Choose **Comparative Analysis**.

**2 — Choose profiles.** Either select two or more profiles already defined in `config.yml`, or
click **Add Profile** to build custom ones in the interface, each with its own name, disease file
and parameters.

**3 — Run.** Each profile runs in sequence, with progress shown per profile.

**4 — View results.** A combined table across profiles, a profile overlap heatmap, and score
distributions to compare. Export the combined results to CSV.

## How the app uses profiles

On startup the app reads the available profiles from `scripts/config.yml`. When you pick an
existing profile it respects that profile's settings for `signatures`, `drug_meta`, `drug_valid`,
`gene_conversion_table`, `percentile_filtering`, `logfc_cutoff`, `mode`, `n_permutations`,
`ncores`, `pvalue_method` and `phipson_smyth_correction`.

This matters most for Tahoe, where large runs benefit from both lower-cost verification profiles
and parallel scoring.

For a custom run you can also set **Permutation Count**, **Enable Parallel Scoring** and, once
parallel mode is on, **CPU Cores**. The app reports how many cores it detects and warns that using
too many can hurt responsiveness and raise memory use.

## Runtime guidance

Browser runs happen inside the current Shiny session, so they suit shorter or exploratory work.

- `n_permutations: 100000` for final or publication-quality analyses
- `n_permutations: 1000` or `10000` for faster validation

Higher counts improve p-value resolution; lower counts run faster but can change borderline FDR
calls.

For Tahoe specifically: full profiles can take a long time, `ncores` helps on Unix-like systems,
and `TAHOE_Acne_Standard_Smoke` is the best first verification profile.

!!! tip "Long runs belong in the terminal"

    A browser run needs the window to stay open and its output is session-scoped unless you
    download it. For long Tahoe or multi-profile work, run it in the terminal and upload the
    results afterwards.

## Upload Results mode

The app can load hit tables produced by the terminal workflow, so you can visualize a long
background run without re-running it.

Point it at any `scripts/results/<analysis_folder>/*_hits_*.csv`.

This is useful when you ran the analysis on a server or HPC cluster, want to revisit older results,
or need to share results with collaborators for interactive exploration.
