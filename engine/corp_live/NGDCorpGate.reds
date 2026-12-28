// Read-only eligibility checks. No new persistent fields or replacements.
// Only NGDCWEngage can change AI state, and only for an owned dynamic entity.
@addMethod(PlayerPuppet)
public final func NGDCWZone() -> Int32 {
  let gi: GameInstance = this.GetGame();
  let scene = GameInstance.GetSceneSystem(gi).GetScriptInterface();
  let facts = GameInstance.GetQuestsSystem(gi);
  let psm = this.GetPlayerStateMachineBlackboard();
  let phone = GameInstance.GetBlackboardSystem(gi).Get(GetAllBlackboardDefs().UI_ComDevice);
  let call: PhoneCallInformation;
  let phase: Variant;
  let zone: Int32;
  if !IsDefined(scene) || !IsDefined(facts) || !IsDefined(psm) || !IsDefined(phone)
    || facts.GetFact(n"q101_done") <= 0
    || facts.GetFactStr(GameInstance.GetPlayerSystem(gi).GetPossessedByJohnnyFactName()) != 0
    // IsEntityInScene(player) stays true even on a free-roam street in 2.51.
    || scene.IsEntityInDialogue(this.GetEntityID()) || scene.IsRewindableSectionActive()
    || psm.GetInt(GetAllBlackboardDefs().PlayerStateMachine.SceneTier) != 1
    || psm.GetInt(GetAllBlackboardDefs().PlayerStateMachine.HighLevel) > 1
    || LiftDevice.IsPlayerInsideElevator(gi) || GameInstance.GetWorkspotSystem(gi).IsActorInWorkspot(this)
    || PreventionSystem.IsChasingPlayer(gi) || GameInstance.GetSafeAreaManager(gi).IsPointInSafeArea(this.GetWorldPosition()) {
    return -1;
  };
  phase = phone.GetVariant(GetAllBlackboardDefs().UI_ComDevice.PhoneCallInformation);
  if IsDefined(phase) {
    call = FromVariant<PhoneCallInformation>(phase);
    if Equals(call.callPhase, questPhoneCallPhase.IncomingCall) || Equals(call.callPhase, questPhoneCallPhase.StartCall) {
      return -1;
    };
  };
  zone = psm.GetInt(GetAllBlackboardDefs().PlayerStateMachine.Zones);
  if zone == 2 || zone < 0 || zone > 4 { return -1; };
  if zone == 1 && GameInstance.GetPreventionSpawnSystem(gi).IsPointInPreventionFreeArea(this.GetWorldPosition()) {
    return 0;
  };
  return zone;
}

// Include untracked jobs. Never select or change the player's tracked quest.
@addMethod(PlayerPuppet)
public final func NGDCWJobsClear(block: String, other: String) -> Bool {
  let gi = this.GetGame();
  let journal = GameInstance.GetJournalManager(gi);
  let pins = GameInstance.GetMappinSystem(gi);
  let here = this.GetWorldPosition();
  let filter: JournalRequestStateFilter;
  let context: JournalRequestContext;
  let jobs: array<wref<JournalEntry>>;
  let entries: array<wref<JournalEntry>>;
  let pos: array<Vector3>;
  let obj: wref<JournalQuestObjective>;
  let i: Int32;
  let j: Int32;
  let key: String;
  let d: Float;
  if !IsDefined(journal) || !IsDefined(pins) { return false; };
  filter.active = true;
  context.stateFilter = filter;
  journal.GetQuests(context, jobs);
  if ArraySize(jobs) == 0 { return false; };
  while i < ArraySize(jobs) {
    key = jobs[i].GetId();
    if (StrLen(block) > 0 && StrContains(key, block)) || (StrLen(other) > 0 && StrContains(key, other)) {
      return false;
    };
    QuestLogUtils.UnpackRecursiveWithFilter(journal, jobs[i] as JournalContainerEntry, filter, entries);
    i += 1;
  };
  i = 0;
  while i < ArraySize(entries) {
    obj = entries[i] as JournalQuestObjective;
    if IsDefined(obj) && Equals(journal.GetEntryState(obj), gameJournalEntryState.Active) {
      d = journal.GetDistanceToNearestMappin(obj, filter);
      if d > 0.00 && d < 155.00 { return false; };
      ArrayClear(pos);
      pins.GetQuestMappinPositionsByObjective(Cast<Uint32>(journal.GetEntryHash(obj)), pos);
      j = 0;
      while j < ArraySize(pos) {
        if AbsF(pos[j].X - here.X) < 155.00 && AbsF(pos[j].Y - here.Y) < 155.00 { return false; };
        j += 1;
      };
    };
    i += 1;
  };
  return true;
}

