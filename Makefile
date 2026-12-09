.PHONY: build-editor test-editor build run run-sandbox run-live app install test clean

build-editor:
	cd editor && bun run typecheck && bun run build

test-editor:
	cd editor && bun test ./src

build: build-editor
	swift build

run: build
	swift run NotesApp

run-sandbox: build
	swift run NotesApp --sandbox

VAULT ?= $(HOME)/Notes

run-live: build
	swift run NotesApp --vault "$(VAULT)" --writable

app:
	bash scripts/build-app.sh

install: app
	rm -rf /Applications/Notes.app
	cp -R build/Notes.app /Applications/Notes.app
	@echo "Installed /Applications/Notes.app"

test: test-editor
	swift build

clean:
	rm -rf .build build Sources/NotesApp/Resources/EditorBundle
