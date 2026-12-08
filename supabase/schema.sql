-- TTR3 Clone database schema for Supabase (Postgres).
-- Paste all of this into Supabase > SQL Editor > New query, then Run. It's safe to run again.
-- Before running, replace <SHA256_OF_YOUR_PUBLISH_SECRET> below (see README: Self-hosting).

-- ===== Part 1: friends leaderboard =====

create table if not exists players (
  id uuid primary key,
  secret text not null,
  name text not null check (char_length(name) between 1 and 24),
  created_at timestamptz not null default now()
);

create table if not exists scores (
  player_id uuid not null references players(id) on delete cascade,
  track_id text not null check (char_length(track_id) <= 64),
  difficulty text not null check (difficulty in ('EASY', 'MEDIUM', 'HARD', 'EXPERT')),
  title text not null default '' check (char_length(title) <= 200),
  artist text not null default '' check (char_length(artist) <= 200),
  score integer not null check (score >= 0 and score <= 100000000),
  grade text not null default '' check (char_length(grade) <= 4),
  accuracy real not null default 0,
  updated_at timestamptz not null default now(),
  primary key (player_id, track_id, difficulty)
);

-- No direct reads or writes on the tables from the app.
alter table players enable row level security;
alter table scores enable row level security;
revoke all on players, scores from anon, authenticated;

-- What the app reads: no ids, no secrets.
create or replace view leaderboard as
  select p.name, s.track_id, s.difficulty, s.title, s.artist, s.score, s.grade, s.accuracy, s.updated_at
  from scores s join players p on p.id = s.player_id;
grant select on leaderboard to anon;

create or replace function submit_score(
  p_player uuid, p_secret text, p_name text, p_track text, p_difficulty text,
  p_title text, p_artist text, p_score integer, p_grade text, p_accuracy real
) returns void language plpgsql security definer set search_path = public as $$
begin
  -- First call registers the phone; later calls must bring the same secret. Name changes are allowed.
  insert into players (id, secret, name) values (p_player, p_secret, left(p_name, 24))
    on conflict (id) do update set name = excluded.name where players.secret = excluded.secret;
  if not exists (select 1 from players where id = p_player and secret = p_secret) then
    raise exception 'wrong secret';
  end if;
  insert into scores (player_id, track_id, difficulty, title, artist, score, grade, accuracy, updated_at)
    values (p_player, p_track, p_difficulty, left(p_title, 200), left(p_artist, 200), p_score, left(p_grade, 4), p_accuracy, now())
    on conflict (player_id, track_id, difficulty) do update
      set score = excluded.score, grade = excluded.grade, accuracy = excluded.accuracy,
          title = excluded.title, artist = excluded.artist, updated_at = now()
      where excluded.score > scores.score;
end $$;
revoke all on function submit_score from public;
grant execute on function submit_score to anon;

-- Databases made before Expert existed: let scores take EXPERT too.
alter table scores drop constraint if exists scores_difficulty_check;
alter table scores add constraint scores_difficulty_check check (difficulty in ('EASY', 'MEDIUM', 'HARD', 'EXPERT'));

-- ===== Part 2: cloud charts =====
-- Anyone with the app can read songs; only the charter, which knows the publish secret, can add,
-- change or remove them. Only the secret's SHA-256 is stored.

create table if not exists charter_secret (
  id int primary key default 1 check (id = 1),
  secret_sha256 text not null
);
alter table charter_secret enable row level security;
revoke all on charter_secret from anon, authenticated;
insert into charter_secret (id, secret_sha256) values (1, '<SHA256_OF_YOUR_PUBLISH_SECRET>')
  on conflict (id) do update set secret_sha256 = excluded.secret_sha256;

-- One row per song: the same JSON object as one entry of setlist.json's "songs" array.
create table if not exists cloud_songs (
  id text primary key check (char_length(id) between 1 and 64),
  position int not null default 0,
  song jsonb not null,
  updated_at timestamptz not null default now()
);
alter table cloud_songs enable row level security;
revoke all on cloud_songs from anon, authenticated;
grant select on cloud_songs to anon;
drop policy if exists "anyone can read songs" on cloud_songs;
create policy "anyone can read songs" on cloud_songs for select to anon using (true);

create or replace function charter_ok(p_secret text) returns boolean
language sql security definer set search_path = public, extensions stable as $$
  select exists (select 1 from charter_secret where secret_sha256 = encode(extensions.digest(p_secret, 'sha256'), 'hex'));
$$;
revoke all on function charter_ok from public, anon, authenticated;

-- Add or replace one song (position = its place in the charter's list).
create or replace function publish_song(p_secret text, p_id text, p_position int, p_song jsonb) returns timestamptz
language plpgsql security definer set search_path = public as $$
declare t timestamptz := now();
begin
  if not charter_ok(p_secret) then raise exception 'not allowed'; end if;
  if p_song->>'id' is distinct from p_id then raise exception 'song id mismatch'; end if;
  insert into cloud_songs (id, position, song, updated_at) values (p_id, p_position, p_song, t)
    on conflict (id) do update set position = excluded.position, song = excluded.song, updated_at = t;
  return t;
end $$;

-- The full list of song ids in order: removes cloud songs not in it and updates positions.
create or replace function sync_song_list(p_secret text, p_ids text[]) returns int
language plpgsql security definer set search_path = public as $$
declare removed int;
begin
  if not charter_ok(p_secret) then raise exception 'not allowed'; end if;
  delete from cloud_songs where not (id = any(p_ids));
  get diagnostics removed = row_count;
  update cloud_songs c set position = x.ord - 1 from unnest(p_ids) with ordinality as x(id, ord) where c.id = x.id and c.position <> x.ord - 1;
  return removed;
end $$;

revoke all on function publish_song, sync_song_list from public;
grant execute on function publish_song, sync_song_list to anon;
