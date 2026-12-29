IMAGE := ghcr.io/ponylang/changelog-bot-action
NIGHTLY_IMAGE := ghcr.io/ponylang/nightly/changelog-bot-action
tag ?= $(shell cat VERSION)
DOCKER_BUILD_ARGS ?=
PONYC_FLAGS := -Dlibressl --static
RELEASE_DIR := build/release
LINUX_ARCHIVE := $(RELEASE_DIR)/changelog-bot-action-x86-64-unknown-linux.tar.gz

ifeq ($(shell uname -m),x86_64)
PONYC_FLAGS += --cpu x86-64
endif

all: build

build:
	docker build --pull $(DOCKER_BUILD_ARGS) -t "$(IMAGE):$(tag)" .

test-image:
	docker build --pull $(DOCKER_BUILD_ARGS) --target test .

package-linux: build
	test "$$(docker image inspect --format '{{ .Os }}/{{ .Architecture }}' "$(IMAGE):$(tag)")" = linux/amd64
	mkdir -p "$(RELEASE_DIR)/$(tag)/LICENSES"
	container=$$(docker create "$(IMAGE):$(tag)") && \
	  trap 'docker rm "$$container" >/dev/null' EXIT && \
	  docker cp "$$container:/usr/local/bin/changelog-bot" "$(RELEASE_DIR)/$(tag)/changelog-bot"
	headers=$$(readelf -l "$(RELEASE_DIR)/$(tag)/changelog-bot") && \
	  ! printf '%s\n' "$$headers" | grep -q 'INTERP'
	"$(RELEASE_DIR)/$(tag)/changelog-bot" --ponyhelp >/dev/null
	cp LICENSE "$(RELEASE_DIR)/$(tag)/LICENSE"
	cp -R LICENSES/. "$(RELEASE_DIR)/$(tag)/LICENSES/"
	tar -C "$(RELEASE_DIR)" -czf "$(LINUX_ARCHIVE)" "$(tag)/changelog-bot" "$(tag)/LICENSE" "$(tag)/LICENSES"
	digest=$$(sha512sum "$(LINUX_ARCHIVE)") && \
	  printf '%s\n' "$${digest%% *}" > "$(LINUX_ARCHIVE).sha512"

push: build
	docker tag "$(IMAGE):$(tag)" "$(IMAGE):latest"
	docker push "$(IMAGE):$(tag)"
	docker push "$(IMAGE):latest"

push-nightly: nightly_tag := $(shell date -u +%Y%m%d)
push-nightly:
	$(MAKE) build IMAGE="$(NIGHTLY_IMAGE)" tag="$(nightly_tag)"
	docker push "$(NIGHTLY_IMAGE):$(nightly_tag)"

# Use changelog-tool's editor without its CLI and generated version file.
EDITOR_SRC := _corral/github_com_ponylang_changelog_tool/changelog-tool
editor:
	corral fetch
	mkdir -p _corral/editor
	cp $(addprefix $(EDITOR_SRC)/,changelog.pony changelog_parser.pony t_section.pony) _corral/editor/

binary: editor
	corral run -- ponyc $(PONYC_FLAGS) -o build changelog-bot

test: editor
	corral run -- ponyc --debug $(PONYC_FLAGS) -Dchangelog_tests -o build/test changelog-bot
	build/test/changelog-bot --sequential

lint: editor
	corral run -- pony-lint changelog-bot

.PHONY: all build push push-nightly editor binary test lint test-image package-linux

.PHONY: integration
integration: package-linux
	docker build -f tests/Dockerfile -t changelog-bot-integration .
	docker run --rm --network none \
	  --add-host api.github.com:127.0.0.1 --add-host github.com:127.0.0.1 \
	  -v "$(CURDIR)/$(RELEASE_DIR)/$(tag)/changelog-bot:/usr/local/bin/changelog-bot:ro" \
	  changelog-bot-integration
