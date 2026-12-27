.PHONY: test test-go test-flutter analyze build-backend build-backend-linux build-apk build-windows docker-build

test: test-go test-flutter

test-go:
	cd backend && go test -race -v ./...

test-flutter:
	cd app && flutter analyze && flutter test

analyze:
	cd backend && go vet ./...
	cd app && flutter analyze

build-backend:
	cd backend && go build -trimpath -ldflags="-s -w" -o bin/ridhotasa-server.exe ./cmd/server

build-backend-linux:
	cd backend && CGO_ENABLED=0 GOOS=linux GOARCH=amd64 go build -trimpath -ldflags="-s -w" -o bin/ridhotasa-server-linux-amd64 ./cmd/server

build-apk:
	cd app && flutter build apk --release

build-windows:
	cd app && flutter build windows --release

docker-build:
	docker build -t ridhotasa-server:latest .
