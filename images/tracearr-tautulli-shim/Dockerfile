FROM docker.io/library/node:26.14.0-alpine@sha256:0b8e30cad39525bc7475b098af04fae90f37a981945a51bc129288087ec9129f AS test
WORKDIR /src
COPY server.mjs server.test.mjs ./
RUN node --test

FROM docker.io/library/node:26.14.0-alpine@sha256:0b8e30cad39525bc7475b098af04fae90f37a981945a51bc129288087ec9129f

# No dependencies: the shim uses only Node's built-in http and fetch.
WORKDIR /app
# Copied from the test stage so BuildKit can't skip the tests.
COPY --from=test /src/server.mjs ./

# The base image's unprivileged "node" user (uid 1000).
USER 1000:1000
EXPOSE 8181
CMD ["node", "/app/server.mjs"]
