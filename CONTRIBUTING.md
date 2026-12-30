# Contributing

Issues and pull requests are welcome, in English or Turkish. (Türkçe yazabilirsin.)

- **Bugs:** open an issue with your macOS version, Mac model, Realsky version and the steps that cause it. For a wrong sun, moon or star position, add the date, time and city.
- **Larger changes:** open an issue first, so we can agree on the approach before you write code.

## Working on the code

You need macOS 14 or later and the Command Line Tools (`xcode-select --install`). There is no Xcode project.

```bash
scripts/check.sh          # type-check, release and DEV
DEV=1 scripts/build.sh    # developer build in build/
```

Run a developer build with its own settings, so it never touches yours:

```bash
GOKYUZU_SUITE=gokyuzu.dev build/Realsky.app/Contents/MacOS/Realsky
```

Only the settings are separate. **Match wallpaper and lock screen** and **Open at login** still change your real Mac, and share files and the login item with an installed copy. Leave both off in a developer build unless you are testing them.

The app used to be called Gökyüzü, so the bundle id and the `GOKYUZU_*` test variables still carry that name.

- `Sources/Realsky/Astro`: Sun, Moon, planets and the star catalogue
- `Sources/Realsky/Render`: the Metal sky renderer
- `Sources/Realsky/App`: menu bar panel, windows, settings, sound, location, weather, wallpaper

## Ground rules

- Every visible string goes through `L("Türkçe", "English")`.
- No new permissions, network requests or dependencies without discussing them in an issue.
- Drawing must stay cheap: nothing should redraw while the sky is not changing.
- Keep pull requests to one change, and say how you tested it.
