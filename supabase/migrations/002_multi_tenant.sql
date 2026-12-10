-- Multi-tenant extension. Apply AFTER 001_initial.sql, only in a staging Supabase project first.
-- No tenant data or protected content is seeded. Every write is server-authorized.
begin;
create schema if not exists app_private;
revoke all on schema app_private from public,anon,authenticated;
create table public.roles(id text primary key check(id in ('super_admin','institution_admin','teacher','student')));
insert into public.roles values ('super_admin'),('institution_admin'),('teacher'),('student');
create table public.permissions(id text primary key);
insert into public.permissions values ('platform.manage'),('institution.manage'),('classroom.manage'),('assignment.manage'),('assessment.grade'),('book.read');
create table public.role_permissions(role_id text references public.roles(id),permission_id text references public.permissions(id),primary key(role_id,permission_id));
insert into public.role_permissions values ('super_admin','platform.manage'),('institution_admin','institution.manage'),('teacher','classroom.manage'),('teacher','assignment.manage'),('teacher','assessment.grade'),('student','book.read');
create table public.institutions(id uuid primary key default gen_random_uuid(),name text not null check(length(btrim(name)) between 1 and 160),active boolean not null default true,created_at timestamptz not null default now());
create table public.institution_memberships(institution_id uuid not null references public.institutions(id),user_id uuid not null references auth.users(id),active boolean not null default true,joined_at timestamptz not null default now(),primary key(institution_id,user_id));
create table public.user_role_assignments(id uuid primary key default gen_random_uuid(),user_id uuid not null references auth.users(id),role_id text not null references public.roles(id),institution_id uuid references public.institutions(id),active boolean not null default true,check((role_id='super_admin' and institution_id is null) or (role_id='institution_admin' and institution_id is not null) or role_id in ('teacher','student')),foreign key(institution_id,user_id) references public.institution_memberships(institution_id,user_id));
create unique index roles_global_unique on public.user_role_assignments(user_id,role_id) where institution_id is null;
create unique index roles_tenant_unique on public.user_role_assignments(user_id,role_id,institution_id) where institution_id is not null;
create table public.classrooms(id uuid primary key default gen_random_uuid(),institution_id uuid references public.institutions(id),owner_id uuid not null references auth.users(id),volume_id uuid references public.volumes(id),name text not null check(length(btrim(name)) between 1 and 160),archived_at timestamptz,created_at timestamptz not null default now());
create table public.classroom_teachers(classroom_id uuid not null references public.classrooms(id),teacher_id uuid not null references auth.users(id),active boolean not null default true,primary key(classroom_id,teacher_id));
create table public.classroom_enrollments(classroom_id uuid not null references public.classrooms(id),student_id uuid not null references auth.users(id),active boolean not null default true,enrolled_at timestamptz not null default now(),primary key(classroom_id,student_id));
create table public.classroom_invitations(id uuid primary key default gen_random_uuid(),classroom_id uuid not null references public.classrooms(id),created_by uuid not null references auth.users(id),token_hash bytea unique not null,expires_at timestamptz not null,revoked_at timestamptz,used_at timestamptz,used_by uuid references auth.users(id),created_at timestamptz not null default now());
create table public.license_pools(id uuid primary key default gen_random_uuid(),institution_id uuid references public.institutions(id),owner_id uuid references auth.users(id),book_id uuid not null references public.books(id),order_id uuid not null references public.orders(id),seat_count integer not null check(seat_count>0),starts_at timestamptz not null default now(),expires_at timestamptz,revoked_at timestamptz,check(num_nonnulls(institution_id,owner_id)=1),check(expires_at is null or expires_at>starts_at));
create table public.license_seats(id uuid primary key default gen_random_uuid(),pool_id uuid not null references public.license_pools(id),seat_no integer not null check(seat_no>0),unique(pool_id,seat_no),unique(id,pool_id));
create table public.license_allocations(id uuid primary key default gen_random_uuid(),pool_id uuid not null references public.license_pools(id),seat_id uuid not null,student_id uuid not null references auth.users(id),allocated_by uuid not null references auth.users(id),allocated_at timestamptz not null default now(),revoked_at timestamptz,foreign key(seat_id,pool_id) references public.license_seats(id,pool_id));
create unique index one_active_allocation_per_seat on public.license_allocations(seat_id) where revoked_at is null;
create unique index one_active_seat_per_student_pool on public.license_allocations(pool_id,student_id) where revoked_at is null;
create table public.assignments(id uuid primary key default gen_random_uuid(),classroom_id uuid not null references public.classrooms(id),created_by uuid not null references auth.users(id),book_id uuid not null references public.books(id),title text not null check(length(btrim(title)) between 1 and 200),instructions text not null default '',status text not null default 'draft' check(status in ('draft','published','archived')),available_at timestamptz not null default now(),due_at timestamptz,allowed_attempts integer not null check(allowed_attempts>0),passing_score numeric check(passing_score between 0 and 100),completion_requirements jsonb not null default '{}',feedback_policy jsonb not null default '{}',check(due_at is null or due_at>=available_at));
create table public.assignment_targets(assignment_id uuid not null references public.assignments(id),student_id uuid not null references auth.users(id),primary key(assignment_id,student_id));
-- Explicit target snapshot; a new enrollment does not silently receive old work.
create table public.assignment_content_items(assignment_id uuid not null references public.assignments(id),section_id uuid not null references public.learning_sections(id),sort_order integer not null default 0,primary key(assignment_id,section_id));
create table public.assignment_submissions(id uuid primary key default gen_random_uuid(),assignment_id uuid not null references public.assignments(id),student_id uuid not null references auth.users(id),attempt_no integer not null check(attempt_no>0),status text not null check(status in ('submitted','graded','returned')),submitted_at timestamptz not null default now(),unique(assignment_id,student_id,attempt_no),foreign key(assignment_id,student_id) references public.assignment_targets(assignment_id,student_id));
create table public.learning_objectives(id uuid primary key default gen_random_uuid(),lesson_id uuid not null references public.lessons(id),description text not null,sort_order integer not null default 0);
create table public.question_bank(id uuid primary key default gen_random_uuid(),publisher_question_id uuid references public.questions(id),classroom_id uuid references public.classrooms(id),author_id uuid references auth.users(id),objective_id uuid references public.learning_objectives(id),category text not null,difficulty text,max_points numeric not null check(max_points>0),question_type text not null,prompt text,source_ref text,approval_status text not null default 'draft' check(approval_status in ('draft','in_review','approved','archived')),check((publisher_question_id is not null and classroom_id is null and author_id is null) or (publisher_question_id is null and classroom_id is not null and author_id is not null and prompt is not null)));
create table public.assessments(id uuid primary key default gen_random_uuid(),assignment_id uuid not null unique references public.assignments(id),mode text not null check(mode in ('practice','assigned')));
create table public.assessment_settings(assessment_id uuid primary key references public.assessments(id),time_limit_seconds integer check(time_limit_seconds>0),shuffle_questions boolean not null default false,shuffle_options boolean not null default false,feedback_release_at timestamptz,allow_answer_review boolean not null default false,grading_mode text not null default 'mixed' check(grading_mode in ('automatic','manual','mixed')));
create table public.assessment_questions(assessment_id uuid not null references public.assessments(id),bank_question_id uuid not null references public.question_bank(id),position integer not null,points numeric not null check(points>0),primary key(assessment_id,bank_question_id),unique(assessment_id,position));
-- Existing assessment_attempts is retained for independent publisher practice.
create table public.class_assessment_attempts(id uuid primary key default gen_random_uuid(),assessment_id uuid not null references public.assessments(id),submission_id uuid not null unique references public.assignment_submissions(id),started_at timestamptz not null,submitted_at timestamptz,score numeric check(score>=0),max_score numeric check(max_score>0),check(score is null or max_score is null or score<=max_score),unique(id,assessment_id));
create table public.student_answers(id uuid primary key default gen_random_uuid(),attempt_id uuid not null,assessment_id uuid not null,bank_question_id uuid not null,response jsonb not null,points_awarded numeric check(points_awarded>=0),graded_at timestamptz,unique(attempt_id,bank_question_id),foreign key(attempt_id,assessment_id) references public.class_assessment_attempts(id,assessment_id),foreign key(assessment_id,bank_question_id) references public.assessment_questions(assessment_id,bank_question_id));
create table public.gradebook_entries(id uuid primary key default gen_random_uuid(),submission_id uuid not null unique references public.assignment_submissions(id),score numeric not null check(score>=0),max_score numeric not null check(max_score>0),graded_by uuid references auth.users(id),graded_at timestamptz not null default now(),check(score<=max_score));
create table public.teacher_feedback(id uuid primary key default gen_random_uuid(),submission_id uuid not null references public.assignment_submissions(id),teacher_id uuid not null references auth.users(id),body text not null check(length(btrim(body)) between 1 and 4000),released_at timestamptz,created_at timestamptz not null default now());
create table public.learning_events(id uuid primary key default gen_random_uuid(),user_id uuid not null references auth.users(id),section_id uuid not null references public.learning_sections(id),event_type text not null,occurred_at timestamptz not null default now());
create table public.audit_logs(id bigint generated always as identity primary key,actor_id uuid references auth.users(id),institution_id uuid references public.institutions(id),action text not null,entity_id uuid,metadata jsonb not null default '{}',created_at timestamptz not null default now());
-- Private classroom question keys. No client privileges or policies.
create table app_private.class_question_keys(bank_question_id uuid primary key references public.question_bank(id),approved_answer jsonb not null,explanation text);
revoke all on app_private.class_question_keys from public,anon,authenticated;
create index membership_user_idx on public.institution_memberships(user_id,institution_id) where active;
create index teacher_user_idx on public.classroom_teachers(teacher_id,classroom_id) where active;
create index student_class_idx on public.classroom_enrollments(student_id,classroom_id) where active;
create index class_tenant_idx on public.classrooms(institution_id);
create index target_student_idx on public.assignment_targets(student_id,assignment_id);
create index assignment_class_idx on public.assignments(classroom_id,status);
create index allocation_student_idx on public.license_allocations(student_id,pool_id) where revoked_at is null;
do $$ declare t text; begin
foreach t in array array['roles','permissions','role_permissions','institutions','institution_memberships','user_role_assignments','classrooms','classroom_teachers','classroom_enrollments','classroom_invitations','license_pools','license_seats','license_allocations','assignments','assignment_targets','assignment_content_items','assignment_submissions','learning_objectives','question_bank','assessments','assessment_settings','assessment_questions','class_assessment_attempts','student_answers','gradebook_entries','teacher_feedback','learning_events','audit_logs'] loop
execute format('alter table public.%I enable row level security',t);
execute format('revoke all on public.%I from public,anon,authenticated',t);
end loop; end $$;
-- Policy helpers resolve only the authenticated caller, not a caller-supplied user ID.
create function app_private.has_role(p_role text,p_tenant uuid) returns boolean language sql stable security definer set search_path='' as $$
select exists(select 1 from public.user_role_assignments r where r.user_id=(select auth.uid()) and r.role_id=p_role and r.active and r.institution_id is not distinct from p_tenant and (p_tenant is null or exists(select 1 from public.institution_memberships m join public.institutions i on i.id=m.institution_id where m.institution_id=p_tenant and m.user_id=r.user_id and m.active and i.active))) $$;
create function app_private.is_member(p_tenant uuid) returns boolean language sql stable security definer set search_path='' as $$
select exists(select 1 from public.institution_memberships m join public.institutions i on i.id=m.institution_id where m.institution_id=p_tenant and m.user_id=(select auth.uid()) and m.active and i.active) $$;
create function app_private.manages_class(p_class uuid) returns boolean language sql stable security definer set search_path='' as $$
select exists(select 1 from public.classrooms c where c.id=p_class and c.archived_at is null and (app_private.has_role('super_admin',null) or (c.institution_id is not null and app_private.has_role('institution_admin',c.institution_id)) or (app_private.has_role('teacher',c.institution_id) and exists(select 1 from public.classroom_teachers t where t.classroom_id=c.id and t.teacher_id=(select auth.uid()) and t.active)))) $$;
create function app_private.enrolled(p_class uuid) returns boolean language sql stable security definer set search_path='' as $$
select exists(select 1 from public.classroom_enrollments e join public.classrooms c on c.id=e.classroom_id where e.classroom_id=p_class and e.student_id=(select auth.uid()) and e.active and c.archived_at is null and (c.institution_id is null or app_private.is_member(c.institution_id))) $$;
create function app_private.has_book(p_book uuid) returns boolean language sql stable security definer set search_path='' as $$
select exists(select 1 from public.entitlements e where e.book_id=p_book and e.user_id=(select auth.uid()) and e.revoked_at is null) or exists(select 1 from public.license_allocations a join public.license_pools p on p.id=a.pool_id join public.orders o on o.id=p.order_id where a.student_id=(select auth.uid()) and a.revoked_at is null and p.book_id=p_book and p.revoked_at is null and p.starts_at<=now() and (p.expires_at is null or p.expires_at>now()) and o.status='paid' and (p.institution_id is null or app_private.is_member(p.institution_id))) $$;
create function app_private.can_read_assignment(p_assignment uuid) returns boolean language sql stable security definer set search_path='' as $$
select exists(select 1 from public.assignments a where a.id=p_assignment and (app_private.manages_class(a.classroom_id) or (a.status='published' and a.available_at<=now() and app_private.enrolled(a.classroom_id) and app_private.has_book(a.book_id) and exists(select 1 from public.assignment_targets t where t.assignment_id=a.id and t.student_id=(select auth.uid()))))) $$;
create function app_private.can_read_submission(p_submission uuid) returns boolean language sql stable security definer set search_path='' as $$
select exists(select 1 from public.assignment_submissions s join public.assignments a on a.id=s.assignment_id where s.id=p_submission and (s.student_id=(select auth.uid()) or (app_private.manages_class(a.classroom_id) and exists(select 1 from public.classroom_enrollments e where e.classroom_id=a.classroom_id and e.student_id=s.student_id and e.active)))) $$;
-- Helpers are not public REST endpoints; authenticated receives usage for RLS evaluation only.
grant usage on schema app_private to authenticated;
revoke all on all functions in schema app_private from public,anon,authenticated;
grant execute on function app_private.has_role(text,uuid),app_private.is_member(uuid),app_private.manages_class(uuid),app_private.enrolled(uuid),app_private.has_book(uuid),app_private.can_read_assignment(uuid),app_private.can_read_submission(uuid) to authenticated;
grant select on public.institutions,public.institution_memberships,public.user_role_assignments,public.classrooms,public.classroom_teachers,public.classroom_enrollments,public.assignments,public.assignment_targets,public.assignment_content_items,public.assignment_submissions,public.gradebook_entries,public.teacher_feedback to authenticated;
create policy institution_scope on public.institutions for select to authenticated using(app_private.is_member(id) or app_private.has_role('super_admin',null));
create policy membership_scope on public.institution_memberships for select to authenticated using(user_id=(select auth.uid()) or app_private.has_role('institution_admin',institution_id) or app_private.has_role('super_admin',null));
create policy role_self on public.user_role_assignments for select to authenticated using(user_id=(select auth.uid()));
create policy class_scope on public.classrooms for select to authenticated using(app_private.manages_class(id) or app_private.enrolled(id));
create policy teacher_scope on public.classroom_teachers for select to authenticated using(app_private.manages_class(classroom_id) or teacher_id=(select auth.uid()));
create policy enrollment_scope on public.classroom_enrollments for select to authenticated using(app_private.manages_class(classroom_id) or student_id=(select auth.uid()));
create policy assignment_scope on public.assignments for select to authenticated using(app_private.can_read_assignment(id));
create policy target_scope on public.assignment_targets for select to authenticated using(student_id=(select auth.uid()) and app_private.can_read_assignment(assignment_id) or exists(select 1 from public.assignments a where a.id=assignment_id and app_private.manages_class(a.classroom_id)));
create policy content_item_scope on public.assignment_content_items for select to authenticated using(app_private.can_read_assignment(assignment_id));
create policy submission_scope on public.assignment_submissions for select to authenticated using(app_private.can_read_submission(id));
create policy grade_scope on public.gradebook_entries for select to authenticated using(app_private.can_read_submission(submission_id));
create policy feedback_scope on public.teacher_feedback for select to authenticated using(app_private.can_read_submission(submission_id) and (released_at<=now() or exists(select 1 from public.assignment_submissions s join public.assignments a on a.id=s.assignment_id where s.id=submission_id and app_private.manages_class(a.classroom_id))));
-- Institutional seats extend access independently of existing individual purchases.
drop policy entitled_lessons on public.lessons;
create policy entitled_lessons on public.lessons for select to authenticated using(status='published' and app_private.has_book(book_id));
-- All mutation operations below are narrowly scoped security-definer RPCs. No direct browser writes.
create function public.create_classroom(p_name text,p_volume uuid,p_institution uuid default null) returns uuid language plpgsql security definer set search_path='' as $$
declare c uuid; u uuid:=auth.uid(); begin
if u is null or not (app_private.has_role('teacher',p_institution) or (p_institution is not null and app_private.has_role('institution_admin',p_institution))) then raise exception 'Not authorized' using errcode='42501'; end if;
if not exists(select 1 from public.volumes where id=p_volume and status='published') then raise exception 'Volume unavailable'; end if;
insert into public.classrooms(name,volume_id,institution_id,owner_id) values(btrim(p_name),p_volume,p_institution,u) returning id into c;
if app_private.has_role('teacher',p_institution) then insert into public.classroom_teachers values(c,u,true); end if;
insert into public.audit_logs(actor_id,institution_id,action,entity_id) values(u,p_institution,'classroom.create',c);
return c; end $$;
create function public.create_classroom_invitation(p_class uuid,p_hours integer) returns text language plpgsql security definer set search_path='' as $$
declare token text; begin
if not app_private.manages_class(p_class) then raise exception 'Not authorized' using errcode='42501'; end if;
if p_hours is null or p_hours not between 1 and 168 then raise exception 'Expiry must be 1–168 hours'; end if;
token:=replace(gen_random_uuid()::text,'-','')||replace(gen_random_uuid()::text,'-','');
insert into public.classroom_invitations(classroom_id,created_by,token_hash,expires_at) values(p_class,auth.uid(),sha256(convert_to(token,'UTF8')),now()+make_interval(hours=>p_hours));
return token; end $$;
create function public.join_classroom(p_token text) returns uuid language plpgsql security definer set search_path='' as $$
declare inv public.classroom_invitations%rowtype; c public.classrooms%rowtype; u uuid:=auth.uid(); begin
if u is null or p_token is null or length(p_token)<>64 then raise exception 'Invalid invitation'; end if;
select * into inv from public.classroom_invitations where token_hash=sha256(convert_to(p_token,'UTF8')) and revoked_at is null and used_at is null and expires_at>now() for update;
if not found then raise exception 'Invalid or expired invitation'; end if;
select * into c from public.classrooms where id=inv.classroom_id and archived_at is null;
if not found then raise exception 'Class unavailable'; end if;
-- Institution membership must be separately approved. An invite never creates a role or entitlement.
if c.institution_id is not null and not app_private.is_member(c.institution_id) then raise exception 'Institution membership required' using errcode='42501'; end if;
if not app_private.has_role('student',c.institution_id) and not app_private.has_role('student',null) then raise exception 'Student role required' using errcode='42501'; end if;
insert into public.classroom_enrollments(classroom_id,student_id) values(c.id,u) on conflict(classroom_id,student_id) do update set active=true;
update public.classroom_invitations set used_at=now(),used_by=u where id=inv.id;
insert into public.audit_logs(actor_id,institution_id,action,entity_id) values(u,c.institution_id,'classroom.join',c.id);
return c.id; end $$;
create function public.allocate_license_seat(p_pool uuid,p_student uuid,p_class uuid) returns uuid language plpgsql security definer set search_path='' as $$
declare p public.license_pools%rowtype; c public.classrooms%rowtype; s uuid; a uuid; u uuid:=auth.uid(); begin
select * into p from public.license_pools where id=p_pool for update;
if not found or p.revoked_at is not null or p.starts_at>now() or (p.expires_at is not null and p.expires_at<=now()) then raise exception 'License unavailable'; end if;
if not exists(select 1 from public.orders o join public.payments pay on pay.order_id=o.id where o.id=p.order_id and o.status='paid') then raise exception 'Verified payment required'; end if;
if not app_private.manages_class(p_class) then raise exception 'Not authorized' using errcode='42501'; end if;
select * into c from public.classrooms where id=p_class and archived_at is null;
if not found or not exists(select 1 from public.classroom_enrollments e where e.classroom_id=p_class and e.student_id=p_student and e.active) then raise exception 'Active enrollment required'; end if;
if p.institution_id is not null then
if c.institution_id is distinct from p.institution_id or not app_private.has_role('institution_admin',p.institution_id) or not exists(select 1 from public.institution_memberships m where m.institution_id=p.institution_id and m.user_id=p_student and m.active) then raise exception 'Not authorized' using errcode='42501'; end if;
else
if p.owner_id is distinct from u or c.institution_id is not null then raise exception 'Not authorized' using errcode='42501'; end if;
end if;
select id into a from public.license_allocations where pool_id=p_pool and student_id=p_student and revoked_at is null;
if found then return a; end if;
select seat.id into s from public.license_seats seat where seat.pool_id=p_pool and seat.seat_no<=p.seat_count and not exists(select 1 from public.license_allocations x where x.seat_id=seat.id and x.revoked_at is null) order by seat.seat_no limit 1;
if s is null then raise exception 'No seat available'; end if;
insert into public.license_allocations(pool_id,seat_id,student_id,allocated_by) values(p_pool,s,p_student,u) returning id into a;
insert into public.audit_logs(actor_id,institution_id,action,entity_id) values(u,p.institution_id,'license.allocate',a);
return a; end $$;
create function public.create_assignment(p_class uuid,p_book uuid,p_title text,p_instructions text,p_sections uuid[],p_students uuid[],p_available timestamptz,p_due timestamptz,p_attempts integer) returns uuid language plpgsql security definer set search_path='' as $$
declare a uuid; s uuid; u uuid; tenant uuid; begin
if not app_private.manages_class(p_class) or not app_private.has_book(p_book) then raise exception 'Not authorized or no book entitlement' using errcode='42501'; end if;
if coalesce(cardinality(p_sections),0)=0 or coalesce(cardinality(p_students),0)=0 or p_attempts is null or p_attempts<1 or p_available is null then raise exception 'Missing assignment settings'; end if;
if exists(select 1 from unnest(p_sections) x(id) where not exists(select 1 from public.learning_sections ls join public.lessons l on l.id=ls.lesson_id where ls.id=x.id and l.book_id=p_book and l.status='published' and ls.status='published')) then raise exception 'Invalid section'; end if;
if exists(select 1 from unnest(p_students) x(id) where not exists(select 1 from public.classroom_enrollments e where e.classroom_id=p_class and e.student_id=x.id and e.active)) then raise exception 'Invalid student target'; end if;
insert into public.assignments(classroom_id,created_by,book_id,title,instructions,available_at,due_at,allowed_attempts) values(p_class,auth.uid(),p_book,btrim(p_title),coalesce(p_instructions,''),p_available,p_due,p_attempts) returning id into a;
insert into public.assignment_content_items(assignment_id,section_id,sort_order) select a,x.id,min(x.ord)::integer from unnest(p_sections) with ordinality x(id,ord) group by x.id;
insert into public.assignment_targets(assignment_id,student_id) select distinct a,x from unnest(p_students) x;
select institution_id into tenant from public.classrooms where id=p_class;
insert into public.audit_logs(actor_id,institution_id,action,entity_id) values(auth.uid(),tenant,'assignment.create',a);
return a; end $$;
create function public.publish_assignment(p_assignment uuid) returns void language plpgsql security definer set search_path='' as $$
declare a public.assignments%rowtype; tenant uuid; begin
select * into a from public.assignments where id=p_assignment for update;
if not found or not app_private.manages_class(a.classroom_id) or not app_private.has_book(a.book_id) then raise exception 'Not authorized' using errcode='42501'; end if;
if a.status<>'draft' or (a.due_at is not null and a.due_at<=now()) then raise exception 'Assignment cannot be published'; end if;
if exists(select 1 from public.assignment_targets t where t.assignment_id=a.id and not exists(select 1 from public.classroom_enrollments e where e.classroom_id=a.classroom_id and e.student_id=t.student_id and e.active)) then raise exception 'Inactive target'; end if;
update public.assignments set status='published' where id=a.id;
select institution_id into tenant from public.classrooms where id=a.classroom_id;
insert into public.audit_logs(actor_id,institution_id,action,entity_id) values(auth.uid(),tenant,'assignment.publish',a.id);
end $$;
-- All protected grading, reporting and role grants stay denied until their authorized server services are implemented.
revoke all on function public.create_classroom(text,uuid,uuid),public.create_classroom_invitation(uuid,integer),public.join_classroom(text),public.allocate_license_seat(uuid,uuid,uuid),public.create_assignment(uuid,uuid,text,text,uuid[],uuid[],timestamptz,timestamptz,integer),public.publish_assignment(uuid) from public,anon,authenticated;
grant execute on function public.create_classroom(text,uuid,uuid),public.create_classroom_invitation(uuid,integer),public.join_classroom(text),public.allocate_license_seat(uuid,uuid,uuid),public.create_assignment(uuid,uuid,text,text,uuid[],uuid[],timestamptz,timestamptz,integer),public.publish_assignment(uuid) to authenticated;
commit;
