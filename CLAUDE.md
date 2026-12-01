# CLAUDE.md

Guidance for Claude Code (claude.ai/code) when working in this repository.

## Architecture Overview

A NixOS homelab built with **flake-parts** and deployed with **nixos-rebuild**.
Modelled on [notthebee/nix-config](https://git.notthebe.ee/notthebee/nix-config).

### Core components
- **machines/** holds hosts and their layered config; **modules/** holds only service/software definitions.
- **flake.nix**: inputs (`nixpkgs`, `flake-parts`, `treefmt-nix`) and the flake-parts entrypoint.
- **machines/nixos/default.nix**: auto-discovers each `<host>/configuration.nix`
  and produces `flake.nixosConfigurations.<host>`. No flake edit is needed to add a host.
- **machines/nixos/_common/**: baseline shared by all hosts (users, SSH, nix settings).
- **modules/homelab/**: the `homelab.*` option namespace and shared infrastructure.
- **modules/homelab/services/**: one module per service, each under `homelab.services.<name>`.

### The homelab namespace
- `homelab.enable`, `homelab.baseDomain`, `homelab.timeZone`, `homelab.user/group`, `homelab.mounts.*`
- `homelab.services.enable`: master switch that turns on Caddy + podman.
- `homelab.services.profiles`: named service bundles (`core`, `ai`, `media`,
  `arr`, `downloads`, `productivity`, `git`, `comms`, `analytics`, `smarthome`,
  `net`). Extend or override the attrset to add your own.
- `homelab.services.enabledProfiles`: profiles to enable on a host. Every service
  in those profiles turns on automatically (via `mkDefault`), so an explicit
  `<name>.enable` still wins.
- `homelab.services.<name>.enable`: per-service override.
- `homelab.services.<name>.monitoredServices` (optional): the systemd units the
  login banner checks, when the unit is not named after the service.
- Module assertions fail evaluation if two enabled services share a URL or a
  local Caddy upstream, or the banner names a unit that is not defined.
- `homelab.reverseProxy.acme.*`: opt-in Let's Encrypt via Cloudflare DNS. Off by
  default -> Caddy uses `tls internal` (LAN-friendly).
- `homelab.mkCaddyTls`: read-only helper string that services inject into their
  Caddy `extraConfig` to apply the correct TLS directive.

### Service module pattern
```nix
let service = "<name>"; cfg = config.homelab.services.${service}; homelab = config.homelab; in
{
  options.homelab.services.${service} = {
    enable = lib.mkEnableOption "Enable ${service}";
    url = lib.mkOption { type = lib.types.str; default = "<name>.${homelab.baseDomain}"; };
    homepage.{name,description,icon,category} = ...;   # dashboard metadata
  };
  config = lib.mkIf cfg.enable {
    services.<name>.enable = true;
    services.caddy.virtualHosts."${cfg.url}".extraConfig = ''
      ${homelab.mkCaddyTls}
      reverse_proxy http://127.0.0.1:<port>
    '';
  };
}
```

## Development Commands

```bash
nix develop            # dev shell (just, nixos-rebuild)
just check             # nix flake check - evaluate all hosts + service-wiring
just fmt               # treefmt: nixfmt + deadnix + shellcheck
just build <host>      # build a host closure locally
just dry-run <host>    # dry-activate on the target host
just deploy <host>     # build on target + switch
```

## Adding things

### A new host
1. Copy an existing dir under `machines/nixos/` (e.g. `alison`).
2. Replace `hardware-configuration.nix` with `nixos-generate-config` output.
3. Edit `<host>/homelab.nix` for `baseDomain` and enabled services.
It is picked up automatically - no flake edit.

### A new service
1. Create `modules/homelab/services/<name>/default.nix` using the pattern above.
2. Add it to the `imports` list in `modules/homelab/services/default.nix` and
   to a profile in `homelab.services.profiles`.
3. Enable that profile (or the service) from a host's `homelab.nix`.

## Checks
- Pull requests run `scripts/ci-local.sh`: `nix flake check --no-build`
  (evaluates both hosts and the `service-wiring` check), then builds the
  treefmt check, which fails on any unformatted file. Run `just fmt` first.
- `miniflux-grafana-vm` (aarch64-linux only) is the VM restore test; build it by hand.

## Notes
- Prefer real upstream NixOS `services.*` modules; wrap them in the `homelab.services.<name>` namespace.
- Container-based services use podman (`virtualisation.oci-containers.backend = "podman"`).
- Secret settings are runtime file paths (defaults under `/run/secrets`), never
  values or Nix store files. A service registers each secret setting in
  `homelab.secretFiles`, and an assertion rejects any that points into the store.
  The file list lives in docs/nixos.md#secrets.
```
