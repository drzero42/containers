FROM docker.io/library/node:26.15.0-alpine@sha256:86e5f875d14818ce8131f24a3e8936c20694140045b8f03b645e60534852424e AS test
WORKDIR /src
COPY server.mjs server.test.mjs ./
RUN node --test

FROM docker.io/library/node:26.15.0-alpine@sha256:86e5f875d14818ce8131f24a3e8936c20694140045b8f03b645e60534852424e

# No dependencies: the shim uses only Node's built-in http and fetch.
WORKDIR /app
# Copied from the test stage so BuildKit can't skip the tests.
COPY --from=test /src/server.mjs ./

# The base image's unprivileged "node" user (uid 1000).
USER 1000:1000
EXPOSE 8181
CMD ["node", "/app/server.mjs"]
