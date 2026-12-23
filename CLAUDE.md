# CLAUDE.md

Ansible roles and playbooks that set up a Linux machine. Keep changes
readable: plain and obvious beats clever. README.md is the user guide; this
file is the rules for changing the repo.

## Targets

- **Primary:** Kubuntu 26.04+ desktops and laptops (group `desktops`). The
  repo is cloned on the machine and the playbook runs on it with a local
  connection.
- **Secondary:** Ubuntu Server 24.04+ (group `servers`), set up over SSH from
  a desktop's checkout of this repo.
- **Kept working:** Arch Linux (group `arch`). Not used day to day, but don't
  drop support.
- x86_64 today. Add ARM support only when it is a simple variable mapping.
- The neovim config lives in the separate `dotfiles-nvim` repo, which the
  `packages/neovim` role clones. Don't merge it in.

## Layout

- `setup`: entry point. Runs `site.yaml` limited to one host (this machine by
  default) with vault ids from the keyring.
- `site.yaml`: one play that includes every role in the host's
  `machine_roles`. Don't add roles to it directly.
- `inventory.yaml`: hosts, named by short hostname, in `desktops`, `servers`
  and `arch`.
- `group_vars/<group>/main.yaml`: role lists (`roles_desktop`,
  `roles_server`, `roles_arch`) and group settings. `group_vars/all` builds
  `machine_roles` from them.
- `host_vars/<host>/main.yaml`: per-machine `roles_extra`, `roles_skip` and
  settings. Secrets go in `vault.yaml` beside a `main.yaml`.
- `roles/`: roles, some nested by category (`packages/*`, `apps/*`,
  `desktop/*`, `server/*`, `backup/*`). Refer to them by path, e.g.
  `packages/neovim`. `install_archive` is a helper other roles call with
  `include_role` to install an upstream `.tar.gz`/`.zip` release into
  `~/.local/opt`; it is never in a role list. `update_all` only does
  something with `--tags update`.
- `ROLES.md`: generated from each role's `meta/`. Never edit it by hand.
- `tools/`: `vault`, `vault-ids`, `vault-keyring-client`, `check-vaults`,
  `gen_roles_md.py`.
- `files/scripts/`: personal scripts, kept as they are for now. Don't delete
  them.
- `molecule/`: container tests. Scenarios `desktop` (Ubuntu 26.04),
  `server` (Ubuntu 24.04 and 26.04) and `arch` run each group's
  `machine_roles` twice and check a few commands. `molecule/shared/` holds
  the shared playbooks, the image, links to each group's `main.yaml`
  (never a vault) and test-only settings in `group_vars/all/molecule.yaml`.
- `os/`: Arch Linux base install scripts. `post-clone.sh` installs Ansible
  and the git hooks.

## Commands

```sh
pip install -r requirements-dev.txt
make lint          # yamllint + ansible-lint (production profile)
make docs          # regenerate ROLES.md; commit it with the role change
make docs-check    # CI: fails if ROLES.md is stale
make vault-check   # CI and pre-commit: fails if a vault.yaml isn't encrypted
molecule test -s desktop         # container test: desktop, server or arch
./setup --roles [host]           # list the roles a machine gets
./setup [host] --check --diff    # dry run
./setup --tags update            # update packages, flatpaks and snaps
```

Never run a playbook against a real machine to test a change. Use
`--syntax-check`, `--check`, or a container. The `ci` workflow runs on every PR
and push to main. Its `lint` job runs vault-check, lint and docs-check; run all
three before pushing. Its `molecule` job calls the `molecule` workflow, which
runs the three scenarios and also runs on its own weekly to catch upstream
changes. It starts once `lint` passes. Only one `molecule` run goes at a time
across the repo; the others queue. A new push to a PR cancels that PR's older
`ci` run; runs on main are never cancelled. `increment_version` releases from
main once both have passed.
The `check` job is the one the branch ruleset requires: it passes only when
every other job succeeded. Add any new job to its `needs`.
A role must pass in a container: a second run reports no changes. When a role
adds a main command, add it to `role_commands` in `molecule/shared/verify.yml`.

## Adding or changing a role

- Choose which machines get it by adding it to a group's role list, or to a
  host's `roles_extra`. Don't edit `site.yaml` or comment out list entries;
  use `roles_skip`.
