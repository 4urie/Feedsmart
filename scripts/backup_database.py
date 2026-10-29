"""Encrypted off-site logical backups. Never print credentials or database rows."""
from __future__ import annotations

import argparse
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tarfile
import tempfile
from urllib.parse import parse_qsl, urlencode, urlsplit, urlunsplit

SQL_FILES = ('roles.sql', 'schema.sql', 'data.sql')
VITAL_TABLES = ('profiles', 'pigs', 'cages', 'feeding_schedules', 'feeding_logs',
                'feed_commands', 'sensor_current', 'sensor_readings', 'metric_history',
                'power_statuses', 'daily_consumption', 'health_reminders', 'backup_runs')


def utc_now():
    return datetime.now(timezone.utc).isoformat()


def sha256(path):
    with Path(path).open('rb') as source:
        return hashlib.file_digest(source, 'sha256').hexdigest()


def database_url(value):
    url = urlsplit(value)
    if url.scheme not in ('postgres', 'postgresql') or not url.hostname or not url.password:
        raise ValueError('Set a complete database connection URL in SUPABASE_DB_URL.')
    if url.port == 6543:
        raise ValueError('Use the direct connection or session pooler (5432), not transaction pooling.')
    query = dict(parse_qsl(url.query))
    if query.get('sslmode', 'require') not in ('require', 'verify-ca', 'verify-full'):
        raise ValueError('The database connection must require TLS.')
    query.setdefault('sslmode', 'require')
    query.setdefault('connect_timeout', '20')
    return urlunsplit((url.scheme, url.netloc, url.path, urlencode(query), ''))


def database_identity(url):
    parts = urlsplit(url)
    return hashlib.sha256(f'{parts.hostname}|{parts.username}|{parts.path}'.encode()).hexdigest()


def run(command, *, label, input_data=None, env=None, timeout=1200):
    # Suppress child diagnostics: SQL errors may echo private data or a URL.
    try:
        result = subprocess.run(command, input=input_data, capture_output=True,
                                env=env, timeout=timeout, check=False)
    except (OSError, subprocess.TimeoutExpired):
        raise RuntimeError(f'{label} could not finish. Check tool availability and connectivity.') from None
    if result.returncode:
        raise RuntimeError(f'{label} failed (exit {result.returncode}); no backup success was recorded.')
    return result.stdout


def copy_counts(path):
    counts = {}
    active = None
    pattern = re.compile(r'^COPY "?(\w+)"?\."?(\w+)"? .* FROM stdin;$')
    with Path(path).open(encoding='utf-8') as data:
        for line in data:
            if active:
                if line.rstrip('\r\n') == r'\.':
                    active = None
                else:
                    counts[active] += 1
            else:
                match = pattern.match(line.rstrip('\r\n'))
                if match:
                    active = '.'.join(match.groups())
                    counts[active] = 0
    if active:
        raise ValueError('Incomplete COPY data in backup.')
    return counts


def create_manifest(folder, started_at):
    folder = Path(folder)
    for name in SQL_FILES:
        if not (folder / name).is_file() or (folder / name).stat().st_size == 0:
            raise ValueError(f'Missing or empty backup file: {name}')
    counts = copy_counts(folder / 'data.sql')
    missing = [name for name in VITAL_TABLES if f'public.{name}' not in counts]
    if missing or 'auth.users' not in counts:
        raise ValueError('Backup is missing vital tables or Auth users. Apply migrations and check access.')
    return {
        'format_version': 1, 'started_at': started_at, 'completed_at': utc_now(),
        'cli_version': '2.122.0', 'row_counts': counts,
        'files': {name: {'sha256': sha256(folder / name), 'bytes': (folder / name).stat().st_size}
                  for name in SQL_FILES},
        'limitations': ['Storage object bytes and project settings are not included.',
                        'Avoid schema migrations during the three dump commands.',
                        'Restore custom auth triggers and Realtime publication from repository SQL.'],
    }


