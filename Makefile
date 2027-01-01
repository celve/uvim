PROJECT := uvim
SCHEME  := uvim
CONFIG  := Debug
DERIVED := build
RELEASE := .release
DIST    := dist
APP     := $(DERIVED)/Build/Products/$(CONFIG)/$(PROJECT).app
RELAPP  := $(RELEASE)/$(PROJECT).app
SPARKLE := $(DERIVED)/SourcePackages/artifacts/sparkle/Sparkle/bin
# Sparkle orders updates by CFBundleVersion, which the commit count only ever raises along main.
BUILD   := $(shell git rev-list --count HEAD 2>/dev/null)
# The Homebrew tap `make publish` writes each release's cask to; empty stages and writes no cask.
TAP     := celve/homebrew-tap
# `beta` builds MARKETING_VERSION's next beta and publishes it to beta installs alone (README, Publishing an update).
CHANNEL ?= stable
ifeq ($(filter stable beta,$(CHANNEL)),)
$(error CHANNEL is stable or beta, not '$(CHANNEL)')
endif
ifeq ($(CHANNEL),beta)
VERSION := $(shell scripts/beta-version.sh)
ifeq ($(VERSION),)
$(error scripts/beta-version.sh found no version for the beta)
endif
endif
# Empty signs as project.yml says; `-` signs ad-hoc, and any other value names a keychain identity.
SIGN    :=
# SIGN builds stay unhardened: without a team, the hardened runtime refuses the app's own frameworks.
SIGNING := $(if $(SIGN),CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="$(SIGN)" DEVELOPMENT_TEAM= \
	ENABLE_HARDENED_RUNTIME=NO OTHER_CODE_SIGN_FLAGS=)