- `meta/main.yaml` needs `galaxy_info.description` (one line) and
  `galaxy_info.platforms` (the OSes the role supports).
- Add `meta/argument_specs.yaml` when the role takes inputs or needs a longer
  description. Defaults stay in `defaults/main.yaml`, not in the spec. Then
  run `make docs`.

## Rules for tasks

- Use fully qualified module names (`ansible.builtin.copy`, not `copy`).
- Prefer builtin modules over shell, command and custom code:
  `ansible.builtin.deb822_repository` for apt repos, `ansible.builtin.apt`
  with `deb:` for `.deb` files, `get_url` with `checksum:`, `unarchive`,
  `systemd_service`, `user`, `ansible.posix.authorized_key`.
- No PPAs. If apt's version is too old, install the upstream release (see
  `packages/neovim`) or use the vendor's own apt repo.
- A second run must report no changes. Give every `command` or `shell` task
  `creates:`, `removes:` or `changed_when:`.
- Give every task that uses the network `retries: 3` and `delay: 30`, package
  installs included. Without `until`, Ansible retries until the task succeeds.
  Make sure a retry does something: `creates:` is checked again before each
  one, so it must name a path that only a finished install leaves behind, and
  the command must exit non-zero when it fails (see `packages/node` and
  `packages/neovim`). To limit a download that could hang, start the command
  with `timeout 10m`, because the task keyword `timeout:` skips the retries.
  Don't do that to a command that installs system packages.
- Branch on `ansible_facts['distribution']` (`Ubuntu`, `Archlinux`). When a
  role differs a lot per OS, split it into per-OS task files instead of
  piling up `when:` blocks: `tasks/Ubuntu.yaml` and `tasks/Archlinux.yaml`,
  loaded with `include_tasks: "{{ ansible_facts['distribution'] }}.yaml"`.
  When only package names differ, put them in `vars/Ubuntu.yaml` and
  `vars/Archlinux.yaml` and load them the same way with `include_vars`.
  Give these includes `tags: always` so tag filters reach the tasks inside.
- Tasks don't run in a login shell, so `~/.bashrc` isn't read: tools
  installed into the home folder (`~/.local/bin`, nvm's node, pyenv) aren't
  on PATH yet, even in the run that installed them. Call such a tool by its
  full path (as `packages/pipx_poetry` does with `~/.local/bin/poetry`), or,
  when it needs a sourced environment, use a `shell` task that sources the
  script first (`if [ -s "$HOME/.nvm/nvm.sh" ]; then . "$HOME/.nvm/nvm.sh"; fi`, as the
  CoC step in `packages/neovim` does).
- For an upstream release archive or AppImage, use `install_archive`
  rather than new download and extract tasks. By default each version
  installs beside the others (see `apps/godot`); set
  `install_archive_replace: true` to replace the old version (see
  `apps/arduino`).
- Use `become: true` per task or block, only where root is needed.
- Name every task and play. Use handlers to restart services after config
  changes.
- Use a `# noqa: <rule>` comment only when no reasonable implementation
  passes the lint, with a short reason on the same line or the line above.
  Don't add rules to `skip_list` in `.ansible-lint` to silence one task.
- YAML files use the `.yaml` extension.

## Destructive roles

Roles that can destroy data or lock you out (backups, RAID, SSH lockdown, disk
changes) are never in a group role list. A host gets them only through its own
`roles_extra`, with a comment saying why. Start the role's
`argument_specs` description with `Destructive:` so the warning shows in
ROLES.md. Don't
touch existing restic repositories beyond adding keys.

## Secrets

- Secrets go in `vault.yaml` next to the `main.yaml` that uses them, encrypted
  and committed. Plain vars point at them
  (`restic_password: "{{ vault_restic_password }}"`) and every vault variable
  starts with `vault_`.
- Vault ids are `shared` (group_vars/all), `desktops` (desktop host_vars) and
  `servers` (servers group and host_vars). Passwords come from the system
  keyring. Create and edit vaults with `tools/vault`.
- The repo is public. Never commit a decrypted vault or a vault password,
  never write secrets anywhere but a vault, and set `no_log: true` on tasks
  that handle them.

## Keep docs in sync

When a change alters layout, commands, inventory or a rule above, update this
file and README.md in the same PR. Describe what is true now, not plans.
