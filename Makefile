# MartyMac tasks. `make` lists them.
#
# The Xcode project is generated from project.yml by XcodeGen (brew install xcodegen)
# and is not committed: every build regenerates it.
#
# Options:
#   UNIVERSAL=1     build Release for Apple silicon and Intel (default: this Mac's arch)
#   TIMESTAMP=1     add a secure timestamp to the signature (notarization needs it)
#   SIGN_KEYCHAIN=... sign with the certificate in this keychain (default: search them all)
#   INSTALL_DIR=... where `make install` copies the app (default: /Applications)
#   KEEP_DATA=1     `make uninstall` keeps clipboard history and settings

NAME        := MartyMac
PROJECT     := $(NAME).xcodeproj
BUILD       := build
DERIVED     := $(BUILD)/DerivedData
APP         := $(BUILD)/$(NAME).app
INSTALL_DIR ?= /Applications
# The Apple Developer team, from the environment or .env (kept out of the public repo).
DEVELOPMENT_TEAM ?= $(shell sed -n 's/^[[:space:]]*DEVELOPMENT_TEAM[[:space:]]*=[[:space:]]*"*\([^"]*\)"*$$/\1/p' .env 2>/dev/null | tail -n 1)
VERSION     := $(shell sed -n 's/^ *MARKETING_VERSION: *"*\([^"]*\)"*$$/\1/p' project.yml)

ifeq ($(UNIVERSAL),1)
  ARCHS := arm64 x86_64
else
  ARCHS := $(shell uname -m)
endif
CODESIGN_FLAGS := $(strip $(if $(filter 1,$(TIMESTAMP)),--timestamp) $(if $(SIGN_KEYCHAIN),--keychain $(SIGN_KEYCHAIN)))
SIGN_FLAGS := $(if $(CODESIGN_FLAGS),OTHER_CODE_SIGN_FLAGS="$(CODESIGN_FLAGS)",)

XCODEBUILD = xcodebuild -project $(PROJECT) -scheme $(NAME) -derivedDataPath $(DERIVED) -quiet

.DEFAULT_GOAL := help
.PHONY: help project generate xcode build app install run test build-tests icons social dmg release publish uninstall clean version

help: ## List the tasks
	@awk 'BEGIN {FS = ":.*## "} /^[a-z-]+:.*## / {printf "  make %-11s %s\n", $$1, $$2}' $(MAKEFILE_LIST)

project: ## Generate MartyMac.xcodeproj from project.yml, signed per .env
	@command -v xcodegen >/dev/null || { echo "error: xcodegen not found: brew install xcodegen" >&2; exit 1; }
	@CODESIGN_IDENTITY="$$(scripts/sign-identity.sh)" DEVELOPMENT_TEAM="$(DEVELOPMENT_TEAM)" xcodegen generate --quiet

generate: project ## Same as make project

xcode: project ## Generate the project and open it in Xcode
	open $(PROJECT)

build: project ## Debug build
	$(XCODEBUILD) -configuration Debug build

app: project ## Release build -> build/MartyMac.app
	@echo "==> Building $(NAME) $(VERSION) (release, $(ARCHS))"
	$(XCODEBUILD) -configuration Release ARCHS="$(ARCHS)" ONLY_ACTIVE_ARCH=NO $(SIGN_FLAGS) build
	@rm -rf "$(APP)"
	@ditto "$(DERIVED)/Build/Products/Release/$(NAME).app" "$(APP)"
	@codesign --verify --strict "$(APP)"
	@echo "==> $(APP)"

install: app ## Release build, copy to /Applications and launch
	@echo "==> Installing to $(INSTALL_DIR)"
	@pkill -x $(NAME) 2>/dev/null || true
	@pkill -x mzmac 2>/dev/null || true  # the app's name before the rename
	@sleep 0.5
	@rm -rf "$(INSTALL_DIR)/$(NAME).app" "$(INSTALL_DIR)/mzmac.app"
	@cp -R "$(APP)" "$(INSTALL_DIR)/"
	@touch "$(INSTALL_DIR)/$(NAME).app"  # nudge Finder/Dock to pick up the new icon
	@open "$(INSTALL_DIR)/$(NAME).app"
	@echo "    running; look for the clipboard icon in the menu bar"

run: build ## Debug build, quit any running copy and launch it
	@pkill -x $(NAME) 2>/dev/null || true
	@sleep 0.5
	open "$(DERIVED)/Build/Products/Debug/$(NAME).app"

# Tests don't need a certificate, and its keychain is locked without a login session (SSH).
test build-tests: export CODESIGN_IDENTITY := -

test: project ## Run the unit tests (signed ad-hoc)
	$(XCODEBUILD) -configuration Debug test

build-tests: project ## Compile the unit tests without running them
	$(XCODEBUILD) -configuration Debug build-for-testing

icons: ## Redraw the app and menu bar icons (needs Pillow)
	python3 scripts/make-icons.py

social: ## Redraw the GitHub link preview image (needs Pillow)
	python3 scripts/make-social-preview.py

dmg: ## Notarized DMG -> build/MartyMac-<version>.dmg
	scripts/release.sh

release: ## Notarized DMG, then GitHub release v<version>
	scripts/release.sh --publish

publish: ## GitHub release from the DMG already in build/
	scripts/release.sh --publish-only

uninstall: ## Remove the app, its permissions, history and settings (KEEP_DATA=1 keeps data)
	scripts/uninstall.sh $(if $(filter 1,$(KEEP_DATA)),--keep-data,)

version: ## Print the version (MARKETING_VERSION in project.yml)
	@echo $(VERSION)

clean: ## Remove build output (not DMGs) and the generated project
	rm -rf $(DERIVED) $(APP) $(PROJECT)
