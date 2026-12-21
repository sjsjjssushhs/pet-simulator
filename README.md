# Pet Simulator

A single-file Roblox Studio Command Bar installer for a server-authoritative pet simulator.

## Install

1. Open your place in Roblox Studio.
2. Open **View > Command Bar**.
3. Copy the entire contents of `command-bar.lua`, paste them into the Command Bar, and press Enter.
4. Save the place and select **Play**.

The installer creates:

- `ServerScriptService.PetSimulatorServer` — server Script
- `StarterGui.PetSimulatorClient` — client LocalScript
- `ReplicatedStorage.PetSimulatorRemotes` — RemoteEvents
- `PlayerGui.PetSimulatorUi` — starter interface when Play begins

Running the installer again replaces only those named installer objects.

## Included systems

- Coin and diamond balances with DataStore saving
- Weighted egg hatching, auto hatch, and triple hatch
- Pet inventory, multiple equipped pets, upgrades, and pet index
- World unlocking and checkpoint teleporting
- Daily rewards and rotating quests
- Daycare deposits, withdrawals, and timed rewards
- Rebirth with permanent power bonuses
- Player-to-player trades with offers and two-sided confirmation
- Equipped pet follower visuals

All purchases, hatch results, unlocks, rewards, equipment changes, and trades are validated by the server Script.

## World checkpoints

For `Home`, add a Part named `SpawnLocation` in `Workspace`, or let the default spawn point be used.

For other worlds, create:

```text
Workspace
└── Worlds
    └── CrystalCave
        └── Checkpoint (Part)
    └── Nebula
        └── Checkpoint (Part)
```

## Saving

Player data uses the DataStore `PetSimulatorCommandBarV1`. It saves periodically, when a player leaves, and during Studio shutdown.

## Verification

The file and both embedded source strings passed static Lua syntax checks after normalizing Luau compound assignments. In-Studio playtesting is still required.
