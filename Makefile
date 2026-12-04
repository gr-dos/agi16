# Build agi16.exe for 16-bit MS-DOS with Open Watcom, JWasm and libc16.
#   make                         fetch the pinned libc16 release into
#                                build/libc16, fetch and build the pinned
#                                JWasm, then build agi16.exe
#   make LIBC16_ROOT=../libc16   use a libc16 checkout built with its make
#   make test                    run tests/run.sh under DOSBox-X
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

test: agi16.exe
	sh tests/run.sh $(CURDIR)/agi16.exe

clean:
	rm -rf build/obj agi16.exe agi16.map *.err

.PHONY: test clean
