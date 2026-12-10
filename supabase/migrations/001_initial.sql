-- Draft migration for Supabase PostgreSQL; run in a staging project and test policies before production.
begin;
create type public.publication_status as enum ('draft','in_review','published','coming_soon','archived');
create table public.collections(id uuid primary key default gen_random_uuid(),slug text unique not null,title text not null,arabic_title text,description text,status public.publication_status not null default 'draft',sort_order integer not null default 0);
create table public.volumes(id uuid primary key default gen_random_uuid(),collection_id uuid not null references public.collections(id),slug text not null,title text not null,description text,status public.publication_status not null default 'draft',sort_order integer not null default 0,unique(collection_id,slug));
create table public.book_types(id uuid primary key default gen_random_uuid(),slug text unique not null,title text not null,sort_order integer not null default 0);
create table public.books(id uuid primary key default gen_random_uuid(),volume_id uuid not null references public.volumes(id),book_type_id uuid not null references public.book_types(id),slug text not null,title text not null,description text,cover_asset text,status public.publication_status not null default 'draft',unique(volume_id,slug));
create table public.lessons(id uuid primary key default gen_random_uuid(),book_id uuid not null references public.books(id),slug text not null,title text not null,sort_order integer not null default 0,chapter_number integer check(chapter_number between 1 and 114),verse_count integer check(verse_count>0),status public.publication_status not null default 'draft',unique(book_id,slug));
create table public.learning_sections(id uuid primary key default gen_random_uuid(),lesson_id uuid not null references public.lessons(id),title text not null,sort_order integer not null default 0,kind text not null,verse_number integer check(verse_number>0),status public.publication_status not null default 'draft',free_preview boolean not null default false);
create table public.content_blocks(id uuid primary key default gen_random_uuid(),section_id uuid not null references public.learning_sections(id),kind text not null,sort_order integer not null default 0,body jsonb not null default '{}',source_ref text,status public.publication_status not null default 'draft');
create table public.quran_verses(id uuid primary key default gen_random_uuid(),chapter_number integer not null check(chapter_number between 1 and 114),verse_number integer not null check(verse_number>0),uthmani_text text not null,source_ref text not null,unique(chapter_number,verse_number));
create table public.vocabulary_items(id uuid primary key default gen_random_uuid(),section_id uuid not null references public.learning_sections(id),sort_order integer not null,arabic_word text not null,arabic_gloss text,english_meaning text,details jsonb not null default '{}');
create table public.audio_assets(id uuid primary key default gen_random_uuid(),section_id uuid not null references public.learning_sections(id),storage_path text not null,reciter text not null,license_ref text not null,approved boolean not null default false);
create table public.audio_segments(id uuid primary key default gen_random_uuid(),audio_id uuid not null references public.audio_assets(id),label text not null,start_ms integer not null check(start_ms>=0),end_ms integer not null,check(end_ms>start_ms),approved boolean not null default false);
create table public.products(id uuid primary key default gen_random_uuid(),slug text unique not null,title text not null,price_minor bigint check(price_minor>=0),currency text check(currency ~ '^[A-Z]{3}$'),status public.publication_status not null default 'draft',purchasable boolean not null default false,check(not purchasable or (status='published' and price_minor is not null and currency is not null)));
create table public.product_items(product_id uuid not null references public.products(id),book_id uuid not null references public.books(id),primary key(product_id,book_id));
create table public.orders(id uuid primary key default gen_random_uuid(),user_id uuid not null references auth.users(id),currency text not null check(currency ~ '^[A-Z]{3}$'),total_minor bigint not null check(total_minor>=0),status text not null default 'pending' check(status in ('pending','paid','failed','refunded')),created_at timestamptz not null default now());
create table public.order_items(order_id uuid not null references public.orders(id),product_id uuid not null references public.products(id),price_minor bigint not null check(price_minor>=0),primary key(order_id,product_id));
create table public.payments(id uuid primary key default gen_random_uuid(),order_id uuid not null references public.orders(id),provider text not null,provider_payment_id text not null,provider_event_id text not null,verified_at timestamptz not null,unique(provider,provider_payment_id),unique(provider,provider_event_id));
create table public.entitlements(user_id uuid not null references auth.users(id),book_id uuid not null references public.books(id),order_id uuid references public.orders(id),granted_at timestamptz not null default now(),revoked_at timestamptz,primary key(user_id,book_id));
create table public.user_progress(user_id uuid not null references auth.users(id),section_id uuid not null references public.learning_sections(id),completed_at timestamptz,last_position jsonb not null default '{}',updated_at timestamptz not null default now(),primary key(user_id,section_id));
create table public.bookmarks(user_id uuid not null references auth.users(id),section_id uuid not null references public.learning_sections(id),created_at timestamptz not null default now(),primary key(user_id,section_id));
create table public.user_notes(id uuid primary key default gen_random_uuid(),user_id uuid not null references auth.users(id),section_id uuid not null references public.learning_sections(id),note text not null,updated_at timestamptz not null default now());
create table public.downloadable_resources(id uuid primary key default gen_random_uuid(),section_id uuid not null references public.learning_sections(id),title text not null,storage_path text not null,source_ref text,approved boolean not null default false);
create table public.activities(id uuid primary key default gen_random_uuid(),section_id uuid not null references public.learning_sections(id),kind text not null,instructions text not null,sort_order integer not null default 0,status public.publication_status not null default 'draft');
create table public.questions(id uuid primary key default gen_random_uuid(),activity_id uuid not null references public.activities(id),prompt text not null,sort_order integer not null default 0);
create table public.question_options(id uuid primary key default gen_random_uuid(),question_id uuid not null references public.questions(id),label text not null,sort_order integer not null default 0);
-- Never grant browser access to keys. Server-side grading only.
create table public.question_keys(question_id uuid primary key references public.questions(id),answer_option_id uuid not null references public.question_options(id),explanation text);
create table public.assessment_attempts(id uuid primary key default gen_random_uuid(),user_id uuid not null references auth.users(id),activity_id uuid not null references public.activities(id),score integer check(score>=0),submitted_at timestamptz not null default now());
create table public.site_settings(key text primary key,value jsonb not null,public_read boolean not null default false);
create index volumes_collection_idx on public.volumes(collection_id);
create index books_volume_idx on public.books(volume_id);
create index lessons_book_idx on public.lessons(book_id);
create index sections_lesson_idx on public.learning_sections(lesson_id);
create index blocks_section_idx on public.content_blocks(section_id,sort_order);
create index entitlements_book_idx on public.entitlements(book_id,user_id);
-- Deny by default. Only add policies that have been deliberately reviewed.
do $$ declare t text; begin
foreach t in array array['collections','volumes','book_types','books','lessons','learning_sections','content_blocks','quran_verses','vocabulary_items','audio_assets','audio_segments','products','product_items','orders','order_items','payments','entitlements','user_progress','bookmarks','user_notes','downloadable_resources','activities','questions','question_options','question_keys','assessment_attempts','site_settings'] loop
execute format('alter table public.%I enable row level security',t);
execute format('revoke all on public.%I from anon, authenticated',t);
end loop; end $$;
grant select on public.collections,public.volumes,public.book_types,public.books,public.products to anon,authenticated;
create policy collection_public on public.collections for select to anon,authenticated using(status in ('published','coming_soon'));
create policy volume_public on public.volumes for select to anon,authenticated using(status in ('published','coming_soon') and exists(select 1 from public.collections c where c.id=collection_id));
create policy type_public on public.book_types for select to anon,authenticated using(true);
create policy book_public on public.books for select to anon,authenticated using(status in ('published','coming_soon') and exists(select 1 from public.volumes v where v.id=volume_id));
create policy product_public on public.products for select to anon,authenticated using(status='published');
grant select on public.entitlements,public.orders,public.order_items to authenticated;
create policy own_entitlements on public.entitlements for select to authenticated using(user_id=(select auth.uid()));
create policy own_orders on public.orders for select to authenticated using(user_id=(select auth.uid()));
create policy own_items on public.order_items for select to authenticated using(exists(select 1 from public.orders o where o.id=order_id and o.user_id=(select auth.uid())));
grant select on public.lessons,public.learning_sections,public.content_blocks to authenticated;
create policy entitled_lessons on public.lessons for select to authenticated using(status='published' and exists(select 1 from public.entitlements e where e.book_id=lessons.book_id and e.user_id=(select auth.uid()) and e.revoked_at is null));
create policy entitled_sections on public.learning_sections for select to authenticated using(status='published' and exists(select 1 from public.lessons l where l.id=lesson_id));
create policy entitled_blocks on public.content_blocks for select to authenticated using(status='published' and exists(select 1 from public.learning_sections s where s.id=section_id));
grant select on public.user_progress,public.bookmarks,public.user_notes,public.assessment_attempts to authenticated;
create policy own_progress on public.user_progress for select to authenticated using(user_id=(select auth.uid()));
create policy own_bookmarks on public.bookmarks for select to authenticated using(user_id=(select auth.uid()));
create policy own_notes on public.user_notes for select to authenticated using(user_id=(select auth.uid()));
create policy own_attempts on public.assessment_attempts for select to authenticated using(user_id=(select auth.uid()));
-- All content writes, payment verification, entitlements, grading and private downloads require reviewed server endpoints.
-- No service-role credentials, storage data or protected educational content in this migration.
commit;
