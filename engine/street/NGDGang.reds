// Read the actual streamed district. No edits to game records or quest facts.
@addMethod(PlayerPuppet)
public final func NGDArea() -> String {
  let ps = GameInstance.GetScriptableSystemsContainer(this.GetGame()).Get(n"PreventionSystem") as PreventionSystem;
  if !IsDefined(ps) || !IsDefined(ps.GetCurrentDistrict()) { return ""; };
  if Equals(ps.GetCurrentDistrict().GetDistrictID(), t"Districts.Northside") { return "Northside"; };
  return TDBID.ToStringDEBUG(ps.GetCurrentDistrict().GetDistrictID()) + " " + ps.GetCurrentDistrict().GetDistrictRecord().LocalizedName();
}

@addMethod(PlayerPuppet)
private final func NGDManagedGang(actor: ref<NPCPuppet>) -> Bool {
  let dyn = GameInstance.GetDynamicEntitySystem();
  return IsDefined(actor) && actor.IsAttached() && !actor.IsQuest() && !actor.IsDead()
    && !actor.IsIncapacitated() && dyn.IsManaged(actor.GetEntityID())
    && dyn.IsTagged(actor.GetEntityID(), n"NGD_Gang") && IsDefined(actor.GetAttitudeAgent());
}

// CET wrappers are transient and entity IDs can recur across loads.
// Compare the engine references while the hit callback is still on the stack.
@addMethod(PlayerPuppet)
public final func NGDSameActor(received: ref<Entity>, current: ref<Entity>) -> Bool {
  return IsDefined(received) && IsDefined(current) && Equals(received, current);
}

@addMethod(PlayerPuppet)
public final func NGDSeen(actor: ref<NPCPuppet>) -> Bool {
  let a = this.GetWorldPosition();
  let b: Vector4;
  if !this.NGDManagedGang(actor) { return false; };
  b = actor.GetWorldPosition();
  a.Z += 1.55;
  b.Z += 1.20;
  return GameInstance.GetSenseManager(this.GetGame()).IsPositionVisible(a, b, true);
}

@addMethod(PlayerPuppet)
public final func NGDSpotted(actor: ref<NPCPuppet>) -> Bool {
  if !this.NGDManagedGang(actor) || !IsDefined(actor.GetSensesComponent()) { return false; };
  return actor.GetSensesComponent().IsAgentVisible(this) && this.NGDSeen(actor);
}

@addMethod(PlayerPuppet)
public final func NGDTarget(actor: ref<NPCPuppet>, target: ref<GameObject>) -> Bool {
  return this.NGDManagedGang(actor) && IsDefined(target) && NPCPuppet.IsInCombatWithTarget(actor, target);
}

@addMethod(PlayerPuppet)
public final func NGDFight(actor: ref<NPCPuppet>, target: ref<GameObject>) -> Bool {
  if !this.NGDManagedGang(actor) || !IsDefined(target) || !IsDefined(target.GetAttitudeAgent())
    || !IsDefined(actor.GetTargetTrackerComponent()) || this.NGDCWZone() != 1
    || actor.GetEntityID() == target.GetEntityID()
    || (target.GetEntityID() != this.GetEntityID() && !this.NGDManagedGang(target as NPCPuppet)) {
    return false;
  };
  actor.GetAttitudeAgent().SetAttitudeTowards(target.GetAttitudeAgent(), EAIAttitude.AIA_Hostile);
  if NotEquals(actor.GetAttitudeAgent().GetAttitudeTowards(target.GetAttitudeAgent()), EAIAttitude.AIA_Hostile) {
    return false;
  };
  TargetTrackingExtension.InjectThreat(actor, target, 1.00, 10.00);
  return true;
}

// Managed encounters are transient. Do not create the persistent overhead
// chevron for these actors. Keep combat detection and every other NPC intact.
@addMethod(NPCPuppet)
public final func NGDTemporaryActor() -> Bool {
  let dyn = GameInstance.GetDynamicEntitySystem();
  return !this.IsQuest() && IsDefined(dyn) && dyn.IsManaged(this.GetEntityID())
    && dyn.IsTagged(this.GetEntityID(), n"NGD_Gang");
}

@wrapMethod(StealthMappinController)
public final func SetGameInstance(gameInstance: GameInstance) -> Void {
  wrappedMethod(gameInstance);
  if IsDefined(this.m_ownerNPC) && this.m_ownerNPC.NGDTemporaryActor() {
    this.m_hideUIElements = true;
  };
}

