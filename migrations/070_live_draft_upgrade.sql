-- 070: Live draft upgrade. Re-runnable.
--   1. Opening bid on nominate   nominating places the nominator's opening bid (league min by
--                                default), so every lot is a real offer and nothing goes unsold.
--   2. Auto-skip / auto-end      turns skip players who can't afford the minimum bid; the draft
--                                ends itself (and locks) once nobody can.
--   3. Pause / resume            admin can freeze the clock mid-lot or mid-turn; resume restores
--                                exactly the time that was left (never less than the soft close).
--   4. Undo last sale            admin can reverse the most recent sale: the pick is removed, the
--                                money goes back, the film returns to the pool and the nominator
--                                gets their turn back.
--   5. Presence                  draft_heartbeat() + draft_presence, so the lobby and room can
--                                show who's in the room right now.
-- Every write still goes through these SECURITY DEFINER functions only; each one opens by
-- locking the league's draft_sessions row, so they serialize against each other per league.

-- ── schema ────────────────────────────────────────────────────────────────────
alter table public.draft_sessions drop constraint if exists draft_sessions_status_check;
alter table public.draft_sessions add constraint draft_sessions_status_check
  check (status in ('setup', 'active', 'paused', 'completed'));
alter table public.draft_sessions add column if not exists paused_at timestamptz;
alter table public.draft_sessions add column if not exists paused_item_ms int;  -- time left on the lot when paused
alter table public.draft_sessions add column if not exists paused_nom_ms int;   -- time left on the nomination turn when paused

alter table public.draft_items drop constraint if exists draft_items_status_check;
alter table public.draft_items add constraint draft_items_status_check
  check (status in ('active', 'sold', 'unsold', 'cancelled', 'undone'));

create table if not exists public.draft_presence (
  league_id uuid not null references public.leagues(id) on delete cascade,
  user_id   uuid not null references auth.users(id) on delete cascade,
  last_seen timestamptz not null default now(),
  primary key (league_id, user_id)
);
alter table public.draft_presence enable row level security;
drop policy if exists draft_presence_select on public.draft_presence;
create policy draft_presence_select on public.draft_presence
  for select using (public.is_league_member(league_id, auth.uid()));
revoke insert, update, delete on public.draft_presence from anon, authenticated;
grant select on public.draft_presence to authenticated;

