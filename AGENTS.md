# Repository Guidelines

This homelab is a NixOS flake built with flake-parts and deployed with
`nixos-rebuild`. Keep host reproducibility and the modular service pattern
front of mind.

## Project Structure & Module Organization
- Top-level `machines/` holds the hosts (machines) and their layered config; `modules/` holds only service/software definitions. Never put host definitions under `modules/`.
- `flake.nix` wires inputs, imports the flake-parts modules, and defines `perSystem.checks` (`service-wiring`, `secret-store-paths`, `caddy-upstreams`, `profiles`, and `aarch64-linux`-only `miniflux-grafana-vm`).
- `machines/nixos/default.nix` auto-discovers every `<host>/configuration.nix`
  and exposes it as `flake.nixosConfigurations.<host>`. Adding a host needs no flake edit.
- `machines/nixos/_common/` holds config shared by all Linux hosts (users, SSH, nix daemon).
- Per-host config lives in `machines/nixos/<host>/`: `configuration.nix`
  (hardware/boot), `hardware-configuration.nix`, and `homelab.nix` (service selection).
- `machines/darwin/` is an independent nix-darwin sub-flake (not part of root CI).
- Services live in `modules/homelab/services/<service>/default.nix`, exposed under the
  `homelab.services.<service>` option namespace, and imported from
  `modules/homelab/services/default.nix`.
- Services are grouped into named profiles (`homelab.services.profiles`, e.g.
  `core`, `media`, `arr`). Hosts enable services in bulk via
  `homelab.services.enabledProfiles`; explicit `<service>.enable` overrides the profile.
- Shared homelab settings, GPU/MOTD modules, and the reverse proxy live in
  `modules/homelab/default.nix` and `modules/homelab/services/default.nix`.

## Build, Test, and Development Commands
- `nix develop` (or direnv) enters the dev shell with `just` and `nixos-rebuild`.
- `just fmt` / `nix fmt` runs treefmt (`nixfmt`, `deadnix`, `shellcheck`).
- `nix flake check --no-build` evaluates every Linux host and the `service-wiring`,
  `secret-store-paths`, `caddy-upstreams`, and `profiles` checks.
- `just check` runs `nix flake check`.
- `scripts/ci-local.sh` runs what CI runs: `nix flake check --no-build`, then
  builds the `treefmt` check.
- `just build <host>` builds a host closure locally without deploying.
- `just dry-run <host>` dry-activates on the target; `just deploy <host>` switches;
  `just boot <host>` switches on next boot.
- `nix build .#checks.aarch64-linux.miniflux-grafana-vm --print-build-logs` runs
  the manual `aarch64-linux` VM backup/restore check (see [docs/operability.md](docs/operability.md)).

## Coding Style & Naming Conventions
- Two-space indentation; format with `nix fmt` before committing.
- Follow the service module pattern in [docs/nixos.md#adding-a-service](docs/nixos.md#adding-a-service):
  start with `let service = "<name>"; cfg = config.homelab.services.${service}; in`,
  register `services.caddy.virtualHosts.<url>` with `${config.homelab.mkCaddyTls}`,
  define `homepage.{name,description,icon,category}` for user-facing services, and
  set `monitoredServices` when the systemd unit is not named after the service.
- Add new services to `imports` and one or more profiles in
  `modules/homelab/services/default.nix`.
- Evaluation fails (module assertions) when two enabled services share a URL or
  a local Caddy upstream, or the login banner names a unit that does not exist.
- Expose user-tunable settings via `lib.mkOption` with sensible defaults.
- Secret settings must be runtime file paths typed `lib.types.externalPath`, never
  values or Nix store paths; see [docs/nixos.md#secrets](docs/nixos.md#secrets).
- Section banners use `# ===`/`# ---`; keep `options` above `config`.

## Testing Guidelines
- Run `just fmt`, `nix flake check --no-build`, and `scripts/ci-local.sh` before
  every review; `scripts/ci-local.sh` builds the `treefmt` check, so any
  unformatted file fails CI.
- For `aarch64-linux` backup/restore changes, run
  `nix build .#checks.aarch64-linux.miniflux-grafana-vm --print-build-logs`.
- For behavioural changes, run `just dry-run <host>` and note the result in the PR.
- New services: confirm the Caddy vhost and (if applicable) the Homepage entry appear.

## Commit & Pull Request Guidelines
- Short, lower-case imperative commit summaries (e.g. `add vaultwarden service`).
- PRs should explain motivation, list affected hosts/services, and call out any
  required secrets, DNS, or `/etc/hosts` entries.
