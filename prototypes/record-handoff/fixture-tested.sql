-- Insert after the chat fixture, before the hospital suspension step.
set role authenticated;
select pg_temp.as_actor(1);
select set_config('bl.handoff_code',code,false),set_config('bl.handoff_id',handoff_id::text,false)
from public.create_bloodlink_record_handoff(array['conditions'],2);
select pg_temp.as_actor(2);
do $$ begin
 perform public.claim_bloodlink_record_handoff(current_setting('bl.handoff_code'),pg_temp.fixture_id(20));
 raise exception 'AAL1 scanner was accepted';
exception when insufficient_privilege then null;
end $$;
select pg_temp.as_actor(2,'aal2');
select public.claim_bloodlink_record_handoff(current_setting('bl.handoff_code'),pg_temp.fixture_id(20));
select pg_temp.assert_ok(not exists(select 1 from public.patient_conditions where patient_id=pg_temp.fixture_id(1)),
 'A hospital QR claim alone cannot read patient records') test;
select pg_temp.as_actor(1);
select public.approve_bloodlink_record_handoff(current_setting('bl.handoff_id')::uuid);
select pg_temp.as_actor(2,'aal2');
select pg_temp.assert_ok(exists(select 1 from public.patient_conditions where patient_id=pg_temp.fixture_id(1)),
 'The claiming hospital receives the requested condition scope only after patient approval') test;
select pg_temp.as_actor(1);
select public.cancel_bloodlink_record_handoff(current_setting('bl.handoff_id')::uuid);
select pg_temp.as_actor(2,'aal2');
select pg_temp.assert_ok(not exists(select 1 from public.patient_conditions where patient_id=pg_temp.fixture_id(1)),
 'Cancelling an approved handoff revokes its linked share') test;
reset role;
