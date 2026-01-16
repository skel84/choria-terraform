# Choria Login Helper

Small helper to perform AAA login without an interactive TTY. It signs the
request using the client ed25519 seed and writes the JWT token to disk.

## Build

```sh
make
```

Optional Linux builds (useful for containers):

```sh
make linux-arm64
make linux-amd64
```
The OpenTofu workflow uses `make linux-amd64` and copies the binary to the
management VM.

## Usage

```sh
./choria-login-helper \
  -seed /home/choria/.config/choria/client.key \
  -token /home/choria/.config/choria/client.jwt \
  -user admin \
  -pass secret \
  -url https://aaa.choria.local:8080/choria/v1/login \
  -insecure
```

Notes:
- `-insecure` skips TLS verification (needed for the self-signed cert in
  this stack).
- The seed file is the hex-encoded ed25519 seed created by
  `choria jwt keys <path>`.
