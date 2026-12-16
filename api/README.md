# CDRPipe API

REST API exposing the CDRPipe transcriptional drug-repurposing engine, built
with [Plumber](https://www.rplumber.io/).

All scoring, permutation and FDR logic lives in the **CDRPipe R package**,
which remains the single scientific implementation. This API prepares inputs,
calls CDRPipe, and serves results. It does not reimplement the method.

```
client  ->  CDRPipe API (Plumber)  ->  CDRPipe R package  ->  CMap / Tahoe-100M
```

## Why jobs, not request/response

Scoring one disease signature against Tahoe-100M takes several minutes and
needs a ~3 GB matrix in memory. That is far beyond any reasonable HTTP timeout,
so analyses are submitted as jobs and polled.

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

Interactive documentation is served at **`/__docs__/`**.

## Running it

Two processes are required: the API and at least one worker. They communicate
through a shared state directory, so both need the same `CDRPIPE_STATE_DIR`.

```bash
cd api
export CDRPIPE_STATE_DIR=/var/lib/cdrpipe

Rscript run_api.R      # HTTP listener
Rscript worker_main.R  # job executor; run several for concurrency
```

`CDRPIPE_DATA_ROOT` defaults to the repository's own `scripts/data`, so if you
followed the [installation guide](../docs/installation.md) and unpacked the Box
archive there, no path needs setting. Point it elsewhere if your matrices live
outside the repository.

Or with containers, which keeps the hosting choice open:

```bash
cd api
docker compose up --scale worker=2
```

The build context is the repository root, because the image installs the
CDRPipe R package from `../CDRPipe`.

The matrices are deliberately **not** baked into the image: they are large and
separately licensed. Mount them read-only at `/data`.

## Example

```bash
curl -X POST http://localhost:8000/jobs \
  -H 'Content-Type: application/json' \
  -d '{
        "dataset": "cmap",
        "signature": {"genes": ["TP53","MYC","EGFR","BRCA1","CDKN1A","MKI67"],
                      "logfc": [1.5, 2.0, 1.2, -1.4, -2.1, -1.1]},
        "params": {"permutations": 10000, "method": "drug_level"}
      }'
# {"job_id":"68fe0ca4...","state":"queued","poll":"/jobs/68fe0ca4..."}

curl http://localhost:8000/jobs/68fe0ca4.../results?limit=3
```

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

### `drug_level` versus `legacy`

`legacy` reproduces the published behaviour: FDR is applied to every
perturbation profile, and each drug is reduced to its single strongest profile
*afterwards*. A drug represented by many profiles therefore gets many
opportunities to clear the threshold with no adjustment across them.

`drug_level`, the default, reduces to one profile per drug first, corrects that
p-value across the drug's *k* profiles with a Šidák adjustment, then applies
Benjamini–Hochberg across unique drugs.

The asymmetry between resources makes this matter: CMap carries a median of 4
profiles per drug, Tahoe-100M a median of 150.

Use `legacy` only when reproducing previously published numbers.

### Permutation count and the floor

With a drug-level correction, a p-value sitting on the permutation floor is
multiplied by the Šidák factor and then by the Benjamini–Hochberg factor, so a
low permutation count can make a threshold hard to reach. The server returns a
`warning` on submission when that applies.

It is a warning rather than an error for two reasons: Benjamini–Hochberg's
threshold relaxes with rank, so hits can still appear when many drugs share the
floor, and the generalised Pareto tail fit extrapolates below it. In
validation, 10,000 permutations with the tail fit reproduced
100,000-permutation hit counts to within 1–3% (median Jaccard 0.97).

## Configuration

Every setting is an environment variable, so one image serves every host.

| Variable | Default | Purpose |
|---|---|---|
| `CDRPIPE_DATA_ROOT` | `../scripts/data` | Directory holding `drug_signatures/` and the gene conversion table |
| `CDRPIPE_STATE_DIR` | temp dir | Job database and results; **share between API and workers** |
| `CDRPIPE_WORKER_MODE` | `spawn` | `spawn` or `pool` — see below |
| `CDRPIPE_POOL_SIZE` | 1 | Sessions per dataset in `pool` mode |
| `CDRPIPE_JOB_NCORES` | 4 | Cores per job |
| `CDRPIPE_MAX_QUEUED` | 50 | Backpressure limit |
| `CDRPIPE_JOB_TIMEOUT_SEC` | 7200 | Hard per-job limit |
| `CDRPIPE_DEFAULT_PERMUTATIONS` | 10000 | Default null size |
| `CDRPIPE_MAX_PERMUTATIONS` | 100000 | Ceiling callers may request |
| `CDRPIPE_REQUIRE_API_KEY` | `false` | Enforce `X-API-Key` |
| `CDRPIPE_API_KEYS` | — | Comma-separated accepted keys |
| `CDRPIPE_PAGE_SIZE` | 1000 | Default JSON page |
| `CDRPIPE_MAX_PAGE_SIZE` | 10000 | Maximum JSON page |

### Choosing a worker mode

This is the one setting that depends on where the API runs, and it is a
deployment choice rather than an architectural one.

- **`spawn`** — a fresh R process per job, loading only what that job needs.
  Idle memory near zero; every job pays the matrix load (Tahoe's is ~3 GB).
  Appropriate for shared or autoscaled infrastructure, and the right default
  when capacity is unknown.
- **`pool`** — persistent sessions, one per dataset, each holding its matrix in
  memory. The first job pays the load, later jobs do not. Budget roughly 4 GB
  per Tahoe worker. Appropriate for a dedicated server.

A measured caution from benchmarking this workload: it is bound by memory
bandwidth, not cores. On a 24 GB machine, raising per-job cores from 4 to 10
made throughput **2.5× worse** once paging began. Add workers only with memory
headroom to match, and measure before scaling.

## Before exposing this publicly

- **Licensing.** Serving scores derived from CMap and Tahoe-100M is a different
  posture from distributing analysis code. Check both licences first.
- **Authentication and rate limiting.** Set `CDRPIPE_REQUIRE_API_KEY=true`. An
  open endpoint running multi-minute CPU jobs is trivially abusable.
- **Result retention.** Results accumulate in `CDRPIPE_STATE_DIR`; nothing
  prunes them yet.
- **TLS.** Terminate at a reverse proxy; Plumber should not face the internet
  directly.

## Tests

```bash
Rscript tests/test_api.R
```

Covers request validation and the job store; no perturbation matrix required.

## License

MIT.
