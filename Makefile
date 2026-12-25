BLOOD ?= blood
PREFIX ?= $(HOME)/.local
DESTDIR ?=
OUT ?= build/vein

.PHONY: check lint test build run install clean

check:
	$(BLOOD) check

lint:
	$(BLOOD) lint

test:
	$(BLOOD) test

build:
	mkdir -p build
	$(BLOOD) build vein.main -o $(OUT)

run: build
	./$(OUT)

install: build
	install -Dm755 $(OUT) "$(DESTDIR)$(PREFIX)/bin/vein"

clean:
	rm -rf build