def verify_folder(folder):
    folder = Path(folder)
    manifest = json.loads((folder / 'manifest.json').read_text(encoding='utf-8'))
    if manifest.get('format_version') != 1 or set(manifest.get('files', {})) != set(SQL_FILES):
        raise ValueError('Unsupported or incomplete backup manifest.')
    for name in SQL_FILES:
        path = folder / name
        expected = manifest['files'][name]
        if not path.is_file() or path.stat().st_size != expected['bytes'] or sha256(path) != expected['sha256']:
            raise ValueError(f'Backup integrity verification failed: {name}')
    if copy_counts(folder / 'data.sql') != manifest['row_counts']:
        raise ValueError('Backup row counts do not match the manifest.')
    if any(f'public.{table}' not in manifest['row_counts'] for table in VITAL_TABLES):
        raise ValueError('Backup is missing a vital table.')
    if 'auth.users' not in manifest['row_counts']:
        raise ValueError('Backup is missing Auth users.')
    return manifest


def gpg(input_path, output_path, *, decrypt=False):
    key = os.environ.get('BACKUP_PASSPHRASE', '')
    if len(key) < 32 or '\n' in key or '\r' in key:
        raise ValueError('BACKUP_PASSPHRASE must be at least 32 characters and contain no line breaks.')
    executable = os.environ.get('GPG_BIN', 'gpg')
    def tool_path(path):
        path = Path(path).resolve().as_posix()
        if os.name == 'nt' and '/usr/bin/' in executable.replace('\\', '/').lower():
            return '/' + path[0].lower() + path[2:]
        return path
    # Separate keyring prevents agent passphrase caching from masking a wrong-key test.
    with tempfile.TemporaryDirectory(prefix='feedsmart-gpg-') as home:
        os.chmod(home, 0o700)
        command = [executable, '--homedir', tool_path(home), '--batch', '--yes', '--pinentry-mode', 'loopback',
                   '--passphrase-fd', '0', '--output', tool_path(output_path)]
        command += ['--decrypt'] if decrypt else ['--symmetric', '--cipher-algo', 'AES256', '--compress-algo', 'none']
        command.append(tool_path(input_path))
        try:
            run(command, label='Backup decryption' if decrypt else 'Backup encryption',
                input_data=(key + '\n').encode(), timeout=600)
        finally:
            agent_tool = str(Path(executable).with_name('gpgconf.exe' if executable.endswith('.exe') else 'gpgconf'))
            try:
                subprocess.run([agent_tool, '--homedir', tool_path(home), '--kill', 'gpg-agent'],
                               capture_output=True, timeout=10)
            except (OSError, subprocess.TimeoutExpired):
                pass


def unpack_verified(archive, destination):
    destination = Path(destination)
    if destination.exists():
        raise ValueError('Extraction destination must not already exist.')
    with tempfile.TemporaryDirectory(prefix='feedsmart-verify-') as temporary:
        temporary = Path(temporary)
        compressed = temporary / 'backup.tar.gz'
        gpg(archive, compressed, decrypt=True)
        extracted = temporary / 'verified'
        extracted.mkdir()
        allowed = set(SQL_FILES) | {'manifest.json'}
        with tarfile.open(compressed, 'r:gz') as bundle:
            members = bundle.getmembers()
            if len(members) != len(allowed) or {m.name for m in members} != allowed:
                raise ValueError('Unexpected backup archive contents.')
            for member in members:
                if not member.isfile():
                    raise ValueError('Links and directories are not allowed in a backup.')
                source = bundle.extractfile(member)
                with (extracted / member.name).open('wb') as target:
                    shutil.copyfileobj(source, target)
        manifest = verify_folder(extracted)
        shutil.copytree(extracted, destination)
    return manifest


