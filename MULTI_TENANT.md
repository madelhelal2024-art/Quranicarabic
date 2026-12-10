# Multi-role extension — staging status

The public bookstore and free sample remain separate from the account workspace. The application still uses static HTML and a configurable Supabase REST/Auth client. It is not a finished multi-tenant production service.

## Files
- supabase/migrations/002_multi_tenant.sql: role, membership, class, assignment, assessment, gradebook, licensing and audit relations; denied-by-default RLS, scoped RPCs.
- supabase/migrations/003_workspace_services.sql: workspace queries, class edit/archive, member removal, license revocation, feedback release, stronger grade visibility.
- workspace.html: actual API-backed account interface for existing verified accounts, authorized role switcher, classroom operations, assignments, seat allocation and grade/feedback reading.
- workspace-config.js: empty public configuration. Never put privileged keys here.
- supabase/tests/multi_tenant_authorization.sql: synthetic authorization fixtures, rollback; NOT RUN in current environment.

## Staging setup
1. Use a fresh disposable Supabase staging project; apply migrations 001, 002, 003 in order. Apply the metadata-only seed if needed.
2. Run authorization tests through a privileged SQL test connection. Review migrations and all grants. Do not import actual student records before passing tests.
3. Configure email verification and create test accounts and roles through a reviewed administrator-only process. Role grants, institution creation, verified commercial pool provisioning, and assessment submission/grading services are not implemented in the UI yet.
4. Configure the project HTTPS URL and public publishable/anon key in workspace-config.js. Never use a service-role key. Deploy index.html, workspace.html and workspace-config.js together. Use an appropriate commercial host before selling.
5. Verify classroom creation, single-use expiring/revocable invitations, independent enrollment/entitlements, assignment drafts and publication, seat allocation/revocation and feedback against real staging fixtures. Test concurrent seat claims, expired/revoked membership, failed payment, withheld results and direct API access. Do not rely on client role switching for authorization.

## Unimplemented / blocked
Sign-up and password recovery, server-managed auth/session lifecycle, administrator and institution membership provisioning UI, verified purchase/license-pool provisioning, protected full reader, assignment submission, assessment builder/delivery/automatic and manual grading, question bank approval flow, complete reports/CSV, student profiles and cross-device progress, private PDF delivery, safeguarding and account privacy administration. No live Supabase credentials or connection available in this session. The blank config prevents credential collection; no statistics, users, student records or fake checkout results are invented.

Earlier Git history/deployments may expose the old full lesson/quiz. Remediate privacy/history and old deployments before commercial launch.

## Verification status
JavaScript parsing and unconfigured workspace behavior checked. Database migrations, RLS integration tests and authenticated end-to-end workflow have not been executed. This work is a partial, reviewable implementation, not a claim of production readiness.
