-- 072: one scoring rule everywhere (issue #10). Re-runnable.
-- Unspent draft budget now counts toward every team's total in league_standings(), as the
-- written rules say ("any budget you don't spend in the draft rolls into your total"). Before,
-- the server only counted it for leagues with Acquisitions on, while the league page used a
-- hand-written table for the 2026 league that still had pre-rename team codes. The league page,
-- dashboard, Wrapped and the new-leader alert now all read this one function.
-- check_new_leaders() now takes #1 from league_standings() (box office + Oscar bonuses + unspent
-- budget) instead of box office alone, and keeps the current leader on an exact tie.
-- Finalized leagues are unaffected: their results are frozen in league_results.

create or replace function public.league_standings(p_league_id uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  v_league leagues%rowtype;
  v_out jsonb;
begin
  select * into v_league from leagues where id = p_league_id;
  if not found then raise exception 'League not found'; end if;
  -- (current_user can't be used here: inside a SECURITY DEFINER function it is always the owner)
  if not (coalesce(auth.role(), '') = 'service_role' or v_league.is_public or public.is_league_member(p_league_id, auth.uid())
          or public.is_league_admin(p_league_id, auth.uid()) or public.is_site_admin(auth.uid())) then
    raise exception 'Not a member of this league';
  end if;

  with osc as (
    select o.imdb_id,
           count(*)                                                        as noms,
           count(*) filter (where o.is_winner and o.category <> 'Best Picture') as wins,
           bool_or(o.is_winner and o.category = 'Best Picture')            as bp_win,
           jsonb_agg(jsonb_build_object('category', o.category, 'performer', o.performer, 'won', o.is_winner) order by o.is_winner desc, o.category) as detail
    from oscar_results o where o.season = v_league.season and o.imdb_id is not null group by o.imdb_id
  ), films as (
    select lp.team_name,
           jsonb_build_object(
             'pick_id', lp.id, 'imdb_id', lp.imdb_id, 'title', coalesce(uf.title, lp.title), 'bid', lp.bid,
             'source', lp.source, 'voided', lp.voided, 'release', coalesce(uf.release_date, lp.release_date),
             'bo', case when lp.voided then 0 else coalesce(uf.bo, 0) end,
             'noms', coalesce(o.noms, 0), 'wins', coalesce(o.wins, 0), 'bp_win', coalesce(o.bp_win, false),
             'oscar_m', case when lp.voided then 0 else
                coalesce(o.noms, 0) * v_league.oscar_nom_bonus + coalesce(o.wins, 0) * v_league.oscar_win_bonus
                + case when coalesce(o.bp_win, false) then v_league.bp_bonus else 0 end end,
             'oscar_detail', coalesce(o.detail, '[]'::jsonb)) as f,
           case when lp.voided then 0 else coalesce(uf.bo, 0) end as bo,
           case when lp.voided then 0 else
              coalesce(o.noms, 0) * v_league.oscar_nom_bonus + coalesce(o.wins, 0) * v_league.oscar_win_bonus
              + case when coalesce(o.bp_win, false) then v_league.bp_bonus else 0 end end as oscar_m,
           lp.bid, lp.source
    from league_picks lp
    left join universe_films uf on uf.imdb_id = lp.imdb_id
    left join osc o on o.imdb_id = lp.imdb_id
    where lp.league_id = p_league_id
  ), teams as (
    select t.team_name, lm.user_id, p.display_name as player
    from (select team_name from league_members where league_id = p_league_id and team_name is not null
          union select team_name from league_picks where league_id = p_league_id) t
    left join league_members lm on lm.league_id = p_league_id and lm.team_name = t.team_name
    left join profiles p on p.id = lm.user_id
  ), agg as (
    select t.team_name, t.user_id, t.player,
           coalesce(sum(f.bo), 0) as bo, coalesce(sum(f.oscar_m), 0) as oscar_m, coalesce(sum(f.bid), 0) as spent,
           coalesce(jsonb_agg(f.f order by (f.f->>'bo')::numeric desc) filter (where f.f is not null), '[]'::jsonb) as films,
           -- unspent budget counts toward the total (the written rules): a league with
           -- Acquisitions uses that budget (which absorbs the converted draft remainder);
           -- every other league uses budget minus what the team spent in the draft
           case when v_league.acquisitions_enabled and t.user_id is not null
                then greatest(public.acq_remaining_budget(p_league_id, t.user_id), 0)
                else greatest(coalesce(v_league.budget, 0)
                              - coalesce(sum(f.bid) filter (where f.source is distinct from 'acquisition'), 0), 0) end as remaining_m
    from teams t left join films f on f.team_name = t.team_name
    group by t.team_name, t.user_id, t.player
  ), ranked as (
    select a.*, a.bo + (a.oscar_m + a.remaining_m) * 1e6 as total,
           rank() over (order by a.bo + (a.oscar_m + a.remaining_m) * 1e6 desc, a.bo desc) as rnk
    from agg a
  )
  select jsonb_agg(jsonb_build_object(
           'rank', rnk, 'team', team_name, 'user_id', user_id, 'player', player,
           'bo', bo, 'oscar_m', oscar_m, 'remaining_m', remaining_m, 'total', total, 'spent', spent,
           'roi', case when spent > 0 then round(bo / (spent * 1e6), 4) else null end,
           'films', films) order by rnk, team_name)
  into v_out from ranked;
  return coalesce(v_out, '[]'::jsonb);
end;
$$;

revoke all on function public.league_standings(uuid) from public;
grant execute on function public.league_standings(uuid) to anon, authenticated, service_role;

create or replace function public.check_new_leaders()
returns void language plpgsql security definer set search_path = public as $$
declare
  r record;
  v_st jsonb;
  v_leader text;
begin
  for r in
    select l.id, l.name, l.current_leader_team
    from leagues l
    where l.finalized_at is null and exists (select 1 from league_picks lp where lp.league_id = l.id)
  loop
    v_st := public.league_standings(r.id);
    -- #1 by the full total; on an exact tie keep whoever was already leading (no flip-flopping)
    select e->>'team' into v_leader
    from jsonb_array_elements(v_st) e
    where (e->>'rank')::int = 1
    order by (e->>'team') = r.current_leader_team desc nulls last, (e->>'bo')::numeric desc
    limit 1;
    continue when v_leader is null;
    if r.current_leader_team is not null and r.current_leader_team <> v_leader then
      insert into notifications (user_id, league_id, type, title, body, link)
      select lm.user_id, r.id, 'new_leader', v_leader || ' takes the lead!',
             v_leader || ' is now #1 in ' || r.name || '.', '/league?id=' || r.id
      from league_members lm left join notification_preferences np on np.user_id = lm.user_id
      where lm.league_id = r.id and coalesce(np.notify_new_leader, true);
    end if;
    update leagues set current_leader_team = v_leader where id = r.id;
  end loop;
end;
$$;
revoke all on function public.check_new_leaders() from public;
revoke execute on function public.check_new_leaders() from anon, authenticated;
grant execute on function public.check_new_leaders() to service_role;

-- check: the 2026 league's standings with unspent budget included
select (e->>'rank')::int as rank, e->>'team' as team, (e->>'remaining_m')::numeric as unspent_m,
       round((e->>'total')::numeric / 1e6, 1) as total_m
from jsonb_array_elements(public.league_standings('c388b799-6240-46c4-ba75-da8a0d2e8db5')) e
order by 1;