ifneq ($(and $(SIGN),$(filter dist publish,$(MAKECMDGOALS))),)
$(error SIGN is for local builds: installs keep their grants only under project.yml's identity)
endif

.PHONY: all gen build run release dist publish clean distclean test test-clickables test-overlay test-pasteboard test-beliefs test-prefs test-hub test-press test-tap test-keys test-appcast test-help

all: build

# The pure engine: everything under Sources/Vim but Runtime/, the only home for AppKit/AX code.
VIM_PURE := $(shell find Sources/Vim -name '*.swift' -not -path '*/Runtime/*')

CLICKABLES_PURE := $(shell find Sources/Clickables -name '*.swift' -not -path '*/Runtime/*')

# Sources/Core is NOT swept: most of it is UserDefaults- or AX-bound. Files are
# listed here one at a time, and only when they are pure enough to link against
# nothing but the stdlib — Surface.swift holds the rung algebra and precedence
# walks, which are the part of per-surface config worth pinning.
CORE_PURE := Sources/Core/Surface.swift Sources/Core/CapabilitySeeds.swift Sources/Core/CapabilityConfig.swift Sources/Core/WebAreaWalk.swift Sources/Core/MarkerText.swift Sources/Core/Mods.swift Sources/Core/ModeTrigger.swift

# swiftc compiles each file as its own job, and without -j runs those jobs one at a time.
JOBS := $(shell sysctl -n hw.ncpu)

# Permission-free unit tests for the pure Vim engine. No Xcode/app build, no Accessibility grant.
test:
	@mkdir -p $(DERIVED)
	@swiftc -j$(JOBS) -o $(DERIVED)/vim-engine-test $(VIM_PURE) $(CORE_PURE) Tests/VimEngineTests/*.swift
	@$(DERIVED)/vim-engine-test

.PHONY: test-nav
NAV_PURE := $(shell find Sources/Nav -name '*.swift' -not -path '*/Runtime/*')
test-nav:
	@mkdir -p $(DERIVED)
	@swiftc -j$(JOBS) -o $(DERIVED)/nav-test $(NAV_PURE) Sources/Core/Mods.swift Sources/Core/ModeTrigger.swift Sources/Core/KeyEvent.swift Sources/Core/InputSource.swift Sources/Clickables/Scan.swift Tests/NavTests/*.swift
	@$(DERIVED)/nav-test

.PHONY: test-pointer
# Which mouse events each click is, and when an accessibility action stands in for it: posts nothing, no grant.
test-pointer:
	@mkdir -p $(DERIVED)
	@swiftc -o $(DERIVED)/pointer-test Sources/Core/PointerClick.swift Tests/PointerTests/main.swift
	@$(DERIVED)/pointer-test

test-clickables:
	@mkdir -p $(DERIVED)
	@swiftc -j$(JOBS) -o $(DERIVED)/clickables-test $(CLICKABLES_PURE) Sources/Core/AXReader.swift Sources/Nav/ScrollSpot.swift Tests/ClickablesTests/*.swift
	@$(DERIVED)/clickables-test
	@$(DERIVED)/clickables-test --corpus > $(DERIVED)/hits.txt
	@python3 scripts/hints-lab/score.py --test $(DERIVED)/hits.txt

# Where labels go on screens of any arrangement, and how they come and go on a real panel: no grant.
test-overlay:
	@mkdir -p $(DERIVED)
	@swiftc -o $(DERIVED)/overlay-test $(shell find Sources/Overlay -name '*.swift') Tests/OverlayTests/*.swift
	@$(DERIVED)/overlay-test

# The register paste's pasteboard loan, on a private named pasteboard: needs a login session, no grant.
test-pasteboard:
	@mkdir -p $(DERIVED)
	@swiftc -o $(DERIVED)/pasteboard-test Sources/Vim/Runtime/PasteboardLoan.swift Tests/PasteboardTests/main.swift
	@$(DERIVED)/pasteboard-test

# The beliefs file's reads, writes and migration, in a temporary directory and private defaults: no grant.
test-beliefs:
	@mkdir -p $(DERIVED)
	@swiftc -o $(DERIVED)/beliefs-test $(VIM_PURE) $(CORE_PURE) Sources/Vim/Runtime/Beliefs.swift Tests/BeliefsTests/main.swift
	@$(DERIVED)/beliefs-test

# The preferences' defaults, seeds and stored choices, in the argument domain and the test's own defaults, removed after: no grant.
test-prefs:
	@mkdir -p $(DERIVED)
	@swiftc -o $(DERIVED)/prefs-test Sources/Core/Prefs.swift Sources/Core/Mods.swift Sources/Core/ModeTrigger.swift Tests/PrefsTests/main.swift
	@$(DERIVED)/prefs-test

# Which handlers see a key, what ends an exclusive grab and how a held key is given back: no tap is created, no grant.
test-hub:
	@mkdir -p $(DERIVED)
	@swiftc -o $(DERIVED)/hub-test Sources/Core/HeldKey.swift Sources/Core/Synth.swift Sources/Core/KeyHandlers.swift Sources/Core/KeyEvent.swift Sources/Core/Mods.swift Sources/Core/InputSource.swift Tests/KeyHandlersTests/main.swift
	@$(DERIVED)/hub-test

# How long a mouse press is held for the main thread: posts nothing, no grant.
test-press:
	@mkdir -p $(DERIVED)
	@swiftc -o $(DERIVED)/press-test Sources/Core/PressHold.swift Sources/Core/Synth.swift Sources/Core/Log.swift Tests/PressHoldTests/main.swift
	@$(DERIVED)/press-test

# When the keyboard tap may be attempted, as a rule apart from the calls: no tap is created, no grant.
test-tap:
	@mkdir -p $(DERIVED)
	@swiftc -o $(DERIVED)/tap-test Sources/Core/TapStanding.swift Tests/TapStandingTests/main.swift
	@$(DERIVED)/tap-test

# Which Get Started step the Help window shows, when it opens by itself and on which tab: no window, no grant.
test-help:
	@mkdir -p $(DERIVED)
	@swiftc -o $(DERIVED)/help-test Sources/Core/TapStanding.swift Sources/Core/HelpGuide.swift Tests/HelpGuideTests/main.swift
	@$(DERIVED)/help-test

# The tap's key text, re-resolved where a poster's modifiers lag a key behind: reads the current layout, assumed U.S.-family.
test-keys:
	@mkdir -p $(DERIVED)
	@swiftc -o $(DERIVED)/keys-test Sources/Core/KeyEvent.swift Sources/Core/Mods.swift Sources/Core/InputSource.swift Tests/KeyEventTests/main.swift
	@$(DERIVED)/keys-test

# The release script's merge of a new update into the live Sparkle feed, on feeds built in memory.
test-appcast:
	@mkdir -p $(DERIVED)
	@swiftc -o $(DERIVED)/appcast-test scripts/appcast/Appcast.swift Tests/AppcastTests/main.swift
	@$(DERIVED)/appcast-test

gen:
	xcodegen generate

build: gen
	xcodebuild \
		-project $(PROJECT).xcodeproj \
		-scheme $(SCHEME) \
		-configuration $(CONFIG) \
		-derivedDataPath $(DERIVED) \
		$(SIGNING) \
		build

run: build
	open "$(APP)"

# The rm before ditto is load-bearing: ditto merges into an existing bundle, and a file left
# from an older build breaks the signature's seal.
release: gen
	xcodebuild \
		-project $(PROJECT).xcodeproj \
		-scheme $(SCHEME) \
		-configuration Release \
		-derivedDataPath $(DERIVED) \
		$(if $(BUILD),CURRENT_PROJECT_VERSION=$(BUILD)) \
		$(if $(VERSION),MARKETING_VERSION=$(VERSION)) \
		$(SIGNING) \
		build
	rm -rf $(RELAPP)
	ditto $(DERIVED)/Build/Products/Release/$(PROJECT).app $(RELAPP)
	codesign --verify --deep --strict $(RELAPP)
	@echo "Release app: $(RELAPP)"

# Stages an update in dist/ without publishing it: the zipped app, the appcast pointing at it and the cask.
dist: release
	CHANNEL=$(CHANNEL) scripts/sparkle-release.sh dist $(RELAPP) $(SPARKLE) $(DIST) $(TAP)

# Stages as dist does, then releases it on GitHub, where every installed copy's feed looks, and writes the cask to $(TAP).
publish: release
	CHANNEL=$(CHANNEL) scripts/sparkle-release.sh publish $(RELAPP) $(SPARKLE) $(DIST) $(TAP)

# Spares $(RELEASE): SMAppService records the path of the bundle its login item was registered from.
clean:
	rm -rf $(DERIVED) $(PROJECT).xcodeproj $(DIST)

distclean: clean
	rm -rf $(RELEASE)
