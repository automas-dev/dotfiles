.PHONY: lint docs docs-check vault-check hooks

lint:
	yamllint -c yamllint.yml .
	ansible-lint

# Regenerate ROLES.md from each role's meta/
docs:
	python3 tools/gen_roles_md.py

docs-check:
	python3 tools/gen_roles_md.py --check

# Fail if any vault.yaml is not encrypted
vault-check:
	tools/check-vaults

# Run the vault check before every commit
hooks:
	git config core.hooksPath .githooks
