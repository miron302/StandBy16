# StandBy16

StandBy for iPhones on iOS 16. Plug in, lock, turn it sideways, and your phone becomes a bedside clock.
Made for iPhone X on iOS 16 with a rootless jailbreak (palera1n / Dopamine). **Version 1.6.2**

## Install
Install the `.deb` with Sileo or Filza, then respring. Open **Settings > StandBy16** to customize it.

## Using it
- Lock the phone, put it on a charger and turn it sideways. StandBy appears on its own.
- **Swipe left / right** to switch between Widgets and Clocks. **Swipe up / down** to change the clock style
  (Digital, Analog, Solar, Float, Float Color, World, Bold, Photos) or to scroll a widget stack.
- **Long-press** a widget stack to edit it. **Long-press** a clock to try a quick color.
- **Swipe up from the bottom edge** to leave StandBy.
- Night mode turns everything red (or your own color) in a dark room.
- **Always On** (Settings > StandBy16 > Display) keeps StandBy lit and dims it after 15 seconds; touch to brighten.
  To turn the screen off, swipe up from the bottom edge to leave StandBy, then press the side button.
- Now Playing, timers, alarms, notifications and calls take over the screen when they happen.
- A ringing alarm stays on screen until you press Snooze or Stop (or leave StandBy).
- Swipe a Now Playing screen away and it shrinks into a small circle at the top (artwork, progress, equalizer).
  Tap the circle to bring it back.

## Photos
Settings > StandBy16 > **Photos**: add your pictures and choose how often they fade to the next one. Tap to skip.

## Require Charging
On by default. Turn it off in **Experimental** to start StandBy without a charger.

## Cylinder
In **Experimental**, turn on **Use Cylinder effect** to switch clock faces with your Cylinder Reborn (1.2.0+) effect.

## Settings
- **Show Seconds:** adds seconds to the digital time (off by default).
The preview at the top shows the real clock faces. Tap a name to make it the one StandBy opens with.
- **Colors:** pick your own color for normal mode and for night mode.
- **Night Mode:** Automatic, Always, Never or Scheduled (pick the start and end times).
- **Show:** turn Now Playing, Timers, Notifications, Calls, Alarms and Smart Rotate on or off.
- **Advanced > Weather:** your city and coordinates for the weather widget and world clock.
- **Advanced > Preview:** see StandBy right now without plugging in, or open the Preview app.
- **Advanced > Trigger Methods:** only if StandBy won't start. Every change asks for confirmation first.

## If StandBy doesn't appear
1. Settings > StandBy16 > Advanced > **Preview StandBy**. If it shows, the UI is fine.
2. Advanced > Trigger Methods > **Test mode** shows it whenever the phone is locked.
3. Send the log at `/var/mobile/Library/Logs/StandBy16.log` (Filza > Share) when asking for help.

## Build from source
Needs [Theos](https://theos.dev). Run `make clean package` (rootless by default), then check the package with
`dpkg-deb -I packages/*.deb | grep Architecture` (should say `iphoneos-arm64`).
