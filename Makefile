SHELL := /bin/bash

GRADLE := ./gradlew --no-daemon
IMAGE_NAME ?= autobol4ik/devops-engineer-from-scratch-project-318
IMAGE_TAG ?= latest
LOCAL_CONTAINER_NAME ?= hexlet-4-local-app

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

.PHONY: install app-install ansible-install test backend-test frontend-check \
	lint backend-lint frontend-lint ansible-lint dashboards-lint build run start \
	docker-build docker-run ansible-syntax prepare deploy deploy-app \
	deploy-monitoring smoke vault-edit

install: app-install ansible-install

app-install:
	$(GRADLE) dependencies
	npm ci --prefix frontend

ansible-install:
	mkdir -p $(ANSIBLE_COLLECTIONS_PATH) $(ANSIBLE_VENDOR_ROLES_PATH)
	$(ANSIBLE_ENV) ansible-galaxy role install --force \
		--role-file ansible/requirements.yml \
		--roles-path $(ANSIBLE_VENDOR_ROLES_PATH)
	$(ANSIBLE_ENV) ansible-galaxy collection install --force \
		--requirements-file ansible/requirements.yml \
		--collections-path $(ANSIBLE_COLLECTIONS_PATH)

test: backend-test frontend-check ansible-syntax

backend-test:
	$(GRADLE) test

frontend-check:
	npm run type-check --prefix frontend

lint: backend-lint frontend-lint ansible-lint dashboards-lint

backend-lint:
	$(GRADLE) spotlessCheck

frontend-lint:
	npm run lint --prefix frontend

ansible-lint:
	$(ANSIBLE_ENV) ansible-lint --profile production \
		$(ANSIBLE_ROLE_DIRS)
	$(ANSIBLE_ENV) ansible-lint --profile production \
		$(ANSIBLE_PLAYBOOKS)
	$(ANSIBLE_ENV) ansible-lint --profile production \
		$(ANSIBLE_VARIABLE_FILES)

dashboards-lint:
	find ansible/roles/grafana/files/dashboards -type f -name '*.json' \
		-print0 | xargs -0 -r -n1 jq empty

build: lint test
	$(GRADLE) bootJar
	npm run build --prefix frontend

run:
	$(GRADLE) bootRun

start: run

docker-build:
	docker build --tag $(IMAGE_NAME):$(IMAGE_TAG) .

docker-run:
	docker run --rm --name $(LOCAL_CONTAINER_NAME) \
		--publish 8080:8080 \
		--publish 127.0.0.1:9090:9090 \
		--env SPRING_PROFILES_ACTIVE=dev \
		--volume hexlet-4-local-data:/tmp/bulletin-images \
		$(IMAGE_NAME):$(IMAGE_TAG)

ansible-syntax:
	$(ANSIBLE_ENV) ansible-playbook \
		--inventory $(ANSIBLE_EXAMPLE_INVENTORY) \
		--extra-vars @ansible/group_vars/all/vault.yml.example \
		--syntax-check $(ANSIBLE_SITE_PLAYBOOK)

prepare: ansible-install
	test -f $(ANSIBLE_INVENTORY)
	test -f .vault-password
	$(ANSIBLE_ENV) ansible-playbook \
		--inventory $(ANSIBLE_INVENTORY) \
		--vault-password-file .vault-password \
		--extra-vars @ansible/group_vars/all/vault.yml \
		$(ANSIBLE_SITE_PLAYBOOK) --tags prepare

deploy: ansible-install
	test -f $(ANSIBLE_INVENTORY)
	test -f .vault-password
	[[ "$(IMAGE_TAG)" =~ ^[0-9a-f]{40}$$ ]]
	$(ANSIBLE_ENV) ansible-playbook \
		--inventory $(ANSIBLE_INVENTORY) \
		--vault-password-file .vault-password \
		$(ANSIBLE_SITE_PLAYBOOK) \
		--extra-vars @ansible/group_vars/all/vault.yml \
		--extra-vars app_image_tag=$(IMAGE_TAG)

deploy-app: ansible-install
	test -f $(ANSIBLE_INVENTORY)
	test -f .vault-password
	[[ "$(IMAGE_TAG)" =~ ^[0-9a-f]{40}$$ ]]
	$(ANSIBLE_ENV) ansible-playbook \
		--inventory $(ANSIBLE_INVENTORY) \
		--vault-password-file .vault-password \
		$(ANSIBLE_APP_PLAYBOOK) \
		--extra-vars @ansible/group_vars/all/vault.yml \
		--extra-vars app_image_tag=$(IMAGE_TAG)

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
