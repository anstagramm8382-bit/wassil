WASL | وَصْل — current handoff (2026-12-19)

Repository: https://github.com/anstagramm8382-bit/wassil
Published app: https://anstagramm8382-bit.github.io/wassil/
Admin page: https://anstagramm8382-bit.github.io/wassil/admin.html

Current published frontend release: 1.8.9.
The successful GitHub Actions deployment is run 50528205000:
https://github.com/anstagramm8382-bit/wassil/actions/runs/50528205000

Before making changes, read STATUS-AND-HANDOFF.md and the latest section at the top of WASL-CHANGES.md.
For frontend-only changes, update app-version.json and the service-worker cache key in sw.js, validate all inline scripts, then verify the GitHub Actions deployment against the main branch SHA.

Do not run schema.sql or old migrations on production. Do not change Supabase Auth, RLS, Storage, database objects, project settings, or existing data without the owner's explicit approval.
