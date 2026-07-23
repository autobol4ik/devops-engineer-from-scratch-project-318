SHELL := /bin/bash

APP_SOURCE_REF := 37355381d5cd873be072f5cf09631ff9d6136128
APP_IMAGE_REPOSITORY ?= autobol4ik/hexlet-4-bulletin-board

ANSIBLE_DIR := $(CURDIR)/ansible
ANSIBLE_CONFIG_PATH := $(ANSIBLE_DIR)/ansible.cfg
ANSIBLE_RUNTIME_DIR ?= /tmp/hexlet-4-ansible
ANSIBLE_COLLECTIONS_PATH ?= $(ANSIBLE_RUNTIME_DIR)/collections
ANSIBLE_VENDOR_ROLES_PATH ?= $(ANSIBLE_RUNTIME_DIR)/roles
ANSIBLE_ROLES_PATH := $(ANSIBLE_DIR)/roles:$(ANSIBLE_VENDOR_ROLES_PATH)
ANSIBLE_INVENTORY ?= $(ANSIBLE_DIR)/inventories/production.yml
ANSIBLE_EXAMPLE_INVENTORY := $(ANSIBLE_DIR)/inventories/production.example.yml
ANSIBLE_SITE_PLAYBOOK := $(ANSIBLE_DIR)/playbooks/site.yml
ANSIBLE_APP_PLAYBOOK := $(ANSIBLE_DIR)/playbooks/app.yml
ANSIBLE_MONITORING_PLAYBOOK := $(ANSIBLE_DIR)/playbooks/monitoring.yml
ANSIBLE_SMOKE_PLAYBOOK := $(ANSIBLE_DIR)/playbooks/smoke.yml
ANSIBLE_PLAYBOOKS := $(wildcard $(ANSIBLE_DIR)/playbooks/*.yml)
ANSIBLE_ROLE_DIRS := $(wildcard $(ANSIBLE_DIR)/roles/*)
ANSIBLE_VARIABLE_FILES := $(wildcard $(ANSIBLE_DIR)/group_vars/*/*.yml) \
	$(ANSIBLE_EXAMPLE_INVENTORY)
ANSIBLE_ENV := ANSIBLE_CONFIG=$(ANSIBLE_CONFIG_PATH) \
	ANSIBLE_COLLECTIONS_PATH=$(ANSIBLE_COLLECTIONS_PATH) \
	ANSIBLE_ROLES_PATH=$(ANSIBLE_ROLES_PATH)

.PHONY: setup install check test lint boundary validate-app-source-ref \
	ansible-install ansible-lint ansible-syntax dashboards-lint prepare deploy \
	deploy-app deploy-monitoring smoke vault-edit print-app-source-ref

setup: install

install: ansible-install

check: lint ansible-syntax

test: boundary validate-app-source-ref ansible-syntax dashboards-lint

lint: boundary validate-app-source-ref ansible-lint dashboards-lint

boundary:
	@for path in src frontend gradle Dockerfile build.gradle.kts \
		settings.gradle.kts gradlew gradlew.bat public versions.properties \
		terraform k8s; do \
		test ! -e "$$path" || { \
			echo "$$path belongs in the application repository"; \
			exit 1; \
		}; \
	done

validate-app-source-ref:
	@printf '%s\n' "$(APP_SOURCE_REF)" | grep -Eq '^[0-9a-f]{40}$$'

ansible-install:
	mkdir -p $(ANSIBLE_COLLECTIONS_PATH) $(ANSIBLE_VENDOR_ROLES_PATH)
	$(ANSIBLE_ENV) ansible-galaxy role install --force \
		--role-file requirements.yml \
		--roles-path $(ANSIBLE_VENDOR_ROLES_PATH)
	$(ANSIBLE_ENV) ansible-galaxy collection install --force \
		--requirements-file requirements.yml \
		--collections-path $(ANSIBLE_COLLECTIONS_PATH)

ansible-lint:
	$(ANSIBLE_ENV) ansible-lint --profile production \
		$(ANSIBLE_ROLE_DIRS)
	$(ANSIBLE_ENV) ansible-lint --profile production \
		$(ANSIBLE_PLAYBOOKS)
	$(ANSIBLE_ENV) ansible-lint --profile production \
		$(ANSIBLE_VARIABLE_FILES)

ansible-syntax:
	$(ANSIBLE_ENV) ansible-playbook \
		--inventory $(ANSIBLE_EXAMPLE_INVENTORY) \
		--extra-vars @ansible/group_vars/all/vault.yml.example \
		--syntax-check $(ANSIBLE_SITE_PLAYBOOK)

dashboards-lint:
	find ansible/roles/grafana/files/dashboards -type f -name '*.json' \
		-print0 | xargs -0 -r -n1 jq empty

prepare: ansible-install
	test -f $(ANSIBLE_INVENTORY)
	test -f .vault-password
	$(ANSIBLE_ENV) ansible-playbook \
		--inventory $(ANSIBLE_INVENTORY) \
		--vault-password-file .vault-password \
		--extra-vars @ansible/group_vars/all/vault.yml \
		$(ANSIBLE_SITE_PLAYBOOK) --tags prepare

deploy: ansible-install validate-app-source-ref
	test -f $(ANSIBLE_INVENTORY)
	test -f .vault-password
	$(ANSIBLE_ENV) ansible-playbook \
		--inventory $(ANSIBLE_INVENTORY) \
		--vault-password-file .vault-password \
		$(ANSIBLE_SITE_PLAYBOOK) \
		--extra-vars @ansible/group_vars/all/vault.yml \
		--extra-vars app_image_repository=$(APP_IMAGE_REPOSITORY) \
		--extra-vars app_image_tag=$(APP_SOURCE_REF)

deploy-app: ansible-install validate-app-source-ref
	test -f $(ANSIBLE_INVENTORY)
	test -f .vault-password
	$(ANSIBLE_ENV) ansible-playbook \
		--inventory $(ANSIBLE_INVENTORY) \
		--vault-password-file .vault-password \
		$(ANSIBLE_APP_PLAYBOOK) \
		--extra-vars @ansible/group_vars/all/vault.yml \
		--extra-vars app_image_repository=$(APP_IMAGE_REPOSITORY) \
		--extra-vars app_image_tag=$(APP_SOURCE_REF)

deploy-monitoring: ansible-install
	test -f $(ANSIBLE_INVENTORY)
	test -f .vault-password
	$(ANSIBLE_ENV) ansible-playbook \
		--inventory $(ANSIBLE_INVENTORY) \
		--vault-password-file .vault-password \
		--extra-vars @ansible/group_vars/all/vault.yml \
		$(ANSIBLE_MONITORING_PLAYBOOK)

smoke:
	test -f $(ANSIBLE_INVENTORY)
	test -f .vault-password
	$(ANSIBLE_ENV) ansible-playbook \
		--inventory $(ANSIBLE_INVENTORY) \
		--vault-password-file .vault-password \
		--extra-vars @ansible/group_vars/all/vault.yml \
		$(ANSIBLE_SMOKE_PLAYBOOK)

vault-edit:
	ansible-vault edit ansible/group_vars/all/vault.yml

print-app-source-ref:
	@printf '%s\n' "$(APP_SOURCE_REF)"
