#!/usr/bin/env python3
"""Discover SDL2_mixer build flags from pkg-config or installed Homebrew formulae.

The Homebrew fallback uses formula-specific prefixes and files actually found
under those prefixes. It does not assume /opt/homebrew or /usr/local.
"""
from __future__ import annotations

import argparse
import os
import shlex
import subprocess
import sys
from pathlib import Path
from typing import Optional

MODULE_NAMES = ("SDL2_mixer", "sdl2_mixer")


def _run(args: list[str], env: Optional[dict[str, str]] = None) -> Optional[subprocess.CompletedProcess[str]]:
    try:
        return subprocess.run(args, check=False, capture_output=True, text=True, env=env)
    except (OSError, subprocess.SubprocessError):
        return None


def _homebrew_prefixes(platform_name: str) -> dict[str, Path]:
    if platform_name != "darwin":
        return {}
    prefixes: dict[str, Path] = {}
    for formula in ("sdl2_mixer", "sdl2-compat", "sdl2"):
        result = _run(["brew", "--prefix", formula])
        if result and result.returncode == 0 and result.stdout.strip():
            path = Path(result.stdout.strip()).expanduser()
            if path.exists():
                prefixes[formula] = path
    return prefixes


def _pkg_config_dirs(prefixes: dict[str, Path]) -> list[Path]:
    directories: list[Path] = []
    for prefix in prefixes.values():
        for relative in ("lib/pkgconfig", "share/pkgconfig"):
            candidate = prefix / relative
            if candidate.is_dir() and candidate not in directories:
                directories.append(candidate)
        # Discover unusual .pc locations by inspecting the actual formula tree.
        for candidate in prefix.rglob("*.pc"):
            if candidate.is_file() and candidate.name.lower() in {
                "sdl2_mixer.pc", "sdl2-mixer.pc", "sdl2.pc"
            } and candidate.parent not in directories:
                directories.append(candidate.parent)
    return directories


def _try_pkg_config(extra_dirs: list[Path]) -> Optional[dict[str, object]]:
    env = os.environ.copy()
    paths = [str(path) for path in extra_dirs]
    existing = env.get("PKG_CONFIG_PATH", "")
    if existing:
        paths.append(existing)
    if paths:
        env["PKG_CONFIG_PATH"] = os.pathsep.join(paths)

    for module in MODULE_NAMES:
        exists = _run(["pkg-config", "--exists", module], env)
        if not exists or exists.returncode != 0:
            continue
        cflags = _run(["pkg-config", "--cflags", module], env)
        libs = _run(["pkg-config", "--libs", module], env)
        if cflags and libs and cflags.returncode == 0 and libs.returncode == 0:
            return {
                "mode": "pkg-config",
                "module": module,
                "cflags": shlex.split(cflags.stdout),
                "libs": shlex.split(libs.stdout),
                "prefixes": {},
            }
    return None


def _find_file(prefix: Optional[Path], names: tuple[str, ...], roots: tuple[str, ...]) -> Optional[Path]:
    if not prefix:
        return None
    for relative in roots:
        root = prefix / relative
        if not root.is_dir():
            continue
        for name in names:
            for candidate in root.rglob(name):
                if candidate.is_file():
                    return candidate
    return None


