"""Check publication scope against both real flake output sets, without builds."""

import importlib.util
import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location(
    "publication_checks", ROOT / "nix/publication-checks.py"
)
selection = importlib.util.module_from_spec(spec)
spec.loader.exec_module(selection)


def evaluate(attribute, apply=None):
    command = ["nix", "eval", "--json", f".#{attribute}"]
    if apply:
        command += ["--apply", apply]
    return json.loads(subprocess.check_output(command, cwd=ROOT, text=True))


class PublicationChecksTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.mappings = {
            system: evaluate(f"ci.publicationChecks.{system}")
            for system in selection.SYSTEMS
        }

    def test_every_exported_package_has_reviewed_existing_gates(self):
        for system, mapping in self.mappings.items():
            with self.subTest(system=system):
                packages = evaluate(f"packages.{system}", "builtins.attrNames")
                checks = evaluate(f"ci.checks.{system}", "builtins.attrNames")
                self.assertEqual(set(mapping), set(packages))
                self.assertLessEqual(set(selection.SHARED), set(checks))
                for gates in mapping.values():
                    self.assertIsInstance(gates, list)
                    self.assertLessEqual(set(gates), set(checks))

    def test_product_defaults_select_existing_publisher_outputs(self):
        # Core selects catalog keys. Publisher outputs must use the same
        # canonical names, not a test-only alias for a differently named
        # output. Core ADR 0107, 0117: these are plugin folders; Core's images
        # still seed their published archives.
        folders = [
            "korri-plugin-ssh", "korri-plugin-sunshine", "korri-plugin-tailscale", "korri-plugin-viewer",
            "korri-plugin-gamescope", "korri-plugin-steam", "korri-plugin-fex", "korri-plugin-proton",
            "korri-plugin-solarus", "korri-plugin-zquest-classic", "korri-plugin-starter-pack",
            "korri-plugin-homebrewhub", "korri-plugin-retrobrews", "korri-plugin-pico8", "korri-plugin-sandbox",
        ]
        source = json.dumps("git+" + ROOT.as_uri())
        for system in selection.SYSTEMS:
            with self.subTest(system=system):
                selected = json.loads(subprocess.check_output(
                    ["nix", "eval", "--json", "--impure", f".#packages.{system}", "--apply",
                     f'''p:
                       let
                         core = (builtins.getFlake {source}).inputs.korri;
                         names = builtins.mapAttrs (name: _: name) p
                           // builtins.listToAttrs (map (name: {{ inherit name; value = name; }})
                             (builtins.fromJSON {json.dumps(json.dumps(folders))}));
                         selected = import (core + "/nix/product/plugin-selection.nix") {{ plugins = names; }};
                       in builtins.mapAttrs (_: packages: map toString packages) selected'''],
                    cwd=ROOT, text=True,
                ))
                self.assertTrue(selected)
                for names in selected.values():
                    self.assertLessEqual(set(names) - set(folders), set(self.mappings[system]))
                self.assertNotIn("korri-plugin-tailscale", self.mappings[system])

    def test_removed_moonlight_client_has_no_output_or_publication_gate(self):
        for system, mapping in self.mappings.items():
            with self.subTest(system=system):
                self.assertNotIn("korri-plugin-moonlight", mapping)
                self.assertNotIn("moonlight-embedded-korri", mapping)
                checks = evaluate(f"ci.checks.{system}", "builtins.attrNames")
                self.assertFalse(any("moonlight" in check for check in checks))

    def test_netplay_batch_does_not_pull_unrelated_native_runtimes(self):
        for mapping in self.mappings.values():
            checks = selection.select_checks(
                mapping,
                [
                    "korri-plugin-snes9x",
                    "korri-plugin-snes9x2010",
                    "korri-plugin-retroarch",
                ],
            )
            self.assertIn("korri-libretro-netplay", checks)
            self.assertIn("korri-libretro-typecheck", checks)
            for unrelated in (
                "korri-pyxel-native",
                "korri-native-fantasy-runners",
                "korri-cemu-package",
            ):
                self.assertNotIn(unrelated, checks)

    def test_melonds_batch_keeps_pane_overlay_and_netplay_gates(self):
        for mapping in self.mappings.values():
            checks = selection.select_checks(
                mapping, ["korri-plugin-melonds", "korri-plugin-retroarch"]
            )
            for gate in (
                "korri-melonds-admission",
                "korri-retroarch-core-options-overlay",
                "korri-retroarch-netplay-password",
                "korri-retroarch-netplay-host-during-play",
            ):
                self.assertIn(gate, checks)
            self.assertNotIn("korri-pyxel-native", checks)
            self.assertNotIn(
                "korri-melonds-admission",
                selection.select_checks(mapping, ["korri-plugin-retroarch"]),
            )

    def test_native_gates_still_apply_to_their_packages(self):
        for mapping in self.mappings.values():
            for package, gate in (
                ("korri-pyxel-program", "korri-pyxel-native"),
                ("korri-plugin-tic80", "korri-native-fantasy-runners"),
                ("korri-cemu-program", "korri-cemu-package"),
                ("korri-sunshine-program", "sunshine-korri-input-seat-patch"),
            ):
                self.assertIn(gate, selection.select_checks(mapping, [package]))

    def test_composed_packages_keep_dependency_gates(self):
        for mapping in self.mappings.values():
            steam = selection.select_checks(mapping, ["korri-steam-program"])
            self.assertIn("korri-fex-package", steam)
            self.assertIn("korri-proton-package", steam)
            # A plugin folder has no `requires` (Core ADR 0107): the pack's
            # program gates only the pack.
            starter = selection.select_checks(mapping, ["korri-starter-pack-program"])
            self.assertIn("korri-starter-pack-package", starter)
            self.assertNotIn("korri-fake08-package", starter)

    def test_empty_and_unknown_batches_fail_closed(self):
        for mapping in self.mappings.values():
            for batch in (
                [],
                ["missing"],
                ["korri-pyxel-program", ".#checks.x86_64-linux.other"],
            ):
                with self.assertRaises(ValueError):
                    selection.select_checks(mapping, batch)

    def test_duplicate_packages_do_not_repeat_checks(self):
        for mapping in self.mappings.values():
            self.assertEqual(
                selection.select_checks(mapping, ["korri-pyxel-program"]),
                selection.select_checks(
                    mapping, ["korri-pyxel-program", "korri-pyxel-program"]
                ),
            )


class PublicationPlatformsTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.mappings = {
            system: evaluate(f"ci.publicationChecks.{system}")
            for system in selection.SYSTEMS
        }
        cls.platforms = {
            system: evaluate(f"ci.publicationPlatforms.{system}")
            for system in selection.SYSTEMS
        }

    def test_existing_x86_only_cores_keep_their_ids_and_x86_outputs(self):
        packages = [
            "korri-plugin-blastem",
            "korri-plugin-pcsx2",
            "korri-plugin-parallel-n64",
            "korri-plugin-mgba",
        ]
        self.assertEqual(
            selection.select_packages(self.mappings, self.platforms, packages, "x86_64-linux"),
            packages,
        )
        self.assertEqual(
            selection.select_packages(self.mappings, self.platforms, packages, "aarch64-linux"),
            ["korri-plugin-mgba"],
        )

    def test_cli_records_the_exact_supported_package_selection(self):
        with tempfile.TemporaryDirectory() as temporary:
            path = Path(temporary) / "packages.txt"
            result = subprocess.run(
                [sys.executable, str(ROOT / "nix/publication-checks.py"),
                 "--system", "aarch64-linux", "--packages-file", str(path),
                 "korri-plugin-blastem", "korri-plugin-mgba"],
                cwd=ROOT, text=True, capture_output=True, check=True,
            )
            self.assertEqual(path.read_text(), "korri-plugin-mgba\n")
            self.assertIn("Skipping korri-plugin-blastem on aarch64-linux", result.stderr)
            self.assertIn(".#ci.checks.aarch64-linux.korri-libretro-netplay", result.stdout)

    def test_no_package_can_be_skipped_on_both_architectures(self):
        platforms = {
            system: values | {"korri-plugin-mgba": False}
            for system, values in self.platforms.items()
        }
        for system in selection.SYSTEMS:
            with self.subTest(system=system), self.assertRaisesRegex(ValueError, "every publication architecture"):
                selection.select_packages(
                    self.mappings, platforms, ["korri-plugin-mgba"], system
                )

    def test_single_architecture_outputs_are_skipped_only_where_absent(self):
        # @korri:viewer exports only an x86_64 output, the V4L2 M2M Sunshine
        # tool only an aarch64 one. A batch with an output that both export
        # keeps a supported output on each architecture.
        for package, present, absent in (
            ("korri-viewer-program", "x86_64-linux", "aarch64-linux"),
            ("sunshine-korri-v4l2m2m", "aarch64-linux", "x86_64-linux"),
        ):
            batch = [package, "korri-sunshine-program"]
            with self.subTest(package=package):
                self.assertIn(package, self.mappings[present])
                self.assertNotIn(package, self.mappings[absent])
                self.assertEqual(
                    selection.select_packages(self.mappings, self.platforms, batch, present),
                    batch,
                )
                self.assertEqual(
                    selection.select_packages(self.mappings, self.platforms, batch, absent),
                    ["korri-sunshine-program"],
                )

    def test_single_architecture_output_cannot_be_skipped_everywhere(self):
        platforms = {
            system: values | {"korri-viewer-program": False}
            for system, values in self.platforms.items()
        }
        for system in selection.SYSTEMS:
            with self.subTest(system=system), self.assertRaisesRegex(ValueError, "every publication architecture"):
                selection.select_packages(
                    self.mappings, platforms, ["korri-viewer-program"], system
                )

    def test_cli_skips_an_output_that_the_architecture_does_not_export(self):
        with tempfile.TemporaryDirectory() as temporary:
            path = Path(temporary) / "packages.txt"
            result = subprocess.run(
                [sys.executable, str(ROOT / "nix/publication-checks.py"),
                 "--system", "aarch64-linux", "--packages-file", str(path),
                 "korri-viewer-program", "korri-sunshine-program"],
                cwd=ROOT, text=True, capture_output=True, check=True,
            )
            self.assertEqual(path.read_text(), "korri-sunshine-program\n")
            self.assertIn(
                "Skipping korri-viewer-program on aarch64-linux: no aarch64-linux package output",
                result.stderr,
            )
            self.assertIn(".#ci.checks.aarch64-linux.korri-sunshine-plugin-native", result.stdout)
            self.assertNotIn("korri-viewer", result.stdout)

    def test_cli_refuses_an_architecture_with_no_selected_output(self):
        result = subprocess.run(
            [sys.executable, str(ROOT / "nix/publication-checks.py"),
             "--system", "aarch64-linux", "korri-viewer-program"],
            cwd=ROOT, text=True, capture_output=True,
        )
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("No selected packages are available on aarch64-linux", result.stderr)
        self.assertEqual(result.stdout, "")

    def test_platform_filter_does_not_hide_unknown_packages(self):
        for system in selection.SYSTEMS:
            with self.subTest(system=system), self.assertRaisesRegex(ValueError, "No reviewed publication gates"):
                selection.select_packages(
                    self.mappings, self.platforms, ["missing"], system
                )

    def test_existing_arm_only_output_keeps_its_local_reviewed_gates(self):
        package = "sunshine-korri-v4l2m2m"
        self.assertNotIn(package, self.mappings["x86_64-linux"])
        self.assertIn(package, self.mappings["aarch64-linux"])
        self.assertEqual(
            selection.select_packages(
                self.mappings, self.platforms, [package], "aarch64-linux"
            ),
            [package],
        )

    def test_outputs_without_a_core_platform_restriction_are_not_skipped(self):
        packages = ["korri-plugin-mgba", "korri-pyxel-program", "korri-starter-pack-program"]
        for system in selection.SYSTEMS:
            with self.subTest(system=system):
                self.assertEqual(
                    selection.select_packages(self.mappings, self.platforms, packages, system),
                    packages,
                )


