SHELL   := /bin/bash
APP     := Chalk
BUNDLE  := build/$(APP).app
BIN     := $(BUNDLE)/Contents/MacOS/$(APP)
CORE    := core/target/release/libcal_core.a
ICON    := app/Icon/Chalk.icns
SOURCES := $(wildcard app/Sources/*.swift)
ARCH    := $(shell uname -m)
TARGET  := $(ARCH)-apple-macos14.0

export PATH := $(HOME)/.cargo/bin:$(PATH)

.PHONY: all core app icon run test smoke bench clean

all: app

core:
	cd core && cargo build --release

$(CORE): $(wildcard core/src/*.rs) core/Cargo.toml
	$(MAKE) core

icon: tools/make-icon.swift
	@mkdir -p build
	swiftc -O -swift-version 5 tools/make-icon.swift -o build/make-icon
	./build/make-icon

$(ICON): tools/make-icon.swift
	$(MAKE) icon

app: $(CORE) app/Info.plist $(ICON) $(SOURCES) app/include/cal_core.h
	@mkdir -p "$(BUNDLE)/Contents/MacOS" "$(BUNDLE)/Contents/Resources"
	@cp app/Info.plist "$(BUNDLE)/Contents/Info.plist"
	@cp $(ICON) "$(BUNDLE)/Contents/Resources/Chalk.icns"
	swiftc -O -wmo -swift-version 5 -parse-as-library -target $(TARGET) \
		-import-objc-header app/include/cal_core.h \
		-L core/target/release -lcal_core \
		-framework SwiftUI -framework AppKit \
		$(SOURCES) -o "$(BIN)"
# Ad-hoc sign. Finder/iCloud can re-attach com.apple.FinderInfo to the bundle while we
# sign it, which codesign refuses; fall back to signing an xattr-free copy and swapping it in.
	@xattr -d com.apple.FinderInfo "$(BUNDLE)" 2>/dev/null || true
	@codesign --force --sign - "$(BUNDLE)" 2>/dev/null && exit 0; \
		rm -rf build/sign.app && ditto --norsrc --noextattr "$(BUNDLE)" build/sign.app && \
		codesign --force --sign - build/sign.app && \
		rm -rf "$(BUNDLE)" && mv build/sign.app "$(BUNDLE)"
	@echo "built $(BUNDLE)"

run: app
	open "$(BUNDLE)"

test:
	cd core && cargo test

smoke: $(CORE)
	@mkdir -p build
	swiftc -O -swift-version 5 -parse-as-library -target $(TARGET) \
		-import-objc-header app/include/cal_core.h \
		-L core/target/release -lcal_core \
		app/Sources/Core.swift tools/smoke.swift -o build/smoke
	./build/smoke

bench:
	cd core && cargo run --release --example bench

clean:
	rm -rf build core/target
	rm -f app/Icon/Chalk.icns app/Icon/Chalk-1024.png
