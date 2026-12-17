.PHONY: build app app-arm64 app-intel dmg run test icon clean

build:            ## Compile every target (debug)
	swift build

app:              ## Build and sign build/MacFan.app (release)
	scripts/build-app.sh

app-arm64:        ## Native Apple Silicon app
	MACFAN_ARCH=arm64 scripts/build-app.sh

app-intel:        ## Native Intel app
	MACFAN_ARCH=x86_64 scripts/build-app.sh

dmg:              ## Native app + DMG + SHA-256
	scripts/build-app.sh
	scripts/build-dmg.sh

run: app          ## Build the app and launch it
	open build/MacFan.app

test:             ## Run unit tests
	swift test

icon:             ## Regenerate Resources/AppIcon.icns
	scripts/make-icon.sh

clean:
	rm -rf .build build
