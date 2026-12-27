# syntax=docker/dockerfile:1

FROM golang:1.27-alpine AS builder

WORKDIR /src

COPY backend/go.mod backend/go.sum ./backend/
RUN cd backend && go mod download

COPY backend/ ./backend/
COPY contracts/ ./contracts/

RUN cd backend && CGO_ENABLED=0 GOOS=linux GOARCH=amd64 \
    go build -trimpath -ldflags="-s -w" -o /out/ridhotasa-server ./cmd/server

FROM alpine:3.21

RUN apk add --no-cache ca-certificates tzdata && \
    adduser -D -H -u 10001 ridhotasa && \
    mkdir -p /data/media /data/releases && \
    chown -R ridhotasa:ridhotasa /data

WORKDIR /app
COPY --from=builder /out/ridhotasa-server /app/ridhotasa-server

USER ridhotasa

ENV HTTP_ADDR=:8080 \
    DATA_DIR=/data \
    TURN_ENABLED=true \
    TURN_PORT=3478 \
    TURN_RELAY_MIN_PORT=49152 \
    TURN_RELAY_MAX_PORT=49252

EXPOSE 8080/tcp
EXPOSE 3478/udp
EXPOSE 3478/tcp
EXPOSE 49152-49252/udp

VOLUME ["/data"]

ENTRYPOINT ["/app/ridhotasa-server"]
