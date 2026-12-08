extends RefCounted

const MAP_ONLY_EVENTS: Array = ["ActorSpawned", "ActorDespawned", "Sighted", "WorldAction"]
const MONEY_EVENTS: Array = ["Posted", "WagePaid", "WageOwed", "InterestPosted", "FuelUsed", "LaneFare", "DockFee",
  "DebtArrears", "DebtCured", "DebtCleared", "DebtDemand", "DebtCollection", "DebtUltimatum", "DebtBorrowed", "MechSeized", "SeleneEmbargo", "Plundered", "Resupplied", "Traded", "SoulRent", "DaySummary"]
const CREW_EVENTS: Array = ["JobDone", "JobStarted", "WearWarning", "BrokeLoose", "Sustained", "Stiffened", "Mounted", "MyceliumOvergrown", "Suppressed",
  "Devoured", "MoltStarted", "Molted", "Brooded", "Mutated", "Accompanied", "NodeMastered", "Hired", "Left", "Died", "AbilityGained", "SoulAwakened",
  "Woken", "Named", "LostMech", "CarcassSalvaged", "SalvageGained", "SalvageStashed", "Assigned", "GraftRejected", "SoulNodeOpened", "ResearchDone", "Levelled", "Withering", "Talked"]
const WORLD_EVENTS: Array = ["RiftPhase", "PlaceBlighted", "PlaceReclaimed", "CityLost", "PlaceTransferred", "RelationChanged", "WarDeclared",
  "TreatySigned", "TreatyBroken", "TreatyExpired", "OperationStarted", "OperationPhase", "OperationEngaged", "OperationResolved", "OperationFailed", "OperationAborted",
  "LineageOpened", "LineageStalled", "ModelReleased", "TechLeaked", "CaptainCreated", "CaravanLost"]
const ROUTINE_EVENTS: Array = ["DayStart", "DaySummary", "Posted", "WagePaid", "InterestPosted", "FuelUsed", "LaneFare", "DockFee", "Waiting",
  "SaveRequested", "LoadRequested", "Sustained", "Accompanied", "Talked", "OpsEffectApplied"]