// Apply only to a verified temporary actor. This instance and its modifiers
// disappear together when the encounter ends.
@addMethod(PlayerPuppet)
public final func NGDPrepare(actor: ref<NPCPuppet>) -> Bool {
  let stats = GameInstance.GetStatsSystem(this.GetGame());
  if !IsDefined(stats) || !this.NGDManagedGang(actor) { return false; };
  stats.AddModifier(Cast<StatsObjectID>(actor.GetEntityID()), RPGManager.CreateStatModifier(gamedataStatType.CanDropWeapon, gameStatModifierType.Multiplier, 0.00));
  return true;
}

// No repeated weapon rewards from disposable street encounters.
@wrapMethod(ScriptedPuppet)
private final func DropHeldItems() -> Bool {
  let dyn = GameInstance.GetDynamicEntitySystem();
  if IsDefined(dyn) && dyn.IsManaged(this.GetEntityID()) && dyn.IsTagged(this.GetEntityID(), n"NGD_Gang") {
    return false;
  };
  return wrappedMethod();
}

// Loot held by a downed, temporary fighter can turn into a bag at despawn.
// Only consider the current slot. Never scan the street or touch player gear.
@addMethod(NPCPuppet)
public final func NGDReclaimDrops(slot: CName) -> Int32 {
  let items: array<wref<gameItemData>>;
  let i: Int32;
  let count: Int32;
  let data: wref<gameItemData>;
  let ts: ref<TransactionSystem>;
  if !this.IsAttached() || !this.NGDTemporaryActor() || !GameInstance.GetDynamicEntitySystem().IsTagged(this.GetEntityID(), slot)
    || (!this.IsIncapacitated() && !this.IsDead()) {
    return -1;
  };
  ts = GameInstance.GetTransactionSystem(this.GetGame());
  if !IsDefined(ts) || !ts.GetItemList(this, items) { return -1; };
  while i < ArraySize(items) {
    data = items[i];
    if IsDefined(data) && !data.HasTag(n"Quest") && !data.HasTag(n"IconicWeapon") && !data.HasTag(n"UnequipBlocked")
      && !IsDefined(ts.GetItemInSlotByItemID(this, data.GetID())) && data.GetQuantity() > 0 {
      if ts.RemoveItem(this, data.GetID(), data.GetQuantity()) {
        count += 1;
      };
    };
    i += 1;
  };
  return count;
}

// Status effects and AI disarm tasks can bypass DropHeldItems.
@wrapMethod(DropWeaponTask)
protected func Activate(context: ScriptExecutionContext) -> Void {
  let actor = ScriptExecutionContext.GetOwner(context) as NPCPuppet;
  if IsDefined(actor) && actor.NGDTemporaryActor() { return; };
  wrappedMethod(context);
}

@wrapMethod(ScriptedPuppet)
public final static func DropWeaponFromSlot(obj: wref<GameObject>, slot: TweakDBID) -> Void {
  let actor = obj as NPCPuppet;
  if IsDefined(actor) && actor.NGDTemporaryActor() { return; };
  wrappedMethod(obj, slot);
}

@wrapMethod(ScriptedPuppet)
public final static func DropItemFromSlot(obj: wref<GameObject>, slot: TweakDBID) -> Void {
  let actor = obj as NPCPuppet;
  if IsDefined(actor) && actor.NGDTemporaryActor() { return; };
  wrappedMethod(obj, slot);
}

// Read-only observations. The mod never asks the game to create or replace a save.
@addMethod(SaveMetadataInfo)
public final func NGDLocalManual() -> Bool {
  return this.isValid && Equals(this.saveType, inkSaveType.ManualSave)
    && (Equals(this.saveStatus, inkSaveStatus.Local) || Equals(this.saveStatus, inkSaveStatus.InSync));
}

@addMethod(PlayerPuppet)
public final func NGDElapsed() -> Float {
  return EngineTime.ToFloat(GameInstance.GetPlaythroughTime(this.GetGame()));
}

@addMethod(SaveGameMenuGameController)
public final func NGDNewSave(e: ref<inkPointerEvent>) -> Bool {
  let item: wref<LoadListItem>;
  if !IsDefined(e) || !this.m_saveInProgress || !(e.IsAction(n"click") || e.IsAction(n"tap")) { return false; };
  item = e.GetCurrentTarget().GetController() as LoadListItem;
  return IsDefined(item) && item.EmptySlot();
}

@addMethod(SaveGameMenuGameController)
public final func NGDListedSaves() -> Int32 {
  return ArraySize(this.m_saves);
}
