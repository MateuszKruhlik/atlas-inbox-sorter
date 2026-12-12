"""Build and optionally install the local, ad-hoc signed manual app and its Desktop shortcut."""

import argparse
import os
import platform
import plistlib
import shutil
import subprocess
import zipfile
from pathlib import Path
from tempfile import TemporaryDirectory
from uuid import uuid4

from atlas_inbox.review.core import DEFAULT_POLICY, load_policy, read_json

from .classifier import Model
from .engine import InboxClient, guard

HERE = Path(__file__).resolve().parent
NAME = 'Atlas Inbox Sorter.app'
ID = 'com.mateuszkruhlik.AtlasInboxSorter'
HOME = Path.home()
SUPPORT = HOME / 'Library/Application Support/Atlas Inbox Sorter'
APP = HOME / 'Applications' / NAME
ALIAS = HOME / 'Desktop' / NAME
SOURCE = ['__init__', 'classifier', 'sources', 'media', 'planning', 'imports', 'journal', 'engine', 'main']


def command(*args):
    subprocess.run([str(x) for x in args], check=True)


def build(folder, policy, icon=None):
    folder.mkdir(mode=0o700, parents=True, exist_ok=True)
    target = folder / NAME
    if target.exists() or target.is_symlink():
        raise SystemExit('Choose a new build folder.')
    contents = target / 'Contents'
    bin_dir, res = contents / 'MacOS', contents / 'Resources'
    bin_dir.mkdir(parents=True)
    res.mkdir()
    plist = {
        'CFBundleName': 'Atlas Inbox Sorter',
        'CFBundleDisplayName': 'Atlas Inbox Sorter',
        'CFBundleExecutable': 'AtlasInboxSorter',
        'CFBundleIdentifier': ID,
        'CFBundlePackageType': 'APPL',
        'CFBundleShortVersionString': '0.1.0',
        'CFBundleVersion': '1',
        'CFBundleDevelopmentRegion': 'pl',
        'LSUIElement': True,
        'LSMinimumSystemVersion': '14.0',
        'NSHighResolutionCapable': True,
        'NSPrincipalClass': 'NSApplication',
    }
    if icon:
        plist['CFBundleIconFile'] = 'AppIcon.icns'
        with TemporaryDirectory(dir=folder) as temp:
            icons = Path(temp) / 'AppIcon.iconset'
            icons.mkdir()
            # Package the supplied, pre-rendered artwork in each size required by Finder.
            for size in (16, 32, 128, 256, 512):
                for scale, suffix in ((1, ''), (2, '@2x')):
                    output = icons / f'icon_{size}x{size}{suffix}.png'
                    subprocess.run(
                        [
                            '/usr/bin/sips',
                            '-z',
                            str(size * scale),
                            str(size * scale),
                            str(icon),
                            '--out',
                            str(output),
                        ],
                        stdout=subprocess.DEVNULL,
                        check=True,
                    )
            command('/usr/bin/iconutil', '-c', 'icns', icons, '-o', res / 'AppIcon.icns')
    (contents / 'Info.plist').write_bytes(plistlib.dumps(plist))
    for src, name in [('Features', 'AtlasFeatures'), ('Launcher', 'AtlasInboxSorter')]:
        command(
            '/usr/bin/swiftc',
            '-O',
            '-target',
            platform.machine() + '-apple-macosx14.0',
            HERE.parent / 'mac' / (src + '.swift'),
            '-o',
            bin_dir / name,
        )
        command('/usr/bin/codesign', '--force', '--sign', '-', '--timestamp=none', bin_dir / name)
    for name, modules in [('atlas_inbox', SOURCE), ('atlas_inbox/review', ['__init__', 'client', 'core'])]:
        sub = res / name
        sub.mkdir(parents=True)
        for module in modules:
            shutil.copyfile(HERE.parent / name / (module + '.py'), sub / (module + '.py'))
    (res / 'config').mkdir()
    shutil.copyfile(policy['path'], res / 'config/taxonomy.json')
    command('/usr/bin/plutil', '-lint', contents / 'Info.plist')
    command('/usr/bin/codesign', '--force', '--sign', '-', '--timestamp=none', target)
    verify(target)
    return target


def verify(path):
    command('/usr/bin/codesign', '--verify', '--deep', '--strict', path)
    plist = plistlib.loads((path / 'Contents/Info.plist').read_bytes())
    if not plist['LSUIElement'] or plist['CFBundleIdentifier'] != ID:
        raise ValueError('Wrong application identity.')


def archive_copy(bundle):
    """Keep rollback copies without registering duplicate applications in Spotlight."""
    if (
        bundle.name != NAME
        or bundle.is_symlink()
        or bundle.resolve() == APP.resolve()
        or (APP.exists() and bundle.samefile(APP))
    ):
        raise ValueError('Refusing to archive the installed app or an unrelated item.')
    verify(bundle)
    output = bundle.parent / (NAME + '.zip')
    if output.exists() or output.is_symlink():
        raise FileExistsError(output)
    entries = list(bundle.rglob('*'))
    if any(item.is_symlink() or not (item.is_file() or item.is_dir()) for item in entries):
        raise ValueError('Unexpected bundle contents.')
    files = {str(f.relative_to(bundle.parent)): f for f in entries if f.is_file()}
    if not files:
        raise ValueError('Empty bundle.')
    with zipfile.ZipFile(output, 'x', compression=zipfile.ZIP_DEFLATED) as archive:
        for name, file in files.items():
            archive.write(file, name)
    with zipfile.ZipFile(output) as archive:
        if (
            archive.testzip() is not None
            or set(archive.namelist()) != set(files)
            or any(archive.read(k) != p.read_bytes() for k, p in files.items())
        ):
            raise ValueError('Backup verification failed. Kept the original.')
    shutil.rmtree(bundle)
    return output


