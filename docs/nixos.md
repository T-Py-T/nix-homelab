# Running the homelab on NixOS

The homelab hosts run NixOS. Each machine is a flake output, and services are
chosen per host by profile. This guide covers installing a box,
deploying changes, extending the fleet, and the day-to-day options.

## Service selection (profiles)

Services are chosen per host by **profile** - a named bundle of services defined
centrally in `modules/homelab/services/default.nix` (`homelab.services.profiles`).
A host lists the profiles it should run; every service in those profiles turns on
automatically.

Built-in profiles include `core` (monitoring + dashboard), `ai` (Ollama + Open
WebUI), `media`, `arr`, `downloads`, `productivity`, `git`, `comms`, `analytics`,
`smarthome`, and `net`. Edit or extend `homelab.services.profiles` to define your
own - there is no fixed set.

A host's `homelab.nix`:

```nix
homelab = {
  enable = true;
  baseDomain = "home.lan";
  services = {
    enable = true;
    enabledProfiles = [ "core" "media" "arr" ];  # the bundles this host runs

    # Per-service overrides always win over the profile default:
    #   jellyfin.enable = false;                  # pull one service out
    #   sonarr.enable = true;                      # pull one in
    prometheus.scrapeTargets = [ /* ... */ ];      # or just pass settings
  };
};
```

Unknown profile names or services fail evaluation with a clear error. To split
the fleet, give each host the profiles it should run - no module changes needed.

