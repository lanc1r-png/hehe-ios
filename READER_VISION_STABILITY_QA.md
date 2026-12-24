# Reader Vision stability 2

- Magnifier: drag down and up across full page without changing sides mid-gesture. Check original image arrival during drag, very tall pages, landscape, memory warning.
- Smart Bubble: tap different lines in the same balloon, including Russian and stylized text; the selected original crop is enlarged while page remains visible. Tap another visible balloon, close overlay, verify reader page and position unchanged. Closed light balloons are detected by local flood fill; open/dark or heavily textured balloons may fall back to text boxes or local crop. No OCR string/translation.
- Panels: test narrow/dark gutters and slanted rectilinear frames. Prototype run on supplied screenshots found four main regions, not all nested frames; rectangular crop may include small adjacent slivers. Confirm Swift behavior and RTL/LTR, manual corrections, full-page spreads and tall strips.
- Widget: configure identical registered `YUME_APP_GROUP` for app and extension, including provisioning profiles. After signing, run `bash scripts/check-widget-signature.sh signed.ipa` on Mac. Unsigned CI artifact cannot demonstrate actual entitlements. In app enable data and refresh; verify read-back status, then widgets on device. Keep titles private on lock screen unless user opts in. If group missing, inspect signing configuration; no reinstall/delete required for diagnosis.
- Regression: offline downloads, original image pipeline, pager, reader settings switches, page navigator.
- Local environment: no Swift/Xcode. Tests will be executed by CI; no claim of device verification.
