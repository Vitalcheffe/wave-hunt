#!/usr/bin/env python3
"""Wave Hunt — headless harness builder.

Generates tools/harness/build/<mirror>.luau wrappers for every server-side
module under src/ (Shared + Server). Each original module source is wrapped
verbatim into a function whose PARAMETERS shadow the Roblox globals:

    return function(script, game, workspace, require, Instance, Color3, ...)
        <original source unchanged>
    end

The harness runner (tools/harness/scenario.luau) calls each wrapper with the
mock Roblox environment from roblox_mock.luau, so the REAL game code runs
unmodified under a simulated scheduler/DataModel.

Regenerate after any src/ change:  python3 tools/build_harness.py
"""

import shutil
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / "src"
BUILD = ROOT / "tools" / "harness" / "build"

PARAMS = [
    "script", "game", "workspace", "require", "Instance",
    "Color3", "ColorSequence", "CFrame", "Enum", "RaycastParams",
    "NumberRange", "NumberSequence", "NumberSequenceKeypoint",
    "Random", "TweenInfo", "UDim", "UDim2", "Vector2", "Vector3",
    "os", "task", "print", "warn",
    # appended last so the existing 23-arg invocations (server scenario) keep
    # working unchanged; only the client harness passes it
    "ColorSequenceKeypoint",
    # same trailing pattern: Mock.typeof answers Roblox-faithful strings
    # ("Vector3" / "Instance" / "Tween" / "Color3" / "CFrame") for the mock's
    # table-based datatypes. Game code branches on those at runtime
    # (DiceFXController payload validation, Motion tween bookkeeping), and the
    # built-in typeof would answer "table" for every one of them.
    "typeof",
]

# server-side modules only: client controllers need UserInputService/camera
# and are covered statically by the CI type gate instead.
MODULES = [
    ("src/ReplicatedStorage/Shared/Config.lua", "Shared/Config"),
    ("src/ReplicatedStorage/Shared/Util.lua", "Shared/Util"),
    ("src/ServerScriptService/Server/Main.server.lua", "Server/Main.server"),
    ("src/ServerScriptService/Server/Modules/AlphaService.lua", "Modules/AlphaService"),
    ("src/ServerScriptService/Server/Modules/BestiaryService.lua", "Modules/BestiaryService"),
    ("src/ServerScriptService/Server/Modules/CaptureService.lua", "Modules/CaptureService"),
    ("src/ServerScriptService/Server/Modules/CreatureRecipes.lua", "Modules/CreatureRecipes"),
    ("src/ServerScriptService/Server/Modules/DataManager.lua", "Modules/DataManager"),
    ("src/ServerScriptService/Server/Modules/EventHub.lua", "Modules/EventHub"),
    ("src/ServerScriptService/Server/Modules/EventService.lua", "Modules/EventService"),
    ("src/ServerScriptService/Server/Modules/LeaderboardService.lua", "Modules/LeaderboardService"),
    ("src/ServerScriptService/Server/Modules/MapService.lua", "Modules/MapService"),
    ("src/ServerScriptService/Server/Modules/MonetizationService.lua", "Modules/MonetizationService"),
    ("src/ServerScriptService/Server/Modules/QuestService.lua", "Modules/QuestService"),
    ("src/ServerScriptService/Server/Modules/RanchService.lua", "Modules/RanchService"),
    ("src/ServerScriptService/Server/Modules/RebirthService.lua", "Modules/RebirthService"),
    ("src/ServerScriptService/Server/Modules/RemoteService.lua", "Modules/RemoteService"),
    ("src/ServerScriptService/Server/Modules/SecurityService.lua", "Modules/SecurityService"),
    ("src/ServerScriptService/Server/Modules/SelfTest.lua", "Modules/SelfTest"),
    ("src/ServerScriptService/Server/Modules/SpeciesService.lua", "Modules/SpeciesService"),
    ("src/ServerScriptService/Server/Modules/TrainingService.lua", "Modules/TrainingService"),
    ("src/ServerScriptService/Server/Modules/UpgradeService.lua", "Modules/UpgradeService"),
    ("src/ServerScriptService/Server/Modules/WaveService.lua", "Modules/WaveService"),
    ("src/ServerScriptService/Server/Modules/WeaponService.lua", "Modules/WeaponService"),
]

# client-side controllers: wrapped identically and booted by
# tools/harness/client_scenario.luau against the client services in the mock
CLIENT_MODULES = [
    ("src/StarterPlayer/StarterPlayerScripts/Client/Modules/DesignTokens.lua", "DesignTokens"),
    ("src/StarterPlayer/StarterPlayerScripts/Client/Modules/Motion.lua", "Motion"),
    ("src/StarterPlayer/StarterPlayerScripts/Client/Modules/UIComponents.lua", "UIComponents"),
    ("src/StarterPlayer/StarterPlayerScripts/Client/Modules/Icons.lua", "Icons"),
    ("src/StarterPlayer/StarterPlayerScripts/Client/Modules/Responsive.lua", "Responsive"),
    ("src/StarterPlayer/StarterPlayerScripts/Client/Modules/Dock.lua", "Dock"),
    ("src/StarterPlayer/StarterPlayerScripts/Client/Modules/Notifications.lua", "Notifications"),
    ("src/StarterPlayer/StarterPlayerScripts/Client/Modules/SoundController.lua", "SoundController"),
    ("src/StarterPlayer/StarterPlayerScripts/Client/Modules/CameraController.lua", "CameraController"),
    ("src/StarterPlayer/StarterPlayerScripts/Client/Modules/InputController.lua", "InputController"),
    ("src/StarterPlayer/StarterPlayerScripts/Client/Modules/CrosshairFX.lua", "CrosshairFX"),
    ("src/StarterPlayer/StarterPlayerScripts/Client/Modules/UIController.lua", "UIController"),
    ("src/StarterPlayer/StarterPlayerScripts/Client/Modules/DiceFXController.lua", "DiceFXController"),
    ("src/StarterPlayer/StarterPlayerScripts/Client/Modules/QuestUI.lua", "QuestUI"),
    ("src/StarterPlayer/StarterPlayerScripts/Client/Modules/CodexUI.lua", "CodexUI"),
    ("src/StarterPlayer/StarterPlayerScripts/Client/Modules/TutorialController.lua", "TutorialController"),
]

HEADER = "-- AUTO-GENERATED by tools/build_harness.py -- do not edit.\n"
FOOTER = "\n"  # closes the wrapper function


def build_one(rel: str, out_rel: str) -> None:
    src_path = ROOT / rel
    out_path = BUILD / (out_rel + ".luau")
    out_path.parent.mkdir(parents=True, exist_ok=True)
    source = src_path.read_text(encoding="utf-8")
    wrapper = (
        HEADER
        + "-- source of truth: " + rel + "\n"
        + "return function("
        + ", ".join(PARAMS)
        + ")\n"
        + source
        + FOOTER
        + "end\n"
    )
    out_path.write_text(wrapper, encoding="utf-8")


def main() -> int:
    if BUILD.exists():
        shutil.rmtree(BUILD)
    BUILD.mkdir(parents=True)
    for rel, out_rel in MODULES:
        build_one(rel, out_rel)
    client_count = 0
    for rel, out_rel in CLIENT_MODULES:
        build_one(rel, "Client/" + out_rel)
        client_count += 1
    print(f"harness build: {len(MODULES)} server modules + {client_count} client modules wrapped -> {BUILD}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
