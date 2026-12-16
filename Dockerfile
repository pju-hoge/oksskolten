FROM node:22.23.4-bookworm-slim@sha256:4b150b48b4116e2a22f2c39cc27025fbf4f153e2078fd3b14d159fdb5c7279da AS base

ENV TZ=UTC
RUN apt-get update -qq && apt-get install -y -qq ca-certificates curl tzdata \
 && rm -rf /var/lib/apt/lists/*

FROM base AS deps

WORKDIR /app
COPY package.json package-lock.json* ./
RUN npm ci

FROM deps AS dev

WORKDIR /app

FROM deps AS build

COPY . .
RUN npm run build && npx tsc -p server/tsconfig.build.json

FROM base AS runtime

ARG GIT_COMMIT=unknown
ARG GIT_TAG=unknown
ARG BUILD_DATE=unknown
ENV GIT_COMMIT=${GIT_COMMIT}
ENV GIT_TAG=${GIT_TAG}
ENV BUILD_DATE=${BUILD_DATE}

WORKDIR /app
COPY package.json package-lock.json* ./
# 2026-10-16 エルちゃん: AUTH_DISABLED=1 は NODE_ENV=development を要求し、その分岐で
#   pino-pretty（devDependency）を transport に使う。--omit=dev だと transport target を
#   解決できず "unable to determine transport target for pino-pretty" で即死するため、
#   runtime でも dev 依存を残す。⚠️--no-package-lock を付けると npm が edgesOut エラーで落ちる。
RUN npm ci
COPY --from=build /app/dist ./dist
COPY --from=build /app/dist-server ./dist-server
COPY migrations ./migrations

RUN addgroup --system app && adduser --system --ingroup app app \
 && mkdir -p /app/data && chown app:app /app/data
USER app

EXPOSE 3000
HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
  CMD curl -f http://localhost:3000/api/health || exit 1
CMD ["node", "--dns-result-order=ipv4first", "dist-server/server/index.js"]
