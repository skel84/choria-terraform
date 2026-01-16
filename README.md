# Choria on Hetzner (OpenTofu)

This directory provisions a small Choria fleet on Hetzner Cloud using OpenTofu:

- 1 management VM running the Choria broker (embedded NATS), AAA service, and Provisioner.
- 2 managed VMs running Choria server containers.
- Podman + quadlets for container lifecycle.
- Cloud-init bootstrap with logs in `/var/log/choria-bootstrap.log`.

## Prereqs

- OpenTofu installed locally (`tofu`).
- `podman` or `docker` on your workstation (only for generating credentials).
- Go toolchain (only for building the AAA login helper).
- `terraform/.env` contains `HCLOUD_TOKEN`.

## Quick start

```sh
cd terraform
set -a; source .env; set +a

./scripts/generate-creds.sh

tofu init
tofu apply
```

## What gets generated locally

`./scripts/generate-creds.sh` writes credentials under `terraform/generated/credentials/`.
Those files are then injected into the VMs via cloud-init. Treat them as secrets.

If you want to regenerate:

```sh
./scripts/generate-creds.sh --force
```

## Debugging the bootstrap

On the management VM:

```sh
sudo tail -f /var/log/choria-bootstrap.log
sudo journalctl -u choria-broker -u choria-aaa -u choria-provisioner --no-pager
sudo podman ps
```

On a managed server VM:

```sh
sudo tail -f /var/log/choria-bootstrap.log
sudo journalctl -u choria-server --no-pager
sudo podman ps
```

Cloud-init logs are also available at `/var/log/cloud-init-output.log`.

## AAA login without TTY

`choria login` still expects a TTY. This repo includes a self-contained helper
in `terraform/tools` and a script that runs the workflow on the management VM.

```sh
./scripts/mgmt-login.sh
```

This builds the helper, copies it to the management VM, installs
`/usr/local/bin/choria-mgmt-login.sh`, and runs `choria ping`.

Optional overrides:

```sh
./scripts/mgmt-login.sh --host <mgmt-public-ip>
CHORIA_USER=admin CHORIA_PASS=secret ./scripts/mgmt-login.sh
CHORIA_AAA_URL=https://aaa.choria.local:8080/choria/v1/login ./scripts/mgmt-login.sh
SSH_KEY=./generated/ssh/id_ed25519 ./scripts/mgmt-login.sh
```

The helper source and Makefile live in `terraform/tools`.
If you want a systemd unit, copy `terraform/templates/choria-mgmt-login.service`
to `/etc/systemd/system/` on the management VM and enable it manually.

You can also run a Choria client container from your workstation and point it at the broker:

```sh
podman run --rm -it \
  --add-host=broker.choria.local:<mgmt-private-ip> \
  --add-host=aaa.choria.local:<mgmt-private-ip> \
  -v /tmp/choria-client:/home/choria/.config/choria \
  registry.choria.io/choria-nightly/choria:nightly choria ping
```

Replace `<mgmt-private-ip>` with the management node private IP from the outputs.

## CCM hoist test workflow (object store)

This is the exact flow used to get CCM hoist working end-to-end with a manifest
bundle stored in the Choria broker object store:

```sh
cd terraform
set -a; source .env; set +a

./scripts/generate-creds.sh
tofu init
tofu apply

# Set up the Choria client config on the management VM.
./scripts/mgmt-login.sh
```

If you want a single end-to-end run, use:

```sh
./scripts/ccm-hoist-e2e.sh
```

It builds `ccm` + the `choria` CLI, uploads the bundle + data to the broker
object store, configures the CCM agent on both servers, and confirms the hoist
data tag.

Then follow the detailed CCM hoist steps in `ccm-hoist/README.md` to:

- Build/install `ccm` on the managed servers.
- Create the broker object store and upload `ccm-hoist.tgz`.
- Configure and start the CCM agent.
- Create the `HOIST` KV bucket and update container tags.

## Gotchas

- Hetzner Cloud `user_data` is limited to 32KB. If you see
  `Length must be between 0 and 32768`, trim `cloud-init` content
  (for example, avoid embedding the persistent client container or login
  helper).
- `systemctl enable` can fail for quadlet-generated units with
  `transient or generated`. If this happens, start the server manually:
  `systemctl start choria-server.service` on each managed node.
- The management VM no longer runs a persistent `choria-client.service`
  by default. Use `./scripts/mgmt-login.sh` when you need a CLI config.

## Notes

- CCM hoist tests require the host Podman socket mounted into the server container and `podman.socket` enabled (see `terraform/templates/quadlet-server.container.tftpl`).
- If you do not use Podman locally, swap `podman` for `docker` in the examples.
- If `aaa.choria.local` does not resolve on your workstation, add it to `/etc/hosts` or use the management VM public IP with `-insecure`.
- Hostname resolution is handled via `/etc/hosts` entries on each VM.
- The provisioning token (`provisioning.jwt`) is shared across servers for simplicity.
- Defaults (names, sizes, images) are in `variables.tf` and can be overridden with `-var`.
