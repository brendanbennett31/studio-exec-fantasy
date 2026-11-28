-- 071: every bid in the live draft adds 5 seconds to the clock. Re-runnable.
-- Before: a bid only touched the clock inside the last soft_close_seconds (reset to that many).
-- Now:    each bid pushes ends_at out by 5s, never past a full bid clock (timer_seconds from now),
--         and never below the soft-close window, so a last-second bid still gives everyone a
--         fair chance to answer. Everything else in place_draft_bid() is unchanged from 070.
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
      ends_at = greatest(
        least(ends_at + interval '5 seconds', now() + (v_session.timer_seconds || ' seconds')::interval),
        now() + (v_session.soft_close_seconds || ' seconds')::interval
      )
  where id = p_draft_item_id;
end;
$$;
revoke all on function public.place_draft_bid(uuid, uuid, numeric) from public;
revoke execute on function public.place_draft_bid(uuid, uuid, numeric) from anon;
grant execute on function public.place_draft_bid(uuid, uuid, numeric) to authenticated;

select 'bids add 5 seconds' as check,
       pg_get_functiondef('public.place_draft_bid(uuid, uuid, numeric)'::regprocedure) like '%ends_at + interval ''5 seconds''%' as ok;
