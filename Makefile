# SPDX-FileCopyrightText: 2026 AppKitTesting contributors
# SPDX-License-Identifier: MPL-2.0

SWIFT_TEST = ./Verification/test.sh
SWIFTLINT_VERSION = 0.65.1
SWIFTLINT_SHA256 = c1e429b0599cf1b516f369a2d9ec04eaf0e436f3c12b637df8851fa52ff694d0
SWIFTLINT_BIN = .build/swiftlint/$(SWIFTLINT_VERSION)/swiftlint
SDK ?= $(shell xcrun --sdk macosx --show-sdk-path)
EXAMPLE = Examples/Tags
SWIFT_FILES = Package.swift Sources Tests Verification $(EXAMPLE)/Package.swift $(EXAMPLE)/Sources $(EXAMPLE)/Tests

.PHONY: help capabilities test test-default release examples diagnostics docs docs-site swiftlint lint check coverage sanitize sdk-check measure measure-components measure-windows sampling stress replay compatibility appearances drawing layout-study desktop-probe caret-study checkbox-study fitted-study compare

help:
	@echo "make test          Run quiet tests and verify every test finished"
	@echo "make test-default  Check library and examples using swift test’s default scheduling"
	@echo "make docs          Build searchable DocC archives for both products"
	@echo "make docs-site     Preview versioned DocC for the checkout and releases since 0.4.0"
	@echo "make diagnostics   Check caller locations and attachments in a disposable failing consumer"
	@echo "make release       Run the quiet suite with optimization"
	@echo "make examples      Test Swift Testing and XCTest from a separate package"
	@echo "make swiftlint     Run strict SwiftLint checks (downloads the pinned tool on first use)"
	@echo "make lint          Check Swift formatting, SwiftLint and verification scripts"
	@echo "make check         Run lint, Debug tests under both schedules, examples, Release and replay"
	@echo "make coverage      Report library coverage from the verified quiet tests"
	@echo "make sanitize      Check fresh Address Sanitizer and Thread Sanitizer builds"
	@echo "make sdk-check     Test Release library and examples with SDK=/path/to/MacOSX.sdk"
	@echo "make measure-components  Time 16 quiet component checks with fresh fixtures in Debug and Release"
	@echo "make measure-windows  Compare hidden window lifetime in plain AppKit and AppKitTesting"
	@echo "make measure       Measure Release presses, clicks, double-clicks, drags, selection, editing and table snapshots"
	@echo "make sampling      Compare transient warnings with sampled absence in 2,800 quiet trials"
	@echo "make stress        Check scoped queries, editor sequences, 16 active windows, table navigation, 64 drag paths and 90,959 alterations per stepper configuration"
	@echo "make capabilities  Print machine-readable commands and limits"
	@echo "make replay        Compare a fresh hidden run with recorded results and platform contracts"
	@echo "make compatibility Run the same comparison and require both historical Git commits"
	@echo "make appearances   Replay in four AppKit appearances and check fixture release"
	@echo "make drawing       Compare offscreen archive fills with saved XCUITest readings in four appearances"
	@echo "make layout-study  Compare 1,752 label fit observations with local AppKit drawings"
	@echo "make desktop-probe VISIBLE. Check clicks and typing on one task form before a comparison"
	@echo "make caret-study   VISIBLE. Compare 193 center clicks and edits with both local caret modes"
	@echo "make checkbox-study VISIBLE. Compare 504 checkbox clicks near tracking edges and overlays"
	@echo "make fitted-study  VISIBLE. Compare 512 clicks on fitted buttons and switches"
	@echo "make compare       VISIBLE. XCUITest uses the desktop and checks paired results"

capabilities:
	@cat capabilities.json

test:
	$(SWIFT_TEST)

test-default:
	$(SWIFT_TEST) --default-scheduling
	$(SWIFT_TEST) --package-path $(EXAMPLE) --default-scheduling

release:
	$(SWIFT_TEST) -c release

examples:
	$(SWIFT_TEST) --package-path $(EXAMPLE)

docs:
	./Verification/docs.sh

docs-site:
	./Verification/docs-site.sh


diagnostics:
	./Verification/test-diagnostics.sh

# Keep the tool out of both package manifests. Publish only a verified binary.
$(SWIFTLINT_BIN):
	@mkdir -p "$(@D)"
	@set -eu; \
	tmp=$$(mktemp -d "$(@D)/download.XXXXXXXX"); \
	trap 'rm -rf "$$tmp"' EXIT; \
	curl -fsSL --retry 3 "https://github.com/realm/SwiftLint/releases/download/$(SWIFTLINT_VERSION)/portable_swiftlint.zip" -o "$$tmp/tool.zip"; \
	echo "$(SWIFTLINT_SHA256)  $$tmp/tool.zip" | shasum -a 256 -c -; \
	unzip -q "$$tmp/tool.zip" -d "$$tmp"; \
	mv "$$tmp/swiftlint" "$@"

swiftlint: $(SWIFTLINT_BIN)
	$(SWIFTLINT_BIN) lint --strict --quiet --no-cache --config .swiftlint.yml

lint: swiftlint
	swift format lint --strict --recursive $(SWIFT_FILES)
	python3 -B Verification/test_runtime_warnings.py
	python3 -B Verification/test_ci_guards.py
	python3 -B Verification/test_release_summary.py
	python3 -B Verification/Migration/test_validate.py
	python3 -B Verification/MoonRabbit/test_study.py

check: lint test test-default examples release replay

coverage:
	$(SWIFT_TEST) --coverage

sanitize:
	$(SWIFT_TEST) --sanitize address
	$(SWIFT_TEST) --sanitize thread --default-scheduling

sdk-check:
	$(SWIFT_TEST) -c release --sdk "$(SDK)"
	$(SWIFT_TEST) -c release --sdk "$(SDK)" --package-path $(EXAMPLE)

measure-components:
	./Verification/measure-components.sh

measure-windows:
	./Verification/measure-windows.sh

measure:
	APPKIT_TESTING_MEASURE=1 $(SWIFT_TEST) -c release --filter 'measurePressesAcrossFormSizes|measureDragsAcrossFormSizes|measureSelectionsAcrossFormSizes|EditingSequenceTests|measureSnapshotsAcrossTableSizes'

sampling:
	APPKIT_TESTING_SAMPLING=1 $(SWIFT_TEST) -c release --filter AbsenceSamplingTests

stress:
	APPKIT_TESTING_STRESS=1 $(SWIFT_TEST) -c release --filter 'QuerySequenceTests|EditingSequenceTests|DirectionalEditingTests|CaretLayoutTests|FieldHandoffTests|InterleavedEditorTests|TableSequenceTests|dragSpacingCanSkipTheTuesdayPreview|ComparisonStressTests|StepperContractTests'

replay:
	./Verification/replay.sh

compatibility:
	./Verification/replay.sh --matrix

appearances:
	./Verification/replay.sh --appearances

drawing:
	./Verification/replay.sh --drawing

layout-study:
	APPKIT_TESTING_LAYOUT=1 $(SWIFT_TEST) -c release --filter LabelDrawingTests

desktop-probe:
	./Verification/compare.sh --probe

caret-study:
	./Verification/compare.sh --carets

checkbox-study:
	./Verification/compare.sh --checkboxes

fitted-study:
	./Verification/compare.sh --fitted

compare:
	./Verification/compare.sh
