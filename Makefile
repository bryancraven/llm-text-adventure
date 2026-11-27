APP := Folio.app

.PHONY: build app run engine clean

build:
	swift build

app: build
	rm -rf $(APP)
	mkdir -p $(APP)/Contents/MacOS $(APP)/Contents/Resources
	cp .build/debug/Folio $(APP)/Contents/MacOS/Folio
	cp -R .build/debug/Folio_Folio.bundle $(APP)/Contents/Resources/
	cp Support/Info.plist $(APP)/Contents/Info.plist

run: app
	FOLIO_SESSIONS="$(CURDIR)/sessions" "$(CURDIR)/$(APP)/Contents/MacOS/Folio" >/tmp/folio.log 2>&1 &

# The key stays in this process. Launch it as: withmeta python3 backend/app.py
engine:
	withmeta python3 backend/app.py

clean:
	swift package clean
	rm -rf $(APP)
