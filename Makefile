# =============================================================================
#  Entware Installer for webOS - an app that installs Entware on a rooted TV and keeps it mounted
#  Everything runs in the build container: docker and make are all the host needs.
#
#  make                  list the targets
#  make check            lint + tests + ipk
#  make deploy TV=ip     build, install + launch on the TV
#  make tv-info TV=ip    how Entware is set up on the TV now (read only)
#
#  Variables: TV=<address> TV_USER=root TV_PORT=22 TV_PASS=<password, else ~/.ssh keys>
#             ARGS (tv-ew)
# =============================================================================

SHELL := sh
.DEFAULT_GOAL := help
.DELETE_ON_ERROR:

ROOT     := $(patsubst %/,%,$(dir $(abspath $(lastword $(MAKEFILE_LIST)))))
IMAGE    := webos-entware-build:1
APP_ID   := webos.entware.installer
VERSION  := $(shell cat VERSION)
IPK      := dist/$(APP_ID)_$(VERSION)_all.ipk
STAMPS   := build/.stamps

UID_GID  := $(shell id -u):$(shell id -g)
TTY      := $(shell [ -t 0 ] && echo -it)

TV       ?=
TV_USER  ?= root
TV_PORT  ?= 22
TV_PASS  ?=
ARGS     ?= status

# A command in the build container, as the host user, with the repo at the same path. The host's
# ~/.ssh and passwd are mounted read only so ssh finds the user and the keys; the known hosts live
# in build/. TV_PASS goes to sshpass through the environment, never the command line.
RUN = docker run --rm $(TTY) --user $(UID_GID) \
	-v $(ROOT):$(ROOT) -w $(ROOT) \
	-v /etc/passwd:/etc/passwd:ro -v /etc/group:/etc/group:ro \
	$(if $(wildcard $(HOME)/.ssh),-v $(HOME)/.ssh:$(HOME)/.ssh:ro) \
	-e TV=$(TV) -e TV_USER=$(TV_USER) -e TV_PORT=$(TV_PORT) $(if $(TV_PASS),-e SSHPASS) \
	-e APP_ID=$(APP_ID) \
	$(IMAGE)
export SSHPASS = $(TV_PASS)

SCRIPTS = scripts/entware-webos.sh scripts/profile.sh tools/package.sh tools/tv.sh \
	tests/run.sh tests/stubs/* tests/fixtures/generic.sh

.PHONY: check clean deploy distclean help icons image ipk lint shell test \
	tv-close tv-ew tv-info tv-install tv-launch tv-logs tv-uninstall

help: ## this list
	@grep -hE '^(# --- |[a-z][a-zA-Z0-9_-]*:.*## )' $(MAKEFILE_LIST) | awk -F':.*## ' \
		'/^# --- / { sub(/^# --- /, ""); sub(/ -+$$/, ""); printf "\n\033[4m%s\033[0m\n", $$0; next } \
		{ printf "  \033[1m%-14s\033[0m %s\n", $$1, $$2 }'

# --- environment -------------------------------------------------------------------------------

image: $(STAMPS)/image ## build the Docker image (ares-package, busybox, dash, shellcheck, node; once)
$(STAMPS)/image: tools/Dockerfile
	docker build -t $(IMAGE) tools
	@mkdir -p $(STAMPS) && touch $@

shell: | $(STAMPS)/image ## a shell in the build container
	$(RUN) bash

# --- build -------------------------------------------------------------------------------------

check: lint test ipk ## everything a change needs before it goes to the TV

lint: | $(STAMPS)/image ## shellcheck, sh -n under busybox and dash, node --check, JSON
	$(RUN) sh -c 'shellcheck -s sh -S warning $(SCRIPTS) && \
	  for f in $(SCRIPTS) scripts/motd.sh; do busybox sh -n "$$f" && dash -n "$$f" || exit 1; done && \
	  node --check app/app.js && \
	  node -e "JSON.parse(require(\"fs\").readFileSync(\"app/appinfo.json\", \"utf8\"))"'

test: | $(STAMPS)/image ## the scripts' tests on a fake TV, under busybox sh and dash
	$(RUN) sh -c 'sh tests/run.sh "busybox sh" && sh tests/run.sh dash'

ipk: | $(STAMPS)/image ## the package -> dist/
	$(RUN) sh tools/package.sh $(VERSION)

icons: | $(STAMPS)/image ## re-draw app/icon.png, app/largeIcon.png and app/splash.png
	$(RUN) python3 tools/icons.py app

# --- TV ----------------------------------------------------------------------------------------
# Over ssh as TV_USER (tools/tv.sh). tv-info and tv-logs only read, as does tv-ew with ARGS=status
# or ARGS=space (that one downloads the package index to the TV's /tmp); the others change the TV.

define need_tv
	@[ -n "$(TV)" ] || { echo "Set TV=<address> (and TV_PASS=... if the TV has no key of yours)"; exit 1; }
endef

deploy: ipk ## build, install + launch the ipk
	$(need_tv)
	$(RUN) sh tools/tv.sh install $(IPK)
	$(RUN) sh tools/tv.sh launch

tv-info: | $(STAMPS)/image ## how Entware is set up on the TV: /opt, init.d, ~/.profile, room (read only)
	$(need_tv)
	$(RUN) sh tools/tv.sh info

tv-logs: | $(STAMPS)/image ## the install and boot logs in the TV's /tmp (read only)
	$(need_tv)
	$(RUN) sh tools/tv.sh logs

tv-ew: | $(STAMPS)/image ## run the installed script: ARGS="status" (default), "space", "enable", ...
	$(need_tv)
	$(RUN) sh tools/tv.sh ew $(ARGS)

tv-install: | $(STAMPS)/image ## install the ipk in dist/ without building
	$(need_tv)
	$(RUN) sh tools/tv.sh install $(IPK)

tv-launch: | $(STAMPS)/image ## start the app
	$(need_tv)
	$(RUN) sh tools/tv.sh launch

tv-close: | $(STAMPS)/image ## close the app
	$(need_tv)
	$(RUN) sh tools/tv.sh close

tv-uninstall: | $(STAMPS)/image ## remove the app (its init.d link tidies up at the next boot)
	$(need_tv)
	$(RUN) sh tools/tv.sh uninstall

# --- cleaning ----------------------------------------------------------------------------------

clean: ## remove dist/ and build/'s package staging
	rm -rf dist build/pkg

distclean: clean ## also build/ and the Docker image
	rm -rf build
	-docker image rm $(IMAGE)
