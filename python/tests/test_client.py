"""Unit tests for the client. No network: a stub session replays responses."""
import json
import pytest
import pandas as pd

from cdrpipe import (
    CDRPipeClient, ValidationError, AuthError, NotFoundError, NotReadyError,
    ServerBusyError, JobFailedError, JobTimeoutError, CDRPipeError,
)


class FakeResponse:
    def __init__(self, status=200, payload=None, text="", content=b""):
        self.status_code = status
        self._payload = payload
        self.text = text or (json.dumps(payload) if payload is not None else "")
        self.content = content

    def json(self):
        if self._payload is None:
            raise ValueError("no json")
        return self._payload


class FakeSession:
    """Returns queued responses and records the requests made."""

    def __init__(self, *responses):
        self.headers = {}
        self._queue = list(responses)
        self.calls = []

    def request(self, method, url, **kw):
        self.calls.append((method, url, kw))
        if not self._queue:
            raise AssertionError(f"unexpected request: {method} {url}")
        nxt = self._queue.pop(0)
        if isinstance(nxt, Exception):
            raise nxt
        return nxt


def client(*responses):
    s = FakeSession(*responses)
    return CDRPipeClient("http://test.local", session=s, retries=0), s


# --------------------------------------------------------------- error mapping
@pytest.mark.parametrize("status,exc", [
    (400, ValidationError), (401, AuthError), (404, NotFoundError),
    (409, NotReadyError), (503, ServerBusyError), (418, CDRPipeError),
])
def test_status_maps_to_exception(status, exc):
    c, _ = client(FakeResponse(status, {"detail": "nope"}))
    with pytest.raises(exc):
        c.health()


def test_validation_error_carries_field():
    c, _ = client(FakeResponse(400, {"field": "signature.logfc", "detail": "bad"}))
    with pytest.raises(ValidationError) as ei:
        c.health()
    assert ei.value.field == "signature.logfc"
    assert ei.value.status == 400


def test_not_ready_carries_state():
    c, _ = client(FakeResponse(409, {"state": "running", "detail": "wait"}))
    with pytest.raises(NotReadyError) as ei:
        c.health()
    assert ei.value.state == "running"


# ------------------------------------------------------------------- submit
def test_submit_builds_genes_payload():
    c, s = client(FakeResponse(202, {"job_id": "abc"}))
    job = c.submit("cmap", genes=["A", "B"], logfc=[1.0, -1.0], permutations=5000)
    assert job.id == "abc"
    body = s.calls[0][2]["json"]
    assert body["dataset"] == "cmap"
    assert body["signature"]["genes"] == ["A", "B"]
    assert body["params"]["permutations"] == 5000


def test_submit_builds_updown_payload():
    c, s = client(FakeResponse(202, {"job_id": "abc"}))
    c.submit("tahoe", up=["A"], down=["B"])
    body = s.calls[0][2]["json"]
    assert body["signature"] == {"up": ["A"], "down": ["B"]}
    assert "params" not in body


def test_submit_omits_none_params():
    c, s = client(FakeResponse(202, {"job_id": "x"}))
    c.submit("cmap", up=["A"], down=["B"], method="legacy", seed=None)
    assert s.calls[0][2]["json"]["params"] == {"method": "legacy"}


def test_submit_surfaces_warning():
    c, _ = client(FakeResponse(202, {"job_id": "x", "warning": "too few permutations"}))
    assert c.submit("cmap", up=["A"], down=["B"]).warning == "too few permutations"


def test_submit_length_mismatch_is_local():
    c, s = client()
    with pytest.raises(ValueError, match="differ in length"):
        c.submit("cmap", genes=["A", "B"], logfc=[1.0])
    assert s.calls == []          # no network call attempted


def test_submit_requires_a_signature():
    c, _ = client()
    with pytest.raises(ValueError, match="provide either"):
        c.submit("cmap")


def test_submit_genes_without_logfc():
    c, _ = client()
    with pytest.raises(ValueError, match="logfc is required"):
        c.submit("cmap", genes=["A", "B"])


# --------------------------------------------------------------------- wait
def test_wait_returns_on_success():
    c, _ = client(
        FakeResponse(200, {"state": "running", "stage": "scoring"}),
        FakeResponse(200, {"state": "succeeded", "stage": "complete", "n_hits": 3}),
    )
    from cdrpipe.client import Job
    job = Job(c, "abc")
    out = job.wait(timeout=10, poll=0.01)
    assert out["state"] == "succeeded" and out["n_hits"] == 3


def test_wait_raises_on_failure():
    c, _ = client(FakeResponse(200, {"state": "failed", "error": "matrix missing"}))
    from cdrpipe.client import Job
    with pytest.raises(JobFailedError, match="matrix missing"):
        Job(c, "abc").wait(timeout=10, poll=0.01)


def test_wait_times_out_without_cancelling():
    c, _ = client(*[FakeResponse(200, {"state": "running"}) for _ in range(40)])
    from cdrpipe.client import Job
    with pytest.raises(JobTimeoutError) as ei:
        Job(c, "abc").wait(timeout=0.05, poll=0.01)
    assert ei.value.job_id == "abc"
    assert "still running on the server" in str(ei.value)


# ------------------------------------------------------------------ results
def test_results_paging_sets_attrs():
    c, _ = client(FakeResponse(200, {
        "total": 124, "method": "drug_level",
        "results": [{"drug": "x", "score": -0.3, "p": 1e-5, "q": 1e-3, "n_profiles": 2}],
    }))
    from cdrpipe.client import Job
    df = Job(c, "abc").results(limit=1)
    assert isinstance(df, pd.DataFrame) and len(df) == 1
    assert df.attrs["total"] == 124 and df.attrs["method"] == "drug_level"


def test_results_empty_page_is_empty_frame():
    c, _ = client(FakeResponse(200, {"total": 5, "method": "drug_level", "results": []}))
    from cdrpipe.client import Job
    assert Job(c, "abc").results(limit=10, offset=99).empty


def test_datasets_returns_frame():
    c, _ = client(FakeResponse(200, {"datasets": [
        {"id": "cmap", "n_drugs": 1309}, {"id": "tahoe", "n_drugs": 379}]}))
    df = c.datasets()
    assert list(df["id"]) == ["cmap", "tahoe"]


def test_jobs_empty_has_columns():
    c, _ = client(FakeResponse(200, {"jobs": [], "count": 0}))
    assert list(c.jobs().columns) == ["id", "state", "dataset", "created_at"]


# ------------------------------------------------------------------ transport
def test_api_key_header_is_set():
    c = CDRPipeClient("http://t", api_key="secret", session=FakeSession())
    assert c._session.headers["X-API-Key"] == "secret"


def test_unreachable_server_raises_cdrpipe_error():
    import requests
    c, _ = client(requests.RequestException("boom"))
    with pytest.raises(CDRPipeError, match="could not reach"):
        c.health()


def test_retries_then_succeeds_on_5xx():
    s = FakeSession(FakeResponse(500, {"detail": "transient"}),
                    FakeResponse(200, {"status": "ok"}))
    c = CDRPipeClient("http://t", session=s, retries=1)
    assert c.health()["status"] == "ok"
    assert len(s.calls) == 2


def test_no_retry_on_client_error():
    s = FakeSession(FakeResponse(400, {"detail": "bad"}))
    c = CDRPipeClient("http://t", session=s, retries=3)
    with pytest.raises(ValidationError):
        c.health()
    assert len(s.calls) == 1
