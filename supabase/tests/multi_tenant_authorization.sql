-- Run only against a disposable Supabase staging database after migrations 001–003.
-- Fixtures are synthetic and the transaction is rolled back.
begin;
do $$ begin
if has_function_privilege('anon','public.create_classroom(text,uuid,uuid)','EXECUTE') then raise exception 'FAIL: anonymous create class'; end if;
if has_function_privilege('anon','public.join_classroom(text)','EXECUTE') then raise exception 'FAIL: anonymous join'; end if;
if has_table_privilege('authenticated','public.user_role_assignments','INSERT') then raise exception 'FAIL: self-grant role'; end if;
if has_table_privilege('authenticated','public.entitlements','INSERT') then raise exception 'FAIL: self-grant entitlement'; end if;
if has_table_privilege('authenticated','public.question_keys','SELECT') then raise exception 'FAIL: exposed publisher keys'; end if;
if has_table_privilege('authenticated','app_private.class_question_keys','SELECT') then raise exception 'FAIL: exposed classroom keys'; end if;
if has_table_privilege('authenticated','public.student_answers','SELECT') then raise exception 'FAIL: direct answer API is not gated'; end if;
end $$;
insert into auth.users(id,email) values
('f1000000-0000-4000-8000-000000000001','teacher-a@example.invalid'),
('f1000000-0000-4000-8000-000000000002','teacher-b@example.invalid'),
('f1000000-0000-4000-8000-000000000003','student-a@example.invalid'),
('f1000000-0000-4000-8000-000000000004','student-b@example.invalid');
insert into public.institutions(id,name) values('f2000000-0000-4000-8000-000000000001','Synthetic tenant A'),('f2000000-0000-4000-8000-000000000002','Synthetic tenant B');
insert into public.institution_memberships(institution_id,user_id) values
('f2000000-0000-4000-8000-000000000001','f1000000-0000-4000-8000-000000000001'),
('f2000000-0000-4000-8000-000000000002','f1000000-0000-4000-8000-000000000002'),
('f2000000-0000-4000-8000-000000000001','f1000000-0000-4000-8000-000000000003'),
('f2000000-0000-4000-8000-000000000002','f1000000-0000-4000-8000-000000000004');
insert into public.user_role_assignments(user_id,role_id,institution_id) values
('f1000000-0000-4000-8000-000000000001','teacher','f2000000-0000-4000-8000-000000000001'),
('f1000000-0000-4000-8000-000000000002','teacher','f2000000-0000-4000-8000-000000000002'),
('f1000000-0000-4000-8000-000000000003','student','f2000000-0000-4000-8000-000000000001'),
('f1000000-0000-4000-8000-000000000004','student','f2000000-0000-4000-8000-000000000002');
insert into public.classrooms(id,institution_id,owner_id,name) values
('f3000000-0000-4000-8000-000000000001','f2000000-0000-4000-8000-000000000001','f1000000-0000-4000-8000-000000000001','Synthetic class A'),
('f3000000-0000-4000-8000-000000000002','f2000000-0000-4000-8000-000000000002','f1000000-0000-4000-8000-000000000002','Synthetic class B');
insert into public.classroom_teachers values
('f3000000-0000-4000-8000-000000000001','f1000000-0000-4000-8000-000000000001',true),
('f3000000-0000-4000-8000-000000000002','f1000000-0000-4000-8000-000000000002',true);
insert into public.classroom_enrollments(classroom_id,student_id) values
('f3000000-0000-4000-8000-000000000001','f1000000-0000-4000-8000-000000000003'),
('f3000000-0000-4000-8000-000000000002','f1000000-0000-4000-8000-000000000004');
set local role authenticated;
select set_config('request.jwt.claim.sub','f1000000-0000-4000-8000-000000000001',true);
select set_config('request.jwt.claims','{"sub":"f1000000-0000-4000-8000-000000000001","role":"authenticated"}',true);
do $$ begin
if not exists(select 1 from public.classrooms where id='f3000000-0000-4000-8000-000000000001') then raise exception 'FAIL: assigned class missing'; end if;
if exists(select 1 from public.classrooms where id='f3000000-0000-4000-8000-000000000002') then raise exception 'FAIL: cross-tenant class'; end if;
if exists(select 1 from public.classroom_enrollments where student_id='f1000000-0000-4000-8000-000000000004') then raise exception 'FAIL: unassigned student'; end if;
begin perform public.edit_classroom('f3000000-0000-4000-8000-000000000002','Forbidden',false); raise exception 'FAIL: cross-tenant edit'; exception when insufficient_privilege then null; end;
begin perform public.create_classroom_invitation('f3000000-0000-4000-8000-000000000002',24); raise exception 'FAIL: cross-tenant invite'; exception when insufficient_privilege then null; end;
end $$;
select set_config('request.jwt.claim.sub','f1000000-0000-4000-8000-000000000003',true);
select set_config('request.jwt.claims','{"sub":"f1000000-0000-4000-8000-000000000003","role":"authenticated"}',true);
do $$ begin
if not exists(select 1 from public.classrooms where id='f3000000-0000-4000-8000-000000000001') then raise exception 'FAIL: enrolled class missing'; end if;
if exists(select 1 from public.classroom_enrollments where student_id<>'f1000000-0000-4000-8000-000000000003') then raise exception 'FAIL: another student enrollment'; end if;
if exists(select 1 from public.my_accessible_books()) then raise exception 'FAIL: enrollment bypasses book entitlement'; end if;
begin perform public.create_classroom_invitation('f3000000-0000-4000-8000-000000000001',24); raise exception 'FAIL: student invite'; exception when insufficient_privilege then null; end;
end $$;
reset role;
rollback;
