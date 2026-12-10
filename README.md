# Arabic Light Interactive Books
A digital publishing platform by Arabic Light Academy.

## Current stage
English, LTR, responsive **development preview**. Home, catalog and filters, collection, four volumes in publisher order, four books per volume, individual book details, one public interactive sample, and honest disabled checkout/account/library states. No sales, credential collection, mock payments, or full protected lesson data.

## Run locally
```sh
python -m http.server 8000
```
Visit http://localhost:8000. No package installation is required for this current static frontend. Next.js/TypeScript migration remains future implementation work, not a completed feature.

## Repository
- `index.html`: current static storefront and free sample.
- `supabase/migrations/001_initial.sql`: draft relational foundation and deny-by-default access policies; not applied or integration tested.
- `supabase/seed.sql`: metadata-only development seed.
- `ARCHITECTURE.md`: implementation boundaries and security prerequisites.
- `.env.example`: configuration names, no secrets.

## Deployment
Current demo can be deployed as static HTML. Production commerce requires an appropriate commercial hosting plan, a connected Supabase project, approved asset uploads, verified payment integration, configured legal policies, and security and entitlement testing. Do not deploy protected content to public Git or a frontend bundle.

## Known security issue
Earlier revisions exposed lesson and quiz data publicly. The current source no longer contains the full lesson or 20-question answer key, but historical commits and previous deployment URLs may still expose them. A repository privacy/history remediation and previous-deployment review are required before commercial launch. No guarantee of removal of already copied material.
