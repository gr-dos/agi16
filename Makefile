# Build agi16.exe for 16-bit MS-DOS with Open Watcom, JWasm and libc16.
#   make                         fetch the pinned libc16 release into
#                                build/libc16, fetch and build the pinned
#                                JWasm, then build agi16.exe
#   make LIBC16_ROOT=../libc16   use a libc16 checkout built with its make
#   make test                    build tests/dos/state.exe as build/state.exe
#                                and run tests/run.sh under DOSBox-X
#   make check                   check the fixture baseline (host only)
#   make cmdtab                  regenerate src/cmdtab.c from docs/COVERAGE.md
#   make fixtures-report         regenerate tests/fixtures/opcodes.tsv
#                                and SHA256SUMS after updating fixtures
#
# agi16 uses the large memory model (docs/MEMORY.md): it is compiled with
# -ml and linked against libc16's LIBC16L.LIB only (libc16's docs/ABI.md),
# with the Open Watcom snapshot libc16 was built with. Assembly modules
# (src/*.asm) are assembled with JWasm, pinned and patched as in GR-DOS
# and libc16 (scripts/fetch-jwasm), with -D__LARGE__ like libc16's members.

LIBC16_ROOT ?= build/libc16
# A release tree, or a checkout, whose make stages the same layout in
# build/stage.
LIBC16_DIR  := $(if $(wildcard $(LIBC16_ROOT)/build/stage/VERSION),$(LIBC16_ROOT)/build/stage,$(LIBC16_ROOT))
LIBC16      := $(LIBC16_DIR)/lib/LIBC16L.LIB
TOOLS_ENV   := build/tools.env
WATCOM_ENV   = . ./$(TOOLS_ENV) && PATH=$$WATCOM/binl64:$$PATH

VERSION := $(shell cat VERSION)

CC      = wcc
CFLAGS  = -q -zq -zl -zld -x -ml -0 -os -s -bt=dos -wx -we \
          -I$(LIBC16_DIR)/include -Isrc '-DVERSION="$(VERSION)"'
JWFLAGS = -q -D__LARGE__

