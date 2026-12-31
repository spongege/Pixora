CC ?= cc
CFLAGS = -std=c11 -O2 -Wall -Wextra -Werror -ISources/PixoraCCores/include -DPIXORA_ENABLE_LIBRETRO=1
LDFLAGS = -lm -ldl

C_CORE_SOURCES = \
	Sources/PixoraCCores/px_ring_buffer.c \
	Sources/PixoraCCores/px_chip8.c \
	Sources/PixoraCCores/gb/px_gb_mmu.c \
	Sources/PixoraCCores/gb/px_gb_cpu.c \
	Sources/PixoraCCores/gb/px_gb_ppu.c \
	Sources/PixoraCCores/gb/px_gb_apu.c \
	Sources/PixoraCCores/gb/px_gb.c \
	Sources/PixoraCCores/nes/px_nes_mappers.c \
	Sources/PixoraCCores/nes/px_nes_cpu.c \
	Sources/PixoraCCores/nes/px_nes_ppu.c \
	Sources/PixoraCCores/nes/px_nes_apu.c \
	Sources/PixoraCCores/nes/px_nes.c \
	Sources/PixoraCCores/px_libretro_host.c

UNAME_S := $(shell uname -s)
ifeq ($(UNAME_S),Darwin)
    SHARED_EXT := dylib
    SHARED_FLAGS := -dynamiclib -fPIC
else
    SHARED_EXT := so
    SHARED_FLAGS := -shared -fPIC
endif

.PHONY: test-c test-prod-cores cores-linux cores-macos cores-ios clean build-macos test-swift xcodegen app-macos ipa-ios

test-c:
	$(CC) $(CFLAGS) $(SHARED_FLAGS) Tests/CCoresTests/mock_libretro_core.c -o Tests/CCoresTests/mock_libretro_core.$(SHARED_EXT)
	$(CC) $(CFLAGS) -DMOCK_LIBRETRO_PATH=\"./Tests/CCoresTests/mock_libretro_core.$(SHARED_EXT)\" $(C_CORE_SOURCES) Tests/CCoresTests/test_cores.c -o Tests/CCoresTests/test_cores $(LDFLAGS)
	./Tests/CCoresTests/test_cores

cores-linux:
	./scripts/build-cores.sh --platform linux

cores-macos:
	./scripts/build-cores.sh --platform macos

cores-ios:
	./scripts/build-cores.sh --platform ios

CORE_DIR ?= $(CURDIR)/build/cores/linux
test-prod-cores: cores-linux
	$(MAKE) test-installed-cores

.PHONY: test-installed-cores
test-installed-cores:
	$(CC) $(CFLAGS) Sources/PixoraCCores/px_ring_buffer.c Sources/PixoraCCores/px_libretro_host.c Tests/CCoresTests/test_production_cores.c Tests/CCoresTests/test_homebrew.c -o Tests/CCoresTests/test_production_cores $(LDFLAGS)
	python3 Tests/CCoresTests/run_production_tests.py Tests/CCoresTests/test_production_cores "$(CORE_DIR)"

build-macos:
	swift build -c release

test-swift:
	swift test

app-macos:
	./scripts/build-macos-app.sh

ipa-ios:
	./scripts/build-ios-ipa.sh

xcodegen:
	./scripts/generate-xcode-project.sh

clean:
	rm -f Tests/CCoresTests/test_cores Tests/CCoresTests/test_production_cores Tests/CCoresTests/mock_libretro_core.so Tests/CCoresTests/mock_libretro_core.dylib
	rm -rf .build build
