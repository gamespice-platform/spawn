extends RefCounted

## GameSpice Spawn's API level. The rule for bumping it is on [GSAddonApi].
##
## LEVEL rises for anything new a game could call; OLDEST rises to LEVEL when a callable
## is removed or changes meaning.

# 1: everything before this file existed.
# 2: Gone with the move into GameSpice Sim (needs 1129): GSSpawnScoring.scatter_damping, seen_by_any, best, nearest_distance
#    and native. New: allows, bonus, admits and sample.
const LEVEL := 2
const OLDEST := 2
