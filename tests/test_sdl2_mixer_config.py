import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from tools import sdl2_mixer_config


class SDL2MixerConfigTests(unittest.TestCase):
    def test_homebrew_fallback_uses_discovered_formula_paths(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            mixer = root / "opt" / "sdl2_mixer"
            sdl = root / "opt" / "sdl2"
            mixer_header = mixer / "include" / "SDL2" / "SDL_mixer.h"
            sdl_header = sdl / "include" / "SDL2" / "SDL.h"
            mixer_library = mixer / "lib" / "libSDL2_mixer.dylib"
            sdl_library = sdl / "lib" / "libSDL2.dylib"
            for path in (mixer_header, sdl_header, mixer_library, sdl_library):
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text("fixture", encoding="utf-8")

            with patch.object(
                sdl2_mixer_config, "_homebrew_prefixes",
                return_value={"sdl2_mixer": mixer, "sdl2": sdl},
            ), patch.object(sdl2_mixer_config, "_try_pkg_config", return_value=None):
                found = sdl2_mixer_config.discover("darwin")

            self.assertIsNotNone(found)
            assert found is not None
            self.assertEqual(found["mode"], "Homebrew formula-prefix fallback")
            self.assertIn(f"-I{mixer_header.parent}", found["cflags"])
            self.assertIn(f"-I{sdl_header.parent}", found["cflags"])
            self.assertIn(str(mixer_library), found["libs"])
            self.assertIn(str(sdl_library), found["libs"])

    def test_modern_homebrew_prefers_sdl2_compat(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            mixer = root / "opt" / "sdl2_mixer"
            compat = root / "opt" / "sdl2-compat"
            legacy = root / "opt" / "sdl2"
            mixer_header = mixer / "include" / "SDL2" / "SDL_mixer.h"
            mixer_library = mixer / "lib" / "libSDL2_mixer.dylib"
            compat_header = compat / "include" / "SDL2" / "SDL.h"
            compat_library = compat / "lib" / "libSDL2.dylib"
            legacy_header = legacy / "include" / "SDL2" / "SDL.h"
            legacy_library = legacy / "lib" / "libSDL2.dylib"
            for path in (
                mixer_header, mixer_library, compat_header, compat_library,
                legacy_header, legacy_library,
            ):
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text("fixture", encoding="utf-8")

            with patch.object(
                sdl2_mixer_config, "_homebrew_prefixes",
                return_value={
                    "sdl2_mixer": mixer,
                    "sdl2-compat": compat,
                    "sdl2": legacy,
                },
            ), patch.object(sdl2_mixer_config, "_try_pkg_config", return_value=None):
                found = sdl2_mixer_config.discover("darwin")

            self.assertIsNotNone(found)
            assert found is not None
            self.assertIn(f"-I{compat_header.parent}", found["cflags"])
            self.assertIn(str(compat_library), found["libs"])
            self.assertNotIn(f"-I{legacy_header.parent}", found["cflags"])
            self.assertNotIn(str(legacy_library), found["libs"])

    def test_pkg_config_is_preferred_when_available(self):
        pkg_config_result = {
            "mode": "pkg-config",
            "module": "SDL2_mixer",
            "cflags": ["-I/example/include"],
            "libs": ["-L/example/lib", "-lSDL2_mixer"],
            "prefixes": {},
        }
        with patch.object(sdl2_mixer_config, "_homebrew_prefixes", return_value={}), \
             patch.object(sdl2_mixer_config, "_try_pkg_config", return_value=pkg_config_result):
            found = sdl2_mixer_config.discover("linux")

        self.assertIsNotNone(found)
        assert found is not None
        self.assertEqual(found["mode"], "pkg-config")
        self.assertEqual(found["cflags"], ["-I/example/include"])
        self.assertEqual(found["libs"], ["-L/example/lib", "-lSDL2_mixer"])

    def test_no_homebrew_fallback_on_non_macos(self):
        with patch.object(sdl2_mixer_config, "_homebrew_prefixes", return_value={}), \
             patch.object(sdl2_mixer_config, "_try_pkg_config", return_value=None):
            self.assertIsNone(sdl2_mixer_config.discover("linux"))


if __name__ == "__main__":
    unittest.main()
