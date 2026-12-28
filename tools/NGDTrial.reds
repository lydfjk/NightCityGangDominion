// Only installed for the disposable, offline save-directory copy.
// Engine-owned, nonpersistent locks. Do not touch quest facts, cloud or account settings.
@wrapMethod(PlayerPuppet)
protected cb func OnGameAttached() -> Bool {
  let result = wrappedMethod();
  SaveLocksManager.RequestSaveLockAdd(this.GetGame(), n"NGDIsolatedTest");
  GameInstance.GetAutoSaveSystem(this.GetGame()).InvalidateAutoSaveRequests();
  return result;
}

@addMethod(SaveLocksManager)
public final func NGDHasLock() -> Bool {
  return ArrayContains(this.m_saveLocks, n"NGDIsolatedTest");
}

@addMethod(PlayerPuppet)
public final func NGDTestLocked() -> Bool {
  let locks: array<gameSaveLock>;
  let mgr = GameInstance.GetScriptableSystemsContainer(this.GetGame()).Get(n"SaveLocksManager") as SaveLocksManager;
  if !IsDefined(mgr) || !mgr.NGDHasLock() || !GameInstance.IsSavingLocked(this.GetGame(), locks) {
    SaveLocksManager.RequestSaveLockAdd(this.GetGame(), n"NGDIsolatedTest");
    return false;
  };
  return true;
}
