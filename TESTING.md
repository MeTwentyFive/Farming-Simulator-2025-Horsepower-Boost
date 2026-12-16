# Horsepower Boost test plan

## Before testing in game

From the repository root, run `luajit tests/horsepower_boost.lua`. This exercises the production Lua with a simulated GIANTS engine. It checks the torque samples handed to physics, saved settings, AI input, switching tractors, wear, motor replacement, and coexistence with a later torque override. Run GIANTS TestRunner on the actual ZIP as a separate packaging and static-code check.

## Capture evidence in game

1. Use a disposable single-player save with Horsepower Boost enabled. Enter the save and change a global Horsepower Boost setting once if the settings file hasn't been created. Exit the game.
2. In the Farming Simulator 25 profile, open `modSettings/FS25_HorsepowerBoost/settings.xml` and add `diagnostics="true"` to the root `<settings>` element. Leave the other attributes intact. Diagnostics default to off. Remove the attribute or set it to `false` and restart to stop logging.
3. Start the game. Set global boost to +20%, enable extra wear, and select **Use global** in a repaired tractor. Keep its engine running with the pause menu closed. Press the boost key once, wait at least 12 seconds, press it again, and wait another 12 seconds.
4. Keep the game open and run the rest of the checklist. Start with the owned and contract tractors, then test AI, switching tractors, and the global settings. Run the wear checks and the uphill comparison before returning to the main menu. If Real Speed Limit is enabled for the save, the same session can cover both mods.
5. Save and return to the main menu, then reload the save to test persistence. A full game restart is needed to verify that editing the diagnostics setting turns logging off for a fresh run. Copy the profile's `log.txt` before restarting the application.
6. Run `python3 tests/check_log.py /path/to/log.txt`. The checker requires both transitions on the same tractor, observed extra damage while boosted, and a later sample at stock torque with zero extra boost damage while the engine is running. Missing evidence produces `INCOMPLETE` and a nonzero exit status. Use the table to review the additional tests in the same log.

The torque lines compare the current physics-input curve with the original torque function at the same RPM and damage. `refresh=true` records that the Lua physics refresh ran. It does not read back native wheel torque. Wear lines report the damage measured immediately before and after the mod's own wear call. The game's normal wear can still change the condition gauge.

## In-game checklist

| Case | Steps | Evidence to keep |
| --- | --- | --- |
| Owned tractor | Run the +20% smoke test above. Repeat the on/off cycle three times. | `on` reports 1.2000, `off` reports 1.0000, and later samples stay at 1.0000. |
| Borrowed contract tractor | Repeat the smoke test with a borrowed tractor and its assigned equipment. | The same ratios, a passing log check, and no Lua errors. |
| Two tractors and AI | Boost tractor A while its AI worker is driving. Switch to B and boost it separately, then return to A and turn only A off. | Separate tractor IDs. A stays at 1.2000 while unattended and returns to 1.0000 after switching it off. B stays boosted. |
| Settings and master switch | Give A a per-tractor override, leave B on global, then change the global value. Disable the mod while both are boosted. | Only B gets the new global ratio. Both log `master_off` at 1.0000 and stop adding extra damage. |
| Wear conditions | Repeat a full logging window with extra wear off, then with wear enabled and the engine stopped. Keep boost on for both. | `eligible=0.00` and zero `extraDamage` in both windows. |
| Save and reload | Save with a tractor override and boost active, then reload. Toggle again. | The saved override applies when toggled. The active boost starts off after reload. |
| Other mods and actual pull | Repeat the basic cycle with Real Speed Limit, then try the same loaded trailer, route, gear, and starting speed with boost off/on/off. Stay below any speed cap. | Log checker still passes. Record elapsed time or speed at the same uphill marker across repeated runs. |
| Diagnostics off | Disable diagnostics and restart. Repeat the toggle and wear cycle. | Normal behavior and no new `[HorsepowerBoost]` diagnostics in the fresh log. |

Record the ZIP version, game build, tractor, map, and enabled mods with each log. Preserve the raw log and checker result for any failure.
