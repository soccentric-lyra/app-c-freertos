#
# Makefile - Top-level build, clean and flash for the FreeRTOS demo application
#
# Author:  Sandesh Ghimire <sandesh@soccentric.com>
# Target:  NUCLEO-F767ZI (STM32F767ZI)
#
# The firmware is built with CMake + Ninja inside the stm32-dev container
# (DCON-001), the same way as scripts/build.sh. Flashing and debugging also
# run in the container by default; set NATIVE=1 to use the host's OpenOCD,
# GDB and picocom instead (scripts/install-tools.sh).
#
#   make                build the firmware (same as make build)
#   make build          configure (if needed) and build
#   make clean          remove the build directory
#   make rebuild        clean, then build
#   make flash          build, then upload demo.img through BOOT (bootctl)
#   make erase-all      erase the whole flash (asks for confirmation)
#   make reset          reset the board
#   make debug          build, flash, then GDB halted at reset
#   make gdbserver      OpenOCD GDB server on :3333
#   make serial         serial console on the ST-LINK VCP (115200 8N1)
#   make lint           clang-tidy static analysis
#   make lint-strict    clang-tidy, failing on any finding
#   make cppcheck       cppcheck static analysis (host tool)
#   make boot-contract  check the BOOT layout constants (host Python)
#   make test-host      build and run the portable host unit tests
#   make coverage-host  run the host tests with gcov coverage
#   make format         format src/ and board/ with clang-format
#   make probe          detect the ST-LINK and the target chip
#   make size           show the firmware size
#   make docs           build the Doxygen API documentation
#   make image          build the stm32-dev Docker image
#   make help           show this help
#
# Variables (override on the command line, e.g. make BUILD_TYPE=Debug):
#   BUILD_TYPE   Release | Debug                       (Release, as build.sh)
#   NATIVE       1 = flash/debug/serial with host tools (0)
#   BOOTCTL      bootctl.py used by make flash
#                (default ../bootloader/tools/bootctl.py)
#   PORT         serial port for make flash (default: bootctl auto-detect)
#   CLANG_FORMAT clang-format binary used by make format (clang-format)
#

# Windows: run every recipe under Git's POSIX sh, also from cmd.exe or
# PowerShell with only Git\cmd on PATH. Otherwise native make falls back to
# cmd.exe, which cannot run the recipes (quotes, pipes, find, rm -rf), and
# `sh scripts/...` is not found. Git's usr\bin goes first on PATH so find,
# sort and friends are the POSIX tools, not the Windows ones of the same name.
ifeq ($(OS),Windows_NT)
ifneq ($(origin SHELL),command line)
GIT_USR_BIN := $(firstword \
  $(if $(wildcard C:/Program?Files/Git/usr/bin/sh.exe),C:/Program?Files/Git/usr/bin) \
  $(if $(wildcard $(subst \,/,$(LOCALAPPDATA))/Programs/Git/usr/bin/sh.exe),$(subst \,/,$(LOCALAPPDATA))/Programs/Git/usr/bin) \
  $(if $(wildcard C:/msys64/usr/bin/sh.exe),C:/msys64/usr/bin))
ifneq ($(GIT_USR_BIN),)
SHELL := $(subst ?, ,$(GIT_USR_BIN))/sh.exe
export PATH := $(subst /,\,$(subst ?, ,$(GIT_USR_BIN)));$(PATH)
endif
endif
endif

BUILD_TYPE ?= Release
NATIVE     ?= 0

BUILD_DIR  := build
ELF        := $(BUILD_DIR)/app.elf
IMAGE      := $(BUILD_DIR)/demo.img
# Gow make on Windows runs a simple recipe line itself instead of through a
# shell, and the MSYS bash.exe it starts that way exits 1 without running the
# script at all - no output, no status.  Prefixing the command with `sh` (Git
# Bash's own sh) takes the path make needs, so the script runs and its exit
# status is kept.  Linux and macOS start the scripts directly, as before.
ifeq ($(OS),Windows_NT)
DEV        := sh scripts/docker-dev.sh
SERIAL_CMD := sh scripts/serial.sh
else
DEV        := scripts/docker-dev.sh
SERIAL_CMD := scripts/serial.sh
endif
OPENOCD    := openocd -f board/st_nucleo_f7.cfg
BOOTCTL    ?= $(firstword $(wildcard ../bootloader/tools/bootctl.py ../../bootloader/bootloader/tools/bootctl.py) ../bootloader/tools/bootctl.py)
BOOT_DIR   ?= $(patsubst %/tools/bootctl.py,%,$(BOOTCTL))
SIGN_KEY   ?= $(BOOT_DIR)/keys/dev-signing-key.pem
SECURITY_COUNTER ?= 3
SIGNED     := $(IMAGE:.img=-signed.img)
PORT       ?=
# Git Bash resolves python3 to the Microsoft Store stub, which exits non-zero;
# Windows has the interpreter as python.
PYTHON     ?= $(if $(filter Windows_NT,$(OS)),python,python3)
CLANG_FORMAT ?= clang-format

