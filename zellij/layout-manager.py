#!/usr/bin/env python3
"""Save session layouts and restore them in fresh Zellij sessions."""

import argparse
from datetime import datetime
import os
from pathlib import Path
import re
import shlex
import shutil
import subprocess
import sys
import tempfile
import uuid


SCRIPT = Path(__file__).absolute()
CONFIG_DIR = Path(os.environ.get("ZELLIJ_CONFIG_DIR", SCRIPT.parent))
LAYOUT_DIR = CONFIG_DIR / "layouts"
STATE_DIR = Path(os.environ.get("XDG_STATE_HOME", str(Path.home() / ".local/state")))
NAME_PATTERN = re.compile(r"[A-Za-z0-9][A-Za-z0-9._-]{0,79}\Z")


def zellij(*args):
    result = subprocess.run(
        ["zellij", "action", *args], capture_output=True, text=True, timeout=30
    )
    if result.returncode:
        raise RuntimeError(result.stderr.strip() or "Zellij could not complete the action.")
    return result.stdout


def layouts():
    result = []
    for directory in (LAYOUT_DIR, CONFIG_DIR / "kdl"):
        if not directory.is_dir():
            continue
        for path in directory.glob("*.kdl"):
            if path.name.endswith(".swap.kdl") or not path.read_text().strip():
                continue
            result.append(path)
    return sorted(result, key=lambda p: (p.stem.casefold(), str(p)))


def clean_layout(layout):
    """Exclude the manager and turn accidentally captured dump commands into shells.

    Zellij serializes strings on one line, escaping embedded newlines. Match
    the exact script argument rather than relying on a pane's editable title.
    """
    lines = layout.splitlines(keepends=True)
    result = []
    index = 0
    while index < len(lines):
        match = re.match(r"^( *)pane\b.*\{\s*$", lines[index])
        if match:
            end = index + 1
            while end < len(lines) and lines[end].rstrip() != match[1] + "}":
                end += 1
            if end == len(lines):
                raise RuntimeError("The layout dump contains an incomplete pane.")
            # Only a direct args child identifies the command belonging to this pane.
            args_prefix = match[1] + "    args "
            args = next((line[len(args_prefix):] for line in lines[index:end]
                         if line.startswith(args_prefix)), "")
            first_arg = re.match(r'"([^"\\]*)"', args)
            if first_arg and Path(first_arg[1]).resolve() == SCRIPT.resolve():
                index = end + 1
                continue
            command = re.search(r'\bcommand="([^"\\]*)"', lines[index])
            if (command and Path(command[1]).name == "zellij"
                    and args.strip() == '"action" "dump-layout"'):
                # A snapshot taken from a shell can capture the dump command itself.
                # Keep this pane, its cwd, name and geometry, but restore a shell.
                header = re.sub(r'\s+command="[^"\\]*"', "", lines[index])
                header = re.sub(r'\s+(?:start_suspended|close_on_exit)=(?:true|false)', "", header)
                command_fields = re.compile(r"^" + re.escape(match[1])
                                            + r"    (?:args|start_suspended|close_on_exit)\b")
                body = [line for line in lines[index + 1:end]
                        if not command_fields.match(line)]
                if body:
                    result.extend([header, *body, lines[end]])
                else:
                    result.append(header.rstrip().removesuffix(" {") + "\n")
                index = end + 1
                continue
        result.append(lines[index])
        index += 1
    cleaned = "".join(result)
    return re.sub(r"(?m)^( *)floating_panes \{\n\1\}\n", "", cleaned)


def validate_name(name):
    if not NAME_PATTERN.fullmatch(name) or name.endswith(".swap"):
        raise ValueError("Use 1–80 letters, numbers, dots, hyphens or underscores; start with a letter or number.")


def validate_saved_path(path):
    if (path.parent.resolve() not in {LAYOUT_DIR.resolve(), (CONFIG_DIR / "kdl").resolve()}
            or path.suffix != ".kdl" or path.name.endswith(".swap.kdl")):
        raise ValueError("Select a saved layout from this manager.")
    if not path.is_file():
        raise ValueError("This layout no longer exists. Reopen the manager to refresh the list.")


def save_snapshot(target, replace=False):
    if target.exists() and not replace:
        raise FileExistsError(target)
    content = clean_layout(zellij("dump-layout"))
    if not content.strip().startswith("layout {"):
        raise RuntimeError("Zellij returned an empty or unexpected layout; nothing was saved.")
    companion = target.with_name(target.stem + ".swap.kdl")
    if target.exists() or companion.exists():
        backup_dir = STATE_DIR / "zellij/layout-backups"
        backup_dir.mkdir(parents=True, exist_ok=True)
        stamp = datetime.now().strftime("%Y%m%d-%H%M%S-%f")
        if target.exists():
            shutil.copy2(target, backup_dir / f"{target.stem}-{stamp}.kdl")
        if companion.exists():
            shutil.copy2(companion, backup_dir / f"{target.stem}-{stamp}.swap.kdl")
    temporary = None
    try:
        with tempfile.NamedTemporaryFile(mode="w", dir=target.parent, suffix=".tmp", delete=False) as out:
            temporary = Path(out.name)
            out.write(content)
            out.flush()
            os.fsync(out.fileno())
        os.replace(temporary, target)
        # dump-layout includes the session's swap layouts. Retire the old companion
        # so it cannot override the newly saved snapshot with stale definitions.
        if companion.exists():
            companion.unlink()
    finally:
        if temporary and temporary.exists():
            temporary.unlink()
    return target


