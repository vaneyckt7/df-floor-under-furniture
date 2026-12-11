"""Assemble the Steam Workshop mod folder.

    python tools/build_mod.py [output folder]        (default: dist/floor_under_furniture)

The result holds info.txt, preview.png and scripts_modinstalled/ with the script.
DFHack adds scripts_modinstalled/ of every installed mod to its script path, so the tool works in
any fort without the mod being part of the world. To publish, run tools/upload_workshop.py.
"""
import os
import shutil
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
GAME = os.path.join(ROOT, 'game')


def main():
    out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, 'dist', 'floor_under_furniture')
    if os.path.exists(out):
        if not os.path.isdir(os.path.join(out, 'scripts_modinstalled')):   # only ever delete a folder this script built
            sys.exit('%s exists and is not a mod folder; not touching it' % out)
        shutil.rmtree(out)
    scripts = os.path.join(out, 'scripts_modinstalled')
    os.makedirs(scripts)
    for name in ('info.txt', 'preview.png'):
        shutil.copy2(os.path.join(ROOT, 'steam', name), out)
    count = 2
    for name in sorted(os.listdir(GAME)):
        if name.endswith('.lua'):
            shutil.copy2(os.path.join(GAME, name), scripts)
            count += 1
    assert count == 3, 'expected info.txt, preview.png and the script'
    print('%d files in %s' % (count, out))


if __name__ == '__main__':
    main()
