import unittest
from boundary import allowed

class BoundaryTest(unittest.TestCase):
    def test_rejects_customer_and_runtime_files_even_if_forced_into_git(self):
        for path in ('web/.env.production', 'files/roster.csv', 'book.XLSX', 'ops/payload.json',
                     'web/tmp/db.dump', 'web/tests/release.har', 'logs/action.log', 'certs/client.pem',
                     '.github/workflows/publish.yml', 'web/app/other.svg', 'web/.vercel/project.json', 'supabase/export.sql',
                     'supabase/migrations/measurements.sql', 'data.xlsx.zip'):
            with self.subTest(path=path):
                self.assertFalse(allowed(path))

    def test_accepts_code_and_controlled_manifest(self):
        for path in ('web/package-lock.json','web/app/icon.svg','web/lib/origin.ts', 'etl/maestro.py',
                     '.github/workflows/ci.yml','supabase/migrations/20261219220100_maestro.sql'):
            with self.subTest(path=path):
                self.assertTrue(allowed(path))