# Hand-written sources only; generated headers and third_party are not
# formatted here.
ifeq ($(OS),Windows_NT)
# Native make runs $(shell) through cmd.exe, where find is the Windows
# find.exe; ask Git's shell to run the same command instead.
FORMAT_SOURCES := $(shell sh -c "find src board -type f \( -name '*.c' -o -name '*.h' \) -not -path 'src/generated/*'")
else
FORMAT_SOURCES := $(shell find src board -type f \( -name '*.c' -o -name '*.h' \) -not -path 'src/generated/*')
endif

.DEFAULT_GOAL := all

# Build the Docker development image before any containerized app build.
.PHONY: docker-image
docker-image: docker-install ## Build the Docker image only if missing
	@$(DEV) ensure-image

.PHONY: all build configure clean rebuild lint lint-strict cppcheck boot-contract \
        test-host coverage-host format flash erase-all reset debug gdbserver \
        serial probe size docs image help

all: build

# Reconfigure when the build directory is new or the build type changed;
# otherwise let Ninja's own dependency tracking decide what to rebuild.
configure: docker-image
	@if ! grep -qx "CMAKE_BUILD_TYPE:STRING=$(BUILD_TYPE)" $(BUILD_DIR)/CMakeCache.txt 2>/dev/null; then \
		echo "Configuring $(BUILD_TYPE) build in $(BUILD_DIR)/"; \
		$(DEV) run cmake -S /work -B /work/$(BUILD_DIR) -G Ninja -DCMAKE_BUILD_TYPE=$(BUILD_TYPE); \
	fi

build: configure
	$(DEV) run cmake --build /work/$(BUILD_DIR)

clean:
	rm -rf $(BUILD_DIR)

rebuild: clean
	@"$(MAKE)" --no-print-directory build

# clang-tidy needs the compile commands from a configured build tree.  Set the
# strict flag explicitly so a previous `make lint-strict` does not leak into a
# later, non-strict run.
lint: configure
	$(DEV) run cmake -S /work -B /work/$(BUILD_DIR) -G Ninja -DAPP_LINT_STRICT=OFF
	$(DEV) run cmake --build /work/$(BUILD_DIR) --target clang-tidy

lint-strict:
	$(DEV) run cmake -S /work -B /work/$(BUILD_DIR) -G Ninja -DAPP_LINT_STRICT=ON
	$(DEV) run cmake --build /work/$(BUILD_DIR) --target clang-tidy

# cppcheck is a host tool (scripts/install-tools.sh), like clang-format.
cppcheck:
	@command -v cppcheck >/dev/null 2>&1 || { \
		echo "error: cppcheck not installed"; exit 1; }
	scripts/cppcheck.sh

boot-contract:
	$(PYTHON) scripts/check_boot_contract.py

# Host tests cover crc32 and HWLINK framing without Docker or an ARM toolchain.
test-host:
	scripts/test-host.sh

coverage-host:
	scripts/test-host.sh --coverage

# clang-format is a host tool (scripts/install-tools.sh), like doxygen.
format:
	@command -v $(CLANG_FORMAT) >/dev/null 2>&1 || { \
		echo "error: clang-format not installed"; exit 1; }
	$(CLANG_FORMAT) -i $(FORMAT_SOURCES)
	@echo "format: $(FORMAT_SOURCES)"

