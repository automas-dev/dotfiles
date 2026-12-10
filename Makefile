.PHONY: lint docs docs-check

lint:
	yamllint -c yamllint.yml .
	ansible-lint

# Regenerate ROLES.md from each role's meta/
docs:
	python3 tools/gen_roles_md.py

docs-check:
	python3 tools/gen_roles_md.py --check
