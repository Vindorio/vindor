# The public, read-only Vindor (vindor.io). Two stages:
#
# 1. build: Erlang 29.1.2 and Gleam 1.18.1, a C toolchain for the SQLite NIF,
#    the embedding model, the client bundle, and an Erlang shipment of the
#    server.
# 2. run: slim Erlang plus what the daily refresh shells out to (bash,
#    python3, curl, iconv).
#
# Everything the app writes lives on a volume at /data: the database, stats.db
# and the SAM.gov files. On an empty volume the server builds them itself.
# The contract graph (graph.db) is the exception: it is built elsewhere and
# fetched at start when VINDOR_GRAPH_URL and VINDOR_GRAPH_SHA256 are set.
#
#     docker build -t vindor-site .
#     docker run -p 8080:8080 -e PORT=8080 -v vindor-data:/data vindor-site

FROM erlang:29.1.2 AS build

ARG GLEAM_VERSION=1.18.1
ARG GLEAM_SHA256=4955a38c2e8c99457458e2471472ccd5ee3c45bd7637a315ce33bccf0dd75d9e
RUN curl -fsSL -o /tmp/gleam.tar.gz \
      "https://github.com/gleam-lang/gleam/releases/download/v${GLEAM_VERSION}/gleam-v${GLEAM_VERSION}-x86_64-unknown-linux-musl.tar.gz" \
 && echo "${GLEAM_SHA256}  /tmp/gleam.tar.gz" | sha256sum -c - \
 && tar -xzf /tmp/gleam.tar.gz -C /usr/local/bin \
 && rm /tmp/gleam.tar.gz \
 && gleam --version

WORKDIR /src

# Dependencies first, so a code change doesn't fetch them again.
COPY vindor-core vindor-core
COPY vindor-server/gleam.toml vindor-server/manifest.toml vindor-server/
COPY vindor-web/gleam.toml vindor-web/manifest.toml vindor-web/
COPY vindor-web/vendor vindor-web/vendor
RUN cd vindor-server && gleam deps download \
 && cd ../vindor-web && gleam deps download

COPY scripts scripts
RUN scripts/fetch-model.sh

COPY vindor-web vindor-web
COPY vindor-server vindor-server
RUN cd vindor-web && gleam run -m lustre/dev build --minify
RUN cd vindor-server && gleam export erlang-shipment \
 && test -f build/erlang-shipment/vindor_server/priv/static/vindor_web.js \
 && test -f build/erlang-shipment/vindor_server/priv/model/blink-8M/model.safetensors


FROM erlang:29.1.2-slim

RUN apt-get update \
 && apt-get install -y --no-install-recommends bash ca-certificates curl python3 tzdata \
 && rm -rf /var/lib/apt/lists/*

WORKDIR /app
COPY --from=build /src/vindor-server/build/erlang-shipment shipment
COPY scripts scripts
# The scripts write next to themselves, into /app/data: that is the volume.
RUN ln -s /data/sam /app/data

ENV VINDOR_HOST=0.0.0.0 \
    VINDOR_DB=/data/app.db \
    VINDOR_STATS_DB=/data/stats.db \
    VINDOR_GRAPH_DB=/data/graph.db \
    VINDOR_SCRIPTS=/app/scripts \
    VINDOR_NOTICES=/app/data/notices.jsonl \
    VINDOR_DAILY_REFRESH=1 \
    VINDOR_DROP_CSV=1 \
    TZ=America/New_York

EXPOSE 8080
CMD ["/bin/sh", "-c", "mkdir -p /data/sam && exec /app/shipment/entrypoint.sh run"]
