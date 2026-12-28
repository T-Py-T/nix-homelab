# CLAUDE.md

Guidance for Claude Code (claude.ai/code) when working in this repository.

## Architecture Overview

A NixOS homelab built with **flake-parts** and deployed with **nixos-rebuild**.
Modelled on [notthebee/nix-config](https://git.notthebe.ee/notthebee/nix-config).

### Core components
- **machines/** holds hosts and their layered config; **modules/** holds only service/software definitions.
- **flake.nix**: inputs (`nixpkgs`, `flake-parts`, `treefmt-nix`), the flake-parts entrypoint, and `perSystem.checks` (`service-wiring`, `secret-store-paths`, `caddy-upstreams`, `profiles`, and `aarch64-linux`-only `miniflux-grafana-vm`).
- **machines/nixos/default.nix**: auto-discovers each `<host>/configuration.nix`
  and produces `flake.nixosConfigurations.<host>`. No flake edit is needed to add a host.
- **machines/nixos/_common/**: baseline shared by all Linux hosts (users, SSH, nix settings).
- **machines/darwin/**: independent nix-darwin sub-flake (not part of root CI).
- **modules/homelab/**: the `homelab.*` option namespace, shared infrastructure, `gpu/`, and `motd/`.
- **modules/homelab/services/<service>/default.nix**: one module per service, each under `homelab.services.<service>`, imported from `modules/homelab/services/default.nix`.

### The homelab namespace
- `homelab.enable`, `homelab.baseDomain`, `homelab.timeZone`, `homelab.user/group`, `homelab.mounts.*`, `homelab.gpu.enable`
- `homelab.services.enable`: master switch that turns on Caddy + podman.
- `homelab.services.profiles`: named service bundles (`core`, `ai`, `media`,
  `arr`, `downloads`, `productivity`, `git`, `comms`, `analytics`, `smarthome`,
  `net`). Extend or override the attrset to add your own.
- `homelab.services.enabledProfiles`: profiles to enable on a host. Every service
  in those profiles turns on automatically (via `mkDefault`), so an explicit
  `<service>.enable` still wins.
- `homelab.services.<service>.enable`: per-service override.
- `homelab.services.<service>.monitoredServices` (optional): the systemd units the
  login banner checks, when the unit is not named after the service.
- Module assertions fail evaluation if two enabled services share a URL or a
  local Caddy upstream, or the banner names a unit that is not defined.
- `homelab.reverseProxy.acme.*`: opt-in Let's Encrypt via Cloudflare DNS. Off by
  default -> Caddy uses `tls internal` (LAN-friendly).
- `homelab.mkCaddyTls`: read-only helper string that services inject into their
  Caddy `extraConfig` to apply the correct TLS directive.

## Development Commands

```bash
nix develop                  # dev shell (just, nixos-rebuild)
just fmt                     # treefmt: nixfmt + deadnix + shellcheck
nix flake check --no-build   # evaluate every Linux host + eval checks
scripts/ci-local.sh          # what CI runs: flake check --no-build + treefmt build
just check                   # nix flake check
just build <host>            # build a host closure locally
just dry-run <host>          # dry-activate on the target host
just deploy <host>           # build on target + switch
just boot <host>             # apply on next boot
```

## Adding hosts and services

- **New host**: see [docs/nixos.md#add-another-box](docs/nixos.md#add-another-box) (auto-discovered under `machines/nixos/<host>/configuration.nix`; add non-`x86_64-linux` hosts to `systemArchMap` in `machines/nixos/default.nix`).
- **New service**: see [docs/nixos.md#adding-a-service](docs/nixos.md#adding-a-service) for the module template, Caddy vhost, Homepage metadata, `monitoredServices`, and secret path conventions; register the module in `modules/homelab/services/default.nix`.

## Checks
- Pull requests run `scripts/ci-local.sh`: `nix flake check --no-build`
  (evaluates every Linux host and the `service-wiring`, `secret-store-paths`,
  `caddy-upstreams`, and `profiles` checks defined in `flake.nix`), then builds
  the `treefmt` check, which fails on any unformatted file. Run `just fmt` first.
- `miniflux-grafana-vm` (`aarch64-linux` only, defined in `flake.nix`) is the
  manual VM backup/restore test:
  `nix build .#checks.aarch64-linux.miniflux-grafana-vm --print-build-logs`
  (see [docs/operability.md](docs/operability.md)).

## Notes
- Prefer real upstream NixOS `services.*` modules; wrap them in the `homelab.services.<service>` namespace.
- Container-based services use podman (`virtualisation.oci-containers.backend = "podman"`).
- Secret settings are runtime file paths (defaults under `/run/secrets`), never
  values or Nix store files. Type them `lib.types.externalPath` so evaluation
  rejects a store path. The file list lives in [docs/nixos.md#secrets](docs/nixos.md#secrets).
