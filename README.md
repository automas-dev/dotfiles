# Dotfiles

My linux configuration files + some helpful scripts.

## Usage

While this repo can be cloned anywhere, some features depend on it being
`~/dotfiles`.

```sh
git clone https://github.com/automas-dev/dotfiles.git
cd dotfiles
./post-clone.sh
```

### Set up a machine

Each machine is a host in [inventory.yaml](inventory.yaml), named by its short
hostname, with its own settings in `host_vars/<host>/main.yaml`.

```sh
./setup                 # set up this machine
./setup tom-lan         # set up the server over SSH from a desktop
./setup --roles         # list the roles that would run on this machine
./setup --check --diff  # any ansible-playbook options go last
./setup -K              # ask for the sudo password (machine has no vault yet)
./setup --tags update   # update apt/pacman packages, flatpaks and snaps
```

Two steps never run unless their tag is given, and then only that step
runs: `./setup tom-lan --tags init_restic` creates the restic repository
(backup/server), and `./setup tom-lan --tags raid_mount` adds the RAID array
to mdadm.conf and fstab (server/raid).

Add `--skip-tags user_config` to install packages without touching user
configuration such as `~/.bashrc`.

### Choosing roles

Each group lists the roles its machines get:

- `group_vars/desktops/main.yaml`: `roles_desktop`
- `group_vars/servers/main.yaml`: `roles_server`
- `group_vars/arch/main.yaml`: `roles_arch`, added for Arch machines

A machine adds roles with `roles_extra` and drops them with `roles_skip` in
its `host_vars/<host>/main.yaml`:

```yaml
roles_extra:
  - backup/client
roles_skip:
  - packages/node
```

Roles that can destroy data or lock you out (backups, RAID, SSH lockdown) are
never in a group list. A machine only gets them through its own
`roles_extra`. [ROLES.md](ROLES.md) marks them as destructive.

### Server users

The server's users are listed in `server_users` in its host vars. Each entry
names a user and can add a comment, groups, a shell, folders it owns and
scripts to copy into its home folder. See `server/users` in
[ROLES.md](ROLES.md). Users removed from the list are not deleted.

### Backups

Desktops with `backup/client` back up their home folder to the server with
restic every day. The server only accepts the desktop's SSH key once it is
listed:

1. Run `./setup` on the desktop. If the server doesn't accept its key yet, the
   run ends with a message saying so.
2. Add the desktop's `~/.ssh/id_rsa.pub` to `backup_server_client_keys` in
   `host_vars/tom-lan/main.yaml`.
3. Run `./setup tom-lan`.

The backup script `~/.local/bin/backup` has the server, user and repository
path written in as defaults. Each can be overridden with an environment
variable (`BACKUPS_HOST`, `BACKUPS_USER`, `BACKUPS_PATH`), e.g. in `~/.bashrc`.
The timer is a user unit, so it runs while you are logged in.

The roles never create or change the restic repository apart from adding
keys. The server's `clean_backups` timer, which prunes old snapshots, is
installed but left off. Turn it on with
`sudo systemctl enable --now clean_backups.timer` on the server.

### SSH lockdown

`disable_ssh_password` turns off SSH password and root login on the machines
that list it in `roles_extra`. Run over SSH (the server), it first adds this
machine's `~/.ssh/id_rsa.pub` (or every `~/.ssh/id_*.pub` if there is no
`id_rsa.pub`) to your `authorized_keys` and stops unless a key-only login
works. Run locally (a desktop), it only writes the config.

### Apps from release downloads

Godot, Blender, Arduino (on Ubuntu), Bambu Studio and neovim (on Ubuntu
24.04) are installed from their upstream releases into `~/.local/opt` and
linked into `~/.local/bin`, with a desktop entry. Godot and Blender keep each
version: changing `godot_version` installs `godot-<version>` beside the
old one, and old versions are removed by hand. The others replace the
installed version. Bambu Studio installs the latest release on each run
unless `bambu_studio_version` is set. It looks the release up on GitHub,
which allows 60 lookups an hour; set `GITHUB_TOKEN` in the environment to
raise that.

### Adding a machine

1. Add the host under `desktops` or `servers` (and `arch` if it runs Arch) in
   `inventory.yaml`.
2. Create `host_vars/<host>/main.yaml`. Copy a similar machine's file.
3. If it needs secrets, create its vault (below).

## Secrets

Secrets live in `vault.yaml` files next to the vars that use them, encrypted
with Ansible Vault and committed. Plain vars point at them, so you can see
every secret's name without decrypting anything:

```yaml
# group_vars/all/main.yaml
restic_password: "{{ vault_restic_password }}"
```

The sudo password is the exception. It goes in the vault file itself, because
defining it in plain vars would stop `-K` from working on a machine that has no
vault yet:

```yaml
# host_vars/tom-k-pc/vault.yaml (before encrypting)
vault_ansible_become_pass: "..."
ansible_become_pass: "{{ vault_ansible_become_pass }}"
```

There are three vault ids, each with its own password:

