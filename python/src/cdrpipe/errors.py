"""Exception types raised by the CDRPipe client.

Each maps to a documented API response so callers can branch on the cause
rather than parsing messages.
"""

from __future__ import annotations

__all__ = [
    "CDRPipeError",
    "ValidationError",
    "AuthError",
    "NotFoundError",
    "NotReadyError",
    "ServerBusyError",
    "JobFailedError",
    "JobTimeoutError",
    "ResultsGoneError",
]


class CDRPipeError(Exception):
    """Base class for every error raised by this client."""

    def __init__(self, message: str, *, status: int | None = None, detail: str | None = None):
        super().__init__(message)
        self.status = status
        self.detail = detail


class ValidationError(CDRPipeError):
    """The server rejected the request (HTTP 400).

    ``field`` names the offending input where the server identified one, which
    makes a malformed signature straightforward to locate.
    """

    def __init__(self, message: str, *, field: str | None = None, **kw):
        super().__init__(message, **kw)
        self.field = field


class AuthError(CDRPipeError):
    """Missing or rejected API key (HTTP 401)."""


class NotFoundError(CDRPipeError):
    """No such job (HTTP 404)."""


class NotReadyError(CDRPipeError):
    """Results requested before the job finished (HTTP 409)."""

    def __init__(self, message: str, *, state: str | None = None, **kw):
        super().__init__(message, **kw)
        self.state = state


class ServerBusyError(CDRPipeError):
    """The server's queue is full (HTTP 503)."""


class JobFailedError(CDRPipeError):
    """The analysis ran but failed on the server."""

    def __init__(self, message: str, *, job_id: str | None = None, **kw):
        super().__init__(message, **kw)
        self.job_id = job_id


class JobTimeoutError(CDRPipeError):
    """A local wait exceeded its timeout. The job may still be running."""

    def __init__(self, message: str, *, job_id: str | None = None, **kw):
        super().__init__(message, **kw)
        self.job_id = job_id


class ResultsGoneError(CDRPipeError):
    """The job succeeded but its results are no longer stored (HTTP 410)."""
