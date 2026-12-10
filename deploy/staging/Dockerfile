FROM node@sha256:f3690d9da7fcdea20facb2f14f08cbd0f6e442164d8b4bae44f11e850597b48f
WORKDIR /app/apps/staging-api
COPY --chown=node:node apps/staging-api/package*.json ./
RUN --mount=type=secret,id=npm_ca \
    if [ -s /run/secrets/npm_ca ]; then export NODE_EXTRA_CA_CERTS=/run/secrets/npm_ca; fi; \
    npm ci --omit=dev --no-audit --no-fund --cache /tmp/npm-cache && rm -rf /tmp/npm-cache
COPY --chown=node:node apps/staging-api/src ./src
COPY --chown=node:node apps/staging-api/migrations ./migrations
COPY --chown=node:node contracts /app/contracts
COPY --chown=node:node console /app/console
ARG MASTERCHECK_WEB_BUILD=staging-web
ENV MASTERCHECK_BUNDLED_WEB_BUILD=${MASTERCHECK_WEB_BUILD}
COPY --chown=node:node apps/mobile/build/${MASTERCHECK_WEB_BUILD} /app/apps/mobile/build/runtime-web
USER node
CMD ["sh", "-c", "node src/migrate.mjs && exec node src/main.mjs"]
