# Architecture and content boundaries

## Current implementation
Static HTML/CSS/JS, data-driven metadata arrays and hash navigation. This is a foundation, not a production commerce system. Public routes cannot grant access to protected books. The sample contains only the first verse and a small word/grammar demonstration.

## Target
Next.js TypeScript server routes; Supabase Auth + Postgres RLS; private asset storage; verified provider payment webhooks. Use metadata from collections → volumes → books → lessons → sections → blocks. Commercial products and product items remain separate from book content. The supplied SQL is a draft migration, not a deployed database.

## Authorization
Validate authenticated identity and entitlements server-side for all reader and download routes. Never send private quiz keys to clients. Only a verified provider event can trigger a transactional order/entitlement update; use unique provider event/payment identifiers. The migration denies client writes by default. Before enabling server actions, implement input validation, role checks, server-side grading, transactional purchase processing, storage bucket policies and short-lived signed URLs. Do not put privileged secrets in public variables.

## Content editorial workflow
Use exact approved Student Book pages in private editorial storage, with verse text independently verified and Arabic rendering reviewed. Do not publish unapproved companion books. Page 20 is internal reference metadata. Final Review is pages 12–15 only. Pages 16–19 are the approved quiz. Only publish a preview after explicit editorial authorization. No invented recitation URLs, timing data, prices, policies, or cover art. The demo has provisional book illustrations labeled as such; replace with approved artwork and original logo. Audio remains unavailable until rights and assets are confirmed.

## Tests still required
Real-browser responsive and accessibility checks; SQL migration on staging; cross-account and anonymous RLS denial tests; private storage and signed URL tests; verified webhook signature, duplicate event, refund and entitlement tests; auth lifecycle; admin editor; approved source transcription and audio playback. No production launch until these pass.
