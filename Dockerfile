# Al Ittefaq Rice Mill — backend image
# Build (from repo root; build context is backend/):
#   docker build -f Dockerfile -t al-ittefaq-backend backend
# Or simply:  docker compose up -d --build
#
# The backend has zero npm dependencies (Node 22 built-ins only),
# so there is no npm install step. Only the two runtime files are
# copied on purpose: nothing else from backend/ (tests, a local
# data.db, .env) can leak into the image. If the backend is ever
# split into extra .js modules, add them to the COPY line below.

FROM node:22-alpine

ENV NODE_ENV=production \
    PORT=8080 \
    DB_PATH=/data/data.db \
    TZ_NAME=Asia/Karachi

WORKDIR /app
COPY package.json server.js ./

# Data lives on a volume mounted at /data (see docker-compose.yml),
# so accounts and mill data survive container rebuilds and updates.
# Create it owned by the non-root "node" user: a fresh named volume
# inherits this ownership on first use.
RUN mkdir -p /data && chown -R node:node /app /data
VOLUME ["/data"]

USER node
EXPOSE 8080

HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
    CMD wget -qO- http://127.0.0.1:8080/api/health || exit 1

CMD ["node", "server.js"]
