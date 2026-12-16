"""CDRPipe — Python client for transcriptional drug repurposing.

Analyses execute in the CDRPipe R package behind the API, which remains the
single scientific implementation; this package is a client, not a port.

    from cdrpipe import CDRPipeClient
    client = CDRPipeClient("http://localhost:8000")
    df = client.run(dataset="cmap", up=up_genes, down=down_genes)
"""

from .client import CDRPipeClient, Job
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

__version__ = "0.1.0"
__all__ = [
    "CDRPipeClient", "Job", "__version__",
    "CDRPipeError", "ValidationError", "AuthError", "NotFoundError",
    "NotReadyError", "ServerBusyError", "JobFailedError", "JobTimeoutError",
    "ResultsGoneError",
]
