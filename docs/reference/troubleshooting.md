# Troubleshooting

## Common errors

### "Cannot find config.yml"

Run from the repository root:

```bash
Rscript scripts/runall.R
```

The scripts resolve their own location, so `setwd("scripts")` is usually unnecessary. Check that
`scripts/config.yml` exists and that the `scripts/` directory hasn't been renamed.

### "Disease file not found"

Paths in the profile resolve relative to `scripts/config.yml`, not to your shell's working
directory. Verify the file is where the profile says:

```r
file.exists("scripts/data/disease_signatures/your_file.csv")
```

### "points to a missing gene_conversion_table"

`gene_id_conversion_table.tsv` is missing. Download it from Box and place it in `scripts/data/` —
note that it goes there, not in `drug_signatures/`. See [Installation](../installation.md).

### "Gene column not found" or "No genes matched"

`gene_key` must match your CSV's actual column name:

```r
colnames(read.csv("scripts/data/disease_signatures/your_file.csv"))
```

The usual cause is a CSV with no header row. If `colnames()` returns `V1`, `V2`, `V3`, add headers
and try again.

### "P-value column not found"

Set `pval_key: null` if your data has no p-values, or correct the column name to match your CSV.

### Tahoe runs are extremely slow

Tahoe's experiment matrix is far larger than CMap's — 56,827 experiments against 1,968.

- Start with `TAHOE_Acne_Standard_Smoke` to confirm the workflow runs
- Lower `n_permutations` to `1000` or `10000` for validation runs
- Set `ncores` to use several cores (Unix-like systems only)
- Use `n_permutations: 100000` for final runs

Loading the 3.2 GB signature file alone takes a few minutes.

### Corrupted or truncated data file

```r
test_load <- try(load("scripts/data/drug_signatures/cmap_signatures.RData"), silent = TRUE)
if (inherits(test_load, "try-error")) {
  cat("ERROR: File corrupted. Re-download from Box.\n")
} else {
  cat("SUCCESS: File loaded correctly.\n")
}
```

Compare the file size against the figures in [Installation](../installation.md). A download that
stopped early is the usual cause.

## Verifying your installation

```r
# Package
library(CDRPipe)
?run_dr                            # should display help

# Working directory
getwd()
file.exists("scripts/config.yml")  # TRUE from the repository root
```

Full test suite and package check:

```bash
Rscript scripts/ci/check_cdrpipe.R
```

Shiny app dependencies:

```bash
Rscript shiny_app/check_packages.R
```

## Memory

The signature matrices are large — `cmap_signatures.RData` is 232 MB on disk and
`tahoe_signatures.RData` is 3.2 GB — and they expand considerably once loaded into R, with scoring
needing more on top. Tahoe runs are correspondingly memory-hungry.

If you hit memory pressure, reduce `ncores`: each worker holds its own copy of some data, so more
cores means more memory.

## Getting help

- Open an issue on [GitHub](https://github.com/enockniyonkuru/drug_repurposing/issues)
- Email [enock.niyonkuru@ucsf.edu](mailto:enock.niyonkuru@ucsf.edu)

When reporting a problem, include the profile you ran, the error message, and the `sessionInfo.txt`
from the output folder if one was created.
