FROM ghcr.io/pnpm/pnpm:12.28.0-alpine AS pnpm

FROM node:26-alpine AS base

ENV PNPM_HOME="/pnpm"
ENV PATH="$PNPM_HOME/bin:$PATH"

COPY --from=pnpm /opt/pnpm /opt/pnpm
RUN ln -s /opt/pnpm/pnpm /usr/local/bin/pnpm

WORKDIR /app

COPY pnpm-lock.yaml ./
COPY pnpm-workspace.yaml ./
COPY package.json ./

RUN --mount=type=cache,id=pnpm,target=/pnpm/store pnpm fetch

FROM base AS builder

RUN --mount=type=cache,id=pnpm,target=/pnpm/store pnpm install --frozen-lockfile --offline

COPY tsconfig.json tsconfig.build.json ./
COPY src src

RUN pnpm run build

FROM base AS prod-deps

# pnpm fetch leaves every package, devDependencies included, in node_modules/.pnpm, so it is removed first.
RUN --mount=type=cache,id=pnpm,target=/pnpm/store rm -rf node_modules && pnpm install --frozen-lockfile --offline --prod

FROM zenika/alpine-chrome:with-puppeteer-xvfb AS runner

# hadolint ignore=DL3002
USER root

# hadolint ignore=DL3018,DL3016
RUN apk upgrade --no-cache --available && \
  apk update && \
  apk add --update --no-cache tzdata x11vnc && \
  cp /usr/share/zoneinfo/Asia/Tokyo /etc/localtime && \
  echo "Asia/Tokyo" > /etc/timezone && \
  apk del tzdata && \
  apk add --no-cache supervisor bash

WORKDIR /opt
RUN git clone https://github.com/novnc/noVNC.git /opt/noVNC && \
  git clone https://github.com/novnc/websockify.git /opt/noVNC/utils/websockify

WORKDIR /app

COPY --from=base /usr/local/bin/node /usr/local/bin/node
COPY --from=prod-deps /app/package.json ./
COPY --from=prod-deps /app/node_modules ./node_modules
COPY --from=builder /app/dist ./dist

COPY entrypoint.sh /
RUN chmod +x /entrypoint.sh

COPY supervisord.conf /etc/supervisor/conf.d/supervisord.conf

ENV TZ=Asia/Tokyo
ENV NODE_ENV=production
ENV CONFIG_PATH=/data/config.json
ENV CHROMIUM_PATH=/usr/bin/chromium-browser
ENV VNC_SCREEN_SIZE=1024x768
ENV DISPLAY=:1

ENTRYPOINT ["/entrypoint.sh"]
CMD ["/usr/bin/supervisord", "-c", "/etc/supervisor/conf.d/supervisord.conf"]
