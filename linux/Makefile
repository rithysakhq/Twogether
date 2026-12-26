PREFIX ?= /usr/local
APPDIR = $(DESTDIR)$(PREFIX)/lib/twogether
APPLICATION = app.twogether.Letters.Local
MODULES = twogether.py stationery.py keyring_store.py letters.py pages.py playback.py recording.py

.PHONY: test run install
test:
	python3 -B -m unittest discover -s . -v

run:
	python3 -B twogether.py

install:
	mkdir -p "$(APPDIR)/linux" "$(APPDIR)/shared" "$(DESTDIR)$(PREFIX)/bin"
	mkdir -p "$(DESTDIR)$(PREFIX)/share/applications" "$(DESTDIR)$(PREFIX)/share/icons/hicolor/256x256/apps"
	install -m 644 $(MODULES) paper.css "$(APPDIR)/linux/"
	install -m 644 ../shared/notes.png "$(APPDIR)/shared/"
	install -m 644 ../shared/icon.png "$(DESTDIR)$(PREFIX)/share/icons/hicolor/256x256/apps/$(APPLICATION).png"
	install -m 644 $(APPLICATION).desktop "$(DESTDIR)$(PREFIX)/share/applications/"
	install -m 755 twogether "$(DESTDIR)$(PREFIX)/bin/twogether"