def _homebrew_fallback(prefixes: dict[str, Path]) -> Optional[dict[str, object]]:
    mixer_prefix = prefixes.get("sdl2_mixer")
    mixer_header = _find_file(mixer_prefix, ("SDL_mixer.h",), ("include",))
    mixer_library = _find_file(
        mixer_prefix, ("libSDL2_mixer.dylib", "libSDL2_mixer.a"), ("lib",)
    )

    # Current Homebrew SDL2_mixer builds can use sdl2-compat (the SDL2 API
    # compatibility layer backed by SDL3); older installations may still
    # provide the standalone sdl2 formula. Prefer the actual installed files.
    sdl_header = None
    sdl_library = None
    for formula in ("sdl2-compat", "sdl2"):
        prefix = prefixes.get(formula)
        candidate_header = _find_file(prefix, ("SDL.h",), ("include",))
        candidate_library = _find_file(
            prefix, ("libSDL2.dylib", "libSDL2.a"), ("lib",)
        )
        if candidate_header and candidate_library:
            sdl_header = candidate_header
            sdl_library = candidate_library
            break
    if not all((mixer_header, sdl_header, mixer_library, sdl_library)):
        return None

    # Link the exact files discovered under the formula prefixes. This avoids
    # assuming an architecture-specific prefix or an unversioned symlink.
    return {
        "mode": "Homebrew formula-prefix fallback",
        "module": None,
        "cflags": [f"-I{mixer_header.parent}", f"-I{sdl_header.parent}"],
        "libs": [str(mixer_library), str(sdl_library)],
        "prefixes": prefixes,
    }


def discover(platform_name: Optional[str] = None) -> Optional[dict[str, object]]:
    selected_platform = platform_name or sys.platform
    prefixes = _homebrew_prefixes(selected_platform)
    pkg_dirs = _pkg_config_dirs(prefixes)
    pkg_result = _try_pkg_config(pkg_dirs)
    if pkg_result:
        pkg_result["prefixes"] = prefixes
        return pkg_result
    if selected_platform == "darwin":
        return _homebrew_fallback(prefixes)
    return None


def _diagnostics() -> str:
    prefixes = _homebrew_prefixes(sys.platform)
    pkg_dirs = _pkg_config_dirs(prefixes)
    lines = [
        "SDL2_mixer development files could not be discovered.",
        f"Platform: {sys.platform}",
        f"PKG_CONFIG_PATH: {os.environ.get('PKG_CONFIG_PATH', '<unset>')}",
    ]
    pc_path = _run(["pkg-config", "--variable", "pc_path", "pkg-config"])
    lines.append(
        "pkg-config default search path: "
        + (pc_path.stdout.strip() if pc_path and pc_path.returncode == 0 else "<unavailable>")
    )
    lines.append("Homebrew formula prefixes:")
    if prefixes:
        lines.extend(f"  {name}: {path}" for name, path in prefixes.items())
    else:
        lines.append("  <none found>")
    lines.append("Discovered pkg-config directories:")
    if pkg_dirs:
        lines.extend(f"  {path}" for path in pkg_dirs)
    else:
        lines.append("  <none found>")
    lines.append("Candidate SDL headers and libraries under those prefixes:")
    candidates: list[Path] = []
    for prefix in prefixes.values():
        for relative in ("include", "lib"):
            root = prefix / relative
            if root.is_dir():
                for candidate in root.rglob("*"):
                    if candidate.is_file() and candidate.name in {
                        "SDL.h", "SDL_mixer.h", "libSDL2.dylib",
                        "libSDL2.a", "libSDL2_mixer.dylib", "libSDL2_mixer.a",
                    }:
                        candidates.append(candidate)
    if candidates:
        lines.extend(f"  {path}" for path in candidates)
    else:
        lines.append("  <none found>")
    lines.append("Install the SDL2 and SDL2_mixer development formulae, then rerun make voice.")
    return "\n".join(lines)


def main() -> int:
    parser = argparse.ArgumentParser()
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--cflags", action="store_true")
    mode.add_argument("--libs", action="store_true")
    mode.add_argument("--check", action="store_true")
    args = parser.parse_args()

    result = discover()
    if not result:
        if args.check:
            print(_diagnostics(), file=sys.stderr)
            return 1
        return 0

    if args.cflags:
        print(shlex.join(result["cflags"]))
    elif args.libs:
        print(shlex.join(result["libs"]))
    else:
        module = result.get("module")
        suffix = f" ({module})" if module else ""
        print(f"SDL2_mixer found using {result['mode']}{suffix}.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
