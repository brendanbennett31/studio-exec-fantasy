-- 074: signed-out visitors can no longer call the acquisition and notification functions
-- (house rule 4, defence in depth; audit round 2). Re-runnable.
-- These SECURITY DEFINER functions predate the rule (migrations 022-026). Each already rejects
-- anonymous callers itself (auth.uid() membership checks), so nothing leaked, but the anon role
-- could still EXECUTE them. Supabase grants execute through PUBLIC as well as directly to anon,
-- so both are revoked; signed-in players (authenticated) and the Apps Script key (service_role)
-- keep access. Deliberately NOT touched: get_league_by_invite_code, league_standings,
-- is_league_member, is_league_admin (the join page, public league view and RLS policies use them).

do $$
declare
  f regprocedure;
begin
  foreach f in array array[
    'public.submit_acquisition_bid(uuid, text, numeric)',
    'public.withdraw_acquisition_bid(uuid)',
    'public.refund_my_film(uuid, bigint)',
    'public.declare_for_acquisitions(uuid)',
    'public.admin_resolve_acquisitions_week(uuid, uuid)',
    'public.my_acq_remaining_budget(uuid)',
    'public.mark_notifications_read(uuid[])'
  ]::regprocedure[]
  loop
    execute format('revoke all on function %s from public', f);
    execute format('revoke execute on function %s from anon', f);
    execute format('grant execute on function %s to authenticated, service_role', f);
  end loop;
end $$;

-- check: expect 7 rows, anon_can_execute = false and authenticated_can_execute = true on every row
select p.proname || '(' || pg_get_function_identity_arguments(p.oid) || ')' as function,
       has_function_privilege('anon', p.oid, 'execute')          as anon_can_execute,
       has_function_privilege('authenticated', p.oid, 'execute') as authenticated_can_execute
from pg_proc p join pg_namespace n on n.oid = p.pronamespace
where n.nspname = 'public'
  and p.proname in ('submit_acquisition_bid', 'withdraw_acquisition_bid', 'refund_my_film', 'declare_for_acquisitions',
                    'admin_resolve_acquisitions_week', 'my_acq_remaining_budget', 'mark_notifications_read')
order by 1;
