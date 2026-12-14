SWIFT_TEST = swift test -Xswiftc -warnings-as-errors
.PHONY: help test release compare

help:
	@echo "make test       Run hidden tests and the reference form"
	@echo "make release    Repeat with optimization"
	@echo "make compare    VISIBLE. Run both drivers and verify their observations"

test:
	$(SWIFT_TEST)

release:
	$(SWIFT_TEST) -c release

compare:
	./Verification/compare.sh
