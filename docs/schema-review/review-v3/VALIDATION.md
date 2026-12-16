# Isolated local Supabase validation

Use a throwaway directory outside the original repository. This workflow starts only a local Supabase stack in Docker. It does not link to a Supabase project and does not connect to a hosted database.

## Prerequisites

- Docker Desktop running.
- Supabase CLI 3.x. The CLI installed during this review reports 3.6.0.
- Available local ports for a Supabase stack.
- No credentials are required. Do not run `supabase link` or supply `--remote`.

## Prepare a scratch project

From the repository root, run these commands after authorization to begin local validation:

```sh
scratch_dir="$(mktemp -d /tmp/construction-ai-phase1c.phase1g.XXXXXX)"
mkdir -p "$scratch_dir/supabase/migrations" "$scratch_dir/supabase/tests/database"
supabase init --workdir "$scratch_dir"
cp docs/schema-review/review-v3/001_construction_ai_baseline.sql "$scratch_dir/supabase/migrations/20261216000100_construction_ai_baseline.sql"
cp docs/schema-review/review-v3/002_seed_picklists.sql "$scratch_dir/supabase/migrations/20261216000200_seed_picklists.sql"
cp docs/schema-review/review-v3/003_secure_operations.sql "$scratch_dir/supabase/migrations/20261216000300_secure_operations.sql"
cp docs/schema-review/review-v3/004_document_management_foundation.sql "$scratch_dir/supabase/migrations/20261216000400_document_management_foundation.sql"
cp docs/schema-review/review-v3/005_organization_entity_labels.sql "$scratch_dir/supabase/migrations/20261216000500_organization_entity_labels.sql"
cp docs/schema-review/review-v3/tests/phase1c_*.sql docs/schema-review/review-v3/tests/phase1e_storage_test.sql "$scratch_dir/supabase/tests/database/"
cp docs/schema-review/review-v3/tests/phase1f_document_management_test.sql "$scratch_dir/supabase/tests/database/"
cp docs/schema-review/review-v3/tests/phase1g_entity_labels_test.sql "$scratch_dir/supabase/tests/database/"
```

The scratch directory gets its own `supabase/config.jsonc` and only the candidate SQL. The existing POC migrations and app are not copied or touched.

## Start and validate

```sh
supabase start --workdir "$scratch_dir"
supabase db reset --workdir "$scratch_dir"
supabase test db --workdir "$scratch_dir" --jobs 1 "$scratch_dir/supabase/tests/database"
python3 docs/schema-review/review-v3/tests/phase1e_local_integration.py "$scratch_dir"
python3 -m pytest -q tests/test_entity_labels.py
```

The reset applies candidate migrations 001–005 in timestamp order to the disposable local database. Pass the absolute scratch test path because test paths resolve from the shell working directory, even when `--workdir` selects a different project. The pgTAP command runs tests serially. The Python standard-library integration harness then seeds disposable fixtures in the local Postgres container and verifies Storage API upload, trusted version completion, signed URL access, original-file deletion denial, cross-tenant move/delete denial, concurrent awards, and concurrent last-owner protection. It reads local API/JWT settings from `supabase status` internally and does not print or save them. The final command tests the application defaults registry without connecting to Supabase. Run all commands only for this scratch project.

Capture and review the migration output and TAP results. A `no files matched pattern: supabase/seed.sql` message may appear because the generated scratch config names an optional seed file that is absent. It did not prevent migrations or tests in the verified run. For revalidation, `supabase db reset` is permitted only with this new disposable scratch `--workdir`. Never run `supabase link`, `--remote`, hosted connection strings, or the original repository's `supabase/migrations/`. When finished, stop only the named scratch stack with the matching `--workdir`. Remove the scratch directory after reviewing the results.

Current CLI guidance says `supabase test db` requires a local stack and supports positional paths. See the [Supabase CLI test reference](https://supabase.com/docs/reference/cli/supabase-test-db) and [pgTAP testing guide](https://supabase.com/docs/guides/database/testing).
