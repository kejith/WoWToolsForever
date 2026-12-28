# Task runner for WoWToolsForever. Run `just --list` to see all recipes.

set shell := ["bash", "-euo", "pipefail", "-c"]

game := env("WOW_FOREVER_DIR", "/mnt/c/Program Files (x86)/World of Warcraft/_forever_")

# List all available recipes
default:
    @just --list

# Fast iteration check (seconds): the addon in the Lua simulation
check-fast:
    uv run tests/test_addon.py

# Full check, as far as it runs without the packager of CI
check: check-fast
    python3 tests/check_changelog.py

# Renew the banner and the pictures of the CurseForge page (needs build/gameart)
store *args:
    uv run scripts/store_images.py {{args}}
    @# The WowUp Hub shows the screenshots of this folder.
    @rm -rf .previews && mkdir .previews && cp docs/store/[0-9]*.jpg .previews/

# What has to be updated by hand on CurseForge since the last release
store-status:
    @uv run scripts/store_images.py --check
    @# With the tag of the newest release already here, compare with the one before it.
    @from=HEAD; if git describe --exact-match --tags --match 'v*' HEAD > /dev/null 2>&1; then from=HEAD^; fi; \
    last=$(git describe --tags --abbrev=0 --match 'v*' "$from" 2>/dev/null || true); \
    if [ -z "$last" ]; then echo "no release yet: upload everything in docs/store and paste docs/curseforge-description.md"; exit 0; fi; \
    echo "since $last (A new, M changed, D gone, ? not committed yet):"; \
    git diff --name-status "$last" -- docs/store docs/curseforge-description.md; \
    git ls-files --others --exclude-standard -- docs/store docs/curseforge-description.md | sed 's/^/?\t/'

# Check everything, raise the version and commit; only --publish pushes: patch|minor|1.2.3 [-m TITLE] [--dry-run]
[positional-arguments]
release *args:
    @python3 scripts/kit.py release.py "$@"

# Where the addon's own time goes: type /wtf perf on, play, /reload, then e.g. just perf-report --slow 40
perf-report *args:
    @uv run scripts/perf_report.py {{args}}

# Files the desktop app writes there are kept; the stubs only fill in when they are missing
# Copy the addon into the game folder (WOW_FOREVER_DIR overrides the place); then /reload in the game
install:
    test -d "{{game}}/Interface/AddOns"
    rsync -rt --delete --include='/WoWToolsForever.toc' --exclude='/AppData.lua' --exclude='/AppRequest.lua' --exclude='/SyncHistory.lua' --include='/*.lua' --include='/Media/***' --exclude='*' ./ "{{game}}/Interface/AddOns/WoWToolsForever/"
    rsync -t --ignore-existing AppData.lua AppRequest.lua SyncHistory.lua "{{game}}/Interface/AddOns/WoWToolsForever/"
