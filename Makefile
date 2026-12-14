SWIFT_TEST = swift test -Xswiftc -warnings-as-errors
EXAMPLE = Examples/Tags
SWIFT_FILES = Package.swift Sources Tests Verification $(EXAMPLE)/Package.swift $(EXAMPLE)/Sources $(EXAMPLE)/Tests

.PHONY: help capabilities test release examples lint check compare

help:
	@echo "make test          Run the quiet SwiftPM suite"
	@echo "make release       Run the quiet suite with optimization"
	@echo "make examples      Test Swift Testing and XCTest from a separate package"
	@echo "make lint          Check Swift formatting and lint"
	@echo "make check         Run all quiet checks above"
	@echo "make capabilities  Print machine-readable commands and limits"
	@echo "make compare       VISIBLE. XCUITest uses the desktop and checks paired results"

capabilities:
	@cat capabilities.json

test:
	$(SWIFT_TEST)

release:
	$(SWIFT_TEST) -c release

examples:
	$(SWIFT_TEST) --package-path $(EXAMPLE)

lint:
	swift format lint --strict --recursive $(SWIFT_FILES)

check: lint test examples release

compare:
	./Verification/compare.sh
