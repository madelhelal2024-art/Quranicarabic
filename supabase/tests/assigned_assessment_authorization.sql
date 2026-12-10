-- Run on disposable staging after 001–004. No real student data.
begin;
do $$
begin
 if has_function_privilege('anon','public.start_assigned_assessment(uuid)','EXECUTE') then raise exception 'FAIL: anonymous start'; end if;
 if has_function_privilege('anon','public.submit_assigned_assessment(uuid,jsonb)','EXECUTE') then raise exception 'FAIL: anonymous submit'; end if;
 if has_function_privilege('anon','public.class_learning_report(uuid)','EXECUTE') then raise exception 'FAIL: anonymous report'; end if;
 if has_table_privilege('authenticated','app_private.assessment_session_items','SELECT') then raise exception 'FAIL: private snapshots exposed'; end if;
 if has_table_privilege('authenticated','app_private.assessment_sessions','UPDATE') then raise exception 'FAIL: attempt manipulation'; end if;
 if has_table_privilege('authenticated','public.gradebook_entries','INSERT') then raise exception 'FAIL: client grade write'; end if;
 if has_table_privilege('authenticated','public.student_answers','SELECT') then raise exception 'FAIL: direct answer read'; end if;
end $$;
set local role authenticated;
select set_config('request.jwt.claim.sub','f9000000-0000-4000-8000-000000000001',true);
select set_config('request.jwt.claims','{"sub":"f9000000-0000-4000-8000-000000000001","role":"authenticated"}',true);
do $$
declare bogus uuid:='f9000000-0000-4000-8000-000000000002';
begin
 begin perform public.start_assigned_assessment(bogus); raise exception 'FAIL: nonexistent assessment start'; exception when insufficient_privilege then null; end;
 begin perform public.submit_assigned_assessment(bogus,'{}'); raise exception 'FAIL: nonexistent attempt submit'; exception when insufficient_privilege then null; end;
 begin perform public.review_assessment_submission(bogus); raise exception 'FAIL: unauthorized review'; exception when insufficient_privilege then null; end;
 begin perform public.class_learning_report(bogus); raise exception 'FAIL: unauthorized report'; exception when insufficient_privilege then null; end;
end $$;
reset role;
rollback;
