# Market Masters · Classroom Edition

Market Masters is a dark, responsive classroom strategy simulation. It uses Supabase for Google sign-in, shared rooms, and game data. The project URL and public publishable key are saved in `config.js`; players never enter these settings.

## Sign-in and roles

Google sign-in opens the Google account chooser. After signing in, players choose **Faculty** or **Student**. Students join with a room code. Faculty enter a private six-digit PIN before creating a room. The PIN is checked in the database, stored only as a bcrypt hash, and protected by a five-failure/15-minute per-account limit.

Only the allowlisted owner account gets the admin dashboard and recent classroom list. Admins can see all rooms, participation, published round reports, and rename rooms. The admin account is configured in `supabase/admin-portal-migration.sql`.

## Supabase setup

For an existing pilot database:

1. Apply `supabase/faculty-access-migration.sql` if the faculty PIN migration has not already been applied.
2. Open `supabase/admin-portal-migration.sql`. Replace `your-google-email@example.com` with the owner's Google sign-in email, then run it in Supabase SQL Editor.
3. Set or rotate the faculty PIN using this SQL, replacing the placeholder with the chosen six digits. Keep the PIN private and share it only with instructors.

```sql
insert into mm_private.faculty_settings(singleton, faculty_code_hash)
values (true, extensions.crypt('REPLACE_WITH_YOUR_SIX_DIGIT_PIN', extensions.gen_salt('bf', 12)))
on conflict (singleton) do update
set faculty_code_hash = excluded.faculty_code_hash;
```

Never commit the real faculty PIN, a Supabase secret/service-role key, or the Google OAuth client secret. The Google OAuth secret stays in Supabase.

## Publish the app

The GitHub repository is `shreyasnairv/market-masters-pilot`. Vercel uses the inner `market-masters-pilot` folder as its project root.

1. Upload the updated `index.html` and `README.md` into that inner folder. Keep the existing `config.js` in place.
2. Upload the updated SQL files into its `supabase` folder.
3. Commit to `main` and wait for Vercel's deployment to show **Ready**.
4. Open `https://market-masters-pilot.vercel.app`, sign out, and sign in with the intended Google account.
5. Sign in as the owner to see the admin portal. Other accounts can choose Faculty to create a PIN-protected room or Student to join with a room code.

## Simulation notes

- Only faculty can submit the team's decisions, choose market events, and run rounds.
- The database checks decisions and enforces a ₹50 lakh budget; each room can have one result per round.
- The pilot supports one shared team per room.
- The six-digit PIN is intended as a classroom gate, not as a high-security credential. Share it privately with instructors and rotate it if exposed.
