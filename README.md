# GoForWilly's TTR3 Clone

A paint-splatter rhythm game for Android that plays along with your Spotify songs. Tap the paint drops as they hit the circles. New charts download automatically when you open the app.

Songs are charted on a computer with the companion **[TTR3 Clone Charter](https://github.com/goforwilly/ttr3-clone-charter)**, which publishes new charts straight to the app.

## Download

Get the latest APK from the [Releases page](../../releases/latest) (the `TTR3-Clone-v….apk` file under Assets).

## Install

1. Open the APK on your Android phone (Android 8 or newer).
2. If Android asks, allow your browser or file manager to **install unknown apps**, then tap **Install**.
3. If Play Protect warns about an unknown app, tap **More details > Install anyway**. The app isn't on the Play Store, which is why it warns.

## Before you play

- **Spotify Premium** is required, with the Spotify app installed on the same phone. The music has to play on that phone.
- **Send William the email address of your Spotify account.** The game runs in Spotify's developer mode, which only lets people he adds sign in, and Spotify only allows a few of them. Until you're added, Spotify sign-in will fail.
- When the game asks, allow the **audio permission**. It listens to the phone's own sound output to keep the notes in time with the song. Nothing is recorded or sent anywhere.

## Playing

- Sign in to Spotify on the song list, pick a song and a difficulty.
- The first time, the game asks for a name for the **Friends** high score board. Your best scores show up there for everyone who plays.

## Updating

Download the newer APK from Releases and install it over the old one. Your scores and settings stay.

## Database (Supabase)

The friends high score board and the cloud charts live in a [Supabase](https://supabase.com) project (a hosted Postgres database). The whole schema is in [`supabase/schema.sql`](supabase/schema.sql), the same file as in the [charter repo](https://github.com/goforwilly/ttr3-clone-charter/tree/main/supabase), with a longer guide in [`supabase/README.md`](supabase/README.md):

| Object | What it holds | Who can use it |
|---|---|---|
| `players` table | One row per phone: a random id, a secret the phone made up, and the player's name | Nobody directly (row level security on, all access revoked) |
| `scores` table | Each player's best score per song and difficulty (`EASY`, `MEDIUM`, `HARD`, `EXPERT`) | Nobody directly |
| `leaderboard` view | Names, songs, difficulties, scores, grades, accuracy. No ids or secrets | Anyone with the app (read only) |
| `submit_score(...)` function | Registers a phone on its first score, then only accepts scores from the same phone secret, and keeps only the best | Anyone with the app |
| `cloud_songs` table | One row per song: its id, its place in the list, and the song's chart data as JSON | Anyone with the app (read only) |
| `charter_secret` table | The SHA-256 hash of the charter's publish secret (never the secret itself) | Nobody directly |
| `publish_song(...)`, `sync_song_list(...)` functions | Add, update, reorder or remove songs | Only callers who know the publish secret (the charter) |

The app only ever uses the project's public **anon** key. Everything it can't be trusted with is locked behind row level security and the two secret checks above.

## Self-hosting: set up your own Supabase

The released APK has William's Supabase address and anon key built in, so it always talks to his database. To run the game against your own database, you need your own Supabase project **and your own build of the app** with your address and key in it.

1. **Create a project.** Sign up at [supabase.com](https://supabase.com), click **New project**, pick any name and region, and save the database password somewhere safe (you won't need it for these steps).
2. **Make a publish secret** for the charter, a long random string. For example, on Linux or macOS:
   ```bash
   openssl rand -hex 32
   ```
   Keep it private. The database only ever stores its SHA-256 hash.
3. **Create the tables.** In your project, open **SQL Editor > New query**, paste all of [`supabase/schema.sql`](supabase/schema.sql), replace `CHANGE-ME-publish-secret` (near the end) with your secret from step 2, and click **Run**. You should see "Success. No rows returned". It's safe to run again later. Don't save the file with your secret in it.
4. **Find your address and key.** Open **Project Settings > API** (or **Data API**) and copy the **Project URL** (`https://<your-project-ref>.supabase.co`) and the **anon / public** key. The anon key is meant to be public, since the app ships with it. Never put the **service_role** key in the app or in a repo.
5. **Build the app with them.** In the app's source, set `PROJECT_URL` and `ANON_KEY` in `Online.kt` to your values, then build and install it. (The app source isn't in this repo.)
6. **Point the charter at it.** In the charter ([ttr3-clone-charter](https://github.com/goforwilly/ttr3-clone-charter)), put your Project URL, anon key and the publish secret from step 2 in `~/.config/ttr3-charter/cloud.json` as `{"url": "...", "anonKey": "...", "publishSecret": "..."}` (see its README). Charts you publish then show up in your build of the app.

To check it worked, open **Table Editor** in Supabase: after you publish a song with the charter it appears in `cloud_songs`, and after someone finishes a song with a player name set, their best shows up in `scores`.
