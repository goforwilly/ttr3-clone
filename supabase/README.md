# Setting up the database (Supabase)

The TTR3 Clone uses one free Supabase project for two things:

- **Cloud charts:** the charter publishes each song's chart to the `cloud_songs` table, and the app
  downloads them on its own (no cable needed).
- **Friends leaderboard:** the app posts scores through `submit_score()`, and everyone can read the
  `leaderboard` view.

The charter works without any of this: with no cloud settings file, it only sends charts to the phone over adb.

## 1. Create the project

1. Sign up at https://supabase.com and click **New project**. Pick any name, a database password
   (you won't need it here) and a region near you. The free plan is enough.
2. Wait a minute for it to start.

## 2. Pick a publish secret

The charter proves it's allowed to change the song list with a secret only you know. Make a long random
one, for example:

```
openssl rand -hex 32
```

Keep it somewhere safe. The database stores only its SHA-256, never the secret itself.

## 3. Create the tables and functions

1. In Supabase, open **SQL Editor > New query**.
2. Paste in all of [`schema.sql`](schema.sql).
3. Replace `CHANGE-ME-publish-secret` (near the end) with your secret from step 2.
4. Click **Run**. You should see "Success. No rows returned".

This creates:

| Object | What it's for | Who can use it |
|---|---|---|
| `cloud_songs` table | One row per song: `id` (Spotify track ID), `position`, `song` (the same JSON as one entry of `setlist.json`), `updated_at` | Anyone can read; nobody can write directly |
| `charter_secret` table | The SHA-256 of your publish secret | Nobody (only the functions below read it) |
| `publish_song(p_secret, p_id, p_position, p_song)` | Adds or replaces one song | Callers with the right secret |
| `sync_song_list(p_secret, p_ids)` | Removes songs not in the list and fixes their order | Callers with the right secret |
| `players`, `scores` tables | Leaderboard data (each phone has a random id and secret) | Nobody directly |
| `submit_score(...)` | Saves a player's best score per song and difficulty | Anyone; each phone's secret is checked |
| `leaderboard` view | Names and scores only, no ids or secrets | Anyone can read |

Row level security is on for every table, so the public (anon) key can only do what's in the last column.

To change the secret later, run just the `insert into charter_secret ...` statement again with the new one.

## 4. Point the charter at it

In Supabase, open **Project Settings > API** and copy the **Project URL** and the **anon public** key.
Then create `~/.config/ttr3-charter/cloud.json` on the computer that runs the charter:

```json
{
  "url": "https://YOUR-PROJECT-REF.supabase.co",
  "anonKey": "YOUR-ANON-PUBLIC-KEY",
  "publishSecret": "YOUR-PUBLISH-SECRET"
}
```

Keep this file private (`chmod 600 ~/.config/ttr3-charter/cloud.json`) and never commit it. Restart
the charter. After the next song it charts (or **Sync now**), the log shows "☁ Uploaded: ...".

## 5. Point the app at it

The app needs the same Project URL and anon key. They go in `PROJECT_URL` and the anon key constant in
`app/src/main/java/com/lanefall/game/Online.kt` in [ttr3-clone](https://github.com/goforwilly/ttr3-clone).
The anon key is safe to ship in the app: it can only read songs and the leaderboard, and submit scores.
The publish secret must never go in the app.

## Checking it worked

In Supabase, **Table Editor > cloud_songs** should list your songs after the charter syncs. If the charter
says "not allowed (check the publish secret)", the secret in `cloud.json` doesn't match the one you put in
`schema.sql`: run the `charter_secret` insert again with the right one.
