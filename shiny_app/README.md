# shiny_app/

Interactive web application for running and visualizing CDRPipe analyses without editing scripts
by hand.

**Full documentation:
[Shiny App guide](https://enockniyonkuru.github.io/drug_repurposing/guide/shiny-app/)**

Hosted instance: [www.cdrpipe.org](https://www.cdrpipe.org)

## Running locally

From the repository root:

```bash
Rscript shiny_app/run.R
```

Or from R:

```r
shiny::runApp("shiny_app")
```

`run.R` checks dependencies, verifies the key files under `scripts/data/`, and starts the app.

## What's here

| File | Purpose |
|------|---------|
| `app.R` | The application — UI and server |
| `run.R` | Launcher with dependency and data checks |
| `check_packages.R` | Reports which required packages are missing |

## Requirements

`CDRPipe`, `shiny`, `shinydashboard`, `fresh`, `shinyWidgets`, `shinycssloaders`, `shinyjs`, `DT`,
`plotly`, `tidyverse`, `yaml`.

```bash
Rscript shiny_app/check_packages.R
```

The app reads profiles from `scripts/config.yml` and data from `scripts/data/`, so the repository
structure needs to stay intact.

## Notes

- Browser runs are session-scoped. For long Tahoe or multi-profile analyses, run them in the
  terminal and load the resulting `*_hits_*.csv` through **Upload Results**.
- Start Tahoe work with the `TAHOE_Acne_Standard_Smoke` profile.
