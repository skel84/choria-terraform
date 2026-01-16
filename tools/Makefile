BINARY := choria-login-helper

.PHONY: all clean linux-arm64 linux-amd64

all: $(BINARY)

$(BINARY): choria-login-helper.go
	go build -o $(BINARY) ./choria-login-helper.go

linux-arm64: choria-login-helper.go
	GOOS=linux GOARCH=arm64 go build -o $(BINARY)-linux-arm64 ./choria-login-helper.go

linux-amd64: choria-login-helper.go
	GOOS=linux GOARCH=amd64 go build -o $(BINARY)-linux-amd64 ./choria-login-helper.go

clean:
	rm -f $(BINARY) $(BINARY)-linux-arm64 $(BINARY)-linux-amd64