@addMethod(PlayerPuppet)
public final func NGDCWAreaClear(a: Vector4, b: Vector4, hunt: Bool) -> Bool {
  return this.NGDPairBlock(a, b, hunt, false) == 0;
}

@addMethod(PlayerPuppet)
public final func NGDGangClear(a: Vector4, b: Vector4) -> Bool {
  return this.NGDPairBlock(a, b, true, true) == 0;
}

@addMethod(PlayerPuppet)
public final func NGDGangBlock(a: Vector4, b: Vector4) -> Int32 {
  return this.NGDPairBlock(a, b, true, true);
}

// Read and decide once. A second scan could see a different bystander.
@addMethod(PlayerPuppet)
private final func NGDPairBlock(a: Vector4, b: Vector4, hunt: Bool, gang: Bool) -> Int32 {
  let gi = this.GetGame();
  let target = GameInstance.GetTargetingSystem(gi);
  let dyn = GameInstance.GetDynamicEntitySystem();
  let scenes = GameInstance.GetSceneSystem(gi).GetScriptInterface();
  let query = TSQ_NPC();
  let parts: array<TS_TargetPartInfo>;
  let npc: wref<NPCPuppet>;
  let pos: Vector4;
  let id: EntityID;
  let i: Int32;
  if !IsDefined(target) || !IsDefined(dyn) || !dyn.IsReady() || !IsDefined(scenes) { return 1; };
  if GameInstance.GetSafeAreaManager(gi).IsPointInSafeArea(a) || GameInstance.GetSafeAreaManager(gi).IsPointInSafeArea(b) {
    return 2;
  };
  if hunt && (GameInstance.GetPreventionSpawnSystem(gi).IsPointInPreventionFreeArea(a)
    || GameInstance.GetPreventionSpawnSystem(gi).IsPointInPreventionFreeArea(b)) { return 3; };
  query.testedSet = TargetingSet.Complete;
  query.maxDistance = 75.00;
  target.GetTargetParts(this, query, parts);
  while i < ArraySize(parts) {
    if !IsDefined(TS_TargetPartInfo.GetComponent(parts[i])) { return 4; };
    npc = TS_TargetPartInfo.GetComponent(parts[i]).GetEntity() as NPCPuppet;
    if IsDefined(npc) {
      id = npc.GetEntityID();
      if !dyn.IsManaged(id) || !dyn.IsTagged(id, gang ? n"NGD_Gang" : n"NGD_CW_Auto") {
        pos = npc.GetWorldPosition();
        if dyn.IsManaged(id) { return 5; };
        if npc.IsQuest() || npc.IsPlayerCompanion() || npc.IsBoss() { return 6; };
        if scenes.IsEntityInDialogue(id) || (!npc.IsCrowd() && scenes.IsEntityInScene(id)) { return 7; };
        if Vector4.Distance(pos, a) < 5.00 || Vector4.Distance(pos, b) < 5.00 { return 8; };
        if !npc.IsDead() && !npc.IsCrowd() && !npc.IsCivilian() {
          if hunt || npc.IsPrevention() || npc.IsCharacterPolice() || NPCPuppet.IsInCombat(npc)
            || Vector4.Distance(pos, a) < 32.00 || Vector4.Distance(pos, b) < 32.00 {
            return 9;
          };
        };
      };
    };
    i += 1;
  };
  return 0;
}

