#!/bin/bash
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
mkdir -p "$root/dist/module-cache"
(cd "$root" && node test/window-audio.cjs)
swiftc -module-cache-path "$root/dist/module-cache" "$root/macos/VisualClassifier.swift" "$root/test/macos/VisualClassifierTests.swift" -o "$root/dist/visual-tests"
"$root/dist/visual-tests"
swiftc -module-cache-path "$root/dist/module-cache" "$root/macos/VisualBattle.swift" "$root/test/macos/VisualBattleTests.swift" -o "$root/dist/battle-tests"
"$root/dist/battle-tests" "$root/test/fixtures/poring-and-player.png" "$root/test/fixtures/low-health-swarm.png" "$root/test/fixtures/minimap-chest.png" "$root/test/fixtures/minimap-no-chest.png" "$root/test/fixtures/minimap-magnet.png" "$root/test/fixtures/orange-elite.png" "$root/test/fixtures/night-boss-charge.png" "$root/test/fixtures/tan-road-no-enemies.png" "$root/test/fixtures/tree-trap-south-exit.png" "$root/test/fixtures/dusk-no-charge.png" "$root/test/fixtures/warm-sunset-critical-health.png" "$root/test/fixtures/tree-and-green-aura.png" "$root/test/fixtures/frog-jump-cliff.png" "$root/test/fixtures/grass-beside-bright-road.png" "$root/test/fixtures/afternoon-pink-swarm.png" "$root/test/fixtures/player-boots-not-loot.png" "$root/test/fixtures/victory-loot-hud.png" "$root/test/fixtures/victory-gold-coins.png" "$root/test/fixtures/maintenance-overlay.png" "$root/test/fixtures/tree-hidden-enemy-bar.png" "$root/test/fixtures/merged-contact-swarm.png" "$root/test/fixtures/tree-stall-recovery.png" "$root/test/fixtures/hazard-exit-pursuing-pack.png" "$root/test/fixtures/own-casting-bar-night.png" "$root/test/fixtures/dusk-storm-poring.png" "$root/test/fixtures/east-arrow-not-magnet.png" "$root/test/fixtures/warm-lunatic-contact.png"

swiftc -module-cache-path "$root/dist/module-cache" "$root/macos/VisualClassifier.swift" "$root/macos/VisualBattle.swift" "$root/test/macos/VisualPipelineTests.swift" -o "$root/dist/pipeline-tests"
"$root/dist/pipeline-tests"
