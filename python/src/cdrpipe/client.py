"""Python client for the CDRPipe API.

The analyses themselves run in the CDRPipe R package behind the API, which is
the single scientific implementation. Nothing in this module reimplements the
method; it submits work, waits, and hands results back as pandas DataFrames.

Typical use::

    from cdrpipe import CDRPipeClient

    client = CDRPipeClient("http://localhost:8000")
    df = client.run(dataset="cmap", genes=genes, logfc=logfc)
    df.head()

For long analyses, submit and poll explicitly so the notebook stays free::

    job = client.submit(dataset="tahoe", up=up_genes, down=down_genes)
    job.wait(timeout=3600)
    df = job.results()
"""

from __future__ import annotations

import time
from typing import Any, Iterable, Mapping, Sequence
from urllib.parse import urljoin

import pandas as pd
import requests

from .errors import (
    AuthError,
    CDRPipeError,
    JobFailedError,
    JobTimeoutError,
    NotFoundError,
    NotReadyError,
    ResultsGoneError,
    ServerBusyError,
    ValidationError,
)

__all__ = ["CDRPipeClient", "Job"]

_TERMINAL = {"succeeded", "failed", "cancelled"}


def _raise_for_status(resp: requests.Response) -> None:
    """Translate an error response into the matching exception type."""
    if resp.status_code < 400:
        return
    try:
        payload = resp.json()
    except ValueError:
        payload = {}
    detail = payload.get("detail") or resp.text[:500]
    field = payload.get("field")
    msg = f"{detail}" if detail else f"HTTP {resp.status_code}"

    if resp.status_code == 400:
        raise ValidationError(
            f"{field}: {detail}" if field else msg,
            field=field, status=400, detail=detail,
        )
    if resp.status_code == 401:
        raise AuthError(msg, status=401, detail=detail)
    if resp.status_code == 404:
        raise NotFoundError(msg, status=404, detail=detail)
    if resp.status_code == 409:
        raise NotReadyError(msg, state=payload.get("state"), status=409, detail=detail)
    if resp.status_code == 410:
        raise ResultsGoneError(msg, status=410, detail=detail)
    if resp.status_code == 503:
        raise ServerBusyError(msg, status=503, detail=detail)
    raise CDRPipeError(msg, status=resp.status_code, detail=detail)


class Job:
    """A submitted analysis.

    Returned by :meth:`CDRPipeClient.submit`. Not constructed directly.
    """

    def __init__(self, client: "CDRPipeClient", job_id: str, warning: str | None = None):
        self._client = client
        self.id = job_id
        self.warning = warning
        self._last: dict[str, Any] = {}

    def __repr__(self) -> str:  # pragma: no cover - cosmetic
        state = self._last.get("state", "unknown")
        return f"<Job {self.id[:8]} {state}>"

    @property
    def state(self) -> str:
        """Current state, refreshed from the server."""
        return self.status()["state"]

    def status(self) -> dict[str, Any]:
        """Fetch the full job record."""
        self._last = self._client._get(f"/jobs/{self.id}")
        return self._last

    def wait(self, timeout: float = 3600, poll: float = 5.0, max_poll: float = 30.0,
             progress: bool = False) -> dict[str, Any]:
        """Block until the job reaches a terminal state.

        Parameters
        ----------
        timeout
            Seconds to wait before raising :class:`JobTimeoutError`. The job
            keeps running on the server; the timeout is local only.
        poll
            Initial poll interval, which grows geometrically up to ``max_poll``
            so a long analysis is not polled hundreds of times.
        progress
            Print each state change. Useful in a notebook.

        Returns
        -------
        dict
            The final job record.

        Raises
        ------
        JobFailedError
            The analysis failed on the server.
        JobTimeoutError
            ``timeout`` elapsed first.
        """
        deadline = time.monotonic() + timeout
        interval = poll
        last_stage = None
        while True:
            rec = self.status()
            stage = rec.get("stage")
            if progress and stage != last_stage:
                print(f"[{self.id[:8]}] {rec['state']}: {stage}")
                last_stage = stage
            if rec["state"] in _TERMINAL:
                if rec["state"] == "failed":
                    raise JobFailedError(rec.get("error") or "analysis failed", job_id=self.id)
                return rec
            if time.monotonic() >= deadline:
                raise JobTimeoutError(
                    f"job {self.id} still {rec['state']} after {timeout:.0f}s; "
                    "it is still running on the server",
                    job_id=self.id,
                )
            time.sleep(min(interval, max(0.0, deadline - time.monotonic())))
            interval = min(interval * 1.5, max_poll)

    def results(self, *, limit: int | None = None, offset: int = 0) -> pd.DataFrame:
        """Return ranked drug candidates as a DataFrame.

        With no ``limit``, every row is downloaded in one request (Parquet when
        available, otherwise CSV), which is far cheaper than paging JSON for a
        Tahoe-100M result of tens of thousands of rows.
        """
        if limit is None and offset == 0:
            return self._client._download_results(self.id)
        return self._client._page_results(self.id, offset=offset, limit=limit)

    def cancel(self) -> dict[str, Any]:
        """Cancel a queued or running job."""
        return self._client._delete(f"/jobs/{self.id}")