Every enabled service registers a [Caddy](https://caddyserver.com) virtual host
at `<service>.<baseDomain>` and appears on the Homepage dashboard, grouped by
category. New hosts are discovered automatically: any directory under
`machines/nixos/` with a `configuration.nix` becomes
`flake.nixosConfigurations.<dirname>`, and its hostname is the directory name.

## Set up the first box

You need a machine that can run NixOS (bare metal or a VM) and a workstation to
drive deploys from. NixOS is installed once by hand; every change after that is
a one-line `just deploy`.

### 1. Prepare your workstation

Install Nix (the [Determinate Systems installer](https://determinate.systems)
is recommended), then clone the repo and enter the dev shell (it provides `just`
and `nixos-rebuild`; [direnv](https://direnv.net) loads it automatically via the
bundled `.envrc`):

```sh
git clone https://github.com/T-Py-T/nix-homelab
cd nix-homelab
nix develop            # or: direnv allow
```

### 2. Point the repo at your machine

The repo ships a ready example host, `alison`. Use it directly for your first
box, or copy it to a new name (`cp -r machines/nixos/alison machines/nixos/<host>`
- the directory name becomes the hostname). Then, in that host directory:

- **`hardware-configuration.nix`** - replace the placeholder with the real thing.
  Boot the target from the NixOS installer, partition and mount the disk at
  `/mnt`, then run `nixos-generate-config --root /mnt` and copy the generated
  `/mnt/etc/nixos/hardware-configuration.nix` into the host directory.
- **`configuration.nix`** - set the bootloader for your hardware. The example
  uses BIOS/GRUB on `/dev/vda`; for a modern UEFI machine use systemd-boot:

  ```nix
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;
  ```

- **`homelab.nix`** - set `baseDomain`, `timeZone`, and `enabledProfiles`.

Finally add your SSH public key so you can log in and deploy. Edit
`machines/nixos/_common/default.nix` and replace the placeholder key on
`users.users.admin.openssh.authorizedKeys.keys` with your own. Commit the changes.

### 3. Install NixOS on the target

From the NixOS installer (disk mounted at `/mnt`, config committed and pushed),
install the whole flake config:

```sh
nixos-install --flake github:T-Py-T/nix-homelab#<host>
```

(Or clone the repo onto the installer and use `nixos-install --flake .#<host>`
if you would rather not push a half-configured tree.) Set a root password when
prompted, then `reboot`.

### 4. Make the host reachable, then deploy updates

The `admin` user has passwordless sudo and key-only SSH. Add an entry to your
workstation's `~/.ssh/config` so the host name resolves and connects as `admin`
with your key:

```
Host <host>
  HostName 192.168.1.50      # the box's IP or DNS name
  User admin
  IdentityFile ~/.ssh/id_ed25519
```

Confirm it evaluates, then apply every future change with a single command:

```sh
just check                  # nix flake check - evaluate all hosts
just dry-run <host>          # preview the activation (no changes)
just deploy <host>           # build on the target and switch
```

### 5. Reach the services

With no public domain, Caddy issues its own internal TLS certificates and the
service hostnames are not in DNS. On each client, point the names at the box
(e.g. in `/etc/hosts`) and trust Caddy's local CA:

```
192.168.1.50  home.lan grafana.home.lan git.home.lan photos.home.lan  # ...etc
```

Then open `https://home.lan` for the Homepage dashboard. To use real Let's
Encrypt certificates instead, see [TLS](#tls) below.

## Add another box

Once the first box is running, each additional machine is the same pattern with
a different profile selection - that is how load is spread across the fleet:

1. `cp -r machines/nixos/<existing> machines/nixos/<newhost>`.
2. Replace its `hardware-configuration.nix` (`nixos-generate-config` on the new
   machine) and set the bootloader in `configuration.nix`.
3. If it is a different CPU architecture, add it to `systemArchMap` in
   `machines/nixos/default.nix` (e.g. `<newhost> = "aarch64-linux";`).
4. In its `homelab.nix`, set `enabledProfiles` to just the profiles this box
   should run (a GPU node might take `[ "core" "ai" ]`; a NAS `[ "media" "arr"
   "downloads" ]`). Your key is already in `_common`, so no key edit.
5. Add an `~/.ssh/config` entry, then `nixos-install --flake ...#<newhost>` on
   the target and `just deploy <newhost>` from then on.

## GPU / AI model serving

The `ai` profile serves LLMs locally: **Ollama** (model backend, API at
`ollama.<baseDomain>`) and **Open WebUI** (chat UI at `chat.<baseDomain>`).
Matrix defaults to the same `chat.<baseDomain>`, so a host running both must set
one of their `url` options to another name. On a
host with an NVIDIA GPU, enable `homelab.gpu` and Ollama automatically builds
against CUDA:

```nix
homelab = {
  enable = true;
  gpu.enable = true;                    # NVIDIA driver + CUDA + container toolkit
  services = {
    enable = true;
    enabledProfiles = [ "core" "ai" ];
    # ollama.loadModels = [ "llama3.2" ];   # optional: pull models on first boot
  };
};
```

`homelab.gpu` wires the NVIDIA driver, CUDA userspace, and the container toolkit
(CDI) - the same enablement a Kubernetes GPU worker builds on. Without a GPU the
`ai` profile still works (Ollama falls back to the CPU build).

The example GPU node is `grace` (a DGX Spark, aarch64). For a Mac Studio serving
models on Metal, see the `ada` host in [macos.md](./macos.md).

## TLS

By default Caddy issues its own **internal** certificates (`tls internal`),
ideal for a LAN with no public domain. To use real Let's Encrypt certificates
via the Cloudflare DNS-01 challenge:

```nix
homelab.reverseProxy.acme = {
  enable = true;
  email = "you@example.com";
  dnsCredentialsFile = "/run/secrets/cloudflare-dns"; # CF_DNS_API_TOKEN=...
};
```

## Commands

All recipes live in the `justfile` (run `just` to list them):

| Command | Description |
|---|---|
| `just check` | Evaluate the whole flake (`nix flake check`) |
| `just fmt` | Format the tree (nixfmt + deadnix + shellcheck) |
| `just build <host>` | Build a host's system closure locally |
| `just dry-run <host>` | Dry-activate on the target (no changes) |
| `just deploy <host>` | Build on the target and switch |
| `just boot <host>` | Apply on next boot |

`deploy`/`dry-run`/`boot` use `nixos-rebuild --target-host <host>`, so `<host>`
must be reachable over SSH as a user with passwordless sudo (see the SSH config
entry above). Recipes that build locally (`build`, `dry-run`) cannot run on a
macOS workstation - see [macos.md](./macos.md).

## Adding a service

Create `modules/homelab/services/<name>/default.nix` following the existing
modules, then add it to the `imports` list in
`modules/homelab/services/default.nix`. The pattern:

```nix
{ config, lib, ... }:
let
  service = "myservice";
  cfg = config.homelab.services.${service};
  homelab = config.homelab;
in
{
  options.homelab.services.${service} = {
    enable = lib.mkEnableOption "Enable ${service}";
    url = lib.mkOption {
      type = lib.types.str;
      default = "myservice.${homelab.baseDomain}";
    };
    # homepage.{name,description,icon,category} make it appear on the dashboard
    homepage.name = lib.mkOption { type = lib.types.str; default = "My Service"; };
    homepage.description = lib.mkOption { type = lib.types.str; default = "..."; };
    homepage.icon = lib.mkOption { type = lib.types.str; default = "myservice.svg"; };
    homepage.category = lib.mkOption { type = lib.types.str; default = "Services"; };
  };

  config = lib.mkIf cfg.enable {
    services.myservice.enable = true;
    services.caddy.virtualHosts."${cfg.url}".extraConfig = ''
      ${homelab.mkCaddyTls}
      reverse_proxy http://127.0.0.1:1234
    '';
  };
}
```

Evaluation checks three things about every host, and fails with a message
naming what to change:

- no two enabled services share a `url`;
- no two Caddy sites `reverse_proxy` to the same local address, so pick a port
  no other service uses;
- every unit the login banner checks exists. The banner checks a unit named
  after the service; if the real systemd unit differs (a container runs as
  `podman-<name>`, for example), declare it with a `monitoredServices` option
  defaulting to `[ "<unit>" ]`.

Homepage gets one section per `homepage.category` in use, so a new category
needs no dashboard change.

List the new service in a profile (`homelab.services.profiles`) or enable it
directly on a host to turn it on. Icons come from the
[dashboard-icons](https://github.com/homarr-labs/dashboard-icons) set that
Homepage bundles.

A service that needs a secret takes a file path option typed
`lib.types.externalPath` (wrapped in `nullOr` when optional), defaulting to
`/run/secrets/<name>` or to `null` with an assertion. That type rejects Nix
store paths and files kept in this repository:

```nix
passwordFile = lib.mkOption {
  type = lib.types.externalPath;
  default = "/run/secrets/myservice-password";
  description = "Runtime file holding only the myservice password.";
};
```

Add the file to the tables under [Secrets](#secrets).

## Secrets

Secret settings hold paths to runtime files on the host, never the values. No
secret setting defaults to a file in the Nix store, because any local user can
read the store. Every secret setting is typed `lib.types.externalPath`, so
evaluation fails with a type error naming the setting if one points into the
store, for example at a `pkgs.writeText` file or a file kept in this
repository.

The flake neither creates these files nor contains their values. Provision each
file an enabled service needs on the host before activation, with a secret
manager such as [agenix](https://github.com/ryantm/agenix), sops-nix, or
another out-of-band mechanism. A missing file does not fail evaluation; the
service fails when it starts.

systemd reads most of these files as root before the service starts, so they
can be root-only. Synapse and Grafana read theirs as their own service user;
those two files must be readable by `matrix-synapse` and `grafana`, or the
service stops at start.

These settings default to a path under `/run/secrets`; enabling the service is
enough, as long as the file exists:

| Setting | Default path | Contents |
| --- | --- | --- |
| `slskd.environmentFile` | `/run/secrets/slskd.env` | systemd `EnvironmentFile` with the Soulseek login `SLSKD_SLSK_USERNAME` and `SLSKD_SLSK_PASSWORD` (required), the web UI login `SLSKD_USERNAME` and `SLSKD_PASSWORD`, and optionally `SLSKD_JWT_KEY` |
| `plausible.secretKeybaseFile` | `/run/secrets/plausible-secret-keybase` | Secret key base of at least 64 bytes, e.g. from `openssl rand -base64 48`; Plausible starts with 32, but its session cookies need 64 |
| `radicale.passwordFile` | `/run/secrets/radicale.htpasswd` | htpasswd file, one `user:password` line per user, plain-text passwords |
| `matrix.registrationSecretFile` | `/run/secrets/matrix-registration-secret.yaml` | Synapse config with one line, `registration_shared_secret: "<secret>"`; read by the `matrix-synapse` user |
| `wireguard-netns.configFile` | `/run/secrets/wireguard-wg0.conf` | Plain `wg setconf` config (not wg-quick) with the private key and peer |
| `paperless.passwordFile` | `/run/secrets/paperless-admin-password` | Only the initial Paperless admin password |
| `forgejo-runner.atticTokenFile` | `/run/secrets/attic-token.env` | systemd `EnvironmentFile` with `ATTIC_SERVER_TOKEN_RS256_SECRET_BASE64` |

These settings have no default; when the service is enabled, evaluation
requires an explicit path:

| Setting | Path used by the example hosts | Contents |
| --- | --- | --- |
| `miniflux.adminCredentialsFile` | `/run/secrets/miniflux-admin.env` | systemd `EnvironmentFile` with `ADMIN_USERNAME` and `ADMIN_PASSWORD` |
| `grafana.secretKeyFile` | `/run/secrets/grafana-secret-key` | Grafana's `security.secret_key`; read by the `grafana` user |
| `forgejo-runner.tokenFile` | `/run/secrets/forgejo-runner-token` | Only the runner token (see below) |

These settings are optional and off by default:

| Setting | Contents |
| --- | --- |
| `microbin.passwordFile` | systemd `EnvironmentFile` with `MICROBIN_ADMIN_USERNAME`, `MICROBIN_ADMIN_PASSWORD` and `MICROBIN_UPLOADER_PASSWORD` |
| `navidrome.environmentFile` | systemd `EnvironmentFile` with `ND_*` settings such as `ND_LASTFM_APIKEY` |
| `homelab.reverseProxy.acme.dnsCredentialsFile` | systemd `EnvironmentFile` with `CF_DNS_API_TOKEN` |

All settings above except the last live under `homelab.services`. For example:

```nix
homelab.services = {
  miniflux.adminCredentialsFile = "/run/secrets/miniflux-admin.env";
  grafana.secretKeyFile = "/run/secrets/grafana-secret-key";
  forgejo-runner.uuid = "<runner UUID>";
  forgejo-runner.tokenFile = "/run/secrets/forgejo-runner-token";
  # Override a default path if your secret manager puts the file elsewhere:
  paperless.passwordFile = "/run/agenix/paperless-admin-password";
};
```

The Forgejo runner connects with a UUID and token pair created in Forgejo
(Site administration > Actions > Runners); the token file holds only the
token. A runner registered before the runner module change keeps both values
in `/var/lib/gitea-runner/default/.runner`.

The tracked `alison` configuration declares the three required paths and enables
every service with a default path, so deploying it needs all ten files. `grace`
needs only `/run/secrets/grafana-secret-key` for its `core` profile.

Nextcloud takes no admin password: NixOS no longer creates its admin account.
After the first activation, run `nextcloud-occ user:add <username>` and
`nextcloud-occ group:adduser admin <username>` on the host.

### Miniflux and Grafana VM check

Run the representative x86_64-linux service-startup check with:

```sh
nix build .#checks.x86_64-linux.miniflux-grafana-vm
```

The test creates synthetic test-only files in the VM closure, boots Miniflux
and Grafana, and probes their local health endpoints. It validates module
composition and service startup in that isolated VM. It does not exercise a
real host, secret manager, deployment, restore, or production credential.