# A-6: never program the raw ELF into a slot. BOOT only starts an image
# that has its 256-byte header, metadata and records, which bootctl writes.
flash: build
	@test -f $(IMAGE) || { echo "error: $(IMAGE) not found, run make build"; exit 1; }
	@test -f $(BOOTCTL) || { echo "error: $(BOOTCTL) not found; set BOOTCTL=/path/to/bootctl.py"; exit 1; }
	@test -f $(SIGN_KEY) || { echo "error: $(SIGN_KEY) not found; set SIGN_KEY=/path/to/key.pem"; exit 1; }
	$(PYTHON) $(BOOT_DIR)/tools/mkimage.py --sign $(IMAGE) --key $(SIGN_KEY) \
		--security-counter $(SECURITY_COUNTER) --output $(SIGNED)
	$(PYTHON) $(BOOTCTL) $(if $(PORT),--port $(PORT),) update $(SIGNED) --activate

ERASE_CMD = $(if $(filter 1,$(NATIVE)),$(OPENOCD) -c "init; reset halt; flash erase_sector 0 0 last; exit",$(DEV) erase)

erase-all:
	@echo "WARNING: this erases the whole flash: BOOT, both metadata sectors"
	@echo "         and both application slots."
	@printf "Type 'yes' to continue: " && read answer && [ "$$answer" = "yes" ]
	$(ERASE_CMD)

size:
	@test -f $(ELF) || { echo "error: $(ELF) not found, run make build"; exit 1; }
	$(DEV) run arm-none-eabi-size /work/$(ELF)

# Doxygen is a host tool (scripts/install-tools.sh or the stm32-dev image).
docs:
	@command -v doxygen >/dev/null 2>&1 || { echo "error: doxygen not installed"; exit 1; }
	doxygen Doxyfile
	@echo "docs: docs/doxygen/html/index.html"

image:
	$(DEV) build

ifeq ($(NATIVE),1)

reset:
	$(OPENOCD) -c "init; reset run; exit"

debug: build
	$(OPENOCD) -l $(BUILD_DIR)/openocd.log & ocd=$$!; \
	trap 'kill $$ocd 2>/dev/null' EXIT; sleep 1; \
	gdb-multiarch -q $(ELF) -ex "target extended-remote :3333" -ex "monitor reset halt" -ex load

gdbserver:
	$(OPENOCD)

serial:
	$(SERIAL_CMD)

probe:
	st-info --probe

else

reset:
	$(DEV) reset

debug: build
	$(DEV) debug $(ELF) --load

gdbserver:
	$(DEV) gdbserver

serial:
	$(DEV) serial

probe:
	$(DEV) probe

endif

help:
	@sed -n "/^#   make/p; /^# Variables/,/^#$$/p" $(firstword $(MAKEFILE_LIST)) | sed "s/^# \{0,1\}//"

# Host prerequisites. Never uses sudo: Docker must already be installed and
# the current user must be in the docker group. Everything else (buildx,
# emulation, toolchains) is fetched through Docker into $$HOME.
.PHONY: setup docker-install
setup: docker-install ## Prepare host: Docker (installed if missing), buildx, emulation
	@docker buildx version >/dev/null 2>&1 || { \
		echo "Installing docker buildx plugin into $$HOME/.docker/cli-plugins..."; \
		mkdir -p "$$HOME/.docker/cli-plugins" && \
		c=$$(docker create docker/buildx-bin /buildx) && \
		docker cp "$$c:/buildx" "$$HOME/.docker/cli-plugins/docker-buildx" && \
		docker rm "$$c" >/dev/null; }
	@echo "Host is ready."

docker-install: ## Install Docker if missing, add the user to docker group, verify access
	@bash scripts/docker-install.sh

# Standard fleet targets: every repository exposes setup/build/test/lint.
.PHONY: test
test: boot-contract

# Standard fleet target: run the same stages as .basecamp.yml locally.
.PHONY: ci
ci: ## Run the Basecamp pipeline stages locally (setup, build, test, lint)
	@./bootstrap.sh

# Release targets (moved here from the old .gitlab-ci.yml so .basecamp.yml is the single CI definition).
.PHONY: package release
package: build
	@mkdir -p dist
	ci/package.py --name app-c-freertos --version "$$(ci/version.sh)" build/app.elf build/app.bin build/app.hex build/app.map build/demo.img README.md LICENSE

release: package
	@[ -n "$$GITHUB_RELEASE_TOKEN" ] || { echo "release: GITHUB_RELEASE_TOKEN is not set"; exit 1; }
	GITHUB_TOKEN="$$GITHUB_RELEASE_TOKEN" python3 ci/github_release.py --tag "$$(git describe --tags --abbrev=0 2>/dev/null || echo v$$(ci/version.sh))" --version "$$(ci/version.sh)" dist/*