class CDRPipeClient:
    """Client for a CDRPipe API server.

    Parameters
    ----------
    base_url
        Root URL of the API, e.g. ``http://localhost:8000``.
    api_key
        Sent as ``X-API-Key`` when the server requires authentication.
    timeout
        Per-request network timeout in seconds. This bounds individual HTTP
        calls, not the analysis, which runs asynchronously.
    retries
        Retry count for transient network failures and 5xx responses.
    """

    def __init__(self, base_url: str = "http://localhost:8000", *, api_key: str | None = None,
                 timeout: float = 30.0, retries: int = 3,
                 session: requests.Session | None = None):
        self.base_url = base_url.rstrip("/") + "/"
        self.api_key = api_key
        self.timeout = timeout
        self.retries = max(0, int(retries))
        self._session = session or requests.Session()
        if api_key:
            self._session.headers["X-API-Key"] = api_key
        self._session.headers["User-Agent"] = "cdrpipe-python/0.1.0"

    def __repr__(self) -> str:  # pragma: no cover - cosmetic
        return f"<CDRPipeClient {self.base_url}>"

    # ---------------------------------------------------------------- transport
    def _request(self, method: str, path: str, **kw) -> requests.Response:
        url = urljoin(self.base_url, path.lstrip("/"))
        kw.setdefault("timeout", self.timeout)
        last_exc: Exception | None = None
        for attempt in range(self.retries + 1):
            try:
                resp = self._session.request(method, url, **kw)
            except requests.RequestException as exc:
                last_exc = exc
                if attempt == self.retries:
                    raise CDRPipeError(f"could not reach {url}: {exc}") from exc
            else:
                # Retry only transient server-side conditions.
                if resp.status_code >= 500 and attempt < self.retries:
                    time.sleep(0.5 * 2 ** attempt)
                    continue
                _raise_for_status(resp)
                return resp
            time.sleep(0.5 * 2 ** attempt)
        raise CDRPipeError(f"could not reach {url}: {last_exc}")  # pragma: no cover

    def _get(self, path: str, **params) -> dict[str, Any]:
        return self._request("GET", path, params=params or None).json()

    def _delete(self, path: str) -> dict[str, Any]:
        return self._request("DELETE", path).json()

    # ------------------------------------------------------------------ public
    def health(self) -> dict[str, Any]:
        """Server status, queue depth and CDRPipe version."""
        return self._get("/health")

    def datasets(self) -> pd.DataFrame:
        """Perturbation resources available on this server."""
        return pd.DataFrame(self._get("/datasets")["datasets"])

    def submit(
        self,
        dataset: str,
        *,
        genes: Sequence[str] | None = None,
        logfc: Sequence[float] | None = None,
        up: Iterable[str] | None = None,
        down: Iterable[str] | None = None,
        permutations: int | None = None,
        method: str | None = None,
        q_threshold: float | None = None,
        logfc_cutoff: float | None = None,
        reversal_only: bool | None = None,
        gpd_tail: bool | None = None,
        seed: int | None = None,
        **extra: Any,
    ) -> Job:
        """Submit an analysis and return immediately.

        Provide the signature either as ``genes`` with ``logfc``, or as ``up``
        and ``down`` gene lists.

        ``method`` selects the statistics: ``"drug_level"`` (the server default)
        assesses significance per drug, correcting for selection across each
        drug's profiles; ``"legacy"`` reproduces the published behaviour of
        applying FDR per profile and deduplicating afterwards.
        """
        if genes is not None:
            if logfc is None:
                raise ValueError("logfc is required when genes is given")
            if len(genes) != len(logfc):
                raise ValueError(
                    f"genes and logfc differ in length ({len(genes)} vs {len(logfc)})")
            signature: dict[str, Any] = {
                "genes": list(map(str, genes)),
                "logfc": [float(x) for x in logfc],
            }
        elif up is not None or down is not None:
            signature = {"up": [str(g) for g in (up or [])],
                         "down": [str(g) for g in (down or [])]}
        else:
            raise ValueError("provide either genes+logfc, or up and down")

        params = {k: v for k, v in {
            "permutations": permutations, "method": method,
            "q_threshold": q_threshold, "logfc_cutoff": logfc_cutoff,
            "reversal_only": reversal_only, "gpd_tail": gpd_tail, "seed": seed,
            **extra,
        }.items() if v is not None}

        body: dict[str, Any] = {"dataset": dataset, "signature": signature}
        if params:
            body["params"] = params

        payload = self._request("POST", "/jobs", json=body).json()
        return Job(self, payload["job_id"], warning=payload.get("warning"))

    def run(self, dataset: str, *, timeout: float = 3600, progress: bool = False,
            **kw: Any) -> pd.DataFrame:
        """Submit, wait, and return results in one call.

        Convenient for scripts and short analyses. For anything long-running,
        prefer :meth:`submit` so the call does not block.
        """
        job = self.submit(dataset, **kw)
        if job.warning:
            import warnings
            warnings.warn(job.warning, stacklevel=2)
        job.wait(timeout=timeout, progress=progress)
        return job.results()

    def job(self, job_id: str) -> Job:
        """Reattach to a previously submitted job."""
        j = Job(self, job_id)
        j.status()  # raises NotFoundError if unknown
        return j

    def jobs(self, *, state: str | None = None, limit: int = 50) -> pd.DataFrame:
        """Recent jobs on the server."""
        payload = self._get("/jobs", state=state, limit=limit)
        if not payload.get("jobs"):
            return pd.DataFrame(columns=["id", "state", "dataset", "created_at"])
        return pd.json_normalize(payload["jobs"])

    # --------------------------------------------------------------- internals
    def _page_results(self, job_id: str, *, offset: int, limit: int | None) -> pd.DataFrame:
        params: dict[str, Any] = {"offset": offset}
        if limit is not None:
            params["limit"] = limit
        payload = self._get(f"/jobs/{job_id}/results", **params)
        rows = payload.get("results") or []
        df = pd.DataFrame(rows)
        df.attrs["total"] = payload.get("total")
        df.attrs["method"] = payload.get("method")
        return df

    def _download_results(self, job_id: str) -> pd.DataFrame:
        """Fetch all rows in one request, preferring Parquet."""
        try:
            import pyarrow  # noqa: F401
            fmt = "parquet"
        except ImportError:
            fmt = "csv"

        resp = self._request("GET", f"/jobs/{job_id}/results", params={"format": fmt})
        import io

        if fmt == "parquet":
            return pd.read_parquet(io.BytesIO(resp.content))
        return pd.read_csv(io.StringIO(resp.text))
