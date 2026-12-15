# syntax=docker/dockerfile:1
#
# One Dockerfile for every agent. Each agent is its own Go module, so the build context is the repo
# root and AGENT_DIR names the module:
#
#   docker build --build-arg AGENT_DIR=agents/text/summarizer-agent --build-arg PORT=8005 -t summarizer .
#
# The image carries the binary plus the module's non-Go files (kb-agent reads ./kb, org-memory serves
# RESEARCH.md), and no configs/: settings come from the environment only, so nothing in the image can
# shadow a key the deployer passes in.

ARG GO_VERSION=1.26.3
# test-gen-agent runs `go test` on what it writes, so it needs a Go toolchain at run time; the rest
# need nothing and run on distroless.
ARG RUNTIME=gcr.io/distroless/static-debian12:nonroot

FROM --platform=$BUILDPLATFORM golang:${GO_VERSION}-alpine AS build
ARG AGENT_DIR
ARG TARGETOS
ARG TARGETARCH
WORKDIR /src
COPY ${AGENT_DIR}/go.mod ${AGENT_DIR}/go.sum ./
RUN --mount=type=cache,target=/go/pkg/mod go mod download
COPY ${AGENT_DIR}/ ./
RUN --mount=type=cache,target=/go/pkg/mod --mount=type=cache,target=/root/.cache/go-build \
    CGO_ENABLED=0 GOOS=$TARGETOS GOARCH=$TARGETARCH go build -trimpath -ldflags="-s -w" -o /out/agent . \
 && mkdir -p /out/app \
 && cp -r . /out/app/ \
 && find /out/app -name '*.go' -delete \
 && rm -rf /out/app/configs /out/app/docs /out/app/go.mod /out/app/go.sum

FROM ${RUNTIME}
ARG PORT=8000
# COPY before WORKDIR, so /app itself is created owned by the runtime user.
COPY --from=build --chown=65532:65532 /out/app/ /app/
WORKDIR /app
COPY --from=build /out/agent /usr/local/bin/agent
# A non-root user with a writable home: sql-agent seeds a SQLite file in its working directory and
# test-gen-agent's `go test` needs a cache.
ENV HOME=/tmp GOCACHE=/tmp/go-cache GOPATH=/tmp/go HTTP_PORT=${PORT}
USER 65532:65532
EXPOSE ${PORT}
ENTRYPOINT ["/usr/local/bin/agent"]
