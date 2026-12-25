# Horsepower Boost

Mod for Farming Simulator

Give the tractor you're driving a temporary power boost for steep hills and heavy loads. The boost defaults to 20% and works on owned and borrowed contract tractors in single-player.

![Horsepower Boost active while hauling a loaded grain trailer](artwork/horsepower-boost-in-game.png)

## Install and use

Copy `FS25_HorsepowerBoost.zip` into your Farming Simulator 25 mods folder and enable Horsepower Boost for your save.

- Press **Left Ctrl + Left Shift + B** in a tractor to toggle the boost, including while an AI worker is driving. Boost stays on for that tractor when you switch away. The **BOOST** indicator shows the active boost for the tractor you’re in.
- Open **Esc → Settings → Horsepower Boost** to set the global strength, disable the mod, or switch extra wear off.
- To override the global setting, open the menu while seated in the tractor and set **Current tractor boost**. Save your game to keep the override.
- Extra wear applies while the boost is on and the engine is running. At +20%, it adds one percentage point of repairable damage per real minute.

The [test plan](TESTING.md) covers opt-in logging and how to verify a boost cycle from `log.txt`.

## Build the mod ZIP

Run this from the repository root to package the current commit.

```sh
(
    set -e
    staging_dir=$(mktemp -d)
    trap 'rm -r -- "$staging_dir"' EXIT
    git archive --format=zip --output=FS25_HorsepowerBoost.zip HEAD modDesc.xml icon_horsepowerBoost.dds scripts
    {
        git show HEAD:README.md | sed '/^!\[/d'
        printf '\n## MIT License\n\n'
        git show HEAD:LICENSE
    } > "$staging_dir/README.md"
    zip -j FS25_HorsepowerBoost.zip "$staging_dir/README.md"
)
```

The editable GIMP icon is in `artwork/`. The ZIP includes the in-game DDS icon.

## License and credits

The mod code is available under the MIT License. See [LICENSE](LICENSE) in the source repository or the full license at the end of the README in the release ZIP.

- **Twenty Five** designed and playtested Horsepower Boost and adapted the icon. OpenAI Codex assisted with implementation and packaging.
- **DigitaLink** drew the original [Tachometer](https://openclipart.org/detail/3399/tachometer), released under [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/) through [Openclipart](https://openclipart.org/faq). The mod icon repositions the needle and adds the red “Boost” label.
- **The Noto Project Authors** created [Noto Sans](https://github.com/notofonts/latin-greek-cyrillic), used for the icon’s “Boost” label. The font is licensed under the [SIL Open Font License 1.1](https://github.com/google/fonts/blob/main/ofl/notosans/OFL.txt).
- **GIANTS Software** develops Farming Simulator 25 and provides the game’s scripting API and TestRunner.
