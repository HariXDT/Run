# Hit and Run

Snag / de-snagging photo report app (Flutter, Android).

## Build the APK with GitHub
1. Create a new GitHub repo and push this folder to the `main` branch.
2. Open the **Actions** tab -> **Build APK** (it runs on every push, or press *Run workflow*).
3. When it turns green, open the run and download the **HitAndRun-apk** artifact.
4. Unzip it, copy `app-release.apk` to your phone and install it (allow "install unknown apps").
   The build applies the branded Android launcher icon automatically.

## Use
- Home: create a report (the building icon sets your company name for the PDF header).
- Add snag: date, MEP/Civil, description, priority (optional), 2+ photos (tap a photo to draw on it).
- Later: open the snag again and fill the de-snagging photo, date and remark. Status changes to Closed.
- Top bar of a report: export Excel or PDF, then pick where to send/save it.
