-- Apply after 002. Additional scope checks and workspace read/write endpoints.
begin;
create or replace function app_private.has_book(p_book uuid) returns boolean language sql stable security definer set search_path='' as $$
select exists(select 1 from public.entitlements e where e.book_id=p_book and e.user_id=(select auth.uid()) and e.revoked_at is null)
or exists(select 1 from public.license_allocations a join public.license_pools p on p.id=a.pool_id join public.orders o on o.id=p.order_id where a.student_id=(select auth.uid()) and a.revoked_at is null and p.book_id=p_book and p.revoked_at is null and p.starts_at<=now() and (p.expires_at is null or p.expires_at>now()) and o.status='paid' and exists(select 1 from public.payments pay where pay.order_id=o.id) and exists(select 1 from public.order_items oi join public.product_items pi on pi.product_id=oi.product_id where oi.order_id=o.id and pi.book_id=p.book_id) and (p.institution_id is null or app_private.is_member(p.institution_id))) $$;
create or replace function app_private.can_read_submission(p_submission uuid) returns boolean language sql stable security definer set search_path='' as $$
select exists(select 1 from public.assignment_submissions s join public.assignments a on a.id=s.assignment_id join public.classrooms c on c.id=a.classroom_id where s.id=p_submission and (s.student_id=(select auth.uid()) or (app_private.manages_class(a.classroom_id) and exists(select 1 from public.classroom_enrollments e where e.classroom_id=a.classroom_id and e.student_id=s.student_id and e.active) and (c.institution_id is null or exists(select 1 from public.institution_memberships m where m.institution_id=c.institution_id and m.user_id=s.student_id and m.active))))) $$;
create function app_private.manages_pool(p_pool uuid) returns boolean language sql stable security definer set search_path='' as $$
select exists(select 1 from public.license_pools p where p.id=p_pool and (app_private.has_role('super_admin',null) or (p.institution_id is not null and app_private.has_role('institution_admin',p.institution_id)) or (p.owner_id=(select auth.uid()) and app_private.has_role('teacher',null)))) $$;
revoke all on function app_private.manages_pool(uuid) from public,anon,authenticated;
grant execute on function app_private.manages_pool(uuid) to authenticated;
grant select on public.license_pools,public.license_seats,public.license_allocations to authenticated;
create policy pool_scope on public.license_pools for select to authenticated using(app_private.manages_pool(id));
create policy seat_scope on public.license_seats for select to authenticated using(app_private.manages_pool(pool_id));
create policy allocation_scope on public.license_allocations for select to authenticated using(app_private.manages_pool(pool_id) or student_id=(select auth.uid()));
create function public.my_workspaces() returns table(role_id text,institution_id uuid,institution_name text) language sql stable security definer set search_path='' as $$
select r.role_id,r.institution_id,i.name from public.user_role_assignments r left join public.institutions i on i.id=r.institution_id where r.user_id=(select auth.uid()) and r.active and app_private.has_role(r.role_id,r.institution_id) order by r.role_id,i.name $$;
create function public.my_accessible_books() returns table(book_id uuid,book_title text,volume_id uuid,volume_title text,collection_title text,personal boolean,allocated boolean) language sql stable security definer set search_path='' as $$
select b.id,b.title,v.id,v.title,c.title,
exists(select 1 from public.entitlements e where e.book_id=b.id and e.user_id=(select auth.uid()) and e.revoked_at is null),
exists(select 1 from public.license_allocations a join public.license_pools p on p.id=a.pool_id join public.orders o on o.id=p.order_id where a.student_id=(select auth.uid()) and a.revoked_at is null and p.book_id=b.id and p.revoked_at is null and p.starts_at<=now() and (p.expires_at is null or p.expires_at>now()) and o.status='paid' and exists(select 1 from public.payments pay where pay.order_id=o.id) and exists(select 1 from public.order_items oi join public.product_items pi on pi.product_id=oi.product_id where oi.order_id=o.id and pi.book_id=p.book_id) and (p.institution_id is null or app_private.is_member(p.institution_id)))
from public.books b join public.volumes v on v.id=b.volume_id join public.collections c on c.id=v.collection_id where b.status='published' and v.status='published' and c.status='published' and app_private.has_book(b.id) $$;
create function public.edit_classroom(p_class uuid,p_name text,p_archive boolean default false) returns void language plpgsql security definer set search_path='' as $$
declare tenant uuid; begin
if not app_private.manages_class(p_class) then raise exception 'Not authorized' using errcode='42501'; end if;
update public.classrooms set name=btrim(p_name),archived_at=case when p_archive then now() else archived_at end where id=p_class returning institution_id into tenant;
insert into public.audit_logs(actor_id,institution_id,action,entity_id) values(auth.uid(),tenant,case when p_archive then 'classroom.archive' else 'classroom.edit' end,p_class);
end $$;
create function public.remove_classroom_student(p_class uuid,p_student uuid) returns void language plpgsql security definer set search_path='' as $$
declare tenant uuid; begin
if not app_private.manages_class(p_class) then raise exception 'Not authorized' using errcode='42501'; end if;
update public.classroom_enrollments set active=false where classroom_id=p_class and student_id=p_student and active;
select institution_id into tenant from public.classrooms where id=p_class;
insert into public.audit_logs(actor_id,institution_id,action,entity_id) values(auth.uid(),tenant,'classroom.remove_student',p_class);
-- Independent purchases and independently assigned institutional seats are not revoked by classroom removal.
end $$;
create function public.revoke_classroom_invitation(p_class uuid,p_token text) returns void language plpgsql security definer set search_path='' as $$
begin
if not app_private.manages_class(p_class) then raise exception 'Not authorized' using errcode='42501'; end if;
update public.classroom_invitations set revoked_at=now() where classroom_id=p_class and token_hash=sha256(convert_to(p_token,'UTF8')) and used_at is null and revoked_at is null;
end $$;
create function public.revoke_license_allocation(p_allocation uuid) returns void language plpgsql security definer set search_path='' as $$
declare pid uuid; tenant uuid; begin
select a.pool_id,p.institution_id into pid,tenant from public.license_allocations a join public.license_pools p on p.id=a.pool_id where a.id=p_allocation;
if pid is null or not app_private.manages_pool(pid) then raise exception 'Not authorized' using errcode='42501'; end if;
perform 1 from public.license_pools where id=pid for update;
update public.license_allocations set revoked_at=now() where id=p_allocation and revoked_at is null;
insert into public.audit_logs(actor_id,institution_id,action,entity_id) values(auth.uid(),tenant,'license.revoke',p_allocation);
end $$;
-- A user may only see their own assessment answer, and authorized staff only see submissions of active class students.
-- Do not grant direct answer reads until feedback release and review permissions are implemented.
create function public.add_released_feedback(p_submission uuid,p_body text) returns uuid language plpgsql security definer set search_path='' as $$
declare a uuid; c uuid; tenant uuid; fid uuid; begin
select s.assignment_id,ass.classroom_id,cl.institution_id into a,c,tenant from public.assignment_submissions s join public.assignments ass on ass.id=s.assignment_id join public.classrooms cl on cl.id=ass.classroom_id where s.id=p_submission;
if c is null or not app_private.manages_class(c) or not app_private.can_read_submission(p_submission) then raise exception 'Not authorized' using errcode='42501'; end if;
-- Assigned assessment feedback must not be released before the configured time.
if exists(select 1 from public.assessments a1 left join public.assessment_settings st on st.assessment_id=a1.id where a1.assignment_id=a and (st.feedback_release_at is null or st.feedback_release_at>now())) then raise exception 'Feedback release is restricted'; end if;
insert into public.teacher_feedback(submission_id,teacher_id,body,released_at) values(p_submission,auth.uid(),btrim(p_body),now()) returning id into fid;
insert into public.audit_logs(actor_id,institution_id,action,entity_id) values(auth.uid(),tenant,'feedback.release',fid);
return fid; end $$;
revoke all on function public.my_workspaces(),public.my_accessible_books(),public.edit_classroom(uuid,text,boolean),public.remove_classroom_student(uuid,uuid),public.revoke_classroom_invitation(uuid,text),public.revoke_license_allocation(uuid),public.add_released_feedback(uuid,text) from public,anon,authenticated;
grant execute on function public.my_workspaces(),public.my_accessible_books(),public.edit_classroom(uuid,text,boolean),public.remove_classroom_student(uuid,uuid),public.revoke_classroom_invitation(uuid,text),public.revoke_license_allocation(uuid),public.add_released_feedback(uuid,text) to authenticated;
-- Fail closed for staff access to removed students and unpublished assessment grades.
create function app_private.active_student(p_class uuid,p_student uuid) returns boolean language sql stable security definer set search_path='' as $
select exists(select 1 from public.classroom_enrollments e join public.classrooms c on c.id=e.classroom_id where e.classroom_id=p_class and e.student_id=p_student and e.active and c.archived_at is null and (c.institution_id is null or exists(select 1 from public.institution_memberships m where m.institution_id=c.institution_id and m.user_id=p_student and m.active))) $;
create function app_private.can_read_grade(p_submission uuid) returns boolean language sql stable security definer set search_path='' as $
select exists(select 1 from public.assignment_submissions s join public.assignments a on a.id=s.assignment_id where s.id=p_submission and ((app_private.manages_class(a.classroom_id) and app_private.active_student(a.classroom_id,s.student_id)) or (s.student_id=(select auth.uid()) and s.status in ('graded','returned') and not exists(select 1 from public.assessments ass left join public.assessment_settings st on st.assessment_id=ass.id where ass.assignment_id=a.id and (st.feedback_release_at is null or st.feedback_release_at>now()))))) $;
revoke all on function app_private.active_student(uuid,uuid),app_private.can_read_grade(uuid) from public,anon,authenticated;
grant execute on function app_private.active_student(uuid,uuid),app_private.can_read_grade(uuid) to authenticated;
drop policy enrollment_scope on public.classroom_enrollments;
create policy enrollment_scope on public.classroom_enrollments for select to authenticated using(student_id=(select auth.uid()) or (app_private.manages_class(classroom_id) and app_private.active_student(classroom_id,student_id)));
drop policy target_scope on public.assignment_targets;
create policy target_scope on public.assignment_targets for select to authenticated using((student_id=(select auth.uid()) and app_private.can_read_assignment(assignment_id)) or exists(select 1 from public.assignments a where a.id=assignment_id and app_private.manages_class(a.classroom_id) and app_private.active_student(a.classroom_id,student_id)));
drop policy grade_scope on public.gradebook_entries;
create policy grade_scope on public.gradebook_entries for select to authenticated using(app_private.can_read_grade(submission_id));

commit;
