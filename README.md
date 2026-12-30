# Realsky

**A live sky for your Mac desktop.** The sun moves with your real location, date and time. Dawn, golden hour, sunset and blue hour come in their own colours. At night you get real stars, the Moon in its current phase, the planets and the Milky Way. Free and open source, with no account, no ads and no analytics.

[Türkçe](README.tr.md) · [Download](../../releases/latest)

![30-second tour: a day of sky, stars, the menu bar panel, horizons and weather](docs/tour.webp)

*[Download the tour in full quality](../../releases/latest/download/realsky-tour.mp4) (MP4, 9 MB)*

Realsky used to be called *Gökyüzü* ("sky" in Turkish). The settings of the old app carry over: quit it, delete it and put Realsky in its place. If it opened at login, switch that on again.

<p align="center">
  <img src="docs/gun-batimi.jpg" width="49%" alt="Sunset"> <img src="docs/gece.jpg" width="49%" alt="Night sky with stars">
  <img src="docs/safak-deniz.jpg" width="49%" alt="Dawn over the sea"> <img src="docs/sehir-gece.jpg" width="49%" alt="City skyline at night">
</p>

## What it does

- **Shows the real sky.** Sun, Moon with phase and earthshine, Mercury, Venus, Mars, Jupiter, Saturn, more than 5,000 stars, constellation lines and the Milky Way. Positions were checked against NASA JPL Horizons data.
- **Brings in the weather, if you want.** Clouds, rain, snow and fog from current conditions at your location.
- **Lets you move through time.** Drag the sun along its curve in the menu bar panel, play the whole day in a minute, or jump to another date, a solstice or an equinox.
- **Lists what is coming up.** New and full moons, meteor showers, solstices and equinoxes, all calculated on your Mac. Click one to preview that sky.
- **Fits your taste.** Four themes, five horizons (none, hills, mountains, sea, city), ready-made looks, and controls for daytime depth, star brightness and night dimming.
- **Adds quiet sound, if you want.** Wind, crickets, waves and rain, generated in the app.
- **Handles several displays.** One continuous panorama, or each display on its own.
- **Saves a picture.** Export the current sky as a PNG.
- **Goes easy on the battery.** By day it draws only when the sky changes. It stops while the display sleeps, the session is locked or the desktop is fully covered.

The app is in English and Turkish.

## Install

Requires macOS 14 or later. Runs on Apple Silicon and Intel.

1. Download `Realsky-….zip` from [Releases](../../releases/latest), open it and drag **Realsky** to **Applications**.
2. Open the app. macOS will refuse the first time, because the app is not registered with Apple's paid developer program. Click **Done**.
3. Go to **System Settings › Privacy & Security**, find Realsky near the bottom and click **Open Anyway**. On macOS 14, right-click the app and choose **Open** instead.
4. A sun or moon appears in the menu bar. Click it to open the panel.

Each release page lists the SHA-256 of the zip. If you would rather not run a downloaded build, [build it yourself](#build-from-source).

## Privacy

- Astronomy is calculated on your Mac, and settings stay there.
- **Location** is optional. The default is Istanbul; you can search for a city or allow automatic location. It is stored on your Mac, rounded to about 1 km. To find place names, Apple's map service receives your coordinates (automatic location) or the name you typed (search).
- **Live weather**, when on, sends the rounded coordinates to [Open-Meteo](https://open-meteo.com) every 20 minutes. Like any web request, this shows them your IP address.

## Known limits

- **Lock screen sync** (off by default) changes your real wallpaper and restores it when you turn it off or quit. Turn it off before you delete the app, and open each of your Spaces once so all of them are restored. Dynamic or rotating wallpapers must be chosen again in System Settings.
- Use with more than one display has had little testing. Reports are welcome.

## Build from source

You need the Command Line Tools, not Xcode.

```sh
git clone https://github.com/oguzgll8/realsky.git
cd realsky
scripts/build.sh      # build/Realsky.app
scripts/install.sh    # builds, copies to ~/Applications and opens it
scripts/package.sh    # dist/Realsky-<version>.zip
```

Draw a single frame without opening the app:

```sh
build/Realsky.app/Contents/MacOS/Realsky --render-png sky.png --date 2026-06-21T20:15:00+03:00 --width 2880 --height 1800
```

Want to help? See [CONTRIBUTING.md](CONTRIBUTING.md). Found a security problem? See [SECURITY.md](SECURITY.md).

## Credits

- Star catalogue and constellation lines from [d3-celestial](https://github.com/ofrohn/d3-celestial), © 2015 Olaf Frohn (BSD-3). The license text is in [THIRD-PARTY.txt](THIRD-PARTY.txt) and inside the app.
- Weather data by [Open-Meteo.com](https://open-meteo.com) (CC BY 4.0).

## License

[MIT](LICENSE)
