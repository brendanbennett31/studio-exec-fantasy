-- 073: take the three non-films out of the film universe (November 2026 audit). Re-runnable.
-- TMDb's theatrical listings let in an NFL game, an F1 race screening and a re-release:
--   "NFL Netflix Gameday: Thanksgiving Eve, Packers vs. Rams"
--   "F1® on Apple TV Live in IMAX: Italy Race"
--   "Avengers Endgame: Encore"
-- All three have no IMDb id, so nothing can reference them (every pick, bid, draft item and
-- weekend pick joins universe_films by imdb_id), but a league could still hold one by title,
-- so a row is only removed when no league picked it. Their "New film added" notifications go
-- too. UniverseFilmsScraper.gs now holds back titles without an IMDb id and skips obvious
-- events and re-releases, so they won't come back.

with junk as (
  select uf.id, uf.title
  from universe_films uf
  where uf.imdb_id is null
    and (uf.title ilike '%gameday%' or uf.title ilike '%live in imax%' or uf.title ilike '%: encore')
    and not exists (select 1 from league_picks lp where lp.title = uf.title)
), gone_notes as (
  delete from notifications n
  using junk j
  where n.type = 'new_film' and n.title = 'New film added: ' || j.title
  returning n.id
)
delete from universe_films uf
using junk j
where uf.id = j.id;

-- check: expect 0 rows (anything listed is still in the universe; a league picked it by title)
select uf.title, uf.release_date,
       (select count(*) from league_picks lp where lp.title = uf.title) as picked_by_title
from universe_films uf
where uf.imdb_id is null
  and (uf.title ilike '%gameday%' or uf.title ilike '%live in imax%' or uf.title ilike '%: encore');
