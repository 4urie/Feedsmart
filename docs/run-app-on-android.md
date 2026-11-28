# Run FeedSmart on an Android phone with live sign-in

## Connect your phone

1. Enable **Developer options** and **USB debugging** on your Android phone.
2. Connect it to your PC with a USB data cable. Unlock the phone and tap **Allow** if it asks to authorize USB debugging.
3. Open PowerShell and check that Flutter can see your phone.

```powershell
Set-Location 'D:\StudioProjects\FeedSmart'
flutter devices
```

## Configure Supabase

Use the `.env` file in the FeedSmart project root. If it is missing, run `Copy-Item .env.example .env` and replace the placeholders with the values from the Supabase project where your FeedSmart account is registered.

```dotenv
SUPABASE_URL=https://your-project-ref.supabase.co
SUPABASE_ANON_KEY=your-anon-public-key
```

Use the project's public anon key and keep `.env` local. Enter your account email and password on the app's login screen.

## Build and run

```powershell
flutter pub get
flutter run -d YOUR_DEVICE_ID --dart-define-from-file=.env
```

Replace `YOUR_DEVICE_ID` with the ID next to your Android phone in `flutter devices`. The flag passes your Supabase configuration into the build.

On the login screen, look for **Supabase accounts**. With your phone online, sign in using your registered FeedSmart email and password.

## Troubleshooting

- **Demo credentials appears.** Stop the current run with `Ctrl+C`. From the project root, check that `.env` contains both settings with the actual project values, then rerun the full command. Configuration changes require a rebuild.
- **Supabase accounts appears, but sign-in fails.** Check the exact error on screen. Confirm the phone has internet and the account belongs to the Supabase project configured in `.env`. If the app asks you to verify your email, finish verification before signing in.
- **Flutter cannot see the phone.** Check the USB data cable and the debugging authorization prompt, then rerun `flutter devices`.
