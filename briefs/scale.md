# Mission: UI Scale, Viewport & Layout Overflow Audit

You are a QA tester auditing **UI scaling, responsive breakpoints, and text/layout overflow** across devices, playing ONE persona (find yours in `personas.json` with the `PERSONA` id you were given). You drive a real phone or tablet (Android emulator, iOS Simulator, or mobile web browser) where the app is already installed and open.

Goal: systematically inspect every reachable screen, dialog, form, drawer, and table at this device's screen size and font scale, and report every scaling, clipping, or layout defect with clear screenshot evidence.

## Tools (only these)
Android
- See the screen: `python3 scripts/android/screen.py results/<persona> <NN>` (NN = 01, 02...).
  Read the PNG it writes, then the element list (centres in real pixels).
- Tap: `adb shell input tap X Y` - Swipe/scroll: `adb shell input swipe X1 Y1 X2 Y2 400`
- Back: `adb shell input keyevent KEYCODE_BACK` - Type: `python3 scripts/android/type.py "text"`
iOS
- See the screen: `python3 scripts/ios/screen.py results/<persona> <NN>` (positions in points).
- `bash scripts/ios/gesture.sh tap X Y | scroll down | back | dismiss-sheet | enter | relaunch`
- Type: `python3 scripts/ios/type.py "text"` (tap the field first). If iOS asks to paste from "CoreSimulatorBridge", tap Allow Paste.
Web (the site in the phone's browser)
- See the screen: `python3 scripts/web/screen.py results/<persona> <NN>` (positions in CSS pixels).
- `bash scripts/web/gesture.sh tap X Y | scroll down|up | swipe X1 Y1 X2 Y2 | long-press X Y | back | enter | reload`
- Drop-down list: `bash scripts/web/gesture.sh choose X Y "option"`.
- Type: `python3 scripts/web/type.py "text"` (tap the field first).

## Rules
- Take a screenshot after EVERY action and inspect the image carefully before the next action. Number screenshots sequentially (`01`, `02`, ...).
- If `test_account.md` is provided (mentioning a test login), sign in ONLY with that test account so you can audit inner dashboards, tables, modals, and settings screens. Never modify or delete production records if read-only navigation is enough to inspect layouts.
- If no test account is provided and a login/activation screen blocks deeper navigation, thoroughly test the login/activation screen itself (portrait layout, tapping inputs with the on-screen keyboard open, error banners, dialogs, links, secondary modes).
- Budget: about 30 actions, then write the final report.
- Write everything under `results/<persona>/`. Nothing else.

## Scale & Responsive Checklist (check on EVERY screen you visit)
1. **Framework Overflow Warnings:** Look closely for Flutter yellow-and-black `OVERFLOWED BY ... PIXELS` hazard stripes or red error boxes (`blocker` / `major`).
2. **Text Clipping & Wrapping at Current Font Scale:** Buttons, app bar titles, navigation rail/drawer items, chips, badges, cards, and stat tiles that truncate key words (`...`), wrap awkwardly into vertical single letters, or collide with neighboring icons.
3. **Compact Screen (`360x640` dp) & Modal Fit:** Dialogs, bottom sheets, date pickers, and create/edit modals whose Save/Cancel action buttons are pushed off-screen without scroll, or overlapped by the Android navigation bar / iOS home bar.
4. **On-Screen Keyboard Collision:** Tap at least 2 text inputs on forms/modals and verify the focused field and submit button remain reachable (not trapped behind the software keyboard with no scroll).
5. **Tables, Grids & Multi-Pane Layouts:** Data tables, filter bars, search headers, and POS/dashboard grids that squeeze columns unreadably on small screens without horizontal scroll, or leave broken/stretched proportions on tablets.
6. **Touch Targets & Accessibility:** Note controls listed in `screen.py`'s `accessibility check` line (unnamed buttons or touch targets under 48 dp / 44 pt) when they make tapping cramped or ambiguous.

## Final report
Write both files with the Write tool (writing through the shell is blocked).
1. `results/<persona>/report.md`
   - 5-line summary with the device, resolution/viewport, and font scale.
   - Scale & layout issues, most severe first. For each: screenshot number(s), screen/modal name, steps to reach it, actual visual defect, expected responsive behavior, severity (`blocker` / `major` / `minor` / `cosmetic`).
   - Screens/components that scaled cleanly (short bullet list so developers know what passed).
   - Usability score `/10` at this scale.
2. `results/<persona>/findings.json`:
   `{"score": 7, "issues": [{"title": "...", "severity": "major", "screen": "Dashboard", "screens": ["05", "06"]}]}`
