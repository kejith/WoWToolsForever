"""Finds the tools the author's addons share: scripts/addon_kit in the checkout of wow-tools-forever next to this one.

    python3 scripts/kit.py release.py --dry-run minor     runs a tool of the kit for this addon

WOW_TOOLS_DIR names another place for that checkout. Only the author's tools need it, neither the tests nor CI.
"""
import os
import pathlib
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]


def main_checkout():
    """The checkout that owns this one: a worktree lies deeper, so it has neither the neighbours nor build/."""
    ask = ["git", "-C", str(ROOT), "rev-parse", "--path-format=absolute", "--git-common-dir"]
    try:
        out = subprocess.run(ask, capture_output=True, text=True).stdout.strip()
    except FileNotFoundError:
        out = ""
    return pathlib.Path(out).parent if out else ROOT


def path(name):
    """A file or folder of the kit."""
    wow = pathlib.Path(os.environ.get("WOW_TOOLS_DIR") or main_checkout().parent / "wow").resolve()
    found = wow / "scripts/addon_kit" / name
    if not found.exists():
        sys.exit(f"scripts/addon_kit/{name} is missing in {wow}: check out kejith/wow-tools-forever there or set WOW_TOOLS_DIR.")
    return found


def use_store():
    """Makes the picture tool of the kit importable and tells it which addon it paints."""
    os.environ.update(ADDON_ROOT=str(ROOT), ADDON_MAIN_CHECKOUT=str(main_checkout()))
    sys.path[:0] = [str(ROOT / "scripts/store"), str(path("store"))]


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    sys.exit(subprocess.run([sys.executable, path(sys.argv[1]), *sys.argv[2:]], cwd=ROOT).returncode)
