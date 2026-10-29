import json
import os
from pathlib import Path
import sys
import tarfile
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import backup_database as backup
import restore_database as recovery


class BackupTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.folder = Path(self.temporary.name)
        self.addCleanup(self.temporary.cleanup)

    def fixture(self):
        (self.folder / 'roles.sql').write_text('-- test roles\n')
        (self.folder / 'schema.sql').write_text('-- test schema\n')
        tables = ['auth.users', *[f'public.{name}' for name in backup.VITAL_TABLES]]
        (self.folder / 'data.sql').write_text(''.join(
            f'COPY {name} (id) FROM stdin;\nrow-1\n\\.\n' for name in tables))
        manifest = backup.create_manifest(self.folder, backup.utc_now())
        (self.folder / 'manifest.json').write_text(json.dumps(manifest))
        return manifest

    def test_corrupt_sql_fails_verification(self):
        self.fixture()
        backup.verify_folder(self.folder)
        (self.folder / 'data.sql').write_text('corrupted')
        with self.assertRaisesRegex(ValueError, 'integrity'):
            backup.verify_folder(self.folder)

    def test_missing_vital_table_cannot_be_backed_up(self):
        self.fixture()
        (self.folder / 'data.sql').write_text('COPY public.pigs (id) FROM stdin;\n\\.\n')
        with self.assertRaisesRegex(ValueError, 'missing vital'):
            backup.create_manifest(self.folder, backup.utc_now())

    def test_copy_counts_handles_escaped_newlines(self):
        path = self.folder / 'rows.sql'
        path.write_text('COPY "public"."pigs" (id, notes) FROM stdin;\npig\tfirst\\nsecond\n\\.\n')
        self.assertEqual(backup.copy_counts(path), {'public.pigs': 1})
        path.write_text('COPY public.pigs (id) FROM stdin;\nunfinished\n')
        with self.assertRaisesRegex(ValueError, 'Incomplete'):
            backup.copy_counts(path)

    def test_connection_requires_tls_and_session_pooling(self):
        self.assertIn('sslmode=require', backup.database_url('postgresql://postgres:test@example.invalid:5432/postgres'))
        for url in ['postgresql://postgres:test@example.invalid:6543/postgres',
                    'postgresql://postgres:test@example.invalid/postgres?sslmode=disable']:
            with self.assertRaises(ValueError):
                backup.database_url(url)

    def test_child_failure_does_not_disclose_database_contents(self):
        with patch.object(backup.subprocess, 'run') as child:
            child.return_value.returncode = 1
            child.return_value.stderr = b'secret database row'
            with self.assertRaises(RuntimeError) as error:
                backup.run(['tool'], label='Export')
            self.assertNotIn('secret', str(error.exception))

    def test_real_encryption_roundtrip_and_wrong_key(self):
        self.fixture()
        archive = self.folder / 'test.tar.gz'
        with tarfile.open(archive, 'w:gz') as bundle:
            for name in (*backup.SQL_FILES, 'manifest.json'):
                bundle.add(self.folder / name, arcname=name)
        encrypted = self.folder / 'test.gpg'
        executable = 'C:/Program Files/Git/usr/bin/gpg.exe' if os.name == 'nt' else 'gpg'
        with patch.dict(os.environ, {'BACKUP_PASSPHRASE': 'test-key-only-' * 4, 'GPG_BIN': executable}):
            backup.gpg(archive, encrypted)
            restored = self.folder / 'restored'
            backup.unpack_verified(encrypted, restored)
            self.assertEqual((restored / 'data.sql').read_bytes(), (self.folder / 'data.sql').read_bytes())
            with patch.dict(os.environ, {'BACKUP_PASSPHRASE': 'wrong-test-key-' * 4}):
                with self.assertRaises(RuntimeError):
                    backup.unpack_verified(encrypted, self.folder / 'wrong-key')
        self.assertFalse((self.folder / 'wrong-key').exists())

    def test_restore_refuses_source_database_before_any_sql(self):
        url = 'postgresql://postgres:test@example.invalid:5432/postgres?sslmode=require'
        with patch.dict(os.environ, {'RESTORE_DB_URL': url}), \
             patch.object(recovery, 'unpack_verified', return_value={'source_identity': backup.database_identity(url)}), \
             patch.object(recovery, 'run') as command:
            with self.assertRaisesRegex(ValueError, 'source database'):
                recovery.restore('test.gpg')
            command.assert_not_called()

    def test_restore_refuses_populated_destination(self):
        url = 'postgresql://postgres:test@new.invalid:5432/postgres?sslmode=require'
        with patch.dict(os.environ, {'RESTORE_DB_URL': url}), \
             patch.object(recovery, 'unpack_verified', return_value={'source_identity': 'different-source'}), \
             patch.object(recovery, 'run', return_value=b't\n') as command:
            with self.assertRaisesRegex(ValueError, 'new Supabase project'):
                recovery.restore('test.gpg')
            self.assertEqual(command.call_count, 1)  # Only the read-only preflight.


if __name__ == '__main__':
    unittest.main()
