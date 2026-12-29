#!/bin/bash
# Screenshot tour for review: every screen and interaction state, numbered in review order.
# Usage: scripts/screenshot-tour.sh <a|b|store|new> <path/to/LittleMenace.app> <out-dir>
# Part a and part b run on separate CI machines in parallel.
# Part store takes full-size 6.9" App Store screenshots with a clean status bar.
# Part new shoots the newest screens for review.
set -euo pipefail
PART=$1 APP=$2 OUT=$3
BID=com.belevate.littlemenace
mkdir -p "$OUT"

udid() { xcrun simctl list devices available | grep -F "$1 (" | head -1 | sed -E 's/.*\(([0-9A-F-]{36})\).*/\1/'; }
boot() { xcrun simctl boot "$1" || true; xcrun simctl bootstatus "$1" -b >/dev/null; xcrun simctl install "$1" "$APP"; }
shot() { # udid name [launch args...]; every shot starts from a fresh gremlin
  local U=$1 N=$2; shift 2
  xcrun simctl launch --terminate-running-process "$U" $BID -LMReset YES "$@" >/dev/null
  sleep 6 # Intel simulators relaunch slowly, longest after a language change
  xcrun simctl io "$U" screenshot "$OUT/$N.png" >/dev/null 2>&1
}

PM=$(udid "iPhone 16 Pro Max")
# Runner images differ: fall back to the newest Pro Max available.
[ -n "$PM" ] || PM=$(xcrun simctl list devices available | grep -E "iPhone [0-9]+ Pro Max \(" | tail -1 | sed -E 's/.*\(([0-9A-F-]{36})\).*/\1/')
boot "$PM"
if [ "$PART" = store ]; then
  xcrun simctl status_bar "$PM" override --time 9:41 --dataNetwork wifi --wifiBars 3 \
    --cellularMode active --cellularBars 4 --batteryState charged --batteryLevel 100
  shot "$PM" 01-petting -LMScreen touch
  shot "$PM" 02-home -LMScreen home
  shot "$PM" 03-feeding -LMScreen feed
  shot "$PM" 04-snack-toss -LMScreen snackToss
  shot "$PM" 05-round-won -LMScreen snackToss -LMResult win
  shot "$PM" 06-mischief -LMScreen mischief
  shot "$PM" 07-wardrobe -LMScreen wardrobe
  shot "$PM" 08-stamps -LMScreen stamps
  shot "$PM" 09-poked -LMScreen annoyed -LMLoss 1
  shot "$PM" 10-points -LMScreen points
  shot "$PM" 11-share -LMScreen share
  # Slide 06 refresh candidates: the wardrobe with the Fur tab and a Midnight Snack look.
  shot "$PM" 07b-wardrobe-fur -LMScreen wardrobe -LMPreview plum -LMPrice '$3.99'
  shot "$PM" 07c-wardrobe-look -LMScreen wardrobe -LMOwned YES -LMTheme galaxy -LMHat starclip -LMNeck glowstick -LMFur plum
  # In-app purchase review screenshots (App Store Connect › Midnight Snack › Review Information).
  shot "$PM" 12-iap-collection -LMScreen collection -LMPrice '$3.99'
  shot "$PM" 13-iap-collection-buy -LMScreen collection -LMPage 2 -LMPrice '$3.99'
  shot "$PM" 14-iap-wardrobe-preview -LMScreen wardrobe -LMPreview nightcap -LMPrice '$3.99'
  # 1.0.1 screens, also the source art for the product page header and search results assets.
  shot "$PM" 15-furious -LMScreen furious
  shot "$PM" 16-puke -LMScreen puke
  shot "$PM" 17-spite -LMScreen spite
  shot "$PM" 18-copycat -LMScreen copycat -LMFreeze YES
  shot "$PM" 19-stamps -LMScreen stamps -LMPage 4
  shot "$PM" 20-sneeze -LMScreen idleAct -LMAct sneeze
