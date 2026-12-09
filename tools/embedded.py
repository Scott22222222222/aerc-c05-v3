#!/usr/bin/env python3
"""Extract, check and repack the Python embedded in launcher/c05-start-v3.sh.

The launcher carries gzip+base64 overlays and three heredoc scripts. This tool
keeps a readable copy of each one under src/ so they can be diffed and reviewed.

    python tools/embedded.py extract   # launcher -> src/ (overwrites src/)
    python tools/embedded.py check     # fail if src/ and the launcher differ
    python tools/embedded.py pack --out build/c05-start-v3.sh
                                       # src/ -> new launcher; blobs whose
                                       # source is unchanged keep their bytes

pack never writes over the launcher. When nothing in src/ changed, its output
is byte-identical to the launcher, so the deployed SHA-256 stays the same.
"""
import argparse
import base64
import gzip
import hashlib
import re
import sys
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
LAUNCHER = ROOT / 'launcher' / 'c05-start-v3.sh'
SRC = ROOT / 'src'

BLOB = re.compile(r'H4sI[A-Za-z0-9+/=]{200,}')
HEREDOCS = {
    'C05_STATIONARY_PREVIEW': 'inline/stationary_preview.py',
    'C05_REVIEWED_PREVIEW': 'inline/reviewed_preview.py',
    'PY': 'inline/bootstrap.py',
}

# (pattern searched just before the blob, pattern just after, target path).
# {0} in the target is filled from the first group of the "before" pattern.
RULES = [
    (r"from c05 import (\w+) as \w+\\nexec\(compile\(gzip\.decompress\(base64\.b64decode\('$", '', 'overlays/c05/{0}.py'),
    (r"exec\(compile\(gzip\.decompress\(base64\.b64decode\('$", r"^'\)\), 'c05/(\w+)\.py'", 'overlays/c05/{0}.py'),
    (r"SURVEY_RESOURCE = json\.loads\(gzip\.decompress\(base64\.b64decode\('$", '', 'overlays/c05/survey_course.resource.json'),
    (r"source = gzip\.decompress\(base64\.b64decode\('$", r"^'\)\)\.decode\('utf-8'\)", 'overlays/c05/live.py'),
    (r"Path\('diamond_watch\.py'\).*source = gzip\.decompress\(base64\.b64decode\('$", '', 'overlays/diamond_watch.py'),
    (r'b64decode\("$', r'Replay-C05-Preview\.py', 'tools/replay_preview.py'),
]


def name_for(text, match, index):
    before = text[max(0, match.start() - 1500):match.start()]
    after = text[match.end():match.end() + 400]
    for pattern_before, pattern_after, target in RULES:
        found_before = re.search(pattern_before, before, re.S)
        found_after = re.search(pattern_after, after) if pattern_after else True
        if found_before and found_after:
            groups = list(found_before.groups())
            if pattern_after:
                groups += list(found_after.groups())
            return target.format(*groups)
    return f'unknown/blob-{index:02d}.txt'


PLACEHOLDER = '@EMBED({})@'


def scan(text):
    """Return the embedded pieces as (path, kind, span, data).

    Blobs inside a heredoc are not listed separately in the heredoc's text:
    the heredoc copy shows @EMBED(path)@ where the blob sits.
    """
    blobs = []
    for index, match in enumerate(BLOB.finditer(text)):
        name = name_for(text, match, index)
        if any(name == other for other, *_ in blobs):
            raise SystemExit(f'Two embedded pieces map to {name}; extend RULES.')
        blobs.append((name, 'blob', match.span(), gzip.decompress(base64.b64decode(match.group()))))
    pieces = list(blobs)
    for marker, name in HEREDOCS.items():
        opener = re.search(rf"<<'{marker}'[^\n]*\n", text)
        if not opener:
            continue
        start, end = opener.end(), text.index(f'\n{marker}\n', opener.end()) + 1
        body, cursor = [], start
        for blob_name, _, (b_start, b_end), _ in blobs:
            if start <= b_start and b_end <= end:
                body += [text[cursor:b_start], PLACEHOLDER.format(blob_name)]
                cursor = b_end
        body.append(text[cursor:end])
        pieces.append((name, 'heredoc', (start, end), ''.join(body).encode('utf-8')))
    return pieces