C_SRCS   := $(wildcard src/*.c)
ASM_SRCS := $(wildcard src/*.asm)
OBJS     := $(patsubst src/%.c,build/obj/%.obj,$(C_SRCS)) \
            $(patsubst src/%.asm,build/obj/%.obj,$(ASM_SRCS))

agi16.exe: $(OBJS) $(LIBC16) $(TOOLS_ENV)
	$(WATCOM_ENV) && wlink option quiet, nodefaultlibs, map=agi16.map \
	  format dos name $@ $(foreach o,$(OBJS),file $(o)) library $(LIBC16)

build/obj/%.obj: src/%.c $(wildcard src/*.h) VERSION $(LIBC16) $(TOOLS_ENV)
	mkdir -p $(@D)
	$(WATCOM_ENV) && $(CC) $(CFLAGS) -fo=$@ $<

build/obj/%.obj: src/%.asm $(TOOLS_ENV)
	mkdir -p $(@D)
	. ./$(TOOLS_ENV) && "$$JWASM" $(JWFLAGS) -Fo$@ $<

# The machine-state harness (docs/ARCHITECTURE.md), a separate DOS
# program built the same way. It shares src/video.asm.
STATE_OBJS := build/obj/tests/state.obj build/obj/tests/stateio.obj build/obj/video.obj

build/state.exe: $(STATE_OBJS) $(LIBC16) $(TOOLS_ENV)
	$(WATCOM_ENV) && wlink option quiet, nodefaultlibs \
	  format dos name $@ $(foreach o,$(STATE_OBJS),file $(o)) library $(LIBC16)

build/obj/tests/%.obj: tests/dos/%.c src/video.h $(LIBC16) $(TOOLS_ENV)
	mkdir -p $(@D)
	$(WATCOM_ENV) && $(CC) $(CFLAGS) -fo=$@ $<

build/obj/tests/%.obj: tests/dos/%.asm $(TOOLS_ENV)
	mkdir -p $(@D)
	. ./$(TOOLS_ENV) && "$$JWASM" $(JWFLAGS) -Fo$@ $<

# The pinned libc16 release (scripts/fetch-libc16). A LIBC16_ROOT given
# on the command line must already be built.
ifeq ($(LIBC16_ROOT),build/libc16)
$(LIBC16): scripts/fetch-libc16
	scripts/fetch-libc16 $(LIBC16_ROOT)
endif

# The paths of JWasm and of the Open Watcom snapshot libc16 names, as
# shell assignments.
$(TOOLS_ENV): $(LIBC16) scripts/fetch-jwasm $(wildcard patches/jwasm/*.patch)
	mkdir -p build
	jwasm=$$(scripts/fetch-jwasm $(CURDIR)/build/tools) \
	  && watcom=$$(sh $(LIBC16_DIR)/tools/fetch-watcom $(CURDIR)/build/tools) \
	  && printf 'JWASM=%s\nWATCOM=%s\nexport WATCOM\n' "$$jwasm" "$$watcom" > $@

# The executable size gate (docs/MEMORY.md, "Executable size").
EXE_MAX := 65536

test: agi16.exe build/state.exe
	@size=$$(wc -c < agi16.exe); echo "agi16.exe: $$size bytes (limit $(EXE_MAX))"; \
	  [ $$size -le $(EXE_MAX) ] || { echo "agi16.exe is larger than $(EXE_MAX) bytes" >&2; exit 1; }
	sh tests/run.sh $(CURDIR)/agi16.exe $(CURDIR)/build/state.exe
	@# agi16 against the approved oracle screenshots (tests/expect/screens):
	@# every scenario screenshot must have an approved 2.936 one
	d=$$(mktemp -d "$${TMPDIR:-/tmp}/agi16-approved.XXXXXX") \
	  && python3 -I scripts/oracle-compare --require-approved agi16.exe \
	    "$$d/out" approved \
	  && rm -rf "$$d"

# The fixture baseline (tests/fixtures/README.md): the checksums match and
# the command report regenerates identically.
FIXTURES := hello room ego world

# It also checks that src/cmdtab.c is what scripts/gen-cmdtab makes of
# docs/COVERAGE.md, that bad command tables are rejected
# (tests/host/tables.sh), that scripts/dump-diff reports differences by
# name (tests/host/dumpdiff.sh), that the oracle tools decode screenshots
# and compare screens (tests/host/oracle.sh), that tests/expect/qpri/MANIFEST still names the
# fixture pictures behind the qpri games (scripts/qpri-manifest,
# tests/host/qpri.sh), that tests/expect/screens/MANIFEST still has each
# scenario screenshot's key (scripts/screens-manifest,
# tests/host/screens.sh), and that only src/dosio.c does file I/O, so that every DOS
# file call is checked for critical errors (docs/HARDWARE.md).
FILE_IO := \b(_dos_(open|creat|read|write|close)|fopen|freopen|open|creat|read|write|lseek|close|remove|unlink|rename|chsize)[[:space:]]*\(

check:
	@! grep -nE '$(FILE_IO)' $(filter-out src/dosio.c,$(wildcard src/*.c)) \
	  || { echo "file I/O outside src/dosio.c (docs/HARDWARE.md, \"Critical errors\")" >&2; exit 1; }
	python3 -I scripts/gen-cmdtab docs/COVERAGE.md | diff -u src/cmdtab.c - \
	  || { echo "src/cmdtab.c is out of date: make cmdtab" >&2; exit 1; }
	sh tests/host/tables.sh
	sh tests/host/dumps.sh
	sh tests/host/dumpdiff.sh
	sh tests/host/oracle.sh
	sh tests/host/harness.sh
	python3 -I scripts/qpri-manifest
	sh tests/host/qpri.sh
	python3 -I scripts/screens-manifest
	sh tests/host/screens.sh
	cd tests/fixtures && sha256sum --quiet -c SHA256SUMS
	python3 -I scripts/agi-opcodes $(addprefix tests/fixtures/,$(FIXTURES)) \
	  | diff -u tests/fixtures/opcodes.tsv -

cmdtab:
	python3 -I scripts/gen-cmdtab docs/COVERAGE.md > src/cmdtab.c

fixtures-report:
	python3 -I scripts/agi-opcodes $(addprefix tests/fixtures/,$(FIXTURES)) \
	  > tests/fixtures/opcodes.tsv
	cd tests/fixtures && find $(FIXTURES) -type f | LC_ALL=C sort \
	  | xargs sha256sum > SHA256SUMS

clean:
	rm -rf build/obj build/state.exe agi16.exe agi16.map *.err

.PHONY: test check cmdtab fixtures-report clean