@addMethod(PlayerPuppet)
public final func NGDCWRoute(point: Vector4, hunt: Bool) -> Bool {
  let here = this.GetWorldPosition();
  let nav = GameInstance.GetNavigationSystem(this.GetGame());
  let path: ref<NavigationPath>;
  let length: Float;
  if !IsDefined(nav) { return false; };
  path = nav.CalculatePathOnlyHumanNavmesh(here, point, NavGenAgentSize.Human, 0.00);
  if !IsDefined(path) { return false; };
  length = path.CalculateLength();
  return length > 0.00 && length < (hunt ? 27.00 : 74.00)
    && length < Vector4.Distance(here, point) * (hunt ? 1.40 : 2.20);
}

@addMethod(PlayerPuppet)
public final func NGDCWCompany(npc: ref<NPCPuppet>) -> String {
  let team: TweakDBID;
  if !this.NGDCWNative(npc) || !IsDefined(npc.GetRecord()) || !IsDefined(npc.GetRecord().Affiliation()) {
    return "";
  };
  team = npc.GetRecord().Affiliation().GetID();
  if Equals(team, t"Factions.Arasaka") { return "AR"; };
  if Equals(team, t"Factions.Militech") { return "MT"; };
  if Equals(team, t"Factions.KangTao") { return "KT"; };
  if Equals(team, t"Factions.Biotechnica") { return "BT"; };
  if Equals(team, t"Factions.Zetatech") { return "ZT"; };
  return "";
}

@addMethod(PlayerPuppet)
public final func NGDCWNative(npc: ref<NPCPuppet>) -> Bool {
  let scenes = GameInstance.GetSceneSystem(this.GetGame()).GetScriptInterface();
  return IsDefined(npc) && npc.IsAttached() && !npc.IsQuest() && !npc.IsBoss()
    && !npc.IsVendor() && !npc.IsCrowd() && !npc.IsCivilian() && !npc.IsCharacterPolice()
    && !npc.IsPlayerCompanion() && !npc.IsPrevention() && IsDefined(scenes)
    && !scenes.IsEntityInScene(npc.GetEntityID()) && !scenes.IsEntityInDialogue(npc.GetEntityID())
    && !GameInstance.GetDynamicEntitySystem().IsManaged(npc.GetEntityID());
}

@addMethod(PlayerPuppet)
public final func NGDCWContact(npc: ref<NPCPuppet>) -> Bool {
  return IsDefined(npc) && NPCPuppet.IsInCombatWithTarget(npc, this);
}

@addMethod(PlayerPuppet)
public final func NGDCWEngage(npc: ref<NPCPuppet>) -> Bool {
  let dyn = GameInstance.GetDynamicEntitySystem();
  if !IsDefined(npc) || !dyn.IsManaged(npc.GetEntityID()) || !dyn.IsTagged(npc.GetEntityID(), n"NGD_CW_Auto")
    || npc.IsQuest() || npc.IsDead() || npc.IsIncapacitated() || !IsDefined(npc.GetTargetTrackerComponent())
    || !IsDefined(npc.GetAttitudeAgent()) || !IsDefined(this.GetAttitudeAgent()) || this.NGDCWZone() < 0 {
    return false;
  };
  npc.GetAttitudeAgent().SetAttitudeTowards(this.GetAttitudeAgent(), EAIAttitude.AIA_Hostile);
  if NotEquals(npc.GetAttitudeAgent().GetAttitudeTowards(this.GetAttitudeAgent()), EAIAttitude.AIA_Hostile) {
    return false;
  };
  TargetTrackingExtension.InjectThreat(npc, this, 1.00, 10.00);
  return true;
}
