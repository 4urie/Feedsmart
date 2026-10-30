# FeedSmart artwork

`image/FeedSmart Swine Farm Asset Sheet.png` is the supplied original artwork.
Keep this file intact: the application uses it as a shared image atlas rather
than storing duplicate crops. Flutter caches the image across widgets.

`lib/shared/widgets/farm_art.dart` defines named logo, illustration, and icon
regions in the original 1536 × 1024 coordinate system. `FarmArt` clips out the
sheet captions and fits each region into a rounded white tile, including in
dark mode. Use `semanticLabel` for standalone logos; artwork beside existing
labels is decorative. Do not use illustration text or fill levels as readings.

- Logos: login, registration, splash, and dashboard.
- Pig and cage illustrations: profile/list cards and cage assignments.
- Feeder and water container: sensor details and shared water cards.
- Temperature monitor: explicitly labeled illustration above actual readings.
- Category icons: sensor hub, dashboard KPIs, More menu, and WiFi setup.

Some illustrations touch in the source sheet. For independently transparent
artwork or a launcher icon, supply separate exports; this atlas is in-app art.
When replacing the sheet, preserve its dimensions and layout or update the
named regions and run `flutter test test/farm_art_test.dart`.