class RetroarchCheckInvocationTest(unittest.TestCase):
    def test_native_prechecks_use_one_build_job_and_keep_the_existing_gates(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            checkout = root / "checkout with spaces"
            (checkout / "plugins/retroarch").mkdir(parents=True)
            commands = root / "commands"
            commands.mkdir()
            log = root / "commands.jsonl"
            recorder = commands / "record-command"
            recorder.write_text(
                f"#!{sys.executable}\n"
                "import json, os, sys\n"
                "from pathlib import Path\n"
                "command = [Path(sys.argv[0]).name, *sys.argv[1:]]\n"
                "with open(os.environ['COMMAND_LOG'], 'a') as log:\n"
                "    log.write(json.dumps(command) + '\\n')\n"
                "if command[:2] == ['nix', 'eval']:\n"
                "    print('x86_64-linux')\n"
            )
            recorder.chmod(0o755)
            for command in ("bun", "nix"):
                (commands / command).symlink_to(recorder)
            subprocess.run(
                ["bash", str(ROOT / "plugins/retroarch/check.sh")],
                check=True,
                env=os.environ | {
                    "PATH": str(commands) + os.pathsep + os.environ["PATH"],
                    "KORRI_ROOT": str(checkout),
                    "KORRI_CHECKS_ATTRIBUTE": "ci.checks",
                    "COMMAND_LOG": str(log),
                },
            )
            calls = [json.loads(line) for line in log.read_text().splitlines()]
            builds = [call for call in calls if call[:2] == ["nix", "build"]]
            self.assertEqual(len(builds), 1)
            build = builds[0]
            self.assertIn("--max-jobs", build)
            self.assertEqual(build[build.index("--max-jobs") + 1], "1")
            self.assertIn("--print-build-logs", build)
            self.assertEqual(
                [argument for argument in build if "#ci.checks." in argument],
                [f"{checkout}#ci.checks.x86_64-linux.{name}" for name in (
                    "korri-retroarch-settings",
                    "korri-retroarch-netplay-password",
                    "korri-retroarch-netplay-host-during-play",
                )],
            )


if __name__ == "__main__":
    unittest.main()
