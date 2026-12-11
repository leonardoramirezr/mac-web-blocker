# WebBlocker — builds with the Xcode Command Line Tools only (swift build).
#
#   make            Build build/WebBlocker.app
#   make test       Run the unit tests
#   make install    Copy the app to /Applications and install the helper (asks for your password)
#   make uninstall  Remove the helper, its /etc/hosts entries and the app
#   make verify-ports  Check that the installed helper leaves ports 80/443 to other processes

APP_NAME    := WebBlocker
BUILD_DIR   := build
APP         := $(BUILD_DIR)/$(APP_NAME).app
DEBUG_APP   := $(BUILD_DIR)/debug/$(APP_NAME).app
HELPER      := Contents/Resources/Helper/com.webblocker.daemon
INSTALL_DIR ?= /Applications
DEV_DIR     := $(BUILD_DIR)/dev

# Swift Testing ships with the Command Line Tools, but SwiftPM does not find
# it there on its own (and the Foundation cross-import overlay is missing).
DEVELOPER_DIR := $(shell xcode-select -p 2>/dev/null)
ifneq (,$(findstring CommandLineTools,$(DEVELOPER_DIR)))
TESTING_FRAMEWORKS := $(DEVELOPER_DIR)/Library/Developer/Frameworks
TEST_FLAGS := -Xswiftc -F -Xswiftc $(TESTING_FRAMEWORKS) \
              -Xswiftc -Xfrontend -Xswiftc -disable-cross-import-overlays \
              -Xlinker -F -Xlinker $(TESTING_FRAMEWORKS) \
              -Xlinker -rpath -Xlinker $(TESTING_FRAMEWORKS)
endif

.PHONY: all app debug test verify-ports install uninstall icon snapshots dev-daemon dev-app clean

all: app

app:
	@./Scripts/build-app.sh

debug:
	@CONFIGURATION=debug OUTPUT_DIR="$(CURDIR)/$(BUILD_DIR)/debug" ./Scripts/build-app.sh

test:
	swift test $(TEST_FLAGS)

# Run as a normal user while the helper is installed and blocking is on: checks
# that other processes can still listen on ports 80/443 of every address.
verify-ports:
	python3 Scripts/verify-port-sharing.py

install: app
	@if [ -d "$(INSTALL_DIR)/$(APP_NAME).app" ]; then rm -rf "$(INSTALL_DIR)/$(APP_NAME).app"; fi
	cp -R "$(APP)" "$(INSTALL_DIR)/"
	sudo "$(INSTALL_DIR)/$(APP_NAME).app/$(HELPER)" install --app "$(INSTALL_DIR)/$(APP_NAME).app"
	@# Restart the app so it runs the new code, preferably under launchd.
	-@pkill -x $(APP_NAME) && sleep 1
	-@launchctl kickstart -k "gui/$$(id -u)/com.webblocker.agent" 2>/dev/null
	@sleep 1
	open "$(INSTALL_DIR)/$(APP_NAME).app"

uninstall:
	@if [ -x /Library/PrivilegedHelperTools/com.webblocker.daemon ]; then \
		sudo /Library/PrivilegedHelperTools/com.webblocker.daemon uninstall; \
	elif [ -x "$(INSTALL_DIR)/$(APP_NAME).app/$(HELPER)" ]; then \
		sudo "$(INSTALL_DIR)/$(APP_NAME).app/$(HELPER)" uninstall; \
	fi
	rm -rf "$(INSTALL_DIR)/$(APP_NAME).app"

icon:
	@./Scripts/generate-icon.sh

snapshots: debug
	"$(DEBUG_APP)/Contents/MacOS/$(APP_NAME)" --snapshot "$(BUILD_DIR)/snapshots"

# Development: a non-root helper that manages build/dev/hosts instead of
# /etc/hosts, with the block pages on ports 8080/8443. Run `make dev-app` in
# another terminal to connect the app to it.
dev-daemon:
	swift build --product webblockerd
	@mkdir -p "$(DEV_DIR)"
	@[ -f "$(DEV_DIR)/hosts" ] || cp /etc/hosts "$(DEV_DIR)/hosts"
	cd "$(DEV_DIR)" && "$(CURDIR)/.build/debug/webblockerd" run --socket helper.sock --state-dir state \
		--hosts-file hosts --block-address 127.0.0.1 --http-port 8080 --https-port 8443 --no-dns-flush

dev-app: debug
	@mkdir -p "$(DEV_DIR)"
	cd "$(DEV_DIR)" && WEBBLOCKER_SOCKET=helper.sock "$(CURDIR)/$(DEBUG_APP)/Contents/MacOS/$(APP_NAME)"

clean:
	rm -rf .build $(BUILD_DIR)
