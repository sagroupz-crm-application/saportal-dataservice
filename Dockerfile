# Standalone build for this microservice.
#   docker build -t saportal-dataservice .
#   docker run -p 8000:8000 --env-file .env saportal-dataservice
FROM golang:1.26-alpine AS build
WORKDIR /src
COPY go.mod go.sum ./
RUN go mod download
COPY . .
RUN CGO_ENABLED=0 go build -trimpath -ldflags="-s -w" -o /bin/service .

FROM alpine:3.20
RUN adduser -D -u 10001 app && apk add --no-cache ca-certificates tzdata
USER app
COPY --from=build /bin/service /service
EXPOSE 8000
ENTRYPOINT ["/service"]
