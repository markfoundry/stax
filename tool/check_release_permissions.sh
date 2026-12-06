#!/usr/bin/env bash
# check_release_permissions.sh <apk> [--sms]
#
# Reads the built APK (the merged manifest, after every library has added
# its own entries) and fails when it is not what Stax promises:
#   default: no SMS permission, no SMS receiver, no INTERNET, and the bill
#            reminder receivers and boot permission are present.
#   --sms:   the build made with --dart-define=STAX_SMS_CAPTURE=true must
#            declare RECEIVE_SMS, READ_SMS and the SMS receiver (and still
#            no INTERNET).
# Needs aapt2 from the Android SDK build-tools (ANDROID_HOME or
# ANDROID_SDK_ROOT, or the default SDK folder).
set -euo pipefail

apk="${1:?usage: check_release_permissions.sh <apk> [--sms]}"
mode="${2:-}"
[ -f "$apk" ] || { echo "no such APK: $apk" >&2; exit 2; }

sdk="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Library/Android/sdk}}"
aapt2="$(ls "$sdk"/build-tools/*/aapt2 2>/dev/null | sort -V | tail -1 || true)"
[ -x "$aapt2" ] || { echo "aapt2 not found under $sdk/build-tools" >&2; exit 2; }

permissions="$("$aapt2" dump permissions "$apk")"
manifest="$("$aapt2" dump xmltree --file AndroidManifest.xml "$apk")"
echo "$permissions"

fail=0
problem() { echo "FAIL: $1" >&2; fail=1; }
has_permission() { grep -q "uses-permission: name='$1'" <<<"$permissions"; }
has_text() { grep -q "$1" <<<"$manifest"; }

has_permission android.permission.INTERNET && problem "INTERNET is declared"

for needed in android.permission.RECEIVE_BOOT_COMPLETED android.permission.POST_NOTIFICATIONS; do
  has_permission "$needed" || problem "$needed is missing (bill reminders)"
done
for receiver in ScheduledNotificationReceiver ScheduledNotificationBootReceiver; do
  has_text "com.dexterous.flutterlocalnotifications.$receiver" ||
    problem "receiver $receiver is missing (bill reminders)"
done

sms_permissions="$(grep -i "uses-permission: name='[^']*SMS[^']*'" <<<"$permissions" || true)"
if [ "$mode" = "--sms" ]; then
  for needed in android.permission.RECEIVE_SMS android.permission.READ_SMS; do
    has_permission "$needed" || problem "$needed is missing from the SMS build"
  done
  has_text "in.stax.stax.sms.SmsCaptureReceiver" ||
    problem "SmsCaptureReceiver is missing from the SMS build"
else
  [ -z "$sms_permissions" ] || problem "SMS permission declared: $sms_permissions"
  has_text "android.provider.Telephony.SMS_RECEIVED" &&
    problem "a receiver listens for SMS_RECEIVED"
  has_text "SmsCaptureReceiver" && problem "SmsCaptureReceiver is declared"
fi

if [ "$fail" -ne 0 ]; then
  echo "The release manifest is not what Stax promises. See docs/play/data-safety.md." >&2
  exit 1
fi
echo "OK: ${mode:-default} release manifest is as promised."
