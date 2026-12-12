# Desde imagenes/worker-sincronizacion-programada:
#   docker build -t cron-ticker .
#   docker run --rm cron-ticker

# Dependencias de desarrollo
FROM node:22-alpine AS deps
WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci


# Build y Tests
FROM node:22-alpine AS builder
WORKDIR /app
COPY --from=deps /app/node_modules ./node_modules
COPY . .
RUN npm run test


# Dependencias de Producción
FROM node:22-alpine AS prod-deps
WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci --omit=dev


# Ejecutar la APP
FROM node:22-alpine AS runner
ENV NODE_ENV=production
WORKDIR /app
COPY --from=prod-deps /app/node_modules ./node_modules
# Dependencia explícita de 'builder': obliga a BuildKit a ejecutar los tests
COPY --from=builder /app/package.json ./
COPY app.js ./
COPY task/ ./task
USER node
CMD [ "node", "app.js" ]
