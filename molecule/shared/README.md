# Molecule tests

Each scenario starts a container, runs the roles a machine in its groups
gets (the same `machine_roles` list `site.yaml` uses), runs them again to
check nothing changes, then checks a few commands are installed.

- `desktop`: Ubuntu 26.04 in `desktops`
- `server`: Ubuntu 24.04 and 26.04 in `servers`
- `arch`: Arch Linux in `desktops` and `arch`

`group_vars/` holds links to each group's `main.yaml`, never a vault, so the
tests don't need a vault password. Settings that only apply to the tests, such
as longer waits between download retries, go in `group_vars/all/molecule.yaml`.
Host-only roles (`roles_extra` in `host_vars/`) are not tested.

Run one with `molecule test -s desktop`. The containers run systemd, so
they need Docker with cgroup v2, as on GitHub's Ubuntu runners.
