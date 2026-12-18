FROM docker.io/library/node:26.15.1-alpine@sha256:5f34ae846dc28d3666d2929d94301a3cf79ca946c36f467525ee869dfb171e33 AS test
WORKDIR /src
COPY server.mjs server.test.mjs ./
RUN node --test

FROM docker.io/library/node:26.15.1-alpine@sha256:5f34ae846dc28d3666d2929d94301a3cf79ca946c36f467525ee869dfb171e33

# No dependencies: the shim uses only Node's built-in http and fetch.
WORKDIR /app
# Copied from the test stage so BuildKit can't skip the tests.
COPY --from=test /src/server.mjs ./

# The base image's unprivileged "node" user (uid 1000).
USER 1000:1000
EXPOSE 8181
CMD ["node", "/app/server.mjs"]
