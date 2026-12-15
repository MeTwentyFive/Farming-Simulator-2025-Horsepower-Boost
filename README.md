# Horsepower Boost

Mod for Farming Simulator

Give the tractor you're driving a temporary power boost for steep hills and heavy loads. The boost defaults to 20% and works on owned and borrowed contract tractors in single-player.

## Install and use

Copy `FS25_HorsepowerBoost.zip` into your Farming Simulator 25 mods folder and enable Horsepower Boost for your save.

- Press **Left Ctrl + Left Shift + B** in a tractor to toggle the boost. The **BOOST** indicator appears while it's active.
- Open **Esc → Settings → Horsepower Boost** to set the global strength, disable the mod, or switch extra wear off.
- To override the global setting, open the menu while seated in the tractor and set **Current tractor boost**. Save your game to keep the override.
- Extra wear applies while the boost is on and the engine is running. At +20%, it adds one percentage point of repairable damage per real minute.

## Build the mod ZIP

Run this from the repository root to package the current commit.

```sh
git archive --format=zip --output=FS25_HorsepowerBoost.zip HEAD modDesc.xml icon_horsepowerBoost.dds scripts
```

The editable GIMP icon is in `artwork/`. The ZIP includes the in-game DDS icon.
