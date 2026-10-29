"""Restore a verified FeedSmart backup into a NEW, empty Supabase project."""
import argparse
import os
from pathlib import Path
import tempfile

from backup_database import database_identity, database_url, run, unpack_verified


def restore(archive):
    target = database_url(os.environ.get('RESTORE_DB_URL', ''))
    env = dict(os.environ, PGDATABASE=target)
    with tempfile.TemporaryDirectory(prefix='feedsmart-recovery-') as temporary:
        folder = Path(temporary) / 'verified'
        manifest = unpack_verified(archive, folder)
        if not manifest.get('source_identity'):
            raise ValueError('This archive lacks source identification; use the manual recovery guide.')
        if database_identity(target) == manifest['source_identity']:
            raise ValueError('Refusing to restore into the source database.')
        populated = run(['psql', '-X', '-At', '-v', 'ON_ERROR_STOP=1', '-c',
                         "SELECT to_regclass('public.pigs') IS NOT NULL OR EXISTS (SELECT 1 FROM auth.users);"],
                        label='Restore destination check', env=env, timeout=60).strip()
        if populated != b'f':
            raise ValueError('Use a new Supabase project with no FeedSmart schema or Auth users.')
        after = Path(__file__).resolve().parents[1] / 'supabase' / 'after_database_restore.sql'
        run(['psql', '-X', '--single-transaction', '-v', 'ON_ERROR_STOP=1',
             '--file', str(folder / 'roles.sql'), '--file', str(folder / 'schema.sql'),
             '--command', 'SET session_replication_role = replica',
             '--file', str(folder / 'data.sql'), '--file', str(after)],
            label='Database restore transaction', env=env, timeout=1800)
    print('Database restored; pending commands failed and schedules disabled. Validate before reconnecting hardware.')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--archive', required=True)
    parser.add_argument('--confirm-new-project', action='store_true', required=True)
    args = parser.parse_args()
    try:
        restore(args.archive)
    except (RuntimeError, ValueError, OSError) as error:
        message = str(error) if isinstance(error, (RuntimeError, ValueError)) else 'Recovery file operation failed.'
        parser.exit(1, message + '\n')


if __name__ == '__main__':
    main()
