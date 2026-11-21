CONFIGURATION ?= release
export CONFIGURATION

.PHONY: build test app run clean

build:
	swift build

test:
	swift test

app:
	./Scripts/package-app.sh

run:
	-pkill -x LazyClick
	@sleep 1
	@$(MAKE) app
	@open -n build/LazyClick.app

clean:
	swift package clean
	rm -rf build/LazyClick.app Mic/build
