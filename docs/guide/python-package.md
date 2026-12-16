# Python Package

`cdrpipe` is a Python client for the [REST API](rest-api.md). Submit a disease expression
signature, score it against CMap or Tahoe-100M, and get ranked drug candidates back as a pandas
DataFrame — without installing R.

The source lives in
[`python/`](https://github.com/enockniyonkuru/drug_repurposing/tree/main/python).

## It is a client, not a port

Analyses execute in the CDRPipe **R package** behind the API, which is the single scientific
implementation.

```
cdrpipe (Python)  →  CDRPipe API (R Plumber)  →  CDRPipe R package
```

This is deliberate. A second implementation of the scoring method would have to be kept
numerically identical to the first forever, and any drift would surface as a silent scientific
bug rather than a crash.

!!! warning "Requires a running server"
    This package computes nothing locally. It needs network access to a CDRPipe API instance, so
    it will not work offline or on an air-gapped cluster node. If you need local computation, use
    the [R package](r-package.md) directly.

## Install

```bash
pip install cdrpipe            # add [parquet] for faster large result downloads
```

## Quick start

```python
from cdrpipe import CDRPipeClient

client = CDRPipeClient("http://localhost:8000")

client.health()
client.datasets()

# One call: submit, wait, return results.
df = client.run(
    dataset="cmap",
    genes=["TP53", "MYC", "EGFR", "BRCA1", "CDKN1A", "MKI67"],
    logfc=[1.5, 2.0, 1.2, -1.4, -2.1, -1.1],
)
df.head()
```

```
                   drug     score             p             q  n_profiles
0            solasodine -0.355236  5.995204e-15  7.847722e-12           6
1         rosiglitazone -0.352522  6.538992e-12  4.279770e-09          14
2           verteporfin -0.345976  7.417733e-10  3.236604e-07           3
```

A **negative score means the compound reverses the disease signature**, which is what makes it a
repurposing candidate. `n_profiles` is the number of perturbation profiles that drug contributed —
the quantity the drug-level correction adjusts for.

A signature may be given either as `genes` + `logfc`, or as explicit `up` and `down` gene lists.
Either way it needs at least two up- and two down-regulated genes.

## Long analyses

Scoring one disease against Tahoe-100M takes minutes, so prefer submitting and polling over
blocking:

```python
job = client.submit(dataset="tahoe", up=up_genes, down=down_genes,
                    permutations=10000)
print(job.id, job.state)

job.wait(timeout=3600, progress=True)   # local timeout; the job keeps running
df = job.results()
```

`wait()` backs off geometrically rather than hammering the server, and its `timeout` is local —
expiring it raises `JobTimeoutError` but does not cancel the analysis.

Because the job id is durable, you can reattach from a different process or a later session:

```python
job = client.job("68fe0ca44bf31c01705000f2245f2f6d")
df = job.results()
```

## Choosing the statistics

| `method` | behaviour |
|---|---|
| `drug_level` (default) | Takes each drug's strongest profile, corrects across that drug's *k* profiles with a Šidák adjustment, then applies Benjamini–Hochberg across drugs. |
| `legacy` | Reproduces the published behaviour: FDR applied per profile, deduplication to one profile per drug afterwards. |

Use `legacy` only to reproduce previously published numbers. It does not correct for a drug having
many opportunities to clear the threshold, which matters most for Tahoe-100M, where a drug carries
a median of 150 profiles against CMap's 4.

## Permutations

`permutations` defaults to 10,000. Higher counts sharpen p-values below the empirical floor, at
roughly linear cost. A generalised Pareto tail fit (`gpd_tail=True`, the default) extrapolates
below the floor, which keeps 10,000 within a few percent of 100,000 in validation while running
about 2.4× faster.

If the server judges the count too low for the requested `q_threshold`, it returns a warning —
surfaced as a Python warning by `run()`, and as `job.warning` by `submit()`.

## Error handling

Failures are typed, so they can be handled rather than parsed:

```python
from cdrpipe import ValidationError, JobFailedError, ServerBusyError

try:
    df = client.run(dataset="cmap", up=["TP53"], down=["MYC", "EGFR"])
except ValidationError as e:
    print(e.field, "->", e.detail)
    # signature -> needs at least 2 up- and 2 down-regulated genes ...
```

| exception | meaning |
|---|---|
| `ValidationError` | Request rejected; `.field` names the input at fault |
| `AuthError` | Missing or rejected API key |
| `NotFoundError` | No such job |
| `NotReadyError` | Results requested before completion; `.state` gives the current state |
| `ServerBusyError` | Server queue full; retry later |
| `JobFailedError` | Analysis failed server-side |
| `JobTimeoutError` | Local wait expired; the job is still running |
| `ResultsGoneError` | Results no longer stored |

Network errors and `5xx` responses are retried automatically with backoff. `4xx` responses are
never retried — they indicate a request that will not succeed on repetition.

## Authentication

```python
client = CDRPipeClient("https://api.example.org", api_key="...")
```

Sent as `X-API-Key`. Required only when the server is configured with keys.

## Tests

```bash
cd python
pip install -e ".[dev]"
pytest
```

The suite stubs the HTTP layer, so no running server is needed.
