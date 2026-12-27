"""Reject non-source payloads before installing or executing dependencies."""
import re
import subprocess
from pathlib import PurePosixPath


FIXED = {
    '.gitignore', '.github/README.md', '.github/dependabot.yml',
    '.github/workflows/ci.yml', 'requirements.txt', 'control-saldos/Cargo.lock',
    'control-saldos/Cargo.toml', 'web/package-lock.json', 'web/package.json',
    'web/tsconfig.json', 'web/vercel.json', 'web/app/brand/OFL.txt',
    'web/app/brand/google-sans-latin.woff2', 'web/app/brand/google.svg', 'web/app/icon.svg',
    'supabase/sql/conciliacion.sql', 'supabase/sql/diccionario.sql',
    'supabase/sql/ensayo_cierres.sql', 'supabase/sql/inventario.sql',
    'supabase/sql/supervision.sql',
}
CODE = {'web': {'.ts', '.tsx', '.mjs', '.css', '.sh'}, 'qa': {'.py'},
        'etl': {'.py'}, 'qa-sql': {'.sh', '.sql'}, 'control-saldos': {'.rs'}}


def allowed(path):
    if path in FIXED:
        return True
    p = PurePosixPath(path)
    if not p.parts or p.is_absolute() or any(part.startswith('.') for part in p.parts):
        return False
    if p.parts[0] == 'supabase':
        return bool(re.fullmatch(r'supabase/(?:migrations/\d{14}_[a-z0-9_]+|rollback/\d{14}_[a-z0-9_]+\.down)\.sql', path))
    return p.suffix in CODE.get(p.parts[0], set())


if __name__ == '__main__':
    entries = subprocess.check_output(['git', 'ls-files', '--stage', '-z']).decode().split('\0')
    bad = 0
    for entry in filter(None, entries):
        metadata, path = entry.split('\t', 1)
        bad += int(metadata.split()[0] not in {'100644', '100755'} or not allowed(path))
    if bad or len(entries) < 2:
        raise SystemExit(f'Unexpected tracked files or modes: {bad}. Inspect the index privately.')
    print(f'Checked {len(entries)-1} tracked paths.')
