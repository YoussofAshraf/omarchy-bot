#!/usr/bin/env python3
"""
Regression test suite for scripts/safe_fs.py and scripts/action.sh.

Covers:
  - Cross-filesystem Trash move failing closed (both st_dev mismatch and EXDEV)
  - Same-filesystem Trash collision with orphaned Trash payload (file & dir)
    missing `.trashinfo`: verifies RENAME_NOREPLACE preserves existing Trash
    payload and selects a fresh non-colliding slot
  - TOCTOU inode swap, in-place modification, leaf symlink swap, parent symlink swap
  - Missing/mismatched fsIdentity refusal and outside-$HOME refusal
  - Nested symlinks inside permanently removed directories do not affect targets
  - End-to-end scan.sh identity stamping
"""

import errno
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time
import unittest
from unittest import mock

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SCRIPTS_DIR = os.path.join(REPO_ROOT, "scripts")
sys.path.insert(0, SCRIPTS_DIR)

import safe_fs  # noqa: E402


class SafeFsRegressionTests(unittest.TestCase):
    def setUp(self):
        self.home_tmp = tempfile.mkdtemp(prefix="omarchy-bot-home-")
        self.orig_home = safe_fs.HOME_REAL
        self.env_home = os.environ.get("HOME")
        safe_fs.HOME_REAL = os.path.realpath(self.home_tmp)
        os.environ["HOME"] = self.home_tmp

        self.victim_dir = tempfile.mkdtemp(prefix="omarchy-bot-victim-")
        self.victim_file = os.path.join(self.victim_dir, "precious.txt")
        with open(self.victim_file, "w") as f:
            f.write("DO NOT TOUCH\n")

    def tearDown(self):
        safe_fs.HOME_REAL = self.orig_home
        if self.env_home is None:
            os.environ.pop("HOME", None)
        else:
            os.environ["HOME"] = self.env_home
        shutil.rmtree(self.home_tmp, ignore_errors=True)
        shutil.rmtree(self.victim_dir, ignore_errors=True)

    def _read(self, path):
        with open(path, "r") as f:
            return f.read()

    def _make_item(self, path, kind="file"):
        ident = safe_fs.capture_identity(path)
        self.assertIsNotNone(ident, f"Expected valid fsIdentity for {path}")
        return {
            "id": path,
            "path": path,
            "name": os.path.basename(path),
            "kind": kind,
            "sizeBytes": 64,
            "fsIdentity": ident,
        }

    # --- 1. Cross-filesystem Trash move MUST fail closed ---
    def test_cross_filesystem_trash_st_dev_mismatch_fails_closed(self):
        target = os.path.join(self.home_tmp, "big.iso")
        with open(target, "w") as f:
            f.write("cross-fs payload")
        item = self._make_item(target)

        real_fstat = os.fstat

        def fake_fstat(fd):
            st = real_fstat(fd)
            # Detect Trash/files fd by checking its realpath via /proc/self/fd
            try:
                p = os.readlink(f"/proc/self/fd/{fd}")
            except OSError:
                return st
            if p.endswith("/.local/share/Trash/files"):
                class FakeStat:
                    st_dev = st.st_dev + 9999
                    st_ino = st.st_ino
                return FakeStat()
            return st

        with mock.patch("safe_fs.os.fstat", side_effect=fake_fstat):
            ok, msg = safe_fs.safe_delete_item(item, "remove", "file")

        self.assertFalse(ok, "Cross-filesystem Trash move must fail closed")
        self.assertIn("different filesystem", msg.lower())
        self.assertTrue(os.path.isfile(target), "Original file must remain untouched")
        self.assertEqual(self._read(target), "cross-fs payload")
        trash_info_dir = os.path.join(self.home_tmp, ".local/share/Trash/info")
        self.assertEqual(os.listdir(trash_info_dir), [], "No stray .trashinfo should remain")

    def test_cross_filesystem_trash_exdev_from_renameat2_fails_closed(self):
        target = os.path.join(self.home_tmp, "exdev.iso")
        with open(target, "w") as f:
            f.write("exdev payload")
        item = self._make_item(target)

        def fake_exdev(*_args, **_kwargs):
            raise OSError(errno.EXDEV, "Invalid cross-device link")

        with mock.patch("safe_fs._renameat2_noreplace", side_effect=fake_exdev):
            ok, msg = safe_fs.safe_delete_item(item, "remove", "file")

        self.assertFalse(ok, "EXDEV from renameat2 must fail closed")
        self.assertIn("cross-filesystem", msg.lower())
        self.assertTrue(os.path.isfile(target), "Original file must remain untouched on EXDEV")
        trash_info_dir = os.path.join(self.home_tmp, ".local/share/Trash/info")
        self.assertEqual(os.listdir(trash_info_dir), [], "Provisional .trashinfo must be cleaned up")

    # --- 2. Orphaned Trash payload collision (no .trashinfo) MUST NOT overwrite ---
    def test_trash_orphan_file_collision_preserves_existing_and_picks_fresh_name(self):
        trash_files = os.path.join(self.home_tmp, ".local/share/Trash/files")
        trash_info = os.path.join(self.home_tmp, ".local/share/Trash/info")
        os.makedirs(trash_files, exist_ok=True)
        os.makedirs(trash_info, exist_ok=True)

        # Pre-existing orphaned payload in Trash/files WITH NO matching .trashinfo!
        orphan = os.path.join(trash_files, "report.txt")
        with open(orphan, "w") as f:
            f.write("EXISTING ORPHANED TRASH PAYLOAD")
        self.assertFalse(os.path.exists(os.path.join(trash_info, "report.txt.trashinfo")))

        # Newly scanned file with the exact same basename
        src = os.path.join(self.home_tmp, "report.txt")
        with open(src, "w") as f:
            f.write("NEWLY TRASHED FILE")
        item = self._make_item(src)

        ok, msg = safe_fs.safe_delete_item(item, "remove", "file")
        self.assertTrue(ok, f"Expected safe Trash move to succeed on collision: {msg}")
        self.assertFalse(os.path.exists(src), "Source file should have been moved to Trash")

        # Existing orphan MUST remain untouched
        self.assertTrue(os.path.isfile(orphan))
        self.assertEqual(self._read(orphan), "EXISTING ORPHANED TRASH PAYLOAD")
        self.assertFalse(os.path.exists(os.path.join(trash_info, "report.txt.trashinfo")))

        # New file MUST land at fresh non-colliding slot report.1.txt + report.1.txt.trashinfo
        moved = os.path.join(trash_files, "report.1.txt")
        moved_info = os.path.join(trash_info, "report.1.txt.trashinfo")
        self.assertTrue(os.path.isfile(moved))
        self.assertEqual(self._read(moved), "NEWLY TRASHED FILE")
        self.assertTrue(os.path.isfile(moved_info))

    def test_trash_orphan_directory_collision_preserves_existing_and_picks_fresh_name(self):
        trash_files = os.path.join(self.home_tmp, ".local/share/Trash/files")
        trash_info = os.path.join(self.home_tmp, ".local/share/Trash/info")
        os.makedirs(trash_files, exist_ok=True)
        os.makedirs(trash_info, exist_ok=True)

        # Pre-existing orphaned directory in Trash/files with NO .trashinfo
        orphan_dir = os.path.join(trash_files, "oldproj")
        os.makedirs(orphan_dir)
        with open(os.path.join(orphan_dir, "keep.txt"), "w") as f:
            f.write("KEEP EXISTING DIR")

        src_dir = os.path.join(self.home_tmp, "oldproj")
        os.makedirs(src_dir)
        with open(os.path.join(src_dir, "new.txt"), "w") as f:
            f.write("NEW DIR")
        item = self._make_item(src_dir, kind="dir")

        ok, msg = safe_fs.safe_delete_item(item, "remove", "dir")
        self.assertTrue(ok, f"Expected safe Trash dir move to succeed: {msg}")
        self.assertFalse(os.path.exists(src_dir))
        self.assertEqual(self._read(os.path.join(orphan_dir, "keep.txt")), "KEEP EXISTING DIR")

        moved_dir = os.path.join(trash_files, "oldproj.1")
        self.assertTrue(os.path.isdir(moved_dir))
        self.assertEqual(self._read(os.path.join(moved_dir, "new.txt")), "NEW DIR")
        self.assertTrue(os.path.isfile(os.path.join(trash_info, "oldproj.1.trashinfo")))

    # --- 3. TOCTOU & symlink-swap defenses ---
    def test_toctou_inode_swap_refused(self):
        p = os.path.join(self.home_tmp, "swap.bin")
        with open(p, "w") as f:
            f.write("original")
        item = self._make_item(p)

        os.unlink(p)
        with open(p, "w") as f:
            f.write("REPLACEMENT")

        ok, msg = safe_fs.safe_delete_item(item, "remove-permanent", "file")
        self.assertFalse(ok)
        self.assertIn("inode", msg.lower())
        self.assertEqual(self._read(p), "REPLACEMENT")

    def test_toctou_inplace_modification_refused(self):
        p = os.path.join(self.home_tmp, "mod.bin")
        with open(p, "w") as f:
            f.write("v1")
        item = self._make_item(p)

        time.sleep(0.02)
        with open(p, "w") as f:
            f.write("v2 modified in place")

        ok, msg = safe_fs.safe_delete_item(item, "remove-permanent", "file")
        self.assertFalse(ok)
        self.assertEqual(self._read(p), "v2 modified in place")

    def test_toctou_leaf_symlink_swap_refused(self):
        p = os.path.join(self.home_tmp, "sym.bin")
        with open(p, "w") as f:
            f.write("plain")
        item = self._make_item(p)

        os.unlink(p)
        os.symlink(self.victim_file, p)

        ok, _ = safe_fs.safe_delete_item(item, "remove-permanent", "file")
        self.assertFalse(ok)
        self.assertTrue(os.path.islink(p))
        self.assertTrue(os.path.isfile(self.victim_file))

    def test_toctou_parent_dir_symlink_swap_refused(self):
        sub = os.path.join(self.home_tmp, "sub")
        os.makedirs(sub)
        p = os.path.join(sub, "precious.txt")
        with open(p, "w") as f:
            f.write("decoy")
        item = self._make_item(p)

        shutil.rmtree(sub)
        os.symlink(self.victim_dir, sub)

        ok, _ = safe_fs.safe_delete_item(item, "remove-permanent", "file")
        self.assertFalse(ok)
        self.assertTrue(os.path.isfile(self.victim_file))

    def test_nested_symlinks_inside_removed_dir_preserve_targets(self):
        d = os.path.join(self.home_tmp, "stale_dir")
        os.makedirs(os.path.join(d, "nested"))
        with open(os.path.join(d, "nested", "a.txt"), "w") as f:
            f.write("junk")
        os.symlink(self.victim_file, os.path.join(d, "link_file"))
        os.symlink(self.victim_dir, os.path.join(d, "link_dir"))
        item = self._make_item(d, kind="dir")

        ok, msg = safe_fs.safe_delete_item(item, "remove-permanent", "dir")
        self.assertTrue(ok, msg)
        self.assertFalse(os.path.exists(d))
        self.assertTrue(os.path.isfile(self.victim_file))

    def test_missing_identity_and_outside_home_refused(self):
        p = os.path.join(self.home_tmp, "noid.bin")
        with open(p, "w") as f:
            f.write("stay")
        ok, _ = safe_fs.safe_delete_item({"path": p}, "remove-permanent", "file")
        self.assertFalse(ok)
        self.assertTrue(os.path.isfile(p))

        ok2, _ = safe_fs.safe_delete_item({"path": self.victim_file, "fsIdentity": {}}, "remove-permanent", "file")
        self.assertFalse(ok2)
        self.assertTrue(os.path.isfile(self.victim_file))

    # --- 4. End-to-end action.sh invocation ---
    def test_action_sh_end_to_end_trash_and_purge(self):
        src = os.path.join(self.home_tmp, "e2e_file.bin")
        with open(src, "w") as f:
            f.write("e2e trash me")
        item = self._make_item(src)

        action_sh = os.path.join(SCRIPTS_DIR, "action.sh")
        out = subprocess.check_output(
            ["bash", action_sh, "large-files", "remove", json.dumps([item])],
            text=True,
            env=os.environ.copy(),
        )
        res = json.loads(out)
        self.assertTrue(res["ok"], f"action.sh remove failed: {res}")
        self.assertFalse(os.path.exists(src))

        trashed = os.path.join(self.home_tmp, ".local/share/Trash/files/e2e_file.bin")
        tinfo = os.path.join(self.home_tmp, ".local/share/Trash/info/e2e_file.bin.trashinfo")
        self.assertTrue(os.path.isfile(trashed))
        self.assertTrue(os.path.isfile(tinfo))

        purge_item = self._make_item(trashed, kind="trash-item")
        out2 = subprocess.check_output(
            ["bash", action_sh, "downloads-trash", "remove-permanent", json.dumps([purge_item])],
            text=True,
            env=os.environ.copy(),
        )
        res2 = json.loads(out2)
        self.assertTrue(res2["ok"], f"action.sh trash purge failed: {res2}")
        self.assertFalse(os.path.exists(trashed))
        self.assertFalse(os.path.exists(tinfo))

    # --- 5. Bound privileged orphan package removal ---
    def test_orphan_removal_preview_is_concrete_and_never_dynamic(self):
        item = {"id": "health:orphans", "kind": "health-orphans", "orphanPkgs": ["zlib-old", "foo-bar"]}
        cmd = safe_fs.format_orphan_removal_preview(item)
        self.assertEqual(cmd, "pkexec pacman -Rns --noconfirm -- foo-bar zlib-old")
        self.assertNotIn("$(", cmd)

        # End-to-end check through dev_doctor.sh preview-remove
        dd_sh = os.path.join(SCRIPTS_DIR, "dev_doctor.sh")
        out = subprocess.check_output(
            ["bash", dd_sh, "action", "doc-health", "preview-remove", json.dumps([item])],
            text=True,
        )
        parsed = json.loads(out)
        self.assertTrue(parsed["ok"])
        self.assertEqual(parsed["commands"], ["pkexec pacman -Rns --noconfirm -- foo-bar zlib-old"])

    def test_orphan_removal_succeeds_only_when_exact_reviewed_list_matches(self):
        item = {"orphanPkgs": ["pkg-b", "pkg-a"]}
        executed = []
        removed = safe_fs.remove_verified_orphans(
            item,
            query_fn=lambda: ["pkg-a", "pkg-b"],
            exec_fn=lambda argv: executed.append(argv),
        )
        self.assertEqual(removed, ["pkg-a", "pkg-b"])
        self.assertEqual(executed, [["pkexec", "pacman", "-Rns", "--noconfirm", "--", "pkg-a", "pkg-b"]])

    def test_orphan_removal_fails_closed_when_list_changes_after_review(self):
        item = {"orphanPkgs": ["pkg-a", "pkg-b"]}
        executed = []
        # New orphan appeared after user reviewed the plan
        with self.assertRaises(ValueError) as ctx:
            safe_fs.remove_verified_orphans(
                item,
                query_fn=lambda: ["pkg-a", "pkg-b", "pkg-unexpected"],
                exec_fn=lambda argv: executed.append(argv),
            )
        self.assertIn("changed since scan", str(ctx.exception).lower())
        self.assertEqual(executed, [], "Must never invoke pkexec when orphan plan changed")

        # An orphan disappeared after review
        with self.assertRaises(ValueError):
            safe_fs.remove_verified_orphans(
                item,
                query_fn=lambda: ["pkg-a"],
                exec_fn=lambda argv: executed.append(argv),
            )
        self.assertEqual(executed, [])

        # Missing or invalid package name
        with self.assertRaises(ValueError):
            safe_fs.remove_verified_orphans({"orphanPkgs": []}, query_fn=lambda: [], exec_fn=lambda argv: executed.append(argv))
        with self.assertRaises(ValueError):
            safe_fs.remove_verified_orphans({"orphanPkgs": ["bad;rm"]}, query_fn=lambda: ["bad;rm"], exec_fn=lambda argv: executed.append(argv))
        self.assertEqual(executed, [])

    # --- 6. Verified process signaling (PID reuse protection) ---
    def test_verified_process_signaling_and_pid_reuse_refusal(self):
        import signal as sigmod
        proc = subprocess.Popen(["sleep", "30"])
        try:
            ident = safe_fs.capture_proc_identity(proc.pid)
            self.assertIsNotNone(ident)

            # Wrong starttime (simulating recycled PID) MUST be refused
            stale_item = {
                "path": str(proc.pid),
                "procIdentity": {
                    "pid": str(proc.pid),
                    "starttime": str(int(ident["starttime"]) + 12345),
                    "uid": ident["uid"],
                },
            }
            with self.assertRaises(ValueError) as ctx:
                safe_fs.signal_verified_process(stale_item, sigmod.SIGTERM)
            self.assertIn("reused", str(ctx.exception).lower())
            self.assertIsNone(proc.poll(), "Process must NOT be signaled on starttime mismatch")

            # Missing procIdentity MUST be refused
            with self.assertRaises(ValueError):
                safe_fs.signal_verified_process({"path": str(proc.pid)}, sigmod.SIGTERM)
            self.assertIsNone(proc.poll())

            # Matching procIdentity succeeds cleanly via pidfd_send_signal
            good_item = {"path": str(proc.pid), "procIdentity": ident}
            safe_fs.signal_verified_process(good_item, sigmod.SIGTERM)
            proc.wait(timeout=3)
            self.assertIsNotNone(proc.poll())
        finally:
            if proc.poll() is None:
                proc.kill()
                proc.wait()


if __name__ == "__main__":
    unittest.main(verbosity=2)