def save_layout(name, replace=False):
    validate_name(name)
    LAYOUT_DIR.mkdir(parents=True, exist_ok=True)
    return save_snapshot(LAYOUT_DIR / (name + ".kdl"), replace=replace)


def update_layout(path):
    validate_saved_path(path)
    return save_snapshot(path, replace=True)


def restore_layout(path):
    path = path.resolve(strict=True)
    # A unique name guarantees creation instead of attaching to an existing session.
    stem = re.sub(r"[^A-Za-z0-9_-]+", "-", path.stem).strip("-")[:40] or "layout"
    name = f"{stem}-{datetime.now():%H%M%S}-{uuid.uuid4().hex[:8]}"
    zellij("switch-session", name, "--layout", str(path))
    return name


def is_startup_layout(path):
    config = (CONFIG_DIR / "config.kdl").read_text()
    match = re.search(r'^\s*default_layout\s+"([^"\n]+)"', config, re.MULTILINE)
    default = Path(match[1] if match else "default").expanduser()
    if not default.is_absolute():
        default = LAYOUT_DIR / default
    if default.suffix != ".kdl":
        default = default.with_name(default.name + ".kdl")
    return path.resolve() == default.resolve()


def rename_layout(path, name):
    validate_saved_path(path)
    validate_name(name)
    target = path.with_name(name + ".kdl")
    if target == path:
        return path
    if is_startup_layout(path):
        raise ValueError("This is your startup layout. Choose another default before renaming it.")
    companion = path.with_name(path.stem + ".swap.kdl")
    new_companion = target.with_name(target.stem + ".swap.kdl")
    for destination in (target, new_companion):
        if destination.exists() or destination.is_symlink():
            raise ValueError(f"{name} is already in use. Choose another name.")
    moves = [(path, target)]
    if companion.exists():
        moves.append((companion, new_companion))
    stamp = datetime.now().strftime("%Y%m%d-%H%M%S-%f")
    backup_dir = STATE_DIR / "zellij/layout-backups" / f"renamed-{path.stem}-{stamp}"
    backup_dir.mkdir(parents=True)
    for original, _ in moves:
        shutil.copy2(original, backup_dir / original.name)
    completed = []
    try:
        for original, destination in moves:
            # Linking in the same directory fails if the new name appeared since
            # the check above; it never silently replaces another saved layout.
            os.link(original, destination, follow_symlinks=False)
            completed.append((original, destination))
            original.unlink()
    except OSError:
        for original, destination in reversed(completed):
            if not original.exists():
                destination.rename(original)
            elif destination.exists():
                destination.unlink()
        raise
    return target


def delete_layout(path):
    validate_saved_path(path)
    if is_startup_layout(path):
        raise ValueError("This is your startup layout. Choose another default before removing it.")
    companion = path.with_name(path.stem + ".swap.kdl")
    files = [path, companion] if companion.exists() else [path]
    stamp = datetime.now().strftime("%Y%m%d-%H%M%S-%f")
    backup_dir = STATE_DIR / "zellij/layout-backups" / f"removed-{path.stem}-{stamp}"
    backup_dir.mkdir(parents=True)
    for file in files:
        shutil.copy2(file, backup_dir / file.name)
    for file in files:
        file.unlink()
    return backup_dir


def preview(value):
    if value == "@save":
        print("Save the current session\n\nIncludes every tab, pane arrangement, working directory, and command.\n\nChoose a name when saving.\n\nThe manager popup is excluded.")
        return
    path = Path(value)
    print(path.stem)
    print("Saved " + datetime.fromtimestamp(path.stat().st_mtime).strftime("%d %b %Y, %H:%M"))
    content = path.read_text()
    names = re.findall(r'^    tab\b[^\n]*?name="([^"\n]*)"', content, re.MULTILINE)
    print("\nTabs")
    for name in names or ["Default tab"]:
        print("  " + name)
    print("\nEnter opens a fresh session.\nYour current session keeps running.")
    if is_startup_layout(path):
        print("\nThis is your startup layout.\nChoose another default before renaming or removing it.")
    else:
        print("\nF3 renames this layout.\nDelete or F8 removes it, keeping a backup.")
    print("\nF4 updates it from the current session.")
    print("\nSaved commands may wait for Enter to start.")