-- ── draft_advance_turn(): internal ─────────────────────────────────────────────
-- Moves the turn to the next player who can still afford the minimum bid. If nobody can, the
-- draft is over: completed + leagues.draft_status locked, same end state as admin_end_draft().
-- Caller must already hold the draft_sessions row lock.
create or replace function public.draft_advance_turn(p_league_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_session draft_sessions%rowtype;
  v_min numeric;
  v_n int;
  v_idx int;
  k int;
begin
  select * into v_session from draft_sessions where league_id = p_league_id;
  select coalesce(min_bid, 1) into v_min from leagues where id = p_league_id;
  v_n := coalesce(array_length(v_session.turn_order, 1), 0);
  for k in 1..v_n loop
    v_idx := (v_session.current_turn_idx + k) % v_n;
    if public.draft_remaining_budget(p_league_id, v_session.turn_order[v_idx + 1]) >= v_min then
      update draft_sessions
      set current_turn_idx = v_idx,
          nomination_ends_at = now() + (nomination_timeout_seconds || ' seconds')::interval,
          updated_at = now()
      where league_id = p_league_id;
      return;
    end if;
  end loop;
  update draft_sessions
  set status = 'completed', completed_at = now(), nomination_ends_at = null, updated_at = now()
  where league_id = p_league_id;
  update leagues set draft_status = 'locked' where id = p_league_id;
end;
$$;
revoke all on function public.draft_advance_turn(uuid) from public, anon, authenticated;

-- ── nominate_film(): now places the opening bid ────────────────────────────────
drop function if exists public.nominate_film(uuid, text);
create or replace function public.nominate_film(p_league_id uuid, p_imdb_id text, p_opening_bid numeric default null)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_session draft_sessions%rowtype;
  v_league leagues%rowtype;
  v_film universe_films%rowtype;
  v_window record;
  v_current_user uuid;
  v_item_id uuid;
  v_open numeric;
  v_remaining numeric;
begin
  select * into v_session from draft_sessions where league_id = p_league_id for update;
  if found and v_session.status = 'paused' then
    raise exception 'The draft is paused';
  end if;
  if not found or v_session.status <> 'active' then
    raise exception 'Draft is not currently active';
  end if;
  if exists (select 1 from draft_items where league_id = p_league_id and status = 'active') then
    raise exception 'A film is already up for auction';
  end if;

  v_current_user := v_session.turn_order[v_session.current_turn_idx + 1];
  if auth.uid() is distinct from v_current_user then
    raise exception 'It is not your turn to nominate';
  end if;

  select * into v_league from leagues where id = p_league_id;
  select * into v_film from universe_films where imdb_id = p_imdb_id;
  if not found then
    raise exception 'Film not found';
  end if;
  if exists (select 1 from league_picks where league_id = p_league_id and imdb_id = p_imdb_id) then
    raise exception 'This film is already on this league''s slate';
  end if;
  if v_film.release_date is not null and v_film.release_date <= current_date then
    raise exception 'This film has already released';
  end if;
  if v_film.festival_protected_until is not null and v_film.festival_protected_until > current_date then
    raise exception 'This film is still festival-protected';
  end if;
  select * into v_window from public.league_season_window(v_league.season);
  if v_window.window_start is not null and v_film.release_date is not null
     and (v_film.release_date < v_window.window_start or v_film.release_date > v_window.window_end) then
    raise exception 'This film releases outside this league''s season window';
  end if;

  v_open := coalesce(p_opening_bid, v_league.min_bid, 1);
  if v_open is null or v_open = 'NaN'::numeric or v_open < coalesce(v_league.min_bid, 1) then
    raise exception 'Opening bid must be at least %', coalesce(v_league.min_bid, 1);
  end if;
  if v_league.max_bid is not null and v_open > v_league.max_bid then
    raise exception 'Bid cannot exceed %', v_league.max_bid;
  end if;
  v_remaining := public.draft_remaining_budget(p_league_id, auth.uid());
  if v_open > v_remaining then
    raise exception 'This bid would exceed your remaining budget (% available)', v_remaining;
  end if;

  insert into draft_items (league_id, imdb_id, nominated_by, ends_at, current_high_bid, current_high_bidder)
  values (p_league_id, p_imdb_id, auth.uid(), now() + (v_session.timer_seconds || ' seconds')::interval, v_open, auth.uid())
  returning id into v_item_id;
  insert into draft_bids (draft_item_id, league_id, user_id, amount) values (v_item_id, p_league_id, auth.uid(), v_open);

  update draft_sessions set nomination_ends_at = null, updated_at = now() where league_id = p_league_id;
  return v_item_id;
end;
$$;
revoke all on function public.nominate_film(uuid, text, numeric) from public;
revoke execute on function public.nominate_film(uuid, text, numeric) from anon;
grant execute on function public.nominate_film(uuid, text, numeric) to authenticated;

-- ── place_draft_bid(): clearer message while paused ────────────────────────────
create or replace function public.place_draft_bid(p_league_id uuid, p_draft_item_id uuid, p_amount numeric)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_session draft_sessions%rowtype;
  v_item draft_items%rowtype;
  v_league leagues%rowtype;
  v_remaining numeric;
begin
  if not public.is_league_member(p_league_id, auth.uid()) then
    raise exception 'Not a member of this league';
  end if;
  select * into v_session from draft_sessions where league_id = p_league_id for update;
  if found and v_session.status = 'paused' then
    raise exception 'The draft is paused';
  end if;
  if not found or v_session.status <> 'active' then
    raise exception 'Draft is not currently active';
  end if;
  select * into v_item from draft_items where id = p_draft_item_id and league_id = p_league_id;
  if not found or v_item.status <> 'active' then
    raise exception 'This item is not currently up for auction';
  end if;
  if now() >= v_item.ends_at then
    raise exception 'Bidding has closed for this item';
  end if;
  if v_item.current_high_bidder = auth.uid() then
    raise exception 'You already have the high bid';
  end if;
  select * into v_league from leagues where id = p_league_id;
  if p_amount is null or p_amount = 'NaN'::numeric then
    raise exception 'Enter a valid bid';
  end if;
  if v_item.current_high_bid is null then
    if p_amount < v_league.min_bid then
      raise exception 'Bid must be at least %', v_league.min_bid;
    end if;
  elsif p_amount <= v_item.current_high_bid then
    raise exception 'Bid must be higher than the current bid of %', v_item.current_high_bid;
  end if;
  if v_league.max_bid is not null and p_amount > v_league.max_bid then
    raise exception 'Bid cannot exceed %', v_league.max_bid;
  end if;
  v_remaining := public.draft_remaining_budget(p_league_id, auth.uid());
  if p_amount > v_remaining then
    raise exception 'This bid would exceed your remaining budget (% available)', v_remaining;
  end if;

  insert into draft_bids (draft_item_id, league_id, user_id, amount)
  values (p_draft_item_id, p_league_id, auth.uid(), p_amount);
  update draft_items
  set current_high_bid = p_amount,
      current_high_bidder = auth.uid(),
      ends_at = case
        when ends_at - now() < (v_session.soft_close_seconds || ' seconds')::interval
        then now() + (v_session.soft_close_seconds || ' seconds')::interval
        else ends_at
      end
  where id = p_draft_item_id;
end;
$$;
revoke all on function public.place_draft_bid(uuid, uuid, numeric) from public;
revoke execute on function public.place_draft_bid(uuid, uuid, numeric) from anon;
grant execute on function public.place_draft_bid(uuid, uuid, numeric) to authenticated;

-- ── resolve_draft_item(): advance via draft_advance_turn ──────────────────────
create or replace function public.resolve_draft_item(p_league_id uuid, p_draft_item_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_session draft_sessions%rowtype;
  v_item draft_items%rowtype;
  v_team_name text;
  v_final_remaining numeric;
  v_pick_id bigint;
begin
  if not public.is_league_member(p_league_id, auth.uid()) then
    raise exception 'Not a member of this league';
  end if;
  select * into v_session from draft_sessions where league_id = p_league_id for update;
  if not found or v_session.status <> 'active' then
    return;  -- paused or finished: nothing resolves
  end if;
  select * into v_item from draft_items where id = p_draft_item_id and league_id = p_league_id for update;
  if not found or v_item.status <> 'active' then
    return;
  end if;
  if now() < v_item.ends_at then
    raise exception 'This item''s timer has not expired yet';
  end if;

  if v_item.current_high_bidder is not null then
    select team_name into v_team_name from league_members
    where league_id = p_league_id and user_id = v_item.current_high_bidder;
    v_final_remaining := public.draft_remaining_budget(p_league_id, v_item.current_high_bidder);
    if v_final_remaining < v_item.current_high_bid then
      raise exception 'Budget invariant violated for user % in league % (remaining % < bid %) -- refusing to resolve this item',
        v_item.current_high_bidder, p_league_id, v_final_remaining, v_item.current_high_bid;
    end if;
    insert into league_picks (league_id, imdb_id, team_name, bid, source)
    values (p_league_id, v_item.imdb_id, v_team_name, v_item.current_high_bid, 'live_draft')
    returning id into v_pick_id;
    update draft_items set status = 'sold', resolved_at = now(), league_pick_id = v_pick_id where id = p_draft_item_id;
  else
    update draft_items set status = 'unsold', resolved_at = now() where id = p_draft_item_id;
  end if;

  perform public.draft_advance_turn(p_league_id);
end;
$$;
revoke all on function public.resolve_draft_item(uuid, uuid) from public;
revoke execute on function public.resolve_draft_item(uuid, uuid) from anon;
grant execute on function public.resolve_draft_item(uuid, uuid) to authenticated;

-- ── pass_turn(): advance via draft_advance_turn ────────────────────────────────
create or replace function public.pass_turn(p_league_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_session draft_sessions%rowtype;
  v_current_user uuid;
begin
  if not public.is_league_member(p_league_id, auth.uid()) then
    raise exception 'Not a member of this league';
  end if;
  select * into v_session from draft_sessions where league_id = p_league_id for update;
  if found and v_session.status = 'paused' then
    raise exception 'The draft is paused';
  end if;
  if not found or v_session.status <> 'active' then
    raise exception 'Draft is not currently active';
  end if;
  if exists (select 1 from draft_items where league_id = p_league_id and status = 'active') then
    raise exception 'Cannot pass while a film is being auctioned';
  end if;
  v_current_user := v_session.turn_order[v_session.current_turn_idx + 1];
  if auth.uid() is distinct from v_current_user
     and not public.is_league_admin(p_league_id, auth.uid())
     and not (v_session.nomination_ends_at is not null and now() >= v_session.nomination_ends_at)
  then
    raise exception 'Only the current player, a league admin, or an expired nomination timeout can pass this turn';
  end if;
  perform public.draft_advance_turn(p_league_id);
end;
$$;
revoke all on function public.pass_turn(uuid) from public;
revoke execute on function public.pass_turn(uuid) from anon;
grant execute on function public.pass_turn(uuid) to authenticated;

-- ── admin_pause_draft() / admin_resume_draft() ─────────────────────────────────
create or replace function public.admin_pause_draft(p_league_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_session draft_sessions%rowtype;
  v_item draft_items%rowtype;
begin
  if not public.is_league_admin(p_league_id, auth.uid()) then
    raise exception 'Only a league admin can pause the draft';
  end if;
  select * into v_session from draft_sessions where league_id = p_league_id for update;
  if not found or v_session.status <> 'active' then
    raise exception 'The draft is not running';
  end if;
  select * into v_item from draft_items where league_id = p_league_id and status = 'active';
  update draft_sessions
  set status = 'paused',
      paused_at = now(),
      paused_item_ms = case when v_item.id is not null
        then greatest(0, (extract(epoch from (v_item.ends_at - now())) * 1000)::int) end,
      paused_nom_ms = case when v_item.id is null and nomination_ends_at is not null
        then greatest(0, (extract(epoch from (nomination_ends_at - now())) * 1000)::int) end,
      updated_at = now()
  where league_id = p_league_id;
end;
$$;
revoke all on function public.admin_pause_draft(uuid) from public;
revoke execute on function public.admin_pause_draft(uuid) from anon;
grant execute on function public.admin_pause_draft(uuid) to authenticated;

create or replace function public.admin_resume_draft(p_league_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_session draft_sessions%rowtype;
  v_floor int;
begin
  if not public.is_league_admin(p_league_id, auth.uid()) then
    raise exception 'Only a league admin can resume the draft';
  end if;
  select * into v_session from draft_sessions where league_id = p_league_id for update;
  if not found or v_session.status <> 'paused' then
    raise exception 'The draft is not paused';
  end if;
  -- never come back with less than the soft-close window, so nobody loses a lot to the resume
  v_floor := v_session.soft_close_seconds * 1000;
  update draft_items
  set ends_at = now() + (greatest(coalesce(v_session.paused_item_ms, 0), v_floor) || ' milliseconds')::interval
  where league_id = p_league_id and status = 'active';
  update draft_sessions
  set status = 'active',
      nomination_ends_at = case
        when exists (select 1 from draft_items where league_id = p_league_id and status = 'active') then null
        else now() + (greatest(coalesce(paused_nom_ms, nomination_timeout_seconds * 1000), 10000) || ' milliseconds')::interval
      end,
      paused_at = null, paused_item_ms = null, paused_nom_ms = null,
      updated_at = now()
  where league_id = p_league_id;
end;
$$;
revoke all on function public.admin_resume_draft(uuid) from public;
revoke execute on function public.admin_resume_draft(uuid) from anon;
grant execute on function public.admin_resume_draft(uuid) to authenticated;

-- ── admin_undo_last_sale() ─────────────────────────────────────────────────────
-- Only between lots (nothing up for auction). Returns the film's title.
create or replace function public.admin_undo_last_sale(p_league_id uuid)
returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  v_session draft_sessions%rowtype;
  v_item draft_items%rowtype;
  v_pos int;
  v_title text;
begin
  if not public.is_league_admin(p_league_id, auth.uid()) then
    raise exception 'Only a league admin can undo a sale';
  end if;
  select * into v_session from draft_sessions where league_id = p_league_id for update;
  if not found or v_session.status not in ('active', 'paused') then
    raise exception 'The draft is not running';
  end if;
  if exists (select 1 from draft_items where league_id = p_league_id and status = 'active') then
    raise exception 'Finish or cancel the current lot first';
  end if;
  select * into v_item from draft_items
  where league_id = p_league_id and status = 'sold'
  order by resolved_at desc limit 1
  for update;
  if not found then
    raise exception 'Nothing has sold yet';
  end if;

  if v_item.league_pick_id is not null then
    delete from league_picks where id = v_item.league_pick_id;
  end if;
  update draft_items set status = 'undone', league_pick_id = null where id = v_item.id;

  -- the nominator gets their turn back
  v_pos := array_position(v_session.turn_order, v_item.nominated_by);
  update draft_sessions
  set current_turn_idx = coalesce(v_pos - 1, current_turn_idx),
      nomination_ends_at = case when status = 'active' then now() + (nomination_timeout_seconds || ' seconds')::interval end,
      paused_nom_ms = case when status = 'paused' then nomination_timeout_seconds * 1000 end,
      updated_at = now()
  where league_id = p_league_id;

  select title into v_title from universe_films where imdb_id = v_item.imdb_id;
  return v_title;
end;
$$;
revoke all on function public.admin_undo_last_sale(uuid) from public;
revoke execute on function public.admin_undo_last_sale(uuid) from anon;
grant execute on function public.admin_undo_last_sale(uuid) to authenticated;

-- ── admin_end_draft(): also from paused ───────────────────────────────────────
create or replace function public.admin_end_draft(p_league_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if not public.is_league_admin(p_league_id, auth.uid()) then
    raise exception 'Only a league admin can end the draft';
  end if;
  if exists (select 1 from draft_items where league_id = p_league_id and status = 'active') then
    raise exception 'Resolve or cancel the current item before ending the draft';
  end if;
  update draft_sessions
  set status = 'completed', completed_at = now(), nomination_ends_at = null,
      paused_at = null, paused_item_ms = null, paused_nom_ms = null, updated_at = now()
  where league_id = p_league_id;
  update leagues set draft_status = 'locked' where id = p_league_id;
end;
$$;
revoke all on function public.admin_end_draft(uuid) from public;
revoke execute on function public.admin_end_draft(uuid) from anon;
grant execute on function public.admin_end_draft(uuid) to authenticated;

-- ── draft_heartbeat(): "I'm in the room" ──────────────────────────────────────
-- Returns the server's clock so every client can line its countdowns up with the server's
-- (a phone whose clock runs a few seconds off would otherwise show the wrong time left).
drop function if exists public.draft_heartbeat(uuid);
create or replace function public.draft_heartbeat(p_league_id uuid)
returns timestamptz
language plpgsql
security definer
set search_path = public
as $$
begin
  if not public.is_league_member(p_league_id, auth.uid()) then
    raise exception 'Not a member of this league';
  end if;
  insert into draft_presence (league_id, user_id, last_seen) values (p_league_id, auth.uid(), now())
  on conflict (league_id, user_id) do update set last_seen = now();
  return now();
end;
$$;
revoke all on function public.draft_heartbeat(uuid) from public;
revoke execute on function public.draft_heartbeat(uuid) from anon;
grant execute on function public.draft_heartbeat(uuid) to authenticated;

-- ── check ─────────────────────────────────────────────────────────────────────
select 'nominate_film has opening bid' as check,
       exists (select 1 from pg_proc where proname = 'nominate_film' and pronargs = 3) as ok
union all select 'pause/resume/undo present',
       (select count(*) = 3 from pg_proc where proname in ('admin_pause_draft', 'admin_resume_draft', 'admin_undo_last_sale'))
union all select 'presence table',
       to_regclass('public.draft_presence') is not null
union all select 'draft_advance_turn hidden from users',
       not has_function_privilege('authenticated', 'public.draft_advance_turn(uuid)', 'execute');
