-- 004: Approved multiple-choice assessments and scoped reports.
-- Staging only until migrations and end-to-end authorization tests pass.
begin;
create table app_private.assessment_sessions(
 id uuid primary key default gen_random_uuid(),
 assessment_id uuid not null references public.assessments(id),
 student_id uuid not null references auth.users(id),
 attempt_no integer not null check(attempt_no>0),
 started_at timestamptz not null default now(),
 deadline_at timestamptz,
 submitted_at timestamptz,
 submission_id uuid unique references public.assignment_submissions(id),
 unique(assessment_id,student_id,attempt_no)
);
create table app_private.assessment_session_items(
 session_id uuid not null references app_private.assessment_sessions(id),
 bank_question_id uuid not null references public.question_bank(id),
 position integer not null,
 prompt text not null,
 options jsonb not null,
 correct_option_id uuid not null,
 points numeric not null check(points>0),
 primary key(session_id,bank_question_id),
 unique(session_id,position)
);
revoke all on app_private.assessment_sessions,app_private.assessment_session_items from public,anon,authenticated;
alter table app_private.assessment_sessions enable row level security;
alter table app_private.assessment_session_items enable row level security;
create function app_private.student_assignment_access(p_assignment uuid) returns boolean
language sql stable security definer set search_path='' as $$
select exists(select 1 from public.assignments a
where a.id=p_assignment and a.status='published' and a.available_at<=now()
and app_private.enrolled(a.classroom_id)
and app_private.has_book(a.book_id)
and exists(select 1 from public.assignment_targets t where t.assignment_id=a.id and t.student_id=auth.uid()))
$$;
create function app_private.valid_mcq(p_bank uuid,p_assignment uuid) returns boolean
language sql stable security definer set search_path='' as $$
select exists(
 select 1 from public.question_bank b
 join public.questions q on q.id=b.publisher_question_id
 join public.activities ac on ac.id=q.activity_id
 join public.learning_sections ls on ls.id=ac.section_id
 join public.lessons l on l.id=ls.lesson_id
 join public.assignments a on a.id=p_assignment and a.book_id=l.book_id
 join public.assignment_content_items ci on ci.assignment_id=a.id and ci.section_id=ls.id
 join public.question_keys k on k.question_id=q.id
 join public.question_options o on o.id=k.answer_option_id and o.question_id=q.id
 where b.id=p_bank and b.approval_status='approved'
 and b.classroom_id is null and b.author_id is null
 and b.question_type in ('multiple_choice','mcq','multiple-choice')
 and ac.status='published' and ls.status='published' and l.status='published'
 and (select count(*) from public.question_options x where x.question_id=q.id)>=2
) $$;
revoke all on function app_private.student_assignment_access(uuid),app_private.valid_mcq(uuid,uuid) from public,anon,authenticated;
create function public.list_approved_assessment_questions(p_assignment uuid)
returns table(question_id uuid,prompt text,category text,difficulty text,max_points numeric)
language plpgsql stable security definer set search_path='' as $$
declare a public.assignments%rowtype;
begin
select * into a from public.assignments where id=p_assignment;
if not found or not app_private.manages_class(a.classroom_id) or not app_private.has_book(a.book_id) then raise exception 'Not authorized' using errcode='42501'; end if;
return query select b.id,q.prompt,b.category,b.difficulty,b.max_points
from public.question_bank b join public.questions q on q.id=b.publisher_question_id
where app_private.valid_mcq(b.id,a.id) order by b.category,b.id;
end $$;
create function public.configure_assigned_assessment(p_assignment uuid,p_questions uuid[],p_time_limit integer,p_shuffle_questions boolean,p_shuffle_options boolean,p_feedback_release timestamptz,p_allow_review boolean)
returns uuid language plpgsql security definer set search_path='' as $$
declare a public.assignments%rowtype; aid uuid; tenant uuid;
begin
select * into a from public.assignments where id=p_assignment for update;
if not found or not app_private.manages_class(a.classroom_id) or not app_private.has_book(a.book_id) then raise exception 'Not authorized' using errcode='42501'; end if;
if a.status<>'draft' then raise exception 'Only draft assessments may be edited'; end if;
if coalesce(cardinality(p_questions),0) not between 1 and 100 or exists(select 1 from unnest(p_questions) x where not app_private.valid_mcq(x,a.id)) or (select count(distinct x) from unnest(p_questions) x)<>cardinality(p_questions) then raise exception 'Invalid or duplicate approved questions'; end if;
if p_time_limit is not null and p_time_limit not between 60 and 14400 then raise exception 'Time limit must be 60–14400 seconds'; end if;
if p_feedback_release is not null and (a.due_at is null or p_feedback_release<a.due_at) then raise exception 'Assigned feedback must be scheduled no earlier than the assignment deadline'; end if;
insert into public.assessments(assignment_id,mode) values(a.id,'assigned') on conflict(assignment_id) do update set mode='assigned' returning id into aid;
insert into public.assessment_settings(assessment_id,time_limit_seconds,shuffle_questions,shuffle_options,feedback_release_at,allow_answer_review,grading_mode)
values(aid,p_time_limit,coalesce(p_shuffle_questions,false),coalesce(p_shuffle_options,false),p_feedback_release,coalesce(p_allow_review,false),'automatic')
on conflict(assessment_id) do update set time_limit_seconds=excluded.time_limit_seconds,shuffle_questions=excluded.shuffle_questions,shuffle_options=excluded.shuffle_options,feedback_release_at=excluded.feedback_release_at,allow_answer_review=excluded.allow_answer_review,grading_mode='automatic';
delete from public.assessment_questions where assessment_id=aid;
insert into public.assessment_questions(assessment_id,bank_question_id,position,points)
select aid,b.id,x.pos::integer,b.max_points from unnest(p_questions) with ordinality x(id,pos) join public.question_bank b on b.id=x.id;
select institution_id into tenant from public.classrooms where id=a.classroom_id;
insert into public.audit_logs(actor_id,institution_id,action,entity_id) values(auth.uid(),tenant,'assessment.configure',aid);
return aid;
end $$;
create function public.list_class_assessments(p_class uuid)
returns table(assessment_id uuid,assignment_id uuid,title text,status text,available_at timestamptz,due_at timestamptz,allowed_attempts integer,attempts_started bigint)
language sql stable security definer set search_path='' as $$
select ass.id,a.id,a.title,a.status,a.available_at,a.due_at,a.allowed_attempts,
(select count(*) from app_private.assessment_sessions s where s.assessment_id=ass.id and s.student_id=auth.uid())
from public.assessments ass join public.assignments a on a.id=ass.assignment_id
where a.classroom_id=p_class and ass.mode='assigned'
and (app_private.manages_class(p_class) or app_private.student_assignment_access(a.id))
order by a.available_at desc
$$;
create function public.start_assigned_assessment(p_assessment uuid)
returns jsonb language plpgsql security definer set search_path='' as $$
declare a public.assignments%rowtype; st public.assessment_settings%rowtype; sess app_private.assessment_sessions%rowtype; n integer; deadline timestamptz; sid uuid; u uuid:=auth.uid();
begin
if u is null then raise exception 'Not authorized' using errcode='42501'; end if;
select a1.* into a from public.assignments a1 join public.assessments ass on ass.assignment_id=a1.id where ass.id=p_assessment and ass.mode='assigned' for update of a1;
if not found or not app_private.student_assignment_access(a.id) then raise exception 'Not authorized' using errcode='42501'; end if;
if a.due_at is not null and a.due_at<=now() then raise exception 'Assignment deadline passed'; end if;
select * into st from public.assessment_settings where assessment_id=p_assessment;
if not found or st.grading_mode<>'automatic' then raise exception 'Assessment not configured'; end if;
select * into sess from app_private.assessment_sessions where assessment_id=p_assessment and student_id=u and submitted_at is null and (deadline_at is null or deadline_at>now()) order by attempt_no desc limit 1;
if found then sid:=sess.id;
else
select coalesce(max(attempt_no),0)+1 into n from app_private.assessment_sessions where assessment_id=p_assessment and student_id=u;
if n>a.allowed_attempts then raise exception 'Attempt limit reached'; end if;
if not exists(select 1 from public.assessment_questions where assessment_id=p_assessment) or exists(select 1 from public.assessment_questions aq where aq.assessment_id=p_assessment and not app_private.valid_mcq(aq.bank_question_id,a.id)) then raise exception 'Question approval or configuration unavailable'; end if;
deadline:=a.due_at;
if st.time_limit_seconds is not null then deadline:=least(coalesce(deadline,'infinity'::timestamptz),now()+make_interval(secs=>st.time_limit_seconds)); end if;
insert into app_private.assessment_sessions(assessment_id,student_id,attempt_no,deadline_at) values(p_assessment,u,n,deadline) returning id into sid;
insert into app_private.assessment_session_items(session_id,bank_question_id,position,prompt,options,correct_option_id,points)
select sid,b.id,(row_number() over(order by case when st.shuffle_questions then random() else aq.position::double precision end))::integer,q.prompt,
(select jsonb_agg(jsonb_build_object('id',o.id,'label',o.label) order by case when st.shuffle_options then random() else o.sort_order::double precision end,o.id) from public.question_options o where o.question_id=q.id),k.answer_option_id,aq.points
from public.assessment_questions aq join public.question_bank b on b.id=aq.bank_question_id join public.questions q on q.id=b.publisher_question_id join public.question_keys k on k.question_id=q.id where aq.assessment_id=p_assessment;
end if;
return (select jsonb_build_object('session_id',s.id,'attempt_no',s.attempt_no,'deadline_at',s.deadline_at,'title',a.title,'questions',(select jsonb_agg(jsonb_build_object('id',i.bank_question_id,'prompt',i.prompt,'options',i.options,'points',i.points) order by i.position) from app_private.assessment_session_items i where i.session_id=s.id)) from app_private.assessment_sessions s where s.id=sid);
end $$;
create function public.submit_assigned_assessment(p_session uuid,p_answers jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare s app_private.assessment_sessions%rowtype; a public.assignments%rowtype; sub uuid; attempt uuid; total numeric; earned numeric; n integer;
begin
select * into s from app_private.assessment_sessions where id=p_session and student_id=auth.uid() for update;
if not found then raise exception 'Not authorized' using errcode='42501'; end if;
if s.submitted_at is not null then return jsonb_build_object('submitted',true,'submission_id',s.submission_id); end if;
select a1.* into a from public.assignments a1 join public.assessments ass on ass.assignment_id=a1.id where ass.id=s.assessment_id;
if not found or not app_private.student_assignment_access(a.id) then raise exception 'Not authorized' using errcode='42501'; end if;
if (s.deadline_at is not null and s.deadline_at<=now()) or (a.due_at is not null and a.due_at<=now()) then raise exception 'Assessment deadline passed'; end if;
if p_answers is null or jsonb_typeof(p_answers)<>'object' or octet_length(p_answers::text)>50000 then raise exception 'Invalid answers'; end if;
select count(*) into n from app_private.assessment_session_items i where i.session_id=s.id;
if n=0 or (select count(*) from jsonb_object_keys(p_answers))<>n or exists(select 1 from app_private.assessment_session_items i where i.session_id=s.id and not exists(select 1 from jsonb_array_elements(i.options) o where o->>'id'=p_answers->>i.bank_question_id::text)) then raise exception 'Every question must have one valid option'; end if;
select sum(i.points),sum(case when i.correct_option_id::text=p_answers->>i.bank_question_id::text then i.points else 0 end) into total,earned from app_private.assessment_session_items i where i.session_id=s.id;
insert into public.assignment_submissions(assignment_id,student_id,attempt_no,status) values(a.id,s.student_id,s.attempt_no,'graded') returning id into sub;
insert into public.class_assessment_attempts(assessment_id,submission_id,started_at,submitted_at,score,max_score) values(s.assessment_id,sub,s.started_at,now(),earned,total) returning id into attempt;
insert into public.student_answers(attempt_id,assessment_id,bank_question_id,response,points_awarded,graded_at)
select attempt,s.assessment_id,i.bank_question_id,jsonb_build_object('option_id',p_answers->>i.bank_question_id::text),case when i.correct_option_id::text=p_answers->>i.bank_question_id::text then i.points else 0 end,now()
from app_private.assessment_session_items i where i.session_id=s.id;
insert into public.gradebook_entries(submission_id,score,max_score) values(sub,earned,total);
update app_private.assessment_sessions set submitted_at=now(),submission_id=sub where id=s.id;
-- Submission response intentionally contains no score or answer key; release is enforced by grade policies.
return jsonb_build_object('submitted',true,'submission_id',sub);
end $$;
create function public.review_assessment_submission(p_submission uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare s app_private.assessment_sessions%rowtype; a public.assignments%rowtype; st public.assessment_settings%rowtype; staff boolean;
begin
select * into s from app_private.assessment_sessions where submission_id=p_submission and submitted_at is not null;
if not found then raise exception 'Not authorized' using errcode='42501'; end if;
select a1.* into a from public.assignments a1 join public.assessments ass on ass.assignment_id=a1.id where ass.id=s.assessment_id;
staff:=app_private.manages_class(a.classroom_id) and app_private.active_student(a.classroom_id,s.student_id) and app_private.has_book(a.book_id);
select * into st from public.assessment_settings where assessment_id=s.assessment_id;
if not staff and not (s.student_id=auth.uid() and app_private.can_read_grade(p_submission) and coalesce(st.allow_answer_review,false) and app_private.has_book(a.book_id)) then raise exception 'Review not authorized or not released' using errcode='42501'; end if;
return (select jsonb_build_object('submission_id',p_submission,'questions',jsonb_agg(jsonb_build_object('prompt',i.prompt,'options',i.options,'selected_option_id',sa.response->>'option_id','correct_option_id',i.correct_option_id,'points_awarded',sa.points_awarded,'max_points',i.points) order by i.position))
from app_private.assessment_session_items i join public.class_assessment_attempts ca on ca.submission_id=p_submission join public.student_answers sa on sa.attempt_id=ca.id and sa.bank_question_id=i.bank_question_id where i.session_id=s.id);
end $$;
create function public.class_learning_report(p_class uuid)
returns table(student_id uuid,assigned_count bigint,completed_count bigint,graded_attempts bigint,average_score_percent numeric,last_submission timestamptz)
language plpgsql stable security definer set search_path='' as $$
begin
if not app_private.manages_class(p_class) then raise exception 'Not authorized' using errcode='42501'; end if;
return query
select e.student_id,
 (select count(*) from public.assignment_targets t join public.assignments a on a.id=t.assignment_id where t.student_id=e.student_id and a.classroom_id=p_class and a.status='published'),
 (select count(distinct s.assignment_id) from public.assignment_submissions s join public.assignments a on a.id=s.assignment_id where s.student_id=e.student_id and a.classroom_id=p_class and a.status='published' and s.status in ('submitted','graded','returned')),
 (select count(*) from public.gradebook_entries g join public.assignment_submissions s on s.id=g.submission_id join public.assignments a on a.id=s.assignment_id where s.student_id=e.student_id and a.classroom_id=p_class),
 (select round(avg(100*g.score/g.max_score),2) from public.gradebook_entries g join public.assignment_submissions s on s.id=g.submission_id join public.assignments a on a.id=s.assignment_id where s.student_id=e.student_id and a.classroom_id=p_class),
 (select max(s.submitted_at) from public.assignment_submissions s join public.assignments a on a.id=s.assignment_id where s.student_id=e.student_id and a.classroom_id=p_class)
from public.classroom_enrollments e where e.classroom_id=p_class and app_private.active_student(p_class,e.student_id);
end $$;
revoke all on function public.list_approved_assessment_questions(uuid),public.configure_assigned_assessment(uuid,uuid[],integer,boolean,boolean,timestamptz,boolean),public.list_class_assessments(uuid),public.start_assigned_assessment(uuid),public.submit_assigned_assessment(uuid,jsonb),public.review_assessment_submission(uuid),public.class_learning_report(uuid) from public,anon,authenticated;
grant execute on function public.list_approved_assessment_questions(uuid),public.configure_assigned_assessment(uuid,uuid[],integer,boolean,boolean,timestamptz,boolean),public.list_class_assessments(uuid),public.start_assigned_assessment(uuid),public.submit_assigned_assessment(uuid,jsonb),public.review_assessment_submission(uuid),public.class_learning_report(uuid) to authenticated;
commit;