def backup(destination):
    url = database_url(os.environ.get('SUPABASE_DB_URL', ''))
    destination = Path(destination)
    if destination.exists():
        raise ValueError('Backup output already exists; choose a new directory.')
    started = utc_now()
    with tempfile.TemporaryDirectory(prefix='feedsmart-dump-') as temporary:
        folder = Path(temporary)
        for name, flags in [('roles.sql', ['--role-only']), ('schema.sql', []),
                            ('data.sql', ['--data-only', '--use-copy', '-x', 'storage.buckets_vectors',
                                          '-x', 'storage.vector_indexes'])]:
            run(['supabase', 'db', 'dump', '--db-url', url, '-f', str(folder / name), *flags],
                label=f'Database dump ({name})')
        manifest = create_manifest(folder, started)
        manifest['source_identity'] = database_identity(url)
        (folder / 'manifest.json').write_text(json.dumps(manifest, indent=2), encoding='utf-8')
        compressed = folder / 'backup.tar.gz'
        with tarfile.open(compressed, 'w:gz') as bundle:
            for name in (*SQL_FILES, 'manifest.json'):
                bundle.add(folder / name, arcname=name)
        encrypted = folder / 'database.tar.gz.gpg'
        gpg(compressed, encrypted)
        # Verify the exact encrypted artifact before making it eligible for upload.
        unpack_verified(encrypted, folder / 'roundtrip')
        destination.mkdir(parents=True)
        shutil.copyfile(encrypted, destination / encrypted.name)
        (destination / 'SHA256SUMS').write_text(f'{sha256(encrypted)}  {encrypted.name}\n', encoding='ascii')
    print('Encrypted backup created and integrity-verified. Upload is still required.')


def record_status(status, artifact=None, folder=None):
    url = database_url(os.environ.get('SUPABASE_DB_URL', ''))
    run_id = os.environ.get('BACKUP_RUN_ID', '')
    if not re.fullmatch(r'[a-zA-Z0-9_-]{1,100}', run_id):
        raise ValueError('Set a valid BACKUP_RUN_ID.')
    env = dict(os.environ, PGDATABASE=url)
    command = ['psql', '-X', '-q', '-At', '-v', 'ON_ERROR_STOP=1', '-v', f'run_id={run_id}']
    if status == 'running':
        sql = "INSERT INTO public.backup_runs(id, status) VALUES (:'run_id', 'running') RETURNING id;"
    elif status == 'failed':
        sql = "UPDATE public.backup_runs SET status='failed', completed_at=clock_timestamp() WHERE id=:'run_id' AND status <> 'completed';"
    else:
        if not artifact or not folder:
            raise ValueError('Uploaded artifact name and backup directory are required.')
        archive = Path(folder) / 'database.tar.gz.gpg'
        command += ['-v', f'artifact={artifact}', '-v', f'hash={sha256(archive)}',
                    '-v', f'bytes={archive.stat().st_size}']
        sql = """UPDATE public.backup_runs SET status='completed', completed_at=clock_timestamp(),
          expires_at=clock_timestamp()+interval '7 days', artifact_name=:'artifact',
          archive_sha256=:'hash', archive_bytes=:'bytes'::bigint
          WHERE id=:'run_id' AND status='running' RETURNING id;"""
    result = run(command, label='Backup status recording', input_data=sql.encode(), env=env, timeout=60)
    if status != 'failed' and result.strip() != run_id.encode():
        raise RuntimeError('Backup status was not saved. Check the backup_runs migration and run identifier.')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest='command', required=True)
    create = commands.add_parser('backup')
    create.add_argument('--output', required=True)
    verify = commands.add_parser('verify')
    verify.add_argument('--archive', required=True)
    verify.add_argument('--output', required=True, help='New folder for verified SQL files; does not restore a database.')
    status = commands.add_parser('status')
    status.add_argument('state', choices=['running', 'completed', 'failed'])
    status.add_argument('--artifact')
    status.add_argument('--folder')
    args = parser.parse_args()
    try:
        if args.command == 'backup':
            backup(args.output)
        elif args.command == 'verify':
            unpack_verified(args.archive, args.output)
            print('Verified and extracted. No database was modified.')
        else:
            record_status(args.state, args.artifact, args.folder)
    except (ValueError, RuntimeError, OSError, KeyError, tarfile.TarError) as error:
        # All deliberate errors are static descriptions; avoid raw OS/SQL diagnostics.
        message = str(error) if isinstance(error, (ValueError, RuntimeError)) else 'Backup file operation failed.'
        parser.exit(1, message + '\n')


if __name__ == '__main__':
    main()
