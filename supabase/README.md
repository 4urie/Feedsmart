# FeedSmart Supabase Setup

1. Open your Supabase project, then go to SQL Editor.
2. Run `schema.sql` to create/update the FeedSmart tables, auth profiles, role policies, and user-management RPCs.
3. Optional: run `seed.sql` only if you want demo farm records (cages/pigs).
4. Get your Project URL and anon public key from Project Settings > API.
5. Create a `.env` file in the project root:

```env
SUPABASE_URL=https://your-project-ref.supabase.co
SUPABASE_ANON_KEY=your-anon-public-key
```

6. Run the app:

```powershell
flutter run
```

You can also pass the values without a `.env` file:

```powershell
flutter run `
  --dart-define=SUPABASE_URL=https://your-project-ref.supabase.co `
  --dart-define=SUPABASE_ANON_KEY=your-anon-public-key
```

If those values are not provided, FeedSmart still starts with local mock data.

When Supabase is configured, use the Register screen to create either an Admin
or Caretaker account. The app stores the role in `public.profiles` and uses
Supabase Auth for sign in.

Admin user management RPCs included in `schema.sql`:

- `public.admin_create_caretaker(p_username text, p_password text)`:
  creates a caretaker auth user + profile row.
- `public.admin_update_account(p_user_id uuid, p_username text, p_role user_role, p_is_active boolean, p_password text)`:
  edits username, role, active/deactivated state, and optionally password.
- `public.admin_disable_account(p_user_id uuid)`:
  disables a non-admin profile and bans auth sign-in.

The `profiles` table includes `is_active` for disabled-account state. The
`role_permissions` table stores admin-managed permission toggles for each role.

Tables created:

- `profiles`
- `role_permissions`
- `cages`
- `pigs`
- `feeding_schedules`
- `feeding_logs`
- `feed_commands`
- `sensor_readings`
- `alerts`
- `power_statuses`
- `daily_consumption`
