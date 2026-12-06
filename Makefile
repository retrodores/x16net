ASM ?= 64tass
PYTHON ?= python3
PROG8C ?= prog8c
BUILD := build
VERSION := $(shell cat VERSION)
.PHONY: all test check bindings examples network-program gopher-test-program gopher-display-program integration clean package
all: $(BUILD)/x16net.bin bindings
$(BUILD)/x16net.bin: src/x16net.asm
	mkdir -p $(BUILD)
	$(ASM) -q -a -B -C -Wall -Werror -Wno-error=long-branch --nostart -o $@ --labels=$(BUILD)/x16net.labels $<
bindings:
	$(PYTHON) tools/generate_bindings.py --check
test: all
	$(PYTHON) t/test_binary.py
check: test examples network-program gopher-test-program gopher-display-program
examples: all
	$(PROG8C) -target cx16 -out $(BUILD) -srcdirs prog8 examples/connect.p8
	$(PROG8C) -target cx16 -out $(BUILD) -srcdirs prog8 examples/abi_smoke.p8
	$(PROG8C) -target cx16 -out $(BUILD) -srcdirs prog8 examples/gopher.p8
	$(PROG8C) -target cx16 -out $(BUILD) -srcdirs prog8 examples/gopher_replay.p8
gopher-test-program: all
	$(PROG8C) -target cx16 -out $(BUILD) -srcdirs prog8 -srcdirs examples t/gopher_test.p8
gopher-display-program: all
	$(PROG8C) -target cx16 -out $(BUILD) -srcdirs prog8 -srcdirs examples t/gopher_view_test.p8
network-program: all
	$(PROG8C) -target cx16 -out $(BUILD) -srcdirs prog8 t/network_test.p8
integration: network-program
	$(PYTHON) t/run_network.py
package: check portable-gopher calypso-gopher
	mkdir -p $(BUILD)/x16net-$(VERSION)
	cp $(BUILD)/x16net.bin $(BUILD)/sockets.bin $(BUILD)/x16net-$(VERSION)/
	cp $(BUILD)/gopher.prg $(BUILD)/x16net-$(VERSION)/x16net-gopher.prg
	cp -r prog8 include docs examples diagnostics third_party README.md LICENSE $(BUILD)/x16net-$(VERSION)/
	cd $(BUILD) && tar -czf x16net-$(VERSION).tar.gz x16net-$(VERSION)
clean:
	rm -rf $(BUILD)

.PHONY: gopher-diagnostic gopher-comparison
gopher-diagnostic: all
	$(PROG8C) -target cx16 -out $(BUILD) -srcdirs prog8 -srcdirs examples/diagnostic -srcdirs examples -D GDIAG_ALTERNATE_TRANSPORT=0 -D GDIAG_COMPARE_ONLY=0 examples/gopher_diag.p8

gopher-comparison: all
	$(PROG8C) -target cx16 -o $(BUILD)/gcompare.prg -srcdirs prog8 -srcdirs examples/diagnostic -srcdirs examples -D GDIAG_ALTERNATE_TRANSPORT=0 -D GDIAG_COMPARE_ONLY=1 examples/gopher_diag.p8

.PHONY: gopher-timing
gopher-timing: all
	$(PROG8C) -target cx16 -o $(BUILD)/gtiming.prg -srcdirs prog8 -srcdirs examples/diagnostic -srcdirs examples -D GDIAG_ALTERNATE_TRANSPORT=0 -D GDIAG_COMPARE_ONLY=2 examples/gopher_diag.p8

.PHONY: gopher-kit fixture-check
fixture-check:
	$(PYTHON) tools/generate_gopher_fixture.py | diff -u examples/gopher_fixture_contract.p8 -

gopher-kit: fixture-check examples gopher-diagnostic gopher-comparison gopher-timing portable-gopher calypso-gopher gopher-diagnostic-parity
	$(PYTHON) tools/package_gopher_kit.py

.PHONY: portable-gopher
portable-gopher: all $(BUILD)/sockets.bin
	$(PROG8C) -target cx16 -out $(BUILD) -srcdirs prog8 examples/gopher_portable.p8
	$(PROG8C) -target cx16 -out $(BUILD) -srcdirs prog8 examples/socket_probe.p8

$(BUILD)/sockets.bin: src/sockets.asm
	mkdir -p $(BUILD)
	$(ASM) -q -a -B -C -Wall -Werror -Wno-error=long-branch --nostart -o $@ $<

.PHONY: calypso-gopher
calypso-gopher: all
	$(PROG8C) -target cx16 -out $(BUILD) -srcdirs prog8 -srcdirs third_party/gillham -srcdirs examples/calypso -srcdirs examples examples/calypso/gopher_calypso.p8

DIAGNOSTIC_MODULES := -srcdirs examples/diagnostic -srcdirs examples
DIAGNOSTIC_NAMES := gdiag gcompare gtiming
DIAGNOSTIC_MODE_gdiag := 0
DIAGNOSTIC_MODE_gcompare := 1
DIAGNOSTIC_MODE_gtiming := 2

.PHONY: gopher-diagnostic-parity
gopher-diagnostic-parity: $(addprefix diagnostic-calypso-,$(DIAGNOSTIC_NAMES)) $(addprefix diagnostic-sockets-,$(DIAGNOSTIC_NAMES))

define diagnostic_variants
.PHONY: $(addprefix diagnostic-$(1)-,$(DIAGNOSTIC_NAMES))
$(addprefix diagnostic-$(1)-,$(DIAGNOSTIC_NAMES)): diagnostic-$(1)-%: all $(2)
	mkdir -p $(BUILD)/$(1)
	$(PROG8C) -target cx16 -o $(BUILD)/$(1)/$$*.prg -srcdirs prog8 $(3) $(DIAGNOSTIC_MODULES) -D GDIAG_ALTERNATE_TRANSPORT=$(4) -D GDIAG_COMPARE_ONLY=$$(DIAGNOSTIC_MODE_$$*) examples/gopher_diag.p8
endef

$(eval $(call diagnostic_variants,calypso,,-srcdirs third_party/gillham -srcdirs examples/calypso,1))
$(eval $(call diagnostic_variants,sockets,$(BUILD)/sockets.bin,,2))