def read_launcher(path):
    return path.read_bytes().decode('utf-8')


def read_source(name, embedded):
    """Match the embedded text's line endings on existing Windows checkouts."""
    path = SRC / name
    data = path.read_bytes()
    if path.suffix in ('.py', '.json') and b'\r\n' not in embedded:
        return data.replace(b'\r\n', b'\n')
    return data


def extract(args):
    text = read_launcher(args.launcher)
    pieces = list(scan(text))
    for sub in ('overlays', 'tools', 'inline', 'unknown'):
        for old in (SRC / sub).rglob('*') if (SRC / sub).exists() else []:
            if old.is_file():
                old.unlink()
    for name, _, _, data in pieces:
        target = SRC / name
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(data)
        print(f'{name:48} {len(data):7} bytes')
    if any(name.startswith('unknown/') for name, *_ in pieces):
        print('Some pieces could not be named; see src/unknown/.', file=sys.stderr)


def check(args):
    text = read_launcher(args.launcher)
    problems = 0
    expected = set()
    for name, _, _, data in scan(text):
        expected.add(name)
        target = SRC / name
        if not target.is_file():
            print(f'missing  {name}')
            problems += 1
        elif read_source(name, data) != data:
            print(f'differs  {name}')
            problems += 1
    for sub in ('overlays', 'tools', 'inline', 'unknown'):
        base = SRC / sub
        for extra in base.rglob('*') if base.exists() else []:
            rel = extra.relative_to(SRC).as_posix()
            if extra.is_file() and rel not in expected:
                print(f'extra    {rel}')
                problems += 1
    digest = hashlib.sha256(args.launcher.read_bytes()).hexdigest()
    print(f'launcher sha256 {digest}')
    if problems:
        raise SystemExit(f'{problems} difference(s) between src/ and the launcher.')
    print(f'OK: {len(expected)} embedded files match src/.')


def compress(data):
    # Same container as the originals: gzip, level 9, mtime 0.
    packer = zlib.compressobj(9, zlib.DEFLATED, 31)
    return base64.b64encode(packer.compress(data) + packer.flush()).decode('ascii')


def pack(args):
    text = read_launcher(args.launcher)
    out = Path(args.out).resolve()
    if out in (args.launcher.resolve(), LAUNCHER.resolve()):
        raise SystemExit('pack will not overwrite the launcher; choose another --out.')
    pieces = scan(text)
    encoded, changed = {}, []
    for name, kind, (start, end), data in pieces:
        if kind != 'blob':
            continue
        new = read_source(name, data)
        encoded[name] = text[start:end] if new == data else compress(new)
        if new != data:
            changed.append(name)
    heredoc_spans = [span for _, kind, span, _ in pieces if kind == 'heredoc']
    edits = []
    for name, kind, (start, end), data in pieces:
        if kind == 'blob':
            if not any(h0 <= start and end <= h1 for h0, h1 in heredoc_spans):
                edits.append((start, end, encoded[name]))
            continue
        new = read_source(name, data)
        body = new.decode('utf-8')
        if new != data:
            changed.append(name)
        if not body.endswith('\n'):
            body += '\n'
        body = re.sub(r'@EMBED\(([^)]+)\)@', lambda m: encoded[m.group(1)], body)
        edits.append((start, end, body))
    for start, end, replacement in sorted(edits, reverse=True):
        text = text[:start] + replacement + text[end:]
    for name in changed:
        print(f'repacked {name}')
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_bytes(text.encode('utf-8'))
    digest = hashlib.sha256(out.read_bytes()).hexdigest()
    print(f'{out} sha256 {digest}')
    if not changed:
        print('No changes: output is byte-identical to the launcher.')
    else:
        print('Hashes inside the launcher are not updated; run a stationary check before deploying.')


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--launcher', type=Path, default=LAUNCHER)
    commands = parser.add_subparsers(dest='command', required=True)
    commands.add_parser('extract')
    commands.add_parser('check')
    packer = commands.add_parser('pack')
    packer.add_argument('--out', required=True)
    args = parser.parse_args()
    {'extract': extract, 'check': check, 'pack': pack}[args.command](args)


if __name__ == '__main__':
    main()
