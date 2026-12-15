# scripts/

Command-line entry points, configuration and example inputs for CDRPipe.

**Full documentation:
[R Package guide](https://enockniyonkuru.github.io/drug_repurposing/guide/r-package/)** ·
[Configuration reference](https://enockniyonkuru.github.io/drug_repurposing/reference/configuration/)

## Quick start

Both scripts resolve their own location, so they run from the repository root or from inside
`scripts/`:

```bash
Rscript scripts/runall.R            # run the profile named by execution.runall_profile
Rscript scripts/compare_profiles.R  # run and compare execution.compare_profiles
```

Results are written under `scripts/results/`.

## What's here

| File | Purpose |
|------|---------|
| `config.yml` | Analysis profiles and execution defaults |
| `runall.R` | Single-profile entry point |
| `compare_profiles.R` | Multi-profile comparison entry point |
| `load_execution_config.R` | Config parsing and `DRP` construction helpers |
| `preprocess_disease_file.R` | Standardizes disease CSV columns |
| `ci/check_cdrpipe.R` | Runs package tests plus `R CMD check` |
| `data/disease_signatures/` | Example disease inputs shipped in the repo |
| `data/drug_signatures/` | Drug signature databases (downloaded separately) |
| `results/` | Generated output (gitignored) |

## Notes

- Relative paths in `config.yml` resolve from **this directory**, not from your shell's working
  directory.
- The drug signature databases are not in the repository. See
  [Installation](https://enockniyonkuru.github.io/drug_repurposing/installation/).
- `TAHOE_Acne_Standard_Smoke` is a reduced-cost profile (`n_permutations: 1000`, `ncores: 4`) for
  confirming a Tahoe run works end to end before launching a heavy one.
