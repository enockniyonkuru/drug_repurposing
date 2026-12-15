# CDRPipe

**Computational Drug Repurposing Pipeline**
{ .lead }

CDRPipe finds existing drugs that could be repurposed for new therapeutic uses. It compares a
disease gene expression signature against drug-induced expression profiles and ranks the drugs
whose transcriptional effects run *opposite* to the disease.

A strongly negative connectivity score means the drug reverses the disease signature, which makes
it a repurposing candidate.

[Get started](installation.md){ .md-button .md-button--primary }
[Launch the web app](https://www.cdrpipe.org){ .md-button }

## What it does

CDRPipe interrogates disease signatures against two perturbation resources built on different
experimental technologies:

| Resource | Profiles | Technology |
|----------|----------|------------|
| **Connectivity Map (CMap)** | 1,968 quality-filtered experiments | Microarray |
| **Tahoe-100M** | 56,827 experiments | Pseudo-bulk from single-cell RNA-seq |

The two are highly complementary — in the accompanying study only 3.5% of recovered drugs
overlapped — so running both widens therapeutic coverage and surfaces consensus candidates.

For each run the pipeline standardizes preprocessing, computes rank-based connectivity scores,
tests significance against an empirical null built from permutations, applies FDR correction, and
writes ranked hit tables plus heatmaps, score distributions and overlap plots.

## Two ways to run it

<div class="grid cards" markdown>

-   :material-console: **R package and scripts**

    ---

    Full control over every parameter, batch runs, and reproducible output folders on disk.
    Best for long analyses, HPC and automation.

    [R Package guide](guide/r-package.md)

-   :material-cursor-default-click: **Shiny web app**

    ---

    Point-and-click analysis with interactive tables and plots. No code required.

    [Shiny App guide](guide/shiny-app.md) · [www.cdrpipe.org](https://www.cdrpipe.org)

</div>

## Analysis modes

- **Single cutoff** — one fold-change threshold. Fast and straightforward.
- **Sweep** — many thresholds at once, aggregated, to find hits that are robust to the cutoff choice.
- **Comparative** — compare profiles against each other, either different parameters on one dataset
  or the same parameters across datasets.

!!! warning "Results are hypotheses"

    Ranked candidates are computational predictions. They still require experimental and clinical
    validation before any therapeutic claim.

## Where to go next

- [Installation](installation.md) — prerequisites, data download and package setup
- [Configuration](reference/configuration.md) — every `config.yml` parameter
- [Troubleshooting](reference/troubleshooting.md) — common errors and fixes
- [Citation](citation.md) — how to cite CDRPipe
