# CDRPipe — Computational Drug Repurposing Pipeline

[![Documentation](https://img.shields.io/badge/docs-cdrpipe-0F4C75)](https://enockniyonkuru.github.io/drug_repurposing/)
[![Web app](https://img.shields.io/badge/app-cdrpipe.org-3282B8)](https://www.cdrpipe.org)
[![License: MIT](https://img.shields.io/badge/license-MIT-green)](CDRPipe/LICENSE)

CDRPipe finds existing drugs that could be repurposed for new therapeutic uses. It compares a
disease gene expression signature against drug-induced expression profiles from the
**Connectivity Map (CMap)** and **Tahoe-100M**, and ranks the drugs whose transcriptional effects
run opposite to the disease. A strongly negative connectivity score means the drug reverses the
disease signature, which makes it a repurposing candidate.

## 📖 Documentation

**Full documentation: [enockniyonkuru.github.io/drug_repurposing](https://enockniyonkuru.github.io/drug_repurposing/)**

| | |
|---|---|
| [Installation](https://enockniyonkuru.github.io/drug_repurposing/installation/) | Prerequisites, data download, package setup |
| [R Package guide](https://enockniyonkuru.github.io/drug_repurposing/guide/r-package/) | Running analyses from the command line |
| [Shiny App guide](https://enockniyonkuru.github.io/drug_repurposing/guide/shiny-app/) | Using the interactive interface |
| [REST API guide](https://enockniyonkuru.github.io/drug_repurposing/guide/rest-api/) | Running analyses over HTTP from any language |
| [Python package guide](https://enockniyonkuru.github.io/drug_repurposing/guide/python-package/) | `pip install cdrpipe` — results as DataFrames, no R needed |
| [Configuration](https://enockniyonkuru.github.io/drug_repurposing/reference/configuration/) | Every `config.yml` parameter |
| [Troubleshooting](https://enockniyonkuru.github.io/drug_repurposing/reference/troubleshooting/) | Common errors and fixes |

## 🚀 Quick start

```bash
# 1. Clone
git clone https://github.com/enockniyonkuru/drug_repurposing.git
cd drug_repurposing

# 2. Download the data files from Box into scripts/data/
#    https://ucsf.box.com/s/m54ipylmdytjsqmlp7axnabvjh2q8lwl

# 3. Install the package
R -e 'devtools::install("CDRPipe")'

# 4. Run an analysis
Rscript scripts/runall.R            # single profile
Rscript scripts/compare_profiles.R  # compare several profiles
```

Results land in `scripts/results/`. Three example disease signatures (acne, arthritis, glaucoma)
ship with the repository, so you can run a complete analysis before supplying your own data.

Prefer a graphical interface? Use the hosted app at [www.cdrpipe.org](https://www.cdrpipe.org), or
run it locally with `Rscript shiny_app/run.R`.

See [Installation](https://enockniyonkuru.github.io/drug_repurposing/installation/) for the full
setup, including which data files are required and where they go.

## 📁 Repository layout

| Directory | Contents |
|-----------|----------|
| [`CDRPipe/`](CDRPipe/) | The R package: scoring, pipeline classes, CLI, tests |
| [`scripts/`](scripts/) | Entry points (`runall.R`, `compare_profiles.R`), `config.yml`, input data |
| [`shiny_app/`](shiny_app/) | The interactive web application |
| [`api/`](api/) | REST API (Plumber) exposing the engine over HTTP |
| [`python/`](python/) | `cdrpipe` — Python client for the API, returns pandas DataFrames |
| [`docs/`](docs/) | Source for the documentation site |

Related: [cdrpipe-comparative-analysis](https://github.com/enockniyonkuru/cdrpipe-comparative-analysis)
holds the manuscript analyses — the 233-disease CREEDS run, the autoimmune and endometriosis case
studies, and threshold tuning.

## 📄 Citation

> Niyonkuru E, Khan U, Tang X, Almonte L, Chun E, Ametepe B, Pereda Serras C, Oskotsky B,
> Gaudilliere B, Stevenson DK, Neely J, Giudice LC, Oskotsky T, Sirota M.
> **Integrating single-cell and bulk transcriptomic perturbation resources reveals complementary
> therapeutic spaces for drug repurposing.** *bioRxiv* 2026.07.17.739227 (2026).
> doi: [10.64898/2026.07.17.739227](https://doi.org/10.64898/2026.07.17.739227)

Read it on [bioRxiv](https://www.biorxiv.org/content/10.64898/2026.07.17.739227v1) or
[PubMed Central](https://pmc.ncbi.nlm.nih.gov/articles/PMC13419695/).

## 📬 Support

Open an [issue](https://github.com/enockniyonkuru/drug_repurposing/issues) or email
[enock.niyonkuru@ucsf.edu](mailto:enock.niyonkuru@ucsf.edu).

Built at the Bakar Computational Health Sciences Institute, UCSF. Released under the
[MIT License](CDRPipe/LICENSE).

> [!NOTE]
> Ranked candidates are computational predictions. They require experimental and clinical
> validation before any therapeutic claim.
