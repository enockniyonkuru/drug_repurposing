# Container image for the CDRPipe API.
#
# Built so the hosting decision stays open: the same image runs on a laptop, a
# lab server or any cloud that accepts containers. The perturbation matrices
# are NOT baked in — they are large and separately licensed — so mount them at
# /data and point CDRPIPE_DATA_ROOT at the mount.
#
# BUILD CONTEXT IS THE REPOSITORY ROOT, not this directory, because the image
# installs the CDRPipe R package from a sibling path. Build with:
#
#   docker build -f api/Dockerfile -t cdrpipe-api .
#
# (docker-compose.yml already sets the context correctly.)
FROM rocker/r-ver:4.4.1

RUN apt-get update && apt-get install -y --no-install-recommends \
      libcurl4-openssl-dev libssl-dev libxml2-dev libsodium-dev \
      libgit2-dev pandoc && rm -rf /var/lib/apt/lists/*

RUN install2.r --error --skipinstalled \
      plumber callr DBI RSQLite jsonlite arrow R6 dplyr config docopt pbapply \
      tibble tidyr reshape2 && \
    R -e "if (!requireNamespace('BiocManager', quietly=TRUE)) install.packages('BiocManager'); BiocManager::install('qvalue', ask=FALSE, update=FALSE)"

# The scientific implementation. Replace with a versioned tarball or a pinned
# commit for a reproducible deployment.
COPY CDRPipe /tmp/CDRPipe
RUN R CMD INSTALL /tmp/CDRPipe && rm -rf /tmp/CDRPipe

WORKDIR /srv/cdrpipe-api
COPY api/R/ R/
COPY api/plumber.R api/run_api.R api/worker_main.R ./

ENV CDRPIPE_DATA_ROOT=/data \
    CDRPIPE_STATE_DIR=/srv/state \
    CDRPIPE_HOST=0.0.0.0 \
    CDRPIPE_PORT=8000 \
    CDRPIPE_WORKER_MODE=spawn \
    CDRPIPE_JOB_NCORES=4
VOLUME ["/data", "/srv/state"]
EXPOSE 8000

HEALTHCHECK --interval=30s --timeout=5s --start-period=20s \
  CMD R -e "httr::stop_for_status(httr::GET('http://127.0.0.1:8000/health'))" || exit 1

# The API and at least one worker must both run. Compose or a supervisor should
# start them as separate services sharing CDRPIPE_STATE_DIR.
CMD ["Rscript", "run_api.R"]
