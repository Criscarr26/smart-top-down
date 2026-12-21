# Qualitative benchmark of the trained agent

Generated automatically from 1040 recorded runs.

> This copy was translated from the Spanish report the run produced; every number is unchanged. The generator now writes this text in English.

## Summary per scenario

| Scenario | Runs | Agent wins | Agent survival (s) | Agent DPS | Success rate |
|---|---|---|---|---|---|
| One Type A enemy vs 1 agent | 80 | 56% | 10.6 | 8.5 | 0.19 |
| One Type B enemy vs 1 agent | 80 | 69% | 24.9 | 5.7 | 0.69 |
| One Type C enemy vs 1 agent | 80 | 94% | 8.5 | 6.6 | 0.19 |
| One human player (bot) vs 1 agent | 80 | 25% | 14.1 | 5.1 | 0.25 |
| Several Type A enemies vs 1 agent | 80 | 0% | 2.3 | 16.8 | 0.00 |
| Several Type B enemies vs 1 agent | 80 | 25% | 40.6 | 5.3 | 0.52 |
| Several Type C enemies vs 1 agent | 80 | 6% | 11.8 | 10.0 | 0.10 |
| Several of every enemy vs 1 agent | 80 | 0% | 1.8 | 18.2 | 0.00 |
| Several of every enemy vs several agents | 80 | 6% | 10.0 | 26.9 | 0.18 |
| One human player (bot) vs several agents | 80 | 38% | 21.9 | 5.1 | 0.19 |
| One Type D enemy (healer) vs 1 agent | 80 | 94% | 13.9 | 8.2 | 0.63 |
| Two Type A escorted by a healer vs 1 agent | 80 | 0% | 3.1 | 15.1 | 0.02 |
| One of each type, healer included, vs 1 agent | 80 | 0% | 2.4 | 16.5 | 0.01 |

## Observations

- The agent fled more from Type A (3%) than from Type C (2%), which suggests it learned to avoid melee combat.
- The agent barely used defense against Type B (0%): it preferred closing the distance to blocking projectiles.
- WARNING for "One Type A enemy vs 1 agent": the agent wins 56% of the matches but only finishes off 19% of its opponents (0.19 on average, with 8.5 damage per second: it hits, but does not always finish). About 38 points of that win rate come from opponents that die on the level's spikes, not by its hand. Read this row together with the success rate, never on its own.
- WARNING for "One Type C enemy vs 1 agent": the agent wins 94% of the matches but only finishes off 19% of its opponents (0.19 on average, with 6.6 damage per second: it hits, but does not always finish). About 75 points of that win rate come from opponents that die on the level's spikes, not by its hand. Read this row together with the success rate, never on its own.
- The success rate drops from 0.35 in the 1v1 duels to 0.21 against several opponents, which is the stress test of the catalog.
- With several agents against the mixed group the success rate improves (0.18 vs 0.00 with a single agent).
- The hardest scenario was "Several of every enemy vs 1 agent": 0% wins, and the agent lasts only 1.8 s on average. 4 scenarios are tied at that 0% win rate; the tie is broken by survival time.

## Known limitations

- The "human player" scenarios (s04_humano_1v1, s10_humano_varios) were run against the stand-in bot `ScriptedBot`, not against a person. A human cannot take part in an automated sweep of thousands of matches. These results measure the agent against a SIMULATED-HUMAN opponent with fixed rules and must be reported as such; complement them with manual matches against a real human.
- The variable sweep is OFAT (one variable at a time from a base configuration), not full factorial. It measures marginal effects; it does not detect interactions between variables.
- The agent receives the distance and angle to its target even when it cannot see it; occlusion is handled separately by the line-of-sight sensor. It is a design decision, but it means the agent does not have to solve search with partial information.
