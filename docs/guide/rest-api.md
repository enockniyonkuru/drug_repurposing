# REST API

The REST API exposes the CDRPipe engine over HTTP, so analyses can be driven from any
language — Python, JavaScript, a workflow manager, or `curl`.

All scoring, permutation and FDR logic stays in the **CDRPipe R package**, which remains the
single scientific implementation. The API prepares inputs, calls CDRPipe, and serves results.
It does not reimplement the method.

```
client  →  CDRPipe API (Plumber)  →  CDRPipe R package  →  CMap / Tahoe-100M
```

The source lives in [`api/`](https://github.com/enockniyonkuru/drug_repurposing/tree/main/api).

## Why jobs rather than request/response

Scoring one disease signature against Tahoe-100M takes several minutes and needs a ~3 GB matrix
resident in memory. That is well beyond any sensible HTTP timeout, so analyses are **submitted as
jobs and polled**. A submission returns `202` with a job id immediately; results are fetched once
the job reports `succeeded`.

## Starting it

Two processes are required — the HTTP listener and at least one worker. They coordinate through a
shared state directory, so both need the same `CDRPIPE_STATE_DIR`.

```bash
cd api
export CDRPIPE_STATE_DIR=/var/lib/cdrpipe

Rscript run_api.R      # HTTP listener
Rscript worker_main.R  # job executor; run several for concurrency
```

`CDRPIPE_DATA_ROOT` defaults to the repository's own `scripts/data`, so if you followed the
[installation guide](../installation.md) and unpacked the data archive there, no paths need
setting.

Interactive Swagger documentation is served at **`/__docs__/`**.

!!! note "Containers"
    `docker compose up --scale worker=2` from `api/` starts both services. The build context is
    the repository root, because the image installs the R package from `../CDRPipe`. The
    perturbation matrices are deliberately **not** baked into the image — they are large and
    separately licensed — so they are mounted read-only at `/data`.

## Endpoints

| Method | Path | Purpose |
|---|---|---|
| `GET` | `/health` | Liveness, queue depth, CDRPipe version |
| `GET` | `/datasets` | Perturbation resources available |
| `POST` | `/jobs` | Submit an analysis → `202` with a job id |
| `GET` | `/jobs` | Recent jobs, optionally filtered by state |
| `GET` | `/jobs/{id}` | Job status |
| `GET` | `/jobs/{id}/results` | Ranked candidates (JSON, CSV or Parquet) |
| `DELETE` | `/jobs/{id}` | Cancel a queued or running job |

## A complete analysis

Submit a signature, either as `genes` + `logfc` or as explicit `up` and `down` lists:

```bash
curl -X POST http://localhost:8000/jobs \
  -H 'Content-Type: application/json' \
  -d '{
        "dataset": "cmap",
        "signature": {"genes": ["TP53","MYC","EGFR","BRCA1","CDKN1A","MKI67"],
                      "logfc": [1.5, 2.0, 1.2, -1.4, -2.1, -1.1]},
        "params": {"permutations": 10000, "method": "drug_level"}
      }'
```

```json
{"job_id":"68fe0ca4...","state":"queued","poll":"/jobs/68fe0ca4..."}
```

Poll it, then collect the ranked candidates:

```bash
curl http://localhost:8000/jobs/68fe0ca4...
curl 'http://localhost:8000/jobs/68fe0ca4.../results?limit=3'
```

Results are available as JSON (paged), CSV or Parquet via a `format` parameter. Parquet is
substantially faster for the 56,827-profile Tahoe results.

## Parameters

| Field | Default | Notes |
|---|---|---|
| `permutations` | 10000 | Size of the empirical null |
| `method` | `drug_level` | `drug_level` or `legacy` — see below |
| `q_threshold` | 0.05 | FDR threshold for reporting a hit |
| `logfc_cutoff` | 0 | Magnitude filter on the query signature |
| `reversal_only` | `true` | Report only signature reversals |
| `gpd_tail` | `true` | Extrapolate below the permutation floor |
| `seed` | 123 | RNG seed |

A signature needs at least **two** up-regulated and two down-regulated genes: the connectivity
statistic is undefined for a single matched gene.

### `drug_level` versus `legacy`

`legacy` reproduces the published behaviour — FDR is applied to every perturbation profile, and
each drug is reduced to its single strongest profile *afterwards*. A drug represented by many
profiles therefore gets many opportunities to clear the threshold with no adjustment across them.

`drug_level`, the default, reduces to one profile per drug first, corrects that p-value across the
drug's *k* profiles with a Šidák adjustment, then applies Benjamini–Hochberg across unique drugs.

The asymmetry between resources is what makes this matter: CMap carries a median of **4** profiles
per drug, Tahoe-100M a median of **150**. Use `legacy` only when reproducing previously published
numbers.

### Permutation count and the floor

Under a drug-level correction, a p-value sitting on the permutation floor is multiplied by the
Šidák factor and then by the Benjamini–Hochberg factor, so a low permutation count can make a
threshold hard to reach. The server returns a `warning` on submission when that applies.

It is a warning rather than an error for two reasons: Benjamini–Hochberg's threshold relaxes with
rank, so hits can still appear when many drugs share the floor; and the generalised Pareto tail
fit extrapolates below it. In validation, 10,000 permutations with the tail fit reproduced
100,000-permutation hit counts to within 1–3% (median Jaccard 0.97).

## Configuration

Every setting is an environment variable, so one image serves every host. The full table is in
[`api/README.md`](https://github.com/enockniyonkuru/drug_repurposing/blob/main/api/README.md).
The one that depends on where you run it:

- **`CDRPIPE_WORKER_MODE=spawn`** — a fresh R process per job, loading only what that job needs.
  Idle memory near zero; every job pays the matrix load. Right for shared or autoscaled
  infrastructure, and the right default when capacity is unknown.
- **`CDRPIPE_WORKER_MODE=pool`** — persistent sessions, one per dataset, each holding its matrix
  in memory. The first job pays the load, later jobs do not. Budget roughly 4 GB per Tahoe worker.
  Right for a dedicated server.

!!! warning "This workload is bound by memory bandwidth, not cores"
    On a 24 GB machine, raising per-job cores from 4 to 10 made throughput **2.5× worse** once
    paging began. Add workers only with memory headroom to match, and measure before scaling.

## Before exposing this publicly

- **Licensing.** Serving scores derived from CMap and Tahoe-100M is a different posture from
  distributing analysis code. Check both licences first.
- **Authentication and rate limiting.** Set `CDRPIPE_REQUIRE_API_KEY=true`. An open endpoint
  running multi-minute CPU jobs is trivially abusable.
- **Result retention.** Results accumulate in `CDRPIPE_STATE_DIR`; nothing prunes them yet.
- **TLS.** Terminate at a reverse proxy; Plumber should not face the internet directly.

## Tests

```bash
cd api && Rscript tests/test_api.R
```

Covers request validation and the job store. No perturbation matrix required.