def refresh_shortcut():
    """Recreate our link so Finder refreshes the desktop item's own cached icon."""
    if not ALIAS.is_symlink():
        if ALIAS.exists():
            raise ValueError('An unrelated Desktop item exists.')
        ALIAS.symlink_to(APP, target_is_directory=True)
        return
    before = ALIAS.lstat()
    if ALIAS.resolve() != APP.resolve():
        raise ValueError('An unrelated shortcut exists.')
    new = ALIAS.with_name('.AtlasShortcut-' + uuid4().hex)
    new.symlink_to(APP, target_is_directory=True)
    try:
        if not (
            ALIAS.is_symlink()
            and ALIAS.resolve() == APP.resolve()
            and os.path.samestat(before, ALIAS.lstat())
        ):
            raise ValueError('Desktop shortcut changed during installation.')
        new.replace(ALIAS)
    finally:
        new.unlink(missing_ok=True)


def install(target, model, config, policy):
    # Never bind an install to whichever library happens to be open.
    binding = read_json(config)
    if not binding.get('views') or set(binding['views']) != set(policy['data']['views'].values()):
        raise ValueError('The selected smart folders do not match the saved profile.')
    guard(InboxClient(binding['boards']), policy, binding, views=True)
    Model(model)
    if read_json(model / 'weights.json')['policy'] != policy['sha256']:
        raise ValueError('Training policy and installed policy differ.')
    for tool in ('python3', 'ffmpeg', 'ffprobe'):
        if not os.access(Path('/opt/homebrew/bin') / tool, os.X_OK):
            raise ValueError('Missing Mac dependency ' + tool)
    if not (
        HOME / 'Library/Application Support/Atlas/Models/ViT-B-16-SigLIP2_image_8bit.mlmodelc'
    ).is_dir():
        raise ValueError('Missing Atlas model.')
    if ALIAS.is_symlink():
        if ALIAS.resolve() != APP.resolve():
            raise ValueError('An unrelated shortcut exists.')
    elif ALIAS.exists():
        raise ValueError('An unrelated Desktop item exists.')
    if APP.is_symlink() or SUPPORT.is_symlink():
        raise ValueError('Refusing to overwrite an indirect destination.')
    if APP.exists():
        verify(APP)
    if (SUPPORT / 'binding.json').exists() and read_json(SUPPORT / 'binding.json') != binding:
        raise ValueError('This Mac is bound to another library.')
    if (SUPPORT / 'history/active.json').exists():
        raise ValueError('Finish the existing run before upgrading.')
    if (
        subprocess.run(['/usr/bin/pgrep', '-x', 'AtlasInboxSorter'], stdout=subprocess.DEVNULL).returncode
        == 0
    ):
        raise ValueError('Close the running utility before upgrading.')
    SUPPORT.mkdir(mode=0o700, parents=True, exist_ok=True)
    APP.parent.mkdir(parents=True, exist_ok=True)
    if not ALIAS.parent.is_dir():
        raise ValueError('Missing Desktop.')
    (SUPPORT / 'model').mkdir(mode=0o700, exist_ok=True)
    backup = SUPPORT / 'previous' / uuid4().hex
    temporary = APP.parent / ('.AtlasInstall-' + uuid4().hex + '.app')
    shutil.copytree(target, temporary)
    verify(temporary)
    moved, installed = [], []
    try:
        for src, dest in [
            (config, SUPPORT / 'binding.json'),
            (model / 'weights.json', SUPPORT / 'model/weights.json'),
            (model / 'weights.bin', SUPPORT / 'model/weights.bin'),
            (temporary, APP),
        ]:
            if dest.exists():
                backup.mkdir(parents=True, exist_ok=True)
                dest.rename(backup / dest.name)
                moved.append((backup / dest.name, dest))
            if dest == APP:
                temporary.rename(APP)
            else:
                shutil.copyfile(src, dest)
            installed.append(dest)
        verify(APP)
        Model(SUPPORT / 'model')
        had_alias = ALIAS.is_symlink()
        refresh_shortcut()
        if not had_alias:
            installed.append(ALIAS)
        if not ALIAS.samefile(APP):
            raise ValueError('Desktop link does not lead to this app.')
    except Exception:
        for dest in reversed(installed):
            if dest == APP:
                shutil.rmtree(dest)
            else:
                dest.unlink(missing_ok=True)
        for old, dest in moved:
            old.rename(dest)
        raise
    if (backup / NAME).is_dir():
        archive_copy(backup / NAME)
    archive_copy(target)
    print(ALIAS)


def main():
    os.umask(0o077)
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('folder', type=Path)
    parser.add_argument('--install', action='store_true')
    parser.add_argument('--policy', type=Path, default=DEFAULT_POLICY)
    parser.add_argument('--icon', type=Path, help='Optional local square PNG with transparency')
    parser.add_argument('--model', type=Path)
    parser.add_argument('--binding', type=Path)
    args = parser.parse_args()
    if args.install and (not args.model or not args.binding):
        parser.error('--install needs --model and --binding')
    policy = load_policy(args.policy)
    if not policy['data'].get('views'):
        parser.error('Configure at least one smart folder before building.')
    target = build(args.folder.resolve(), policy, args.icon.resolve() if args.icon else None)
    if args.install:
        install(target, args.model.resolve(), args.binding.resolve(), policy)
    else:
        print(target)


if __name__ == '__main__':
    main()
