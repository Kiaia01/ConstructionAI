# Resume the Source Construction demo

- **Local Git checkpoint** `source-construction-demo-2026-12-10`
- **Private backup folder** `~/Documents/Construction-AI-Backups/2026-12-10-crm.YWMi6i`
- **Local preview** http://127.0.0.1:8767
- **Next decision** Review customer-demo hosting before deploying. Transaction and receipt processing can continue locally. The Ring’s End workbook has not been imported.

Start a fresh Codex conversation at the repository root and have it read this note. Use the tag as the baseline, ideally in a separate worktree while the original working tree has changes. The private folder also contains a standalone Git bundle if this checkout is unavailable. Restore it with `git clone --branch checkpoint/source-construction-demo-2026-12-10 <path-to-crm-checkpoint.bundle> <new-directory>`.

If the existing preview no longer runs, use this sequence:

1. In a fresh checkout of the checkpoint, install the Python requirements. With the Supabase CLI installed, run `SUPABASE_EXPERIMENTAL_STACK_ENABLED=1 supabase init` and then `supabase start --runtime native --preparation on-demand`. Start with a fresh local stack. The four repository migrations reconstruct the CRM schema.
2. Save `supabase status --output-format json` to a private temporary file. From the backup folder, run `python3 demo-backup.py restore --status <status.json> --file source-construction-demo.json --credentials-out <new-private-login.json>`. Supply `--psql <path-to-psql>` if it is not on your PATH. The native runtime also includes a `psql` binary in its stack cache. This restores only the synthetic demo tenant and issues a new demo password.
3. Set `SUPABASE_URL` and `SUPABASE_PUBLISHABLE_KEY` from that local stack in your private `.env`. Run `python3 -m app.routes.crm` and open the local preview with the newly generated demo sign-in.
4. Run `supabase test db` and `python3 -m pytest -q`. The checkpoint passed 58 database tests and 6 Python tests. The backup was restored to a separate local instance, compared row for row, and verified through CRM sign-in.

Keep the backup, credentials, and status JSON private. The checkpoint excludes source PDFs, transaction workbooks, and local credentials. No cloud deployment was made.