elif [ "$PART" = new ]; then
  # Owner review: every screen four times, as option A, B, C and D (-LMVariant, DEBUG only).
  abcd() { # screen-id shot-name [launch args...]
    local S=$1 N=$2; shift 2
    for V in A B C D; do shot "$PM" "v-$N-$V" -LMVariant "$S$V" "$@"; done
  }
  # Overlap check: the busiest home screens (score row, temper gauge, mischief chip, bubble, puddle),
  # in English and German, on the biggest and smallest phones, at normal and the largest allowed text.
  busy() { # udid prefix [launch args...]
    local U=$1 P=$2; shift 2
    shot "$U" "$P-1-mischief-angry" -LMScreen mischief -LMDebt 24 -LMLoss 3 -LMTemper 45 -LMLine "gentle. or not at all." "$@"
    shot "$U" "$P-2-mischief-mess" -LMScreen mischief -LMMess YES -LMTemper 80 -LMLine "my alibi is adorable." "$@"
    shot "$U" "$P-3-angry-line" -LMScreen annoyed -LMDelta 12 -LMTemper 45 "$@"
    shot "$U" "$P-4-furious" -LMScreen furious -LMDebt 24 "$@"
    shot "$U" "$P-5-play-picker" -LMScreen playPicker -LMMess YES -LMTemper 45 -LMLine "pick one. quickly." "$@"
    shot "$U" "$P-6-name-prompt" -LMScreen namePrompt -LMTemper 45 -LMLine "who are you again?" "$@"
    shot "$U" "$P-7-snack-toss" -LMScreen snackToss "$@"
    shot "$U" "$P-8-sock-tug" -LMScreen sockTug -LMFreeze YES "$@"
  }
  for U in "$PM" SE; do
    if [ "$U" = SE ]; then
      xcrun simctl shutdown "$PM"
      U=$(udid "iPhone SE (3rd generation)"); [ -n "$U" ] || break
      boot "$U"; N=se
    else N=pm; fi
    xcrun simctl ui "$U" content_size large
    busy "$U" "$N-en"
    busy "$U" "$N-de" -AppleLanguages "(de)" -AppleLocale de
    xcrun simctl ui "$U" content_size extra-extra-extra-large
    busy "$U" "$N-xxxl"
  done
elif [ "$PART" = a ]; then
  shot "$PM" 01-home -LMScreen home
  shot "$PM" 02-name-prompt -LMScreen namePrompt
  shot "$PM" 03-touch -LMScreen touch
  shot "$PM" 04-feed -LMScreen feed
  shot "$PM" 05-refuse-food -LMScreen refuse
  shot "$PM" 06-dialogue -LMScreen dialogue
  shot "$PM" 07-play-picker -LMScreen playPicker
  shot "$PM" 08-snack-toss -LMScreen snackToss
  shot "$PM" 09-sock-tug -LMScreen sockTug -LMFreeze YES
  shot "$PM" 10-cushion-hunt -LMScreen cushionHunt
  shot "$PM" 11-result-win -LMScreen snackToss -LMResult win
  shot "$PM" 12-result-lose -LMScreen sockTug -LMFreeze YES -LMResult lose
  shot "$PM" 13-mischief -LMScreen mischief
else
  shot "$PM" 14-mischief-choice -LMScreen mischiefSheet
  shot "$PM" 15-asleep -LMScreen asleep
  shot "$PM" 16-grumpy-wake -LMScreen grumpy
  shot "$PM" 17-reminder-offer -LMScreen reminderOffer
  shot "$PM" 18-wardrobe-hats -LMScreen wardrobe
  shot "$PM" 19-wardrobe-neck -LMScreen wardrobe -LMSlot neck
  shot "$PM" 20-wardrobe-backgrounds -LMScreen wardrobe -LMSlot theme
  shot "$PM" 21-wardrobe-socks -LMScreen wardrobe -LMSlot sock
  shot "$PM" 22-wardrobe-preview-paid -LMScreen wardrobe -LMPreview nightcap
  shot "$PM" 23-midnight-snack -LMScreen collection
  shot "$PM" 24-stamps -LMScreen stamps
  shot "$PM" 25-share -LMScreen share
  shot "$PM" 26-settings -LMScreen settings
  shot "$PM" 27-settings-reminders -LMScreen reminders
  xcrun simctl ui "$PM" appearance dark
  shot "$PM" 28-dark-grape -LMScreen touch -LMTheme grape -LMHat leaf
  shot "$PM" 29-dark-settings -LMScreen settings
  xcrun simctl shutdown "$PM"
  SE=$(udid "iPhone SE (3rd generation)")
  if [ -n "$SE" ]; then
    boot "$SE"
    shot "$SE" 30-se-home -LMScreen home
    xcrun simctl ui "$SE" content_size accessibility-extra-extra-extra-large
    shot "$SE" 31-se-home-largest-text -LMScreen home
    shot "$SE" 32-se-stamps-largest-text -LMScreen stamps
  fi
fi

# JPEGs for the repo: full size for the store, small for review.
for f in "$OUT"/*.png; do
  if [ "$PART" = store ]; then
    sips -s format jpeg -s formatOptions 90 "$f" --out "${f%.png}.jpg" >/dev/null && rm "$f"
  else
    sips -s format jpeg -s formatOptions 70 --resampleWidth 430 "$f" --out "${f%.png}.jpg" >/dev/null && rm "$f"
  fi
done
ls "$OUT"
