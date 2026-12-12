import tempfile
import unittest
import zipfile
from pathlib import Path
from unittest.mock import patch

from atlas_inbox import build


class Packaging(unittest.TestCase):
    def test_updating_the_app_replaces_the_desktop_icon_entry(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            app = root / 'Applications' / build.NAME
            alias = root / 'Desktop' / build.NAME
            app.mkdir(parents=True)
            alias.parent.mkdir()
            with patch.object(build, 'APP', app), patch.object(build, 'ALIAS', alias):
                build.refresh_shortcut()
                old_inode = alias.lstat().st_ino
                build.refresh_shortcut()
                self.assertNotEqual(old_inode, alias.lstat().st_ino)
                self.assertTrue(alias.is_symlink() and alias.samefile(app))
                self.assertEqual(list(alias.parent.iterdir()), [alias])

    def test_refresh_never_overwrites_an_unrelated_desktop_item(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            app, alias, other = root / 'installed', root / build.NAME, root / 'other'
            app.mkdir()
            other.write_text('leave me alone')
            with patch.object(build, 'APP', app), patch.object(build, 'ALIAS', alias):
                alias.symlink_to(other)
                with self.assertRaises(ValueError):
                    build.refresh_shortcut()
                self.assertTrue(alias.samefile(other))
                alias.unlink()
                alias.write_text('mine')
                with self.assertRaises(ValueError):
                    build.refresh_shortcut()
                self.assertEqual(alias.read_text(), 'mine')

    def test_only_verified_extra_copies_become_archives(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            installed = root / 'Applications' / build.NAME
            extra = root / 'old-version' / build.NAME
            for bundle in (installed, extra):
                part = bundle / 'Contents' / 'MacOS' / 'AtlasInboxSorter'
                part.parent.mkdir(parents=True)
                part.write_bytes(b'old code')
                part.chmod(0o700)
            with patch.object(build, 'APP', installed), patch.object(build, 'verify'):
                with self.assertRaises(ValueError):
                    build.archive_copy(installed)
                archive = build.archive_copy(extra)
                self.assertTrue(installed.exists())
                self.assertFalse(extra.exists())
                with zipfile.ZipFile(archive) as zip_file:
                    self.assertIsNone(zip_file.testzip())
                    self.assertEqual(
                        zip_file.read(build.NAME + '/Contents/MacOS/AtlasInboxSorter'), b'old code'
                    )

    def test_name_collision_does_not_remove_or_replace_source_or_archive(self):
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            bundle = root / build.NAME
            bundle.mkdir()
            existing = root / (build.NAME + '.zip')
            existing.write_bytes(b'old')
            with patch.object(build, 'verify'), self.assertRaises(FileExistsError):
                build.archive_copy(bundle)
            self.assertTrue(bundle.is_dir())
            self.assertEqual(existing.read_bytes(), b'old')
