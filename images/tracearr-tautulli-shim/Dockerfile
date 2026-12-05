FROM docker.io/library/node:26.14.0-alpine@sha256:454d0b047f8c94058fee4e5c4c05c6ff84eb61989321c334cbb6f343f295a9eb AS test
WORKDIR /src
COPY server.mjs server.test.mjs ./
RUN node --test

FROM docker.io/library/node:26.14.0-alpine@sha256:454d0b047f8c94058fee4e5c4c05c6ff84eb61989321c334cbb6f343f295a9eb

# No dependencies: the shim uses only Node's built-in http and fetch.
WORKDIR /app
# Copied from the test stage so BuildKit can't skip the tests.
COPY --from=test /src/server.mjs ./

# The base image's unprivileged "node" user (uid 1000).
USER 1000:1000
EXPOSE 8181
CMD ["node", "/app/server.mjs"]