def pick(rows, header, expect=None, with_preview=False):
    args = ["fzf", "--no-sort", "--layout=reverse", "--border=rounded",
            "--delimiter=\t", "--with-nth=1", "--prompt=Find layout > ",
            "--header=" + header, "--border-label= Layout Manager ",
            "--color=border:#494d64,header:#a5adcb,pointer:#c6a0f6,hl:#c6a0f6,hl+:#c6a0f6"]
    if expect:
        args += ["--expect=" + expect]
    if with_preview:
        command = shlex.join([sys.executable, str(SCRIPT), "--preview"]) + " {2}"
        args += ["--preview=" + command, "--preview-window=right,45%,wrap"]
    # Ignore inherited fzf customizations: they may bind Enter to a different action.
    env = os.environ.copy()
    env.pop("FZF_DEFAULT_OPTS", None)
    env.pop("FZF_DEFAULT_OPTS_FILE", None)
    result = subprocess.run(args, input="\n".join(rows), stdout=subprocess.PIPE,
                            text=True, env=env)
    if result.returncode in (1, 130):
        return None
    if result.returncode:
        raise RuntimeError("The layout picker could not start.")
    return result.stdout.splitlines()


def interactive():
    if not os.environ.get("ZELLIJ"):
        raise RuntimeError("Open this manager from inside Zellij with Ctrl+o, then m.")
    controls = "F2: save as · F3: rename · F4: update\nDel/F8: remove · Esc: close"
    status = "Enter: restore in new session\n" + controls
    while True:
        rows = ["+ Save current session as a layout\t@save"]
        for path in layouts():
            source = "project" if path.parent.name == "kdl" else "saved"
            if is_startup_layout(path):
                source = "startup"
            rows.append(f"{path.stem}  [{source}]\t{path}")
        chosen = pick(rows, status, expect="f2,f3,f4,delete,f8", with_preview=True)
        if chosen is None:
            return
        key = chosen[0] if chosen else ""
        value = chosen[1].split("\t", 1)[1] if len(chosen) > 1 else "@save"
        if key in ("f3", "f4"):
            if value == "@save":
                status = "Select a saved layout first.\n" + controls
                continue
            path = Path(value)
            try:
                if key == "f3":
                    if is_startup_layout(path):
                        raise ValueError("Your startup layout cannot be renamed. Choose another default first.")
                    print("\nRename saved layout. Ctrl+C cancels.\n")
                    name = input(f"New name [{path.stem}]: ").strip() or path.stem
                    target = rename_layout(path, name)
                    status = f"Renamed {path.stem} to {target.stem}\n" + controls
                else:
                    answer = pick(["Cancel\tno", "Update saved layout (keep a backup)\tyes"],
                                  f"Save current session over {path.stem}?\nAll current tabs replace the saved layout.")
                    if answer and answer[0].endswith("\tyes"):
                        update_layout(path)
                        status = f"Updated {path.stem}\n" + controls
            except (ValueError, FileExistsError) as error:
                status = str(error) + "\n" + controls
            continue
        if key in ("delete", "f8"):
            if value == "@save":
                status = "Select a saved layout to remove.\n" + controls
                continue
            path = Path(value)
            if is_startup_layout(path):
                status = "Your startup layout cannot be removed.\nChoose another default first.\n" + controls
                continue
            answer = pick(["Cancel\tno", "Remove saved layout (keep a backup)\tyes"],
                          f"Remove {path.stem}?\nRunning sessions stay open. A backup is kept.")
            if answer and answer[0].endswith("\tyes"):
                delete_layout(path)
                status = f"Removed {path.stem} (backup kept)\n" + controls
            continue
        if key == "f2" or value == "@save":
            default = re.sub(r"[^A-Za-z0-9._-]+", "-", os.environ.get("ZELLIJ_SESSION_NAME", "my-layout"))
            default = default.lstrip(".-_")[:80] or "my-layout"
            print("\nSave all tabs as a layout. Ctrl+C cancels.\n")
            name = input(f"Layout name [{default}]: ").strip() or default
            target = LAYOUT_DIR / (name + ".kdl")
            replace = False
            if target.exists():
                answer = pick(["Cancel\tno", "Replace saved layout (keep a backup)\tyes"], f"{name} already exists.")
                replace = bool(answer and answer[0].endswith("\tyes"))
                if not replace:
                    continue
            try:
                target = save_layout(name, replace=replace)
                status = f"Saved {target.stem}\n" + controls
            except (ValueError, FileExistsError) as error:
                status = str(error)
        else:
            restore_layout(Path(value))
            return


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--preview", metavar="PATH")
    group.add_argument("--save", metavar="NAME")
    group.add_argument("--restore", metavar="PATH", type=Path)
    parser.add_argument("--replace", action="store_true", help="Back up and replace an existing saved layout")
    args = parser.parse_args()
    try:
        if args.preview:
            preview(args.preview)
        elif args.save:
            print(save_layout(args.save, replace=args.replace))
        elif args.restore:
            print(restore_layout(args.restore))
        else:
            interactive()
    except (KeyboardInterrupt, EOFError):
        return
    except (OSError, RuntimeError, ValueError, subprocess.TimeoutExpired) as error:
        print(f"Layout manager: {error}", file=sys.stderr)
        if sys.stdin.isatty() and not (args.preview or args.save or args.restore):
            try:
                input("Press Enter to close.")
            except (KeyboardInterrupt, EOFError):
                pass
        sys.exit(1)


if __name__ == "__main__":
    main()