| Vault id | Files | Needed on |
| --- | --- | --- |
| `shared` | `group_vars/all/vault.yaml` (restic password) | every machine |
| `desktops` | `host_vars/<desktop>/vault.yaml` (that machine's sudo password) | desktops |
| `servers` | `group_vars/servers/vault.yaml`, `host_vars/<server>/vault.yaml` | the desktop you set up servers from |

The vault passwords are kept in the system keyring (KWallet or GNOME Keyring)
and read by [tools/vault-keyring-client](tools/vault-keyring-client), so you
never type them. Store each one once per machine:

```sh
tools/vault-keyring-client --new shared      # first machine: make a new password
tools/vault-keyring-client --show shared     # print it to copy to another machine
tools/vault-keyring-client --set shared      # other machines: paste it in
```

WSL has no desktop keyring, so `post-clone.sh` installs GNOME Keyring there.
Run `wsl --shutdown` from Windows once afterwards so the D-Bus session starts.
The keyring asks for its password in a window. If no window can open, unlock it
in the terminal after each WSL start, before running `./setup` (the first time,
this sets the keyring's password):

```sh
read -rsp 'Keyring password: ' p && printf %s "$p" |
  gnome-keyring-daemon --replace --unlock --components=secrets; unset p
```

Create and edit vaults with `tools/vault`, which is `ansible-vault` with the
passwords from the keyring. `tools/vault new <folder>` picks the vault id from
the folder, adds a `CHANGE_ME` placeholder for every `vault_*` variable that
folder's `main.yaml` mentions, encrypts it and opens it to fill in:

```sh
tools/vault new group_vars/all
tools/vault new host_vars/tom-k-pc
tools/vault edit host_vars/tom-k-pc/vault.yaml
```

Every script here prints its usage with `-h` or `--help`.

Every vault variable starts with `vault_`. The repo is public, so CI and a
pre-commit hook (`make hooks`, also set by `post-clone.sh`) fail if any
`vault.yaml` is not encrypted. Use long random vault passwords: the encrypted
files are public, so the password is the only protection.

### Moving old vaults

Earlier versions kept `vault.yml` files with the `localhost` and `server` ids
outside git. To move one:

```sh
tools/vault-keyring-client --new desktops
ansible-vault rekey --vault-id localhost@.localhost.vaultpass \
  --new-vault-id desktops@tools/vault-keyring-client host_vars/localhost/vault.yml
mv host_vars/localhost/vault.yml host_vars/tom-k-pc/vault.yaml
```

Then delete the old `.vaultpass` file. Put the restic password in the
`shared` vault and the server secrets in the `servers` vault.

## Roles

[ROLES.md](ROLES.md) lists every role with what it does, which OS it supports
and its inputs. It is generated from each role's `meta/` files, so to document a
role:

- `meta/main.yaml`: set `galaxy_info.description` (one line) and
  `galaxy_info.platforms`.
- `meta/argument_specs.yaml`: add it when the role takes inputs or needs a
  longer description. Ansible checks the inputs against it when the role runs.
  Put defaults in `defaults/main.yaml` as usual, not in the spec.

Then run `make docs` and commit `ROLES.md`. CI fails if it is out of date.

## Linting

```sh
pip install -r requirements-dev.txt
make lint
```

This runs yamllint and ansible-lint (production profile). Where a rule has to be
broken, use a `# noqa: <rule>` comment on that line with a short reason on
the same line or the line above.

## Testing

The roles are tested in containers with [Molecule](https://ansible.readthedocs.io/projects/molecule/).
Each scenario runs the roles a machine in its groups gets, runs them again to
check nothing changes, then checks some commands work:

| Scenario  | Container                | Groups              |
|-----------|--------------------------|---------------------|
| `desktop` | Ubuntu 26.04             | `desktops`          |
| `server`  | Ubuntu 24.04 and 26.04   | `servers`           |
| `arch`    | Arch Linux               | `desktops`, `arch`  |

```sh
pip install -r requirements-dev.txt
molecule test -s desktop
```

The containers run systemd, so they need Docker with cgroup v2 (any recent
Linux). Roles a host adds with `roles_extra` aren't tested, and the tests never
read a vault. GitHub Actions runs all three on every PR and push to main, and
every Monday so that upstream changes (renamed packages, moved downloads, new
releases) show up even when nothing here changed. Only one of these runs goes
at a time; the others wait in a queue. A new push to a PR cancels that PR's
older run, but never a run on main.

## sudo-rs

Ubuntu 25.10 and later use `sudo-rs`, which Ansible can't pass a password to.
`group_vars/all/main.yaml` makes Ansible use the original sudo (`sudo.ws`) on
those versions, so nothing needs to be set by hand.

## OS Install

The `./os` directory includes scripts for installing the base Archlinux OS.
This can be used directly with the Archlinux setup media. After booting to
your usb drive, connect to the interned and run the following commands. Follow
all prompts and pay attention, they will appear throughout the install process,
potentially with large gaps of time between.

```sh
pacman -Sy archlinux-keyring git
git clone https://github.com/automas-dev/dotfiles.git
cd dotfiles/os
./install_encrypted.sh /dev/sda
```

To install the os without encrypting the hard drive, run `install.sh` in place of
`install_encrypted.sh`

## TO FIX

- Yay fails to build with makepkg
  - Fails if run as root, prompts for sudo password and times out

## TODO

- Install options
  - Select System
    - Server
    - Ubuntu
    - Arch
    - Laptop?
  - Select Profile
    - Home
    - World
    - Work
    - Other?
  - Select Window Manager
    - plasma
    - cinnamon
    - i3?
- Settings
  - Plasma
    - Keyboard / Mouse
    - Show battery percentage
    - Power mode
      - When to sleep / dim
    - Default Application
      - Browser
      - Terminal
  - Blender
    - Key bindings
    - Plugins
      - Easy HDRI
      - Hard ops
      - Box cutter
      - Lilly
      - Lux core
- Terminal for i3
- Move dotfiles to role
  - most to user config?
- Wallpaper in desktop config

### Tom Lan

- mdadm for raid

