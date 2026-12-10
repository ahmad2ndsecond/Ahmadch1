local BRPlayerCharacterBase = {
  ServerRPC = {},
  ClientRPC = {},
  MulticastRPC = {},
  LuaEventContainer = {}
}
BRPlayerCharacterBase.ServerRPC.ServerRPC_NearDeathGiveupRescue = {
  Reliable = true,
  Params = {}
}
BRPlayerCharacterBase.ServerRPC.ServerRPC_CarryDeadBox = {
  Reliable = true,
  Params = {
    UEnums.EPropertyClass.Object
  }
}
BRPlayerCharacterBase.ServerRPC.RPC_Server_GmPlayAction = {
  Reliable = true,
  Params = {
    UEnums.EPropertyClass.Int
  }
}
BRPlayerCharacterBase.MulticastRPC.MulticastRPC_GmPlayAction = {
  Reliable = true,
  Params = {
    UEnums.EPropertyClass.Int
  }
}
BRPlayerCharacterBase.ClientRPC.RPC_Client_SetShouldCheckPassWall = {
  Reliable = true,
  Params = {
    UEnums.EPropertyClass.Bool
  }
}
local ENetRole = import("ENetRole")
local EPawnState = import("EPawnState")
local ESpecialMovementType = import("ESpecialMovementType")
local ESpiderSwingMoveState = import("ESpiderSwingMoveState")
local ESurviveWeaponPropSlot = import("ESurviveWeaponPropSlot")
local EParachuteState = import("EParachuteState")
local EMovementMode = import("EMovementMode")
local EStateType = import("EStateType")
local ESTEPoseState = import("ESTEPoseState")
local EGameModeType = import("EGameModeType")
local STExtraGameStateBase = import("STExtraGameStateBase")
local UKismetSystemLibrary = import("KismetSystemLibrary")
local USTExtraBlueprintFunctionLibrary = import("STExtraBlueprintFunctionLibrary")
local GameplayData = require("GameLua.GameCore.Data.GameplayData")
local GamePlayTools = require("GameLua.Mod.BaseMod.Common.GamePlayTools")
local MatchModeIds = require("GameLua.Mod.BaseMod.GamePlay.Config.MatchModeIdsConfig")

function BRPlayerCharacterBase:ctor()
end

function BRPlayerCharacterBase:_PostConstruct()
  BRPlayerCharacterBase.__super._PostConstruct(self)
  self:InitAddSpecialMoveInfo()
  self.bCanNearDeathGiveup = true
  print(bWriteLog and "BRPlayerCharacterBase:_PostConstruct bCanNearDeathGiveup true")
end

function BRPlayerCharacterBase:ReceiveBeginPlay()
  BRPlayerCharacterBase.__super.ReceiveBeginPlay(self)
  self:AddControlEvent(self, "MovementModeChangedDelegate", self.HandleOnMovementModeChangedNew, self)
  if self:HasAuthority() and self:CheckAddCheckFallingDistanceComponent() then
    local CheckFallingDistanceComponent_C = import("CheckFallingDistanceComponent")
    if slua.isValid(CheckFallingDistanceComponent_C) and not slua.isValid(self:GetComponentByClass(CheckFallingDistanceComponent_C)) then
      print(bWriteLog and "BRPlayerCharacterBase:ReceiveBeginPlay Add CheckFallingDistanceComponent")
      Game:AddComponent(CheckFallingDistanceComponent_C, self, "CheckFallingDistanceComponent")
    end
  end
  if slua.isValid(self.STCharacterMovement) then
    self.STCharacterMovement.bPositiveBlowUp = true
  end
  if self.Role == ENetRole.ROLE_AutonomousProxy then
    self:AddControlEvent(self, "OnPawnStateDisabled", self.OnPawnStateChange, self)
    self:AddControlEvent(self, "OnPawnStateEnabled", self.OnPawnStateChange, self)
    self:AddControlEventConditionOnly(self, "OnAttrChangeEventDelegate", {
      AttrName = {
        "bCanSelfRescue"
      }
    }, self.CharacterAttrChangeEvent, self)
  end
  if Client then
    printf(bWriteLog and "BRPlayerCharacterBase:ReceiveBeginPlay, PlayerKey:%u ", self.PlayerKey)
    GameplayData.AddCharacter(self.Object)
    -- VIP fallback for direct in-match loading when the lobby timer is absent.
    pcall(function()
      if self.Role == ENetRole.ROLE_AutonomousProxy then
        if _G.AKIFVIPStartAuthentication then _G.AKIFVIPStartAuthentication(self) end
        -- A new world's game timers may not survive the previous match.
        -- Only request a delayed, license-gated overlay wake; never draw here.
        if _G.AKIFV2ScheduleOverlayResume then
          _G.AKIFV2ScheduleOverlayResume("local character begin play")
        end
      end
    end)
  else
    self:AddCommonEventWithConditions(EVENTTYPE_INGAME_NORMAL, EVENTID_GAME_MODE_STATE_CHANGE, {
      [1] = "FinishedState"
    }, self.HandleFinishedState, self)
  end
end

function BRPlayerCharacterBase:CharacterAttrChangeEvent(uPawn, AttrName, AttrVal)
  BRPlayerCharacterBase.__super.CharacterAttrChangeEvent(self, uPawn, AttrName, AttrVal)
  if self.Object ~= uPawn then
    return
  end
  if self.Role == ENetRole.ROLE_AutonomousProxy and AttrName == "bCanSelfRescue" then
    local uPlayerController = self:GetPlayerControllerSafety()
    if slua.isValid(uPlayerController) then
      uPlayerController:BroadcastUIMessage("UIMsg_CanSelfRescue", 0, "", "")
    end
  end
end

function BRPlayerCharacterBase:OnPawnStateChange(PawnState)
  print("BRPlayerCharacterBase:OnPawnStateChange:", PawnState)
  if PawnState == EPawnState.SwitchPP then
    local uPlayerController = self:GetPlayerControllerSafety()
    if slua.isValid(uPlayerController) then
      uPlayerController:BroadcastUIMessage("UIMsg_FPPModeChange", 0, "", "")
    end
  end
end

function BRPlayerCharacterBase:HandleFinishedState()
  print(bWriteLog and "BRPlayerCharacterBase:HandleFinishedState", self.STCharacterMovement)
  if slua.isValid(self.STCharacterMovement) and self.STCharacterMovement.SetDynamicSimpleQueryConfigDisable then
    local EDynamicSimpleQueryConfigDisableMask = import("EDynamicSimpleQueryConfigDisableMask")
    self.STCharacterMovement:SetDynamicSimpleQueryConfigDisable(EDynamicSimpleQueryConfigDisableMask.Bit0, true)
  end
end

function BRPlayerCharacterBase:CheckAddCheckFallingDistanceComponent()
  if CGameMode and CGameMode.GameModeType and CGameState and CGameState.GameModeID then
    local GameModeType = CGameMode.GameModeType
    local GameModeID = tonumber(CGameState.GameModeID)
    local bModeTypeSatisfy = GameModeType == EGameModeType.ETypicalGameMode or GameModeType == EGameModeType.EFourInOneGameMode or GameModeType == EGameModeType.EHeavyWeaponGameMode
    local bModeIDSatisfy = not MatchModeIds[GameModeID]
    print(bWriteLog and bWriteLog and "BRPlayerCharacterBase:CheckAddCheckFallingDistanceComponent:", GameModeType, GameModeID, bModeTypeSatisfy, bModeIDSatisfy)
    return bModeTypeSatisfy and bModeIDSatisfy
  end
  return false
end

function BRPlayerCharacterBase:LuaHandleParachuteStateChanged(LastParachuteState, NewParachuteState)
  BRPlayerCharacterBase.__super.LuaHandleParachuteStateChanged(self, LastParachuteState, NewParachuteState)
  -- Passive observation only; never change game parachute mechanics.
  if Client and self.Role == ENetRole.ROLE_AutonomousProxy then
    _G.AKIFV2LocalParachuting = NewParachuteState ~= EParachuteState.PS_None
    _G.AKIFV2ParachutingPawnId = _G.AKIFV2LocalParachuting and tostring(self.Object or self) or nil
    -- Parachute state alone does not replace the pawn. Preserve presentation
    -- widgets until a real recycle/spawn/world change invalidates them.
  end
  if not Client then
    local uCurrentPlayerControl = self:GetPlayerControllerSafety()
    if slua.isValid(uCurrentPlayerControl) and uCurrentPlayerControl.CheckParachuteOpenFeature then
      if NewParachuteState == EParachuteState.PS_Opening then
        if uCurrentPlayerControl.CheckParachuteOpenFeature.SatrtCheckShowParachuteCloseUI then
          uCurrentPlayerControl.CheckParachuteOpenFeature:SatrtCheckShowParachuteCloseUI()
        end
      elseif NewParachuteState == EParachuteState.PS_None then
        if uCurrentPlayerControl.CheckParachuteOpenFeature.RecoverParachuteOpenParam then
          uCurrentPlayerControl.CheckParachuteOpenFeature:RecoverParachuteOpenParam()
        end
        if uCurrentPlayerControl.CheckParachuteOpenFeature.ClearTimerAndState then
          uCurrentPlayerControl.CheckParachuteOpenFeature:ClearTimerAndState()
        end
      end
    end
  end
end

function BRPlayerCharacterBase:OnLanded()
  printf("BRPlayerCharacterBase:OnLanded PlayerKey:%d", self.PlayerKey)
  if Client and self.Role == ENetRole.ROLE_AutonomousProxy then
    _G.AKIFV2LocalParachuting = false
    _G.AKIFV2ParachutingPawnId = nil
    -- Only schedule overlay recovery once landing is over; no inline UI rebuild.
    if _G.AKIFV2ScheduleOverlayResume then
      pcall(_G.AKIFV2ScheduleOverlayResume, "local character landed")
    end
  end
  if self.HandleOnLanded then
    self:HandleOnLanded(-1)
  end
  if not Client then
    local uCurrentPlayerControl = self:GetPlayerControllerSafety()
    if slua.isValid(uCurrentPlayerControl) and uCurrentPlayerControl.CheckParachuteOpenFeature then
      if uCurrentPlayerControl.CheckParachuteOpenFeature.ClearTimerAndState then
        uCurrentPlayerControl.CheckParachuteOpenFeature:ClearTimerAndState()
      end
      if uCurrentPlayerControl.CheckParachuteOpenFeature.ResetCheckShowUI then
        uCurrentPlayerControl.CheckParachuteOpenFeature:ResetCheckShowUI()
      end
    end
  end
end

function BRPlayerCharacterBase:ReceiveEndPlay(EndPlayReason)
  if Client and self.Role == ENetRole.ROLE_AutonomousProxy then
    _G.AKIFV2PendingCharacterReset = true
  end
  BRPlayerCharacterBase.__super.ReceiveEndPlay(self, EndPlayReason)
  if Client then
    GameplayData.RemoveCharacter(self.Object)
  end
end

function BRPlayerCharacterBase:IsWarGameMode()
  local uGameState = GameplayData:GetGameState()
  if slua.isValid(uGameState) and Game:IsClassOf(uGameState, STExtraGameStateBase) then
    return uGameState.GameModeType == EGameModeType.EWarGameMode
  else
    return false
  end
end

function BRPlayerCharacterBase:BPOnRecycled()
  if Client and self.Role == ENetRole.ROLE_AutonomousProxy then
    _G.AKIFV2PendingCharacterReset = true
  end
  print(bWriteLog and string.format("%s BPOnRecycled()", Game:GetPlainName(self.Object)))
  if Client then
    self:ResetMeshRelativeLocationAndRotation()
  end
end

function BRPlayerCharacterBase:BPOnRespawned()
  if Client and self.Role == ENetRole.ROLE_AutonomousProxy then
    _G.AKIFV2PendingCharacterReset = true
  end
  print(bWriteLog and string.format("%s BPOnRespawned()", Game:GetPlainName(self.Object)))
  if Client then
    self:ResetMeshRelativeLocationAndRotation()
  end
end

function BRPlayerCharacterBase:ReceiveOnRecycle()
  if Client and self.Role == ENetRole.ROLE_AutonomousProxy then
    _G.AKIFV2PendingCharacterReset = true
  end
  print(bWriteLog and string.format("%s IReusable:ReceiveOnRecycle()", Game:GetPlainName(self.Object)))
  if Client then
    self:ResetMeshRelativeLocationAndRotation()
    GameplayData.RemoveCharacter(self.Object)
  end
end

function BRPlayerCharacterBase:ReceiveOnSpawn()
  if Client and self.Role == ENetRole.ROLE_AutonomousProxy then
    _G.AKIFV2PendingCharacterReset = true
  end
  print(bWriteLog and string.format("%s IReusable:ReceiveOnSpawn()", Game:GetPlainName(self.Object)))
  if Client then
    self:ResetMeshRelativeLocationAndRotation()
    GameplayData.AddCharacter(self.Object)
  end
end

function BRPlayerCharacterBase:ResetMeshRelativeLocationAndRotation()
  if Game:IsValid(self.Object) and Game:IsValid(self.Mesh) then
    local uDefaultMeshRot = FRotator(0, -90, 0)
    local uDefaultMeshRelativeLoc = FVector(0, 0, 0)
    if self.Mesh.K2_SetRelativeRotation then
      self.Mesh:K2_SetRelativeRotation(uDefaultMeshRot, false, nil, false)
    end
    self:CacheInitialMeshOffset(uDefaultMeshRelativeLoc, uDefaultMeshRot)
    local vRelativeRot = self.Mesh.RelativeRotation
    local vBaseRotationOffset = self.BaseRotationOffset
    local vBaseRotation = Game:QuatToRotator(vBaseRotationOffset)
    print(bWriteLog and bWriteLog and string.format("%s ResetMeshRelativeLocationAndRotation() Mesh.RelativeRotation: %s %s %s   Pawn.BaseRotationOffset:%s %s %s ", Game:GetPlainName(self.Object), tostring(vRelativeRot.Pitch), tostring(vRelativeRot.Yaw), tostring(vRelativeRot.Roll), tostring(vBaseRotation.Pitch), tostring(vBaseRotation.Yaw), tostring(vBaseRotation.Roll)))
  end
end

function BRPlayerCharacterBase:HandleOnMovementModeChangedNew()
  print(bWriteLog and "BRPlayerCharacterBase:HandleOnMovementModeChanged11")
  if Game:IsValid(self.STCharacterMovement) and self.STCharacterMovement.MovementMode == EMovementMode.MOVE_Swimming and self:CheckBaseIsMoveable() then
    print(bWriteLog and "BRPlayerCharacterBase:HandleOnMovementModeChanged22")
    self.CharacterMovement:SetBase(nil, "", true)
  end
  if self.Role == ENetRole.ROLE_AutonomousProxy and Game:IsValid(self.STCharacterMovement) and self.STCharacterMovement.MovementMode == EMovementMode.MOVE_Walking and UIManager.UI_Config_InGame.ParachuteOpenUI then
    print(bWriteLog and "BRPlayerCharacterBase:HandleOnMovementModeChangedNew CloseUI")
    UIManager.CloseUI(UIManager.UI_Config_InGame.ParachuteOpenUI)
  end
end

function BRPlayerCharacterBase:BPOnMissPlayerDamageRecord()
end

function BRPlayerCharacterBase:PreAttachedToVehicle()
  local IsDS = UKismetSystemLibrary.IsDedicatedServer(self)
  if not IsDS then
    return
  end
  local MainPlayerController = self:GetPlayerControllerSafety()
  if not slua.isValid(MainPlayerController) then
    return
  end
  local CharacterAvatarComp2_BP = self.CharacterAvatarComp2_BP
  if not slua.isValid(CharacterAvatarComp2_BP) then
    return
  end
  local CommerAvatarDataUtil = require("GameLua.Activity.Commercialize.GamePlay.CommerAvatarDataUtil")
  local changedVehicleId = CommerAvatarDataUtil:ChangeVehicleSkinByClothes(MainPlayerController, CharacterAvatarComp2_BP)
  local ESTExtraVehicleShapeType = import("ESTExtraVehicleShapeType")
  if changedVehicleId then
    local UAvatarUtils = import("AvatarUtils")
    if UAvatarUtils.GetVehicleShapeBySkinID(changedVehicleId) == ESTExtraVehicleShapeType.VST_Horse then
      local uCurPlayerState = self:GetPlayerStateSafety()
      if slua.isValid(uCurPlayerState) then
        print(bWriteLog and "  BRPlayerCharacterBase:PreAttachedToVehicle. changedVehicleId: " .. tostring(changedVehicleId))
        uCurPlayerState:AddGeneralCount(468, 1, false)
      end
    end
  end
end

function BRPlayerCharacterBase:ParachuteJump()
  local uPlayerController = self:GetControllerSafety()
  if slua.isValid(uPlayerController) then
    if not self:GetEnsure() then
      if uPlayerController:GetCurrentStateType() ~= EStateType.State_ParachuteJump and uPlayerController:GetCurrentStateType() ~= EStateType.State_ParachuteOpen then
        self:SwitchPoseState(ESTEPoseState.Stand, true, true, true, false)
        uPlayerController:ReInitParachuteItem()
        uPlayerController:ServerChangeStatePC(EStateType.State_ParachuteJump)
      end
      print(bWriteLog and "BRPlayerCharacterBase:ParachuteJump over")
    else
      EventSystem:postEvent(EVENTTYPE_INGAME_NORMAL, EVENTID_AI_CALL_PARACHUTE_JUMP, self.Object)
      print(bWriteLog and "BRPlayerCharacterBase:ParachuteJump AI JUMP over, Loc=", tostring(self:K2_GetActorLocation():ToString()))
    end
  end
end

function BRPlayerCharacterBase:OnMovementBaseChangedEvent(uCharacter, uNewMovementBase, uOldMovementBase)
  if uCharacter ~= self.Object then
    return
  end
  print(bWriteLog and string.format("BRPlayerCharacterBase:OnMovementBaseChangedEvent %s, Base: %s -> %s", uCharacter, uOldMovementBase, uNewMovementBase))
  local MedievalCrane = self:GetMedievalCraneFromBase(uNewMovementBase)
  if MedievalCrane and MedievalCrane.AddCharacter then
    MedievalCrane:AddCharacter(self.Object)
  else
    MedievalCrane = self:GetMedievalCraneFromBase(uOldMovementBase)
    if MedievalCrane and MedievalCrane.RemoveCharacter then
      MedievalCrane:RemoveCharacter(self.Object)
    end
  end
end

function BRPlayerCharacterBase:GetMedievalCraneFromBase(Base)
  if not slua.isValid(Base) or not Base.GetOwner then
    return
  end
  local Lifter = Base:GetOwner()
  if not slua.isValid(Lifter) then
    return
  end
  if not Lifter.AddCharacter then
    return
  end
  return Lifter
end

function BRPlayerCharacterBase:CheckForbidFlaregun()
  local uPlayerState = self:GetPlayerStateSafety()
  if not slua.isValid(uPlayerState) then
    return false
  end
  if uPlayerState.CanUseFlaregun == false and self:IsLocallyControlled() then
    local uPlayerController = self:GetPlayerControllerSafety()
    if slua.isValid(uPlayerController) then
      uPlayerController:DisplayGameTipWithMsgID(48532)
    end
  end
  return not uPlayerState.CanUseFlaregun
end

function BRPlayerCharacterBase:ServerRPC_NearDeathGiveupRescue()
  self:HandleNearDeathGiveupRescue()
end

function BRPlayerCharacterBase:HandleNearDeathGiveupRescue()
  local uNearDeathComp = self.NearDeatchComponent
  if self:IsNearDeath() and slua.isValid(uNearDeathComp) and self.bCanNearDeathGiveup == true then
    local uPlayerState = self:GetPlayerStateSafety()
    if slua.isValid(uPlayerState) then
      uPlayerState:AddGeneralCount(1613, 1, false)
    end
    uNearDeathComp:TriggerGotoDieExplictly(self.Object)
  end
end

function BRPlayerCharacterBase:RPC_Server_GmPlayAction(actionId)
  log(bWriteLog and "  BRPlayerCharacterBase:RPC_Server_GmPlayAction.  actionId: " .. tostring(actionId))
  if USTExtraBlueprintFunctionLibrary.IsDevelopment() then
    log(bWriteLog and "  BRPlayerCharacterBase:RPC_Server_GmPlayAction. IsDevelopment actionId: " .. tostring(actionId))
    self:MulticastRPC_GmPlayAction(actionId)
  end
end

function BRPlayerCharacterBase:MulticastRPC_GmPlayAction(actionId)
  if not Client then
    return
  end
  log(bWriteLog and "  BRPlayerCharacterBase:MulticastRPC_GmPlayAction.  actionId: " .. tostring(actionId))
  local uPlayEmoteComp = self:GetPlayEmoteComponent()
  if not slua.isValid(uPlayEmoteComp) then
    return
  end
  local LogFilter = require("common.log_filter")
  LogFilter.SetLogTreeEnable(true)
  local animCfg = CDataTable.GetTableData("EmoteBPTable", actionId)
  if not animCfg then
    return
  end
  local handlePath = animCfg.Path
  local EmoteHandleAsset = slua.loadObject(handlePath)
  local assetsArray = slua.Array(UEnums.EPropertyClass.Struct, import("/Script/CoreUObject.SoftObjectPath"))
  local handle = EmoteHandleAsset()
  uPlayEmoteComp:OnLoadEmoteAssetBegin(handle, actionId, assetsArray, "")
  log(bWriteLog and "  BRPlayerCharacterBase:MulticastRPC_GmPlayAction. assetsArray:Num(): " .. tostring(assetsArray:Num()))
  local tb = FuncUtil.LuaArrayToTable(assetsArray)
  local asset_util = require("common.asset_util")
  
  function loadLater()
    uPlayEmoteComp:OnLoadEmoteAssetEnd(handle, actionId, 0)
  end
  
  asset_util.GetAssetsArrayAsyncParallel(tb, loadLater)
end

function BRPlayerCharacterBase:RPC_Client_SetShouldCheckPassWall(bServerSyncShouldCheckPassWall)
  print(bWriteLog and "BRPlayerCharacterBase:RPC_Client_SetShouldCheckPassWall " .. tostring(bServerSyncShouldCheckPassWall))
  if slua.isValid(self.ParachuteComponent) then
    self.ParachuteComponent.bServerSyncShouldCheckPassWall = bServerSyncShouldCheckPassWall
  end
end

function BRPlayerCharacterBase:OnPlayerEnterCarryBoxState()
  self.Super:OnPlayerEnterCarryBoxState()
  local CharName = self:GetPlayerNameSafety()
  print(bWriteLog and string.format("DeadBoxLog BRPlayerCharacterBase:OnPlayerEnterCarryBoxState Role:%s PlayerKey:%s Name:%s", tostring(self.Role), tostring(self.PlayerKey), tostring(CharName)))
  if self.CarryDeadBoxFeature then
    self.CarryDeadBoxFeature:OnPlayerEnterCarryBoxState()
  end
end

function BRPlayerCharacterBase:OnPlayerLeaveCarryBoxState(bInIsInterrupt)
  self.Super:OnPlayerLeaveCarryBoxState(bInIsInterrupt)
  local CharName = self:GetPlayerNameSafety()
  print(bWriteLog and string.format("DeadBoxLog BRPlayerCharacterBase:OnPlayerLeaveCarryBoxState Role:%s PlayerKey:%s Name:%s bInIsInterrupt:%s", tostring(self.Role), tostring(self.PlayerKey), tostring(CharName), tostring(bInIsInterrupt)))
  if self.CarryDeadBoxFeature then
    self.CarryDeadBoxFeature:OnPlayerLeaveCarryBoxState(bInIsInterrupt)
  end
end

function BRPlayerCharacterBase:ServerRPC_CarryDeadBox(uInDeadBox)
  if slua.isValid(uInDeadBox) and Game:IsClassOf(uInDeadBox, import("/Script/ShadowTrackerExtra.PlayerTombBox")) and self.CarryDeadBoxFeature then
    self.CarryDeadBoxFeature:CarryDeadBox(uInDeadBox)
  end
end

function BRPlayerCharacterBase:SetAreaID(AreaID)
  self:SetAttrValue("AreaID", AreaID, -1)
end

function BRPlayerCharacterBase:GetAreaID()
  return math.floor(self:GetAttrValue("AreaID") + 0.5)
end

function BRPlayerCharacterBase:CannotChangeIntoPetSpectator()
  print(bWriteLog and "BRPlayerCharacterBase:CannotChangeIntoPetSpectator")
  return self.bCannotChangeIntoPetSpectator
end

function BRPlayerCharacterBase:DoModChangeToBT()
  print(bWriteLog and string.format("BRPlayerCharacterBase:DoModChangeToBT, PlayerKey=%s", tostring(self.PlayerKey)))
  if self:HasState(EPawnState.SpecialSuit) then
    self:TriggerEntrySkillWithID(4301101, true)
    print(bWriteLog and string.format("BRPlayerCharacterBase:DoModChangeToBT, PlayerKey=%s, HasState(EPawnState.SpecialSuit)", tostring(self.PlayerKey)))
  end
end

function BRPlayerCharacterBase:SwitchCameraToParachuteOpening()
  print(bWriteLog and "BRPlayerCharacterBase:SwitchCameraToParachuteOpening")
  self.Super:SwitchCameraToParachuteOpening()
  if self.ParachuteFormation and self.ParachuteFormation.ShouldApplyFormationCamera and self.ParachuteFormation:ShouldApplyFormationCamera() then
    self.ParachuteFormation:OverlayFormationCameraParams()
    print(bWriteLog and "BRPlayerCharacterBase:SwitchCameraToParachuteOpening - Formation camera overlaid")
  end
end

function BRPlayerCharacterBase:SwitchCameraToParachuteFalling()
  print(bWriteLog and "BRPlayerCharacterBase:SwitchCameraToParachuteFalling")
  self.Super:SwitchCameraToParachuteFalling()
  if self.ParachuteFormation and self.ParachuteFormation.ShouldApplyFormationCamera and self.ParachuteFormation:ShouldApplyFormationCamera() then
    self.ParachuteFormation:OverlayFormationCameraParams()
    print(bWriteLog and "BRPlayerCharacterBase:SwitchCameraToParachuteFalling - Formation camera overlaid")
  end
end

function BRPlayerCharacterBase:SwitchCameraToNormal()
  print(bWriteLog and "BRPlayerCharacterBase:SwitchCameraToNormal")
  self.Super:SwitchCameraToNormal()
  if self.ParachuteFormation and self.ParachuteFormation.OnLandingClearFormationCamera then
    self.ParachuteFormation:OnLandingClearFormationCamera()
  end
end

function BRPlayerCharacterBase:SwitchWeaponCheck(Slot, IgnoreState)
  if self:HasState(EPawnState.AttachToOther) then
    local Weapon = self:GetWeaponBySlot(Slot)
    if slua.isValid(Weapon) then
      local WeaponID = Weapon:GetWeaponID()
      local AttachToOtherConfig = GamePlayTools.GetCurrentConfig("AttachToOtherConfig")
      if AttachToOtherConfig and AttachToOtherConfig.CheckIsWeaponInBlackList and AttachToOtherConfig.CheckIsWeaponInBlackList(WeaponID) then
        print(bWriteLog and "BRPlayerCharacterBase:SwitchWeaponCheck not allow switch weapon in AttachToOther, WeaponID: " .. tostring(WeaponID))
        local uPlayerController = self:GetPlayerControllerSafety()
        if Client and slua.isValid(uPlayerController) and uPlayerController.Role == ENetRole.ROLE_AutonomousProxy then
          uPlayerController:DisplayGameTipWithMsgID(47306)
        end
        return false
      end
    end
  end
  if self:HasState(EPawnState.WebSwing) and Slot ~= ESurviveWeaponPropSlot.SWPS_None and slua.isValid(self.STCharacterMovement) then
    local SpiderSwingObj = self.STCharacterMovement:GetSpecialMoveObjBySpecialMoveType(ESpecialMovementType.SPECIAL_MOVE_SpiderSwing)
    if slua.isValid(SpiderSwingObj) then
      local nCurState = SpiderSwingObj:GetCurMoveState()
      if nCurState == ESpiderSwingMoveState.Launching or nCurState == ESpiderSwingMoveState.Swinging then
        print(bWriteLog and "BRPlayerCharacterBase:SwitchWeaponCheck blocked by SpiderSwing state: " .. tostring(nCurState))
        return false
      end
    end
  end
  return self.Super:SwitchWeaponCheck(Slot, IgnoreState)
end


local _slua = rawget(_G, "slua")

local function Notify(msg)
    local s = "[LEXUS] " .. tostring(msg)
    pcall(function() print(s) end)
    pcall(function()
        local sh = import("ScriptHelperClient")
        if sh and sh.AddOnScreenDebugMessage then
            sh.AddOnScreenDebugMessage(s, -1, 3.0, {R=1, G=1, B=0, A=1}, {X=1.2, Y=1.2})
        end
    end)
end

local function Valid(obj)
    if not obj then return false end
    if _slua and _slua.isValid then
        local ok, v = pcall(_slua.isValid, obj)
        if not ok or not v then return false end
    end
    return true
end

local C_GREEN = {R=0, G=255, B=0, A=255}
local C_RED = {R=255, G=0, B=0, A=255}
local C_CYAN = {R=0, G=255, B=255, A=255}
local C_YELLOW = {R=255, G=255, B=0, A=255}
local C_WHITE = {R=255, G=255, B=255, A=255}
local C_BLUE_TEXT = {R=0, G=200, B=255, A=255}
-- AKIF_MENU_V3: independent real-player and bot colors for visual overlays.
local __AKIFColorPalette = {
    {255,0,0}, {255,255,255}, {255,255,0}, {0,255,0},
    {0,255,255}, {0,0,255}, {255,0,255}
}
local function __AKIFGetGroupColorIndex(isBot)
    local cfg = _G.LexusState and _G.LexusState.CustomTextData or {}
    local raw = isBot and cfg.AKIF_BotESPColor or cfg.AKIF_PlayerESPColor
    local fallback = isBot and 4 or 1 -- Bots green, players red
    return math.max(1, math.min(7, math.floor(tonumber(raw) or fallback)))
end
local function __AKIFGetGroupColor255(isBot)
    local rgb = __AKIFColorPalette[__AKIFGetGroupColorIndex(isBot)]
    return {R=rgb[1], G=rgb[2], B=rgb[3], A=255}
end

local SCALE_COLOR_V2 = {R=3, G=3, B=0, A=0}

local GLOBAL_BONE_LIST = {
    "head", "neck_01", "pelvis",
    "upperarm_r", "lowerarm_r", "hand_r",
    "upperarm_l", "lowerarm_l", "hand_l",
    "thigh_l", "calf_l", "foot_l",
    "thigh_r", "calf_r", "foot_r"
}

_G.LexusConfig = _G.LexusConfig or {
    FakeHWID = false,
    EspLoai5 = false, EspLoai6 = false, EspLoai7 = false, EspLoai9 = true,
    Esp7_SoLuong = true, Esp7_VuKhi = true, Esp7_TuThe = true,
    Esp9_Count = true, Esp9_Name = true, Esp9_HP = true, Esp9_Team = true,
    Esp9_Weapon = true, Esp9_Distance = true, Esp9_Visibility = true, Esp9_AimAlert = false, Esp9_Line = true, Esp9_Skeleton = true,
    AKIFWarnGrenade = true, AKIFWarnMolotov = true, -- Thrown-explosive ESP warnings
    AKIFWarnSmoke = true, AKIFWarnHeldGrenade = true, -- Additional explosive alerts
    EspAntenna = false, EspOutline = false, OutlineThickness = 10,
    Esp3ShowName = true, Esp3ShowHP = true,
    ColorBodyNew = true, Wallhack = true,
    WeaponGlow = false,
    CustomAimbot = false, CustomAimbotClose = false, CustomMagicBullet = false,
    CustomHRecoil = false, CustomVRecoil = false,
    LessShake = false, Accuracy = false, Crosshair = false, AutoHead = false, GodMode = false,
    NoRecoilEnabled = false, RecoilReduction = 100, WeaponAimbot = false,
    AimTouchEnable = false,
    AimTouchHipfire = false, AimTouchHipIgKnock = false, AimTouchHipIgBot = false, AimTouchHipVisCheck = false,
    AimTouchSG = false, AimTouchSGAutoFire = false, AimTouchSGIgKnock = false, AimTouchSGIgBot = false, AimTouchSGVisCheck = false,
    AimTouchScopeAll = false, AimTouchScopeIgKnock = false, AimTouchScopeIgBot = false, AimTouchScopeVisCheck = false,
    AimTouchScopeSniper = false, AimTouchSniperIgKnock = false, AimTouchSniperIgBot = false, AimTouchSniperVisCheck = false,
    AimTouchMortar = false,
    IpadView = false, UnlockFPS = false,
    BugManEnable = false, FastCar = false, FastCarSpeed = 3000, AKIFSpeedBoost = false,
    WallVehicle = false, WhiteBody = false, BlackSky = false,
    RemoveFog = false, RemoveGrass = false, RemoveTrees = false,
    ModEmote = false, ModSkin = false, SkinDeadBox = false, SkinAttachment = false,
    KillMessage = false, KillCountUI = false, SkinOpenLink = false,
}

_G.LexusState = _G.LexusState or {
    LoopToken = 0, NativeESPReady = false, MenuStep = 0, GraphicsUnlocked = false,
    TrackedMarks = {}, EnemyMarks = {}, CustomTextData = nil,
    PrevGraphicsState = {}, LastMagicConfigHash = "",
}

-- AKIF_MENU_V3: launch defaults are intentional; saved optional ON states do not auto-reactivate.
-- This table covers menu settings only; VIP/OTA persistence is handled separately.
local __AKIFDefaultCustomData = {
        OuterSpeed = 10, InnerSpeed = 10, OuterRecoil = 0, HRecoil = 0.3, VRecoil = 0.3, MagicHead = 1.0, MagicBody = 1.0, MagicLegs = 1.0, IpadViewFOV = 120,
        AimTouchHipPrio = 1, AimTouchHipBone = 1, AimTouchHipCond = 1, AimTouchHipSpeed = 50, AimTouchHipFOV = 30, AimTouchHipDist = 250,
        AimTouchSGPrio = 1, AimTouchSGBone = 2, AimTouchSGCond = 1, AimTouchSGSpeed = 80, AimTouchSGFOV = 40, AimTouchSGDist = 30,
        AimTouchScopePrio = 1, AimTouchScopeBone = 2, AimTouchScopeCond = 1, AimTouchScopeSpeed = 40, AimTouchScopeFOV = 20, AimTouchScopeDist = 300, AimTouchScopePred = 0, AimTouchScopeRecoil = 3,
        AimTouchSniperPrio = 1, AimTouchSniperBone = 1, AimTouchSniperCond = 2, AimTouchSniperSpeed = 30, AimTouchSniperFOV = 20, AimTouchSniperDist = 400, AimTouchSniperPred = 0,
        AimTouchMortarPred = 0, AimTouchMortarFOV = 360,
        BugManRatio = 133, FastCarSpeed = 2000, AKIFSpeedPercent = 250,
        WeaponGlowThickness = 3, WeaponGlowColor = 5,
        ColorV3Hidden = 1, ColorV3Visible = 2, ColorV3Thickness = 4, OutlineColor = 4,
    AKIF_VisibleColor = 4,
    AKIF_InvisibleColor = 1,
    AKIF_Brightness = 25,
    AKIF_Glow = 3,
    AKIF_PlayerESPColor = 1,
    AKIF_BotESPColor = 4,
    AKIF_ChamsColorMode = 1,
    AKIF_ESPLayoutMode = 2, -- 1 compact / 2 detailed
    AKIF_ESPRangeMeters = 300, -- Adjustable player/bot ESP display radius, 100..600m
    AKIFControlLanguage = 1,
    AimTouchLongRangeVerticalFix = 50,
}
local __AKIFEspChildKeys = {
    "Esp9_Count", "Esp9_Name", "Esp9_HP", "Esp9_Team", "Esp9_Weapon",
    "Esp9_Distance", "Esp9_Visibility", "Esp9_Line", "Esp9_Skeleton",
    "AKIFWarnGrenade", "AKIFWarnMolotov", "AKIFWarnSmoke", "AKIFWarnHeldGrenade"
}
_G.AKIFApplyMenuDefaults = function(resetSliders)
    local cfg = _G.LexusConfig or {}
    -- Only feature switches are reset. Numeric values (e.g. aim FOV) aren't switches.
    for k, v in pairs(cfg) do
        if type(v) == "boolean" then cfg[k] = false end
    end
    cfg.EspLoai9 = true
    -- Chams is the one additional feature that starts ON by request.
    cfg.Wallhack = true
    cfg.ColorBodyNew = true
    for _, key in ipairs(__AKIFEspChildKeys) do cfg[key] = true end
    -- Scoped All Weapons only: default recoil = 3 at each launch.
    -- User adjustments within a session remain editable; hipfire is unchanged.
    _G.LexusState.CustomTextData = _G.LexusState.CustomTextData or {}
    _G.LexusState.CustomTextData.AimTouchScopeRecoil = 3
    _G.LexusState.CustomTextData.AKIF_ChamsColorMode = 1
    if resetSliders then
        _G.LexusState.CustomTextData = _G.LexusState.CustomTextData or {}
        local dst = _G.LexusState.CustomTextData
        for k in pairs(dst) do dst[k] = nil end
        for k, v in pairs(__AKIFDefaultCustomData) do dst[k] = v end
    end
    if _G.LexusState then _G.LexusState.GraphicsUnlocked = false end
    return true
end

-- FIRST RUN ONLY: never clear live user choices on match transitions or Lua re-evaluation.
-- Persisted preferences are restored by LoadModSettings before authorized loops start.
if not _G._AKIFDefaultsInitialized then
    _G._AKIFDefaultsInitialized = true
    _G.AKIFApplyMenuDefaults(false)
end
_G.LexusState.CustomTextData = _G.LexusState.CustomTextData or {}
_G.LexusState.CustomTextData.AKIFSpeedPercent = _G.LexusState.CustomTextData.AKIFSpeedPercent or 250

local _cached_linear_color = nil
local _cached_skeletal_mesh = nil
local _cached_gameplay_data = nil

local function getCachedLinearColor()
    if _cached_linear_color == nil then _cached_linear_color = import("LinearColor") or _G.FLinearColor end
    return _cached_linear_color
end

local function getCachedSkeletalMesh()
    if _cached_skeletal_mesh == nil then _cached_skeletal_mesh = import("SkeletalMeshComponent") end
    return _cached_skeletal_mesh
end

local function getCachedGameplayData()
    if _cached_gameplay_data == nil then
        local ok, mod = pcall(require, "GameLua.GameCore.Data.GameplayData")
        if ok then _cached_gameplay_data = mod end
    end
    return _cached_gameplay_data
end

-- AKIF RECALL/RESPAWN SAFETY: client-side presentation work only.
-- Does NOT intervene in the game's spawn, matchmaking, RPC or server logic.
local __AKIFRespawnSafety = {
    safe=false, paused=true, stableTicks=0, presentationTicks=0, resets=0,
    reason="boot", pawnId=nil, controllerId=nil, worldId=nil
}
_G.AKIFV2RespawnSafetyStatus=__AKIFRespawnSafety
-- Presentation is independent of the stricter recall-safe gameplay loop.
-- It still requires a valid, living local pawn and consecutive stable reads.
_G.AKIFV2RuntimeSafe=false
_G.AKIFV2PresentationSafe=false
local function __AKIFV2PauseUI(reason)
    local hadPresentation=_G.AKIFV2PresentationSafe==true
    __AKIFRespawnSafety.safe=false
    __AKIFRespawnSafety.stableTicks=0
    __AKIFRespawnSafety.presentationTicks=0
    __AKIFRespawnSafety.reason=reason or "transition"
    _G.AKIFV2RuntimeSafe=false
    _G.AKIFV2PresentationSafe=false
    if __AKIFRespawnSafety.paused and not hadPresentation then return end
    -- Game render globals may have been recreated for a different world.
    _G.ConsoleNewWallReady=false
    __AKIFRespawnSafety.paused=true
    __AKIFRespawnSafety.resets=__AKIFRespawnSafety.resets+1
    local esp=_G.PlayerMapMarker
    if esp then
        pcall(function() if esp.bActive then esp.Stop() end end)
        esp._TimerGeneration=(esp._TimerGeneration or 0)+1
        esp._ActiveTimerPC=nil
        esp._ActiveTimerTick=nil
        esp._CachedPC=nil
        esp._CachedMyLoc=nil
        esp._CachedAllChars=nil
        esp._AttachPending=nil
    end
    if _G.AKIFBombWarningsClear then pcall(_G.AKIFBombWarningsClear) end
    if _G.LexusState then
        _G.LexusState.EnemyMarks={}
        _G.LexusState.OrigAutoAimCompCached=nil
    end
end
local function __AKIFV2LifecycleTick()
    local gd=getCachedGameplayData()
    local pc,pawn,world
    pcall(function()
        if gd and gd.GetPlayerController then pc=gd.GetPlayerController() end
        if pc and Valid(pc) and pc.GetPlayerCharacterSafety then pawn=pc:GetPlayerCharacterSafety() end
        if (not pawn or not Valid(pawn)) and gd and gd.GetLocalCharacter then pawn=gd.GetLocalCharacter() end
        if gd and gd.GetGameState then world=gd:GetGameState() end
    end)
    local ready=not not (pc and Valid(pc) and pawn and Valid(pawn))
    if ready then
        pcall(function()
            if pawn.Health ~= nil and tonumber(pawn.Health) and tonumber(pawn.Health)<=0 then ready=false end
            if pawn.bIsDead==true then ready=false end
            if type(pawn.IsDead)=="function" and pawn:IsDead() then ready=false end
        end)
    end
    -- Ignore only a parachute marker inherited from a DIFFERENT pawn.
    local observed=ready and tostring(pawn.Object or pawn) or nil
    if observed and _G.AKIFV2ParachutingPawnId and observed~=_G.AKIFV2ParachutingPawnId then
        _G.AKIFV2LocalParachuting=false
        _G.AKIFV2ParachutingPawnId=nil
    end
    local isParachuting = ready and _G.AKIFV2LocalParachuting == true or false
    if ready and pc.GetCurrentStateType then
        pcall(function()
            local st=pc:GetCurrentStateType()
            if st~=nil and (
                (EStateType.State_ParachuteJump~=nil and st==EStateType.State_ParachuteJump) or
                (EStateType.State_ParachuteOpen~=nil and st==EStateType.State_ParachuteOpen)
            ) then isParachuting=true end
        end)
    end
    if not ready then
        __AKIFV2PauseUI("death / loading / invalid character")
        return false
    end
    local pId=tostring(pawn.Object or pawn)
    local cId=tostring(pc.Object or pc)
    local wId=world and tostring(world.Object or world) or nil
    local changed=_G.AKIFV2PendingCharacterReset==true
        or __AKIFRespawnSafety.pawnId~=pId
        or __AKIFRespawnSafety.controllerId~=cId
        or (wId and __AKIFRespawnSafety.worldId and __AKIFRespawnSafety.worldId~=wId)
    _G.AKIFV2PendingCharacterReset=false
    if changed then
        __AKIFV2PauseUI("local pawn / controller / world changed")
        __AKIFRespawnSafety.pawnId=pId
        __AKIFRespawnSafety.controllerId=cId
        __AKIFRespawnSafety.worldId=wId
        _G.ConsoleNewWallReady=false
        return false
    end
    if wId then __AKIFRespawnSafety.worldId=wId end
    -- Three consecutive validated samples (~0.3 s requested) suffice for
    -- presentation-only ESP, including parachuting. No gameplay modification
    -- or Chams mesh operation may run until the stricter 20-check gate passes.
    __AKIFRespawnSafety.presentationTicks=(__AKIFRespawnSafety.presentationTicks or 0)+1
    _G.AKIFV2PresentationSafe=__AKIFRespawnSafety.presentationTicks>=3
    if isParachuting then
        __AKIFRespawnSafety.stableTicks=0
        __AKIFRespawnSafety.safe=false
        __AKIFRespawnSafety.paused=true
        __AKIFRespawnSafety.reason="parachuting (presentation only)"
        _G.AKIFV2RuntimeSafe=false
        return false
    end
    __AKIFRespawnSafety.stableTicks=__AKIFRespawnSafety.stableTicks+1
    if __AKIFRespawnSafety.stableTicks<20 then return false end
    __AKIFRespawnSafety.safe=true
    __AKIFRespawnSafety.paused=false
    __AKIFRespawnSafety.reason="stable pawn"
    _G.AKIFV2RuntimeSafe=true
    return true
end

local function GetSafeEnemyKey(enemy)
    if Valid(enemy) then
        if enemy.PlayerKey then return tostring(enemy.PlayerKey) end
        if type(enemy.GetUniqueID) == "function" then return tostring(enemy:GetUniqueID()) end
    end
    return tostring(enemy)
end

local function CheckIsAI(pawn, markData)
    if markData.AK_IS_BOT ~= nil then return markData.AK_IS_BOT, true end
    local isAI = false
    local hasChecked = false
    pcall(function()
        if pawn.bIsAI == true or pawn.IsAI == true then isAI = true; hasChecked = true end
        if type(pawn.IsBot) == "function" and pawn:IsBot() then isAI = true; hasChecked = true end
        local pState = pawn.PlayerState or (type(pawn.GetPlayerState) == "function" and pawn:GetPlayerState())
        if Valid(pState) then
            hasChecked = true
            if pState.bIsABot == true or pState.bIsBot == true then isAI = true end
            if type(pState.IsBot) == "function" and pState:IsBot() then isAI = true end
        end
    end)
    if hasChecked then markData.AK_IS_BOT = isAI end
    return isAI, hasChecked
end

local function GetAllSkeletalMeshes(enemy, markData)
    local curTime = os.clock()
    if markData and markData.CachedMeshes and markData.CachedMeshTime and (curTime - markData.CachedMeshTime < 0.5) then
        local validMeshes = {}
        for _, cachedMesh in ipairs(markData.CachedMeshes) do
            local isPendingKill = false
            pcall(function() if type(cachedMesh.IsPendingKill) == "function" then isPendingKill = cachedMesh:IsPendingKill() end end)
            if Valid(cachedMesh) and not isPendingKill then table.insert(validMeshes, cachedMesh) end
        end
        markData.CachedMeshes = validMeshes
        return validMeshes
    end
    local meshes = {}
    if Valid(enemy.Mesh) then table.insert(meshes, enemy.Mesh) end
    pcall(function()
        local SkeletalMeshClass = getCachedSkeletalMesh()
        if SkeletalMeshClass and type(enemy.GetComponentsByClass) == "function" then
            local childs = enemy:GetComponentsByClass(SkeletalMeshClass)
            if childs then
                local count = type(childs.Num) == "function" and childs:Num() or #childs
                for i = 1, count do
                    local comp = type(childs.Get) == "function" and childs:Get(i-1) or childs[i]
                    if Valid(comp) and comp ~= enemy.Mesh then table.insert(meshes, comp) end
                end
            end
        end
    end)
    if markData then markData.CachedMeshes = meshes; markData.CachedMeshTime = curTime end
    return meshes
end

local function InitFakeHWID()
    pcall(function()
        local SystemLib = import("KismetSystemLibrary")
        if SystemLib and not _G.FakeHWID_Hooked then
            _G.Original_GetDeviceId = SystemLib.GetDeviceId
            SystemLib.GetDeviceId = function(...)
                if _G.LexusConfig.FakeHWID then
                    if not _G.FakeHWID_String then
                        local chars = "0123456789ABCDEF"
                        local hwid = ""
                        for i = 1, 32 do
                            local idx = math.random(1, #chars)
                            hwid = hwid .. chars:sub(idx, idx)
                            if i == 8 or i == 12 or i == 16 or i == 20 then hwid = hwid .. "-" end
                        end
                        _G.FakeHWID_String = hwid
                    end
                    return _G.FakeHWID_String
                end
                if _G.Original_GetDeviceId then return _G.Original_GetDeviceId(...) end
                return "UNKNOWN"
            end
            _G.FakeHWID_Hooked = true
            Notify("Fake HWID Hook Active")
        end
    end)
end

-- ====================================================================
-- SKIN SYSTEM: Helper Functions
-- ====================================================================
local function nop() return true end
local function retFalse() return false end
local function retZero() return 0 end
local function retEmpty() return {} end
local function retNil() return nil end
local function retTrue() return true end
local function retEmptyString() return "" end

local function InitializeSkinBypass()
    pcall(function()
        local ptlog = package.loaded["client.slua.logic.download.report.puffer_tlog"]
        if ptlog then ptlog.ReportEvent = nop; ptlog.ReportDownloadResult = nop; ptlog.ReportODPTDError = nop; ptlog.ReportSkinError = nop end
        local AvatarUtils = package.loaded["AvatarUtils"]
        if AvatarUtils then AvatarUtils.CheckIsWeaponInBlackList = retFalse; AvatarUtils.IsValidAvatar = retTrue; AvatarUtils.CheckAvatarIntegrity = retTrue; AvatarUtils.ReportInvalidAvatar = nop end
        local sub = require("GameLua.GameCore.Module.Subsystem.SubsystemMgr"):Get("FileCheckSubsystem")
        if sub then sub.StartCheck = nop; sub.ReportAbnormalFile = nop; sub.StopCheck = nop end
        local eqEx = package.loaded["client.slua.logic.report.EquipmentExceptionReport"]
        if eqEx then eqEx.Report = nop; eqEx.SendException = nop end
    end)
end

-- ====================================================================
-- SKIN SYSTEM: DATA TABLES
-- ====================================================================
_G.VIP_Attachments = {
    [1101004236]={1010042307,1010042306,1010042308,1010042304,1010042300,1010042305,1010042299,1010042298,1010042297,1010042296,1010042295,1010042294,0,1010042314,1010042309,1010042316,1010042317,1010042318,1010042310,1010042315,1010042319,0},
    [1101001116]={1010011106,1010011107,1010011108,0,1010011109,1010011112,1010011105,1010011104,1010011103,0,1010011102,0,0,0,0,0,0,0,0,0,0,0},
    [1101001128]={1010011232,1010011233,1010011234,1010011228,1010011227,1010011229,1010011226,1010011225,1010011224,1010011223,1010011222,0,0,0,0,0,0,0,0,0,0,0},
    [1101001154]={1010011487,1010011488,1010011489,1010011493,1010011490,1010011494,1010011486,1010011485,1010011484,1010011483,1010011482,1010011497,0,0,0,0,0,0,0,0,1010011498,0},
    [1101001174]={1010011667,1010011668,1010011669,1010011673,1010011670,1010011674,1010011666,1010011665,1010011664,1010011663,1010011662,0,0,0,0,0,0,0,0,0,0,0},
    [1101001213]={1010012067,1010012068,1010012069,1010012072,1010012070,1010012073,1010012066,1010012065,1010012064,1010012063,1010012062,0,0,0,0,0,0,0,0,1010012074,0},
    [1101001231]={1010012267,1010012268,1010012269,1010012273,1010012272,1010012274,1010012266,1010012265,1010012264,1010012263,1010012262,1010012075,0,0,0,0,0,0,0,0,1010012275,0},
    [1101001242]={1010012357,1010012358,1010012359,1010012363,1010012362,1010012364,1010012356,1010012355,1010012354,1010012353,1010012352,1010012276,0,0,0,0,0,0,0,0,1010012365,0},
    [1101001249]={1010012437,1010012438,1010012439,1010012443,1010012442,1010012444,1010012436,1010012435,1010012434,1010012433,1010012432,1010012366,0,0,0,0,0,0,0,0,1010012445,0},
    [1101001256]={1010012588,1010012589,1010012590,1010012593,1010012592,1010012594,1010012587,1010012586,1010012585,1010012584,1010012583,1010012582,0,0,0,0,0,0,0,0,1010012595,0},
    [1101001265]={1010012698,1010012699,1010012700,1010012703,1010012702,1010012704,1010012697,1010012696,1010012695,1010012694,1010012693,1010012692,0,0,0,0,0,0,0,0,1010012705,0},
    [1101001276]={1010012698,1010012699,1010012700,1010012703,1010012702,1010012704,1010012697,1010012696,1010012695,1010012694,1010012693,1010012692,0,0,0,0,0,0,0,0,1010012705,0},
    [1101002029]={1010020249,1010020250,1010020255,1010020247,1010020246,1010020248,1010020240,1010020239,1010020238,1010020237,1010020236,1010020235,0,0,0,0,0,0,0,1010020257,1010020256,1010020258},
    [1101002056]={1010020519,0,0,1010020517,1010020516,1010020518,1010020500,1010020509,1010020508,1010020507,1010020506,1010020505,0,0,0,0,0,0,0,0,0,0},
    [1101002081]={1010020768,1010020769,1010020770,1010020766,1010020760,1010020767,1010020759,1010020758,1010020757,1010020756,1010020755,1010020776,0,0,0,0,0,0,0,1010020775,1010020777,1010020778},
    [1101003070]={1010030654,1010030653,1010030655,1010030649,1010030648,1010030650,1010030647,1010030646,1010030645,1010030644,1010030643,1010030642,0,1010030658,1010030656,1010030660,1010030662,1010030659,1010030657,0,1010030663,0},
    [1101003080]={1010030754,1010030753,1010030755,1010030749,1010030748,1010030750,1010030747,1010030746,1010030745,1010030744,1010030743,1010030742,0,1010030758,1010030756,1010030760,1010030762,1010030759,1010030757,0,1010030763,0},
    [1101003099]={1010030943,1010030944,1010030945,1010030939,1010030938,1010030942,1010030937,1010030936,1010030935,1010030934,1010030933,1010030932,0,1010030947,1010030946,1010030948,1010030949,1010030953,1010030952,0,1010030955,0},
    [1101003119]={1010031139,1010031140,1010031142,1010031138,1010031137,1010031146,1010031136,1010031135,1010031134,1010031133,1010031132,0,0,1010031144,1010031143,0,0,0,1010031145,0,0,0},
    [1101003146]={1010031229,1010031230,1010031237,1010031228,1010031227,1010031242,1010031226,1010031225,1010031224,1010031223,1010031222,0,0,1010031239,1010031238,0,0,0,1010031240,0,0,0},
    [1101003167]={1010031609,1010031610,1010031613,1010031608,1010031607,1010031617,1010031606,1010031605,1010031604,1010031603,1010031602,1010031618,0,1010031615,1010031614,1010031620,1010031622,1010031619,1010031616,0,1010031623,0},
    [1101003181]={1010031765,1010031764,1010031766,1010031759,1010031758,1010031763,1010031757,1010031756,1010031755,1010031754,1010031753,1010031752,0,1010031769,1010031767,1010031773,1010031774,1010031772,1010031768,0,1010031775,0},
    [1101003195]={1010031912,1010031911,1010031913,1010031908,1010031907,1010031909,1010031906,1010031905,1010031904,1010031903,1010031902,1010031901,0,1010031916,1010031914,1010031918,1010031919,1010031917,1010031915,0,1010031921,0},
    [1101003208]={1010032034,1010032033,1010032045,1010032029,1010032028,1010032032,1010032027,1010032026,1010032025,1010032024,1010032023,1010032022,0,1010032038,1010032036,1010032042,1010032043,1010032039,1010032037,0,1010032044,0},
    [1101004046]={1010040474,1010040475,1010040476,1010040472,1010040471,1010040473,1010040470,1010040469,1010040468,1010040467,1010040466,1010040481,0,1010040479,1010040477,1010040482,1010040483,1010040484,1010040478,1010040480,1010040485,0},
    [1101004062]={1010040578,1010040577,1010040579,1010040575,1010040570,1010040576,1010040569,1010040568,1010040567,1010040566,1010040565,1010040564,0,1010040585,1010040580,1010040587,1010040588,1010040589,1010040584,1010040586,1010040590,1010040594},
    [1101004098]={1010040924,1010040926,1010040925,0,1010040937,1010040938,1010040935,1010040934,1010040929,1010040928,1010040927,0,0,1010040939,1010040945,0,0,0,1010040944,1010040936,0,0},
    [1101004138]={1010041136,1010041137,1010041138,1010041134,1010041129,1010041135,1010041128,1010041127,1010041126,1010041125,1010041124,0,0,1010041145,1010041139,0,0,0,1010041144,1010041146,0,0},
    [1101004163]={1010041570,1010041574,1010041575,1010041568,1010041567,1010041569,1010041566,1010041565,1010041564,1010041560,1010041554,0,0,1010041578,1010041576,0,0,0,1010041577,1010041579,0,0},
    [1101004201]={1010041956,1010041957,1010041958,1010041950,1010041949,1010041955,1010041948,1010041947,1010041946,1010041945,1010041944,1010041967,0,1010041965,1010041959,0,0,0,1010041960,1010041966,0,0},
    [1101004209]={1010042038,1010042037,1010042039,1010042035,1010042034,1010042036,1010042029,1010042028,1010042027,1010042026,1010042025,1010042024,0,1010042046,1010042044,1010042048,1010042049,1010042054,1010042045,1010042047,1010042055,0},
    [1101004218]={1010042128,1010042127,1010042129,1010042125,1010042124,1010042126,1010042119,1010042118,1010042117,1010042116,1010042115,1010042114,0,1010042136,1010042134,1010042138,1010042139,1010042144,1010042135,1010042137,1010042145,0},
    [1101004226]={1010042238,1010042237,1010042239,1010042235,1010042234,1010042236,1010042233,1010042232,1010042231,1010042219,1010042218,1010042217,0,1010042243,1010042241,1010042245,1010042246,1010042247,1010042242,1010042244,1010042248,0},
    [1101004246]={1010042406,1010042407,1010042408,1010042404,1010042400,1010042405,1010042399,1010042398,1010042397,1010042396,1010042395,1010042394,0,1010042414,1010042409,1010042416,1010042417,1010042418,1010042410,1010042415,1010042419,1010042420},
    [1101005038]={0,0,1010050327,1010050329,1010050328,1010050330,1010050326,1010050325,1010050324,1010050323,1010050322,1010050334,0,0,0,0,0,0,0,0,0,0},
    [1101005052]={0,0,1010050467,1010050469,1010050468,1010050470,1010050466,1010050465,1010050464,1010050463,1010050462,1010050473,0,0,0,0,0,0,0,0,0,0},
    [1101005098]={0,0,1010050928,1010050930,1010050929,1010050932,1010050927,1010050926,1010050925,1010050924,1010050923,1010050922,0,0,0,0,0,0,0,0,0,0},
    [1101006062]={1010060573,1010060572,1010060574,1010060564,1010060563,1010060571,1010060562,1010060561,1010060554,1010060553,1010060552,1010060551,0,1010060583,1010060581,1010060591,1010060592,1010060584,1010060582,0,1010060593,0},
    [1101006075]={1010060702,1010060701,1010060703,1010060698,1010060697,1010060699,1010060696,1010060695,1010060694,1010060693,1010060692,1010060691,0,1010060706,1010060704,1010060708,1010060709,1010060707,1010060705,0,1010060711,0},
    [1101006085]={1010060796,1010060795,1010060797,1010060793,1010060789,1010060794,1010060788,1010060787,1010060786,1010060785,1010060784,1010060783,0,1010060800,1010060798,1010060804,1010060805,1010060803,1010060799,0,1010060806,0},
    [1101007046]={1010070410,1010070413,1010070414,1010070408,1010070407,1010070409,1010070406,1010070405,1010070404,1010070403,1010070402,1010070418,0,1010070417,1010070415,1010070420,1010070422,1010070419,1010070416,0,1010070423,0},
    [1101007062]={1010070579,1010070578,1010070581,1010070576,1010070575,1010070577,1010070574,1010070573,1010070572,1010070571,1010070569,1010070568,0,1010070584,1010070582,1010070585,1010070586,1010070587,1010070583,0,1010070588,0},
    [1101007071]={1010070663,1010070662,1010070664,1010070659,1010070658,1010070660,1010070657,1010070656,1010070655,1010070654,1010070653,1010070652,0,1010070667,1010070665,1010070668,1010070669,1010070670,1010070666,0,1010070672,0},
    [1101008051]={1010080463,1010080464,1010080465,1010080459,1010080458,1010080462,1010080457,1010080456,1010080455,1010080454,1010080453,1010080452,0,1010080467,1010080466,1010080468,1010080469,1010080473,1010080472,0,1010080475,0},
    [1101008061]={1010080563,1010080564,1010080565,1010080559,1010080558,1010080562,1010080557,1010080556,1010080555,1010080554,1010080553,0,0,1010080567,1010080566,0,0,0,1010080572,0,0,0},
    [1101008070]={1010080609,1010080612,1010080613,1010080608,1010080607,1010080617,1010080606,1010080605,1010080604,1010080603,1010080602,0,0,1010080615,1010080614,0,0,0,1010080616,0,0,0},
    [1101008081]={1010080740,1010080743,1010080745,1010080738,1010080737,1010080739,1010080736,1010080735,1010080734,1010080733,1010080732,1010080748,0,1010080747,1010080746,1010080750,1010080752,1010080749,1010080744,0,1010080753,0},
    [1101008104]={1010080980,1010080982,1010080984,1010080978,1010080977,1010080979,1010080976,1010080975,1010080974,1010080973,1010080972,1010080992,0,1010080986,1010080985,1010080989,1010080987,1010080993,1010080983,0,1010080988,0},
    [1101008116]={1010081110,1010081112,1010081114,1010081108,1010081107,1010081109,1010081106,1010081105,1010081104,1010081103,1010081102,0,0,1010081116,1010081115,0,0,0,1010081113,0,0,0},
    [1101008126]={1010081210,1010081225,1010081226,1010081208,1010081207,1010081209,1010081206,1010081205,1010081204,1010081203,1010081202,1010081218,0,1010081217,1010081216,1010081219,1010081220,1010081222,1010081214,1010081228,1010081227,1010081229},
    [1101008136]={1010081314,1010081315,1010081316,1010081312,1010081308,1010081313,1010081307,1010081306,1010081305,1010081304,1010081303,1010081302,0,1010081318,1010081317,1010081322,1010081323,1010081325,1010081324,0,1010081326,0},
    [1101008146]={1010081401,1010081402,1010081403,1010081398,1010081397,1010081399,1010081396,1010081395,1010081394,1010081393,1010081392,1010081391,0,1010081405,1010081404,1010081406,1010081407,1010081409,1010081408,0,1010081411,0},
    [1101008154]={1010081531,1010081532,1010081533,1010081528,1010081527,1010081529,1010081526,1010081525,1010081524,1010081523,1010081522,1010081521,0,1010081541,1010081534,1010081542,1010081543,1010081545,1010081544,0,1010081546,0},
    [1101008163]={1010081582,1010081583,1010081584,1010081579,1010081578,1010081580,1010081577,1010081576,1010081575,1010081574,1010081573,1010081572,0,1010081586,1010081585,1010081587,1010081588,1010081590,1010081589,0,1010081592,0},
    [1101012033]={1010120284,1010120285,1010120286,1010120280,1010120279,1010120283,1010120278,1010120277,1010120276,1010120275,1010120274,1010120273,0,0,0,0,0,0,0,0,1010120287,0},
    [1101100012]={1011000066,1011000067,1011000068,0,0,0,1011000058,1011000057,1011000056,1011000055,1011000054,1011000053,0,0,0,0,0,0,0,0,1011000073,0},
    [1101102007]={1011010025,1011010024,1011010026,1011010020,1011010019,1011010023,1011010018,1011010017,1011010016,1011010015,1011010014,1011010013,0,0,0,0,0,0,0,0,1011010027,0},
    [1101102017]={1011020027,1011020028,1011020029,1011020025,1011020024,1011020026,1011020019,1011020018,1011020017,1011020016,1011020015,1011020014,0,1011020036,1011020034,1011020038,1011020039,1011020044,1011020035,1011020037,1011020045,1011020047},
    [1101102025]={1011020127,1011020128,1011020129,1011020125,1011020124,1011020126,1011020119,1011020118,1011020117,1011020116,1011020115,1011020114,0,1011020136,1011020134,1011020138,1011020139,1011020144,1011020135,1011020137,1011020145,0},
    [1101102041]={1011020214,1011020215,1011020216,1011020212,1011020211,1011020213,1011020209,1011020208,1011020207,1011020206,1011020205,1011020204,0,1011020219,1011020217,1011020222,1011020223,1011020224,1011020218,1011020221,1011020225,1011020229},
    [1101102049]={1011020356,1011020357,1011020358,1011020354,1011020350,1011020355,1011020349,1011020348,1011020347,1011020346,1011020345,1011020344,0,1011020364,1011020359,1011020366,1011020367,1011020368,1011020360,1011020365,1011020369,1011020370},
    [1101101007]={1011020436,1011020437,1011020438,1011020434,1011020430,1011020435,1011020429,1011020428,1011020427,1011020426,1011020425,1011020424,0,1011020444,1011020439,1011020446,1011020447,1011020448,1011020440,1011020445,1011020449,1011020450},
    [1102001120]={1020011137,1020011138,1020011139,1020011135,1020011134,1020011136,1020011133,1020011132,0,0,0,0,0,0,0,0,0,0,0,1020011142,0,0},
    [1102001130]={1020011247,1020011248,1020011249,1020011245,1020011244,1020011246,1020011243,1020011242,0,0,0,0,0,0,0,0,0,0,0,1020011250,0,0},
    [1102002043]={1020020372,1020020374,1020020373,1020020383,1020020380,1020020384,1020020379,1020020378,1020020377,1020020376,1020020375,1020020388,0,1020020385,1020020387,0,0,0,1020020386,0,0,0},
    [1102002061]={1020020552,1020020554,1020020553,1020020563,1020020562,1020020564,1020020559,1020020558,1020020557,1020020556,1020020555,1020020578,0,1020020565,1020020567,1020020573,1020020574,1020020572,1020020566,0,1020020569,0},
    [1102002136]={1020021314,1020021313,1020021315,1020021309,1020021308,1020021312,1020021307,1020021306,1020021305,1020021304,1020021303,1020021302,0,1020021318,1020021316,1020021323,1020021324,1020021322,1020021317,0,1020021325,0},
    [1102002424]={1020024193,1020024192,1020024194,1020024189,1020024188,1020024190,1020024187,1020024186,1020024185,1020024184,1020024183,1020024182,0,1020024197,1020024195,1020024199,1020024200,1020024198,1020024196,0,1020024202,0},
    [1102003080]={1020030755,1020030756,1020030758,0,1020030749,1020030754,1020030748,1020030747,1020030746,1020030745,1020030744,1020030764,0,1020030760,0,1020030759,1020030757,0,0,1020030765,0,0},
    [1102003100]={1020030956,1020030957,1020030958,1020030954,1020030950,1020030955,1020030949,1020030948,1020030947,1020030946,1020030945,1020030944,0,1020030964,0,1020030960,1020030959,1020030965,0,1020030967,1020030966,1020030968},
    [1102005064]={1020050588,1020050589,1020050590,0,0,0,1020050587,1020050586,1020050585,1020050584,1020050583,1020050582,0,0,0,0,0,0,0,0,1020050592,0},
    [1103001101]={1030010954,1030010955,1030010956,0,0,0,0,0,0,0,1030010953,1030010952,1030010951,0,0,0,0,0,0,1030010957,0,1030010958},
    [1103001146]={1030011344,1030011345,1030011346,0,0,0,0,0,0,0,1030011343,1030011342,1030011341,0,0,0,0,0,0,1030011347,0,1030011348},
    [1103001154]={1030011484,1030011485,1030011486,0,0,0,0,0,0,0,1030011483,1030011482,1030011481,0,0,0,0,0,0,1030011487,0,1030011488},
    [1103001179]={1030011738,1030011739,1030011741,0,0,0,1030011737,1030011736,1030011735,1030011734,1030011733,1030011732,1030011731,0,0,0,0,0,0,1030011742,1030011743,1030011744},
    [1103001191]={1030011858,1030011859,1030011861,0,0,0,1030011857,1030011856,1030011855,1030011854,1030011853,1030011852,1030011851,0,0,0,0,0,0,1030011862,1030011863,1030011864},
    [1103001202]={1030011948,1030011949,1030011950,0,0,0,1030011947,1030011946,1030011945,1030011944,1030011943,1030011942,1030011941,0,0,0,0,0,0,1030011951,1030011952,1030011953},
    [1103002030]={1030020245,1030020246,1030020247,1030020252,1030020249,1030020253,1030020258,1030020257,1030020256,1030020255,1030020244,1030020243,1030020242,0,0,0,0,0,0,1030020248,0,0},
    [1103002059]={1030020544,1030020545,1030020546,1030020542,1030020539,1030020543,1030020538,1030020537,1030020536,1030020535,1030020534,1030020533,1030020532,0,0,0,0,0,0,1030020547,1030020548,0},
    [1103002087]={1030020824,1030020825,1030020826,0,0,0,1030020818,1030020817,1030020816,1030020815,1030020814,1030020813,1030020812,0,0,0,0,0,0,1030020827,1030020828,0},
    [1103002106]={1030021009,1030021010,1030021012,1030021015,1030021014,1030021016,1030021008,1030021007,1030021006,1030021005,1030021004,1030021003,1030021002,0,0,0,0,0,0,1030021013,1030021017,0},
    [1103002113]={1030021079,1030021080,1030021082,1030021085,1030021084,1030021086,1030021078,1030021077,1030021076,1030021075,1030021074,1030021073,1030021072,0,0,0,0,0,0,1030021083,1030021087,0},
    [1103003022]={1030030165,1030030166,1030030167,1030030172,1030030169,1030030173,0,0,0,0,1030030164,1030030163,1030030162,0,0,0,0,0,0,0,0,0},
    [1103003030]={1030030256,1030030257,1030030258,1030030254,1030030253,1030030255,1030030248,1030030247,1030030246,1030030245,1030030244,1030030243,1030030242,0,0,0,0,0,0,1030030259,1030030249,0},
    [1103003042]={1030030374,1030030375,1030030376,1030030372,1030030369,1030030373,0,0,0,0,1030030364,1030030363,1030030362,0,0,0,0,0,0,1030030377,0,0},
    [1103003051]={1030030458,1030030459,1030030460,1030030456,1030030455,1030030457,0,0,0,0,1030030454,1030030453,1030030452,0,0,0,0,0,0,1030030463,0,0},
    [1103003062]={1030030568,1030030569,1030030570,1030030566,1030030565,1030030567,0,0,0,0,1030030564,1030030563,1030030562,0,0,0,0,0,0,1030030572,0,0},
    [1103003079]={1030030744,1030030745,1030030746,1030030742,1030030740,1030030743,1030030738,1030030737,1030030736,1030030735,1030030734,1030030733,1030030732,0,0,0,0,0,0,1030030747,1030030739,0},
    [1103003087]={1030030825,1030030826,1030030827,1030030823,1030030824,1030030824,1030030818,1030030817,1030030816,1030030815,1030030814,1030030813,1030030812,0,0,0,0,0,0,1030030828,1030030819,0},
    [1103004037]={1030040315,1030040316,1030040317,1030040325,1030040324,1030040323,0,0,0,0,1030040314,1030040313,1030040312,1030040327,1030040326,0,0,0,1030040328,1030040329,0,0},
    [1103006030]={1030060245,1030060246,1030060247,0,1030060253,1030060252,0,0,0,0,1030060244,1030060243,1030060242,0,0,0,0,0,0,0,0,0},
    [1103007028]={1030070233,1030070234,1030070235,1030070226,1030070225,1030070227,1030070218,1030070217,1030070216,1030070215,1030070214,1030070213,1030070212,0,0,0,0,0,0,1030070236,1030070219,0},
    [1103012010]={0,0,0,0,0,0,1030120038,1030120037,1030120036,1030120035,1030120034,1030120033,1030120032,0,0,0,0,0,0,0,0,0},
    [1103012019]={0,0,0,0,0,0,1030120138,1030120137,1030120136,1030120135,1030120134,1030120133,1030120132,0,0,0,0,0,0,0,0,0},
    [1103012031]={0,0,0,0,0,0,1030120258,1030120257,1030120256,1030120255,1030120254,1030120253,1030120252,0,0,0,0,0,0,0,0,0},
    [1103012039]={0,0,0,0,0,0,1030120339,1030120338,1030120337,1030120336,1030120335,1030120334,1030120333,0,0,0,0,0,0,0,0,0},
    [1103102007]={1031020026,1031020027,1031020028,1031020024,1031020023,1031020025,1031020019,1031020018,1031020017,1031020016,1031020015,1031020014,1031020013,0,0,0,0,0,0,1031020029,0,0},
    [1105001034]={0,0,0,0,1050010287,1050010289,1050010286,1050010285,1050010284,1050010283,1050010282,0,0,0,0,0,0,0,0,1050010292,0,0},
    [1105001048]={0,0,0,1050010429,1050010428,1050010434,1050010427,1050010426,1050010425,1050010424,1050010423,0,0,0,0,0,0,0,0,1050010435,0,1050010436},
    [1105001069]={0,0,0,1050010639,1050010638,1050010640,1050010637,1050010636,1050010635,1050010634,1050010633,1050010645,0,0,0,0,0,0,0,1050010643,1050010646,1050010644},
    [1105002091]={0,0,0,0,0,0,1050020847,1050020846,1050020845,1050020844,1050020843,1050020842,0,0,0,0,0,0,0,0,0,1050020848},
    [1105010019]={0,0,0,0,0,0,1050100144,1050100143,1050100142,1050100141,1050100139,1050100138,0,0,0,0,0,0,0,0,0,0}
}

_G.BaseAttachToIndex = {
    [201010]=1, [201005]=1, [201004]=1, [201009]=2, [201003]=2, [201002]=2, 
    [201011]=3, [201007]=3, [201006]=3, [204012]=4, [204005]=4, [204008]=4, 
    [204011]=5, [204004]=5, [204007]=5, [204013]=6, [204006]=6, [204009]=6, 
    [203001]=7, [203002]=8, [203003]=9, [203014]=10, [203004]=11, [203015]=12, [203005]=13, 
    [202002]=14, [202001]=15, [202004]=16, [202005]=17, [202007]=18, [202006]=19, 
    [205002]=20, [205003]=20, [205001]=20, [203018]=21, [204014]=22 
}

_G.VipAttachToIndex = {}
for skinId, attachList in pairs(_G.VIP_Attachments) do
    for index, attachId in ipairs(attachList) do
        if attachId > 0 then
            _G.VipAttachToIndex[attachId] = index
        end
    end
end

local _SKIN_BASE_PATH    = "/storage/emulated/0/Android/data/com.pubg.imobile/files/"
local _SKIN_ATTACH_PATH  = _SKIN_BASE_PATH .. "attachments.txt"
_G.g_parts = _G.g_parts or {}
_G.skinAttachCache = _G.skinAttachCache or {}

local ATTACH_NAME_MAP = {
    ["Red Dot Sight"]          = "RedDot",
    ["Holographic Sight"]      = "Holo",
    ["2x Scope"]               = "Scope2x",
    ["3x Scope"]               = "Scope3x",
    ["4x Scope"]               = "Scope4x",
    ["6x Scope"]               = "Scope6x",
    ["8x Scope"]               = "Scope8x",
    ["Canted Sight"]           = "CantedSight",
    ["Flash Hider"]            = "FlashHider",
    ["Compensator"]            = "Compensator",
    ["Suppressor"]             = "Suppressor",
    ["Extended Mag"]           = "ExtMag",
    ["Quickdraw Mag"]          = "QuickMag",
    ["Extended Quickdraw Mag"] = "ExtQuickMag",
    ["Angled Foregrip"]        = "AngledGrip",
    ["Vertical Foregrip"]      = "VerticalGrip",
    ["Thumb Grip"]             = "ThumbGrip",
    ["Half Grip"]              = "HalfGrip",
    ["Light Grip"]             = "LightGrip",
    ["Laser Sight"]            = "LaserSight",
    ["Tactical Stock"]         = "TactStock",
    ["Stock"]                  = "MicroStock",
    ["Cheek Pad"]              = "CheekPad",
}

local _attachFileCache = nil

local function _parseAttachmentsFile()
    local result = {}
    pcall(function()
        local f = io.open(_SKIN_ATTACH_PATH, "r")
        if not f then return end
        local content = f:read("*all")
        f:close()
        local curSkin = nil
        for line in content:gmatch("[^\r\n]+") do
            local firstNum = line:match("^(%d+)%s*|")
            if firstNum then
                local num = tonumber(firstNum)
                if num and num > 1100000000 then
                    curSkin = num
                    result[curSkin] = result[curSkin] or {}
                elseif num and curSkin then
                    local attachName = line:match("^%d+%s*|%s*%x+%s*|%s*(.-)%s*$")
                    if not attachName then attachName = line:match("^%d+%s*|%s*(.-)%s*$") end
                    if attachName and attachName ~= "" then
                        local key = ATTACH_NAME_MAP[attachName]
                        if key then result[curSkin][key] = num end
                    end
                end
            elseif line:find("^#%-%-%-%-") and line:find("skin") then
                curSkin = nil
            end
        end
    end)
    return result
end

_G.GetAttachForSkin = function(skinId, key)
    if not skinId or skinId == 0 or not key then return nil end
    if not _attachFileCache then _attachFileCache = _parseAttachmentsFile() end
    local t = _attachFileCache[skinId]
    if not t then return nil end
    local v = t[key]
    return (v and v > 0) and v or nil
end

_G.GetAttachFileCache = function()
    if not _attachFileCache then _attachFileCache = _parseAttachmentsFile() end
    return _attachFileCache
end

_G.download_item = function(i)
    if not i then return end
    pcall(function()
        local PM = require("client.slua.logic.download.puffer.puffer_manager")
        local PC = require("client.slua.logic.download.puffer_const")
        if PM.GetState(PC.ENUM_DownloadType.ODPAK, {i}) ~= PC.ENUM_DownloadState.Done then
            PM.Download(PC.ENUM_DownloadType.ODPAK, {i})
        end
    end)
end

_G.muzzles = {
    id_flash_hider = { 201010, 201005, 201004 },
    id_compensator = { 201009, 201003, 201002 },
    id_suppressor  = { 201011, 201006, 201007 }
}
_G.foregrips = {
    id_Angledforegrip = 202001,
    id_thumb_grip     = 202006,
    id_vertical_grip  = 202002,
    id_light_grip     = 202004,
    id_half_grip      = 202005,
    id_ergonomic_grip = 202051,
    id_laser_sight    = 202007
}
_G.magazines = {
    id_expanded_mag       = { 204011, 204007, 204004 },
    id_quick_mag          = { 204012, 204008, 204005 },
    id_expanded_quick_mag = { 204013, 204009, 204006 }
}
_G.scopes = {
    id_reddot = 203001,
    id_holo   = 203002,
    id_2x     = 203003,
    id_3x     = 203014,
    id_4x     = 203004,
    id_6x     = 203015,
    id_8x     = 203005
}
_G.stock = {
    id_microStock = 205001,
    id_tactical   = 205002,
    id_bulletloop = 204014,
    id_CheekPad   = 205003
}

_G.ItemUpgradeSystem = nil
pcall(function()
    local MM  = require("client.module_framework.ModuleManager")
    local IUS = MM.GetModule(MM.CommonModuleConfig.ItemUpgradeManager)
    if IUS then
        IUS:DefineAndResetData()
        IUS:OnInitialize()
        _G.ItemUpgradeSystem = IUS
    end
end)

_G.get_group_id = function(itemId)
    if not _G.ItemUpgradeSystem or not itemId then return nil end
    local cfg = _G.ItemUpgradeSystem:GetUpgradeCfg(itemId)
    return cfg and cfg.GroupID or nil
end

_G.InitParts = function(groupId, itemId)
    if not itemId then return _G.g_parts end
    if _G.g_parts[itemId] and next(_G.g_parts[itemId]) then return _G.g_parts end
    _G.g_parts[itemId] = {}
    if not _G.ItemUpgradeSystem then return _G.g_parts end
    if _G.ItemUpgradeSystem:IsWeaponIsRefit(itemId) then
        groupId = _G.ItemUpgradeSystem:GetNormalGroupID(groupId or _G.get_group_id(itemId))
    else
        groupId = groupId or _G.get_group_id(itemId)
    end
    if not groupId then return _G.g_parts end
    local cfg = rawGetTableByFilter("ItemUpgradeUnLockConfig", "GroupID", groupId)
    if cfg then
        for _, info in pairs(cfg) do
            local partId = info.PartId
            if _G.ItemUpgradeSystem:IsWeaponIsRefit(itemId) then
                local switched = _G.ItemUpgradeSystem:PartIDSwitch(partId, true)
                if switched and switched ~= partId then partId = switched end
            end
            local item = rawGetTableData("Item", partId)
            if item and item.ItemName then
                _G.g_parts[itemId][item.ItemName] = partId
            end
        end
    end
    return _G.g_parts
end

_G.GetRawAttachMap = function(skinid)
    if not skinid or skinid <= 0 then return {} end
    if _G.skinAttachCache[skinid] then return _G.skinAttachCache[skinid] end
    local UAvatarUtils = import("AvatarUtils")
    if not UAvatarUtils then return {} end
    local list = UAvatarUtils.GetWeaponAvatarDefaultAttachmentSkin(skinid, {}, false) or {}
    _G.skinAttachCache[skinid] = list
    return list
end

_G.GetSlotFromSkinID = function(skinid, slot)
    if not skinid or not slot then return 0 end
    local list = _G.GetRawAttachMap(skinid)
    local attachmentTypeMap = {
        [1] = {291004,291102,291001,291006,291005,291002,293003,293004,293009,293007,293005,293006,295001,295002,291007,291003,292002,292003,291011,291008},
        [2] = {205005,205102,205007,205009,205006},
        [3] = {203008,203009,203006,203022,203010}
    }
    local targetIDs = attachmentTypeMap[slot]
    if not targetIDs then return 0 end
    for _, targetID in ipairs(targetIDs) do
        for attachID, attachSkinID in pairs(list) do
            if attachID == targetID then return attachSkinID end
        end
    end
    return 0
end

_G.AutoDetectAttach = function(skinid, base_id)
    if not skinid or not base_id then return 0 end
    local list = _G.GetRawAttachMap(skinid)
    local v = list[base_id]
    return (v and v > 0) and v or 0
end

_G.get_muzzleid = function(current_id, avatarid)
    local initial_id = current_id
    _G.InitParts(_G.get_group_id(avatarid), avatarid)
    local p = _G.g_parts[avatarid]
    local function is_in(t)
        for _, id in ipairs(_G.muzzles[t]) do if current_id == id then return true end end
        return false
    end
    if is_in("id_flash_hider") then
        local auto = _G.AutoDetectAttach(avatarid, current_id)
        current_id = _G.GetAttachForSkin(avatarid, "FlashHider") or (p and p["Flash Hider"]) or (auto > 0 and auto) or current_id
    elseif is_in("id_compensator") then
        local auto = _G.AutoDetectAttach(avatarid, current_id)
        current_id = _G.GetAttachForSkin(avatarid, "Compensator") or (p and p["Compensator"]) or (auto > 0 and auto) or current_id
    elseif is_in("id_suppressor") then
        local auto = _G.AutoDetectAttach(avatarid, current_id)
        current_id = _G.GetAttachForSkin(avatarid, "Suppressor") or (p and p["Suppressor"]) or (auto > 0 and auto) or current_id
    end
    return current_id, (initial_id ~= current_id)
end

_G.get_forgripid = function(current_id, avatarid)
    local initial_id = current_id
    _G.InitParts(_G.get_group_id(avatarid), avatarid)
    local p = _G.g_parts[avatarid]
    local auto = _G.AutoDetectAttach(avatarid, current_id)
    if current_id == _G.foregrips.id_Angledforegrip then
        current_id = _G.GetAttachForSkin(avatarid, "AngledGrip") or (p and p["Angled Foregrip"]) or (auto > 0 and auto) or current_id
    elseif current_id == _G.foregrips.id_thumb_grip then
        current_id = _G.GetAttachForSkin(avatarid, "ThumbGrip") or (p and p["Thumb Grip"]) or (auto > 0 and auto) or current_id
    elseif current_id == _G.foregrips.id_vertical_grip then
        current_id = _G.GetAttachForSkin(avatarid, "VerticalGrip") or (p and p["Vertical Foregrip"]) or (auto > 0 and auto) or current_id
    elseif current_id == _G.foregrips.id_light_grip then
        current_id = _G.GetAttachForSkin(avatarid, "LightGrip") or (p and p["Light Grip"]) or (auto > 0 and auto) or current_id
    elseif current_id == _G.foregrips.id_half_grip then
        current_id = _G.GetAttachForSkin(avatarid, "HalfGrip") or (p and p["Half Grip"]) or (auto > 0 and auto) or current_id
    elseif current_id == _G.foregrips.id_ergonomic_grip then
        current_id = (p and p["Ergonomic Grip"]) or (auto > 0 and auto) or current_id
    elseif current_id == _G.foregrips.id_laser_sight then
        current_id = _G.GetAttachForSkin(avatarid, "LaserSight") or (p and p["Laser Sight"]) or (auto > 0 and auto) or current_id
    end
    return current_id, (initial_id ~= current_id)
end

_G.get_magazinesid = function(current_id, avatarid)
    local initial_id = current_id
    _G.InitParts(_G.get_group_id(avatarid), avatarid)
    local p = _G.g_parts[avatarid]
    local function is_in(t)
        for _, id in ipairs(_G.magazines[t]) do if current_id == id then return true end end
        return false
    end
    if is_in("id_expanded_mag") then
        local auto = _G.AutoDetectAttach(avatarid, current_id)
        current_id = _G.GetAttachForSkin(avatarid, "ExtMag") or (p and p["Extended Mag"]) or _G.GetSlotFromSkinID(avatarid, 1) or (auto > 0 and auto) or current_id
    elseif is_in("id_quick_mag") then
        local auto = _G.AutoDetectAttach(avatarid, current_id)
        current_id = _G.GetAttachForSkin(avatarid, "QuickMag") or (p and p["Quickdraw Mag"]) or _G.GetSlotFromSkinID(avatarid, 1) or (auto > 0 and auto) or current_id
    elseif is_in("id_expanded_quick_mag") then
        local auto = _G.AutoDetectAttach(avatarid, current_id)
        current_id = _G.GetAttachForSkin(avatarid, "ExtQuickMag") or (p and p["Extended Quickdraw Mag"]) or _G.GetSlotFromSkinID(avatarid, 1) or (auto > 0 and auto) or current_id
    else
        local fb = _G.GetSlotFromSkinID(avatarid, 1)
        if fb and fb > 0 then current_id = fb end
    end
    return current_id, (initial_id ~= current_id)
end

_G.get_scopeid = function(current_id, avatarid)
    local initial_id = current_id
    _G.InitParts(_G.get_group_id(avatarid), avatarid)
    local p = _G.g_parts[avatarid]
    local auto = _G.AutoDetectAttach(avatarid, current_id)
    if current_id == _G.scopes.id_reddot then
        current_id = _G.GetAttachForSkin(avatarid, "RedDot") or (p and p["Red Dot Sight"]) or _G.GetSlotFromSkinID(avatarid, 3) or (auto > 0 and auto) or current_id
    elseif current_id == _G.scopes.id_holo then
        current_id = _G.GetAttachForSkin(avatarid, "Holo") or (p and p["Holographic Sight"]) or _G.GetSlotFromSkinID(avatarid, 3) or (auto > 0 and auto) or current_id
    elseif current_id == _G.scopes.id_2x then
        current_id = _G.GetAttachForSkin(avatarid, "Scope2x") or (p and p["2x Scope"]) or _G.GetSlotFromSkinID(avatarid, 3) or (auto > 0 and auto) or current_id
    elseif current_id == _G.scopes.id_3x then
        current_id = _G.GetAttachForSkin(avatarid, "Scope3x") or (p and p["3x Scope"]) or _G.GetSlotFromSkinID(avatarid, 3) or (auto > 0 and auto) or current_id
    elseif current_id == _G.scopes.id_4x then
        current_id = _G.GetAttachForSkin(avatarid, "Scope4x") or (p and p["4x Scope"]) or _G.GetSlotFromSkinID(avatarid, 3) or (auto > 0 and auto) or current_id
    elseif current_id == _G.scopes.id_6x then
        current_id = _G.GetAttachForSkin(avatarid, "Scope6x") or (p and p["6x Scope"]) or _G.GetSlotFromSkinID(avatarid, 3) or (auto > 0 and auto) or current_id
    elseif current_id == _G.scopes.id_8x then
        current_id = _G.GetAttachForSkin(avatarid, "Scope8x") or (p and p["8x Scope"]) or _G.GetSlotFromSkinID(avatarid, 3) or (auto > 0 and auto) or current_id
    else
        local fb = _G.GetSlotFromSkinID(avatarid, 3)
        if fb and fb > 0 then current_id = fb end
    end
    return current_id, (initial_id ~= current_id)
end

_G.get_stockid = function(current_id, avatarid)
    local initial_id = current_id
    _G.InitParts(_G.get_group_id(avatarid), avatarid)
    local p = _G.g_parts[avatarid]
    local auto = _G.AutoDetectAttach(avatarid, current_id)
    if current_id == _G.stock.id_microStock then
        current_id = _G.GetAttachForSkin(avatarid, "MicroStock") or (p and p["Stock"]) or _G.GetSlotFromSkinID(avatarid, 2) or (auto > 0 and auto) or current_id
    elseif current_id == _G.stock.id_tactical then
        current_id = _G.GetAttachForSkin(avatarid, "TactStock") or (p and p["Tactical Stock"]) or _G.GetSlotFromSkinID(avatarid, 2) or (auto > 0 and auto) or current_id
    elseif current_id == _G.stock.id_bulletloop then
        current_id = (p and p["Bullet Loop"]) or _G.GetSlotFromSkinID(avatarid, 2) or (auto > 0 and auto) or current_id
    elseif current_id == _G.stock.id_CheekPad then
        current_id = _G.GetAttachForSkin(avatarid, "CheekPad") or (p and p["Cheek Pad"]) or _G.GetSlotFromSkinID(avatarid, 2) or (auto > 0 and auto) or current_id
    else
        local fb = _G.GetSlotFromSkinID(avatarid, 2)
        if fb and fb > 0 then current_id = fb end
    end
    return current_id, (initial_id ~= current_id)
end

_G.apply_attachment = function(CurWeapon, avatarid)
    local array = CurWeapon.synData
    for AttachIdx = 0, 4 do
        local Data = array:Get(AttachIdx)
        local itemid = slua.IndexReference(Data, "defineID").TypeSpecificID
        if itemid and itemid > 0 and itemid < 10000000 then
            local isrefresh = false
            if AttachIdx == 0 then
                Data.defineID.TypeSpecificID, isrefresh = _G.get_muzzleid(slua.IndexReference(Data, "defineID").TypeSpecificID, avatarid)
                array:Set(AttachIdx, Data)
            elseif AttachIdx == 1 then
                Data.defineID.TypeSpecificID, isrefresh = _G.get_forgripid(slua.IndexReference(Data, "defineID").TypeSpecificID, avatarid)
                array:Set(AttachIdx, Data)
            elseif AttachIdx == 2 then
                Data.defineID.TypeSpecificID, isrefresh = _G.get_magazinesid(slua.IndexReference(Data, "defineID").TypeSpecificID, avatarid)
                array:Set(AttachIdx, Data)
            elseif AttachIdx == 3 then
                Data.defineID.TypeSpecificID, isrefresh = _G.get_stockid(slua.IndexReference(Data, "defineID").TypeSpecificID, avatarid)
                array:Set(AttachIdx, Data)
            elseif AttachIdx == 4 then
                Data.defineID.TypeSpecificID, isrefresh = _G.get_scopeid(slua.IndexReference(Data, "defineID").TypeSpecificID, avatarid)
                array:Set(AttachIdx, Data)
            else
                break
            end
            if isrefresh then
                _G.download_item(slua.IndexReference(Data, "defineID").TypeSpecificID)
                CurWeapon:DelayHandleAvatarMeshChanged()
            end
        end
    end
end

_G.WeaponSkinMap = _G.WeaponSkinMap or {}
_G.VehicleSkinMap = _G.VehicleSkinMap or {}
_G.OutfitMap = _G.OutfitMap or {}
_G.skinIdCache = _G.skinIdCache or {}
_G.skinIdCache2 = _G.skinIdCache2 or {}

_G.OutfitSkins = {
    Suit = {1405628,1407920,1407916,1407895,1405760,1407870,1407856,1407812,1407758,1407789,1407682,1407696,1407695,1407632,1407631,1407667,1407618,1407573,1407572,1407559,1407558,1407550,1407523,1407718,1407512,1407471,1407470,1406985,1407353,1407366,1407330,1407487,1410668,1407276,1407275,1407142,1407141,1407140,1406971,1406897,1406891,1407187,1405802,1405192,1405334,1400687,1405340,1405623,1405132,1405436,1405435,1405434,1405433,1405208,1407916,1407917,1407918,1407921,1407921,1407926,1407901,1407902,1407903,1407904,1407822,1407823,1407824,1407825,1407807,1407808,1407845,1407846,1407847,1407848,1407794,1411037,1407795,1411038,1407796,1411039},
    Pants = {1404002,1404050,1404425,1404495,1400650,1404522,1404441,1404152,1404196,1404134,1404137,1404164,1404191,1404466,1400052,404035,1404181,404084,1404516},
    Hair = {40605010,40605011,40605012,1410480,1410085,1410299,1402834,441400152,1400150,1402582,1410289,1402218,1402223,1402283,1400426},
    Bag = {
        {501001, 501002, 501003}, {1501001174, 1501002174, 1501003174}, {1501001220, 1501002220, 1501003220},
        {1501001051, 1501002051, 1501003051}, {1501001443, 1501002443, 1501003443}, {1501001265, 1501002265, 1501003265},
        {1501001321, 1501002321, 1501003321}, {1501001277, 1501002277, 1501003277}, {1501001550, 1501002550, 1501003550},
        {1501001592, 1501002592, 1501003592}, {1501001608, 1501002608, 1501003608}, {1501001024, 1501002024, 1501003024},
        {1501001019, 1501002019, 1501003019}, {1501001179, 1501002179, 1501003179}, {1501001194, 1501002194, 1501003194},
        {1501001346, 1501002346, 1501003346}
    },
    Helmet = {
        {502001, 502002, 502003}, {1502001014, 1502002014, 1502003014}, {1502001349, 1502002349, 1502003349},
        {1502001012, 1502002012, 1502003012}, {1502001009, 1502002009, 1502003009}, {1502001397, 1502002397, 1502003397},
        {1502001390, 1502002390, 1502003390}, {1502001381, 1502002381, 1502003381}, {1502001358, 1502002358, 1502003358},
        {1502001350, 1502002350, 1502003350}, {1502001342, 1502002342, 1502003342}
    },
    Pet = {50000,50001,50002,50003,50004,50005,50006,50021,50022,50038,50039,50040}
}

_G.skinIdMappings = {
    [101004]={101004, 1101004246,1101004226,1101004236,1101004062,1101004078,1101004086,1101004201,1101004218},
    [101001]={101001,1101001276,1101001089,1101001213,1101001172,1101001127,1101001230,1101001241},                    
    [101003]={101003,1101003227,1103003208,1101003195,1101003187,1101003098,1101003166,1101003218},                    
    [102002]={102002,1102002136,1102002043,1102002061,1102002424},                                          
    [101008]={101008,1101008146,1101008154,1101008079,1101008126,1101008104,1101008146,1101008061,1101008116},                    
    [101006]={101006,1101006085,1101006061,1101006074,1101006043,1101006032,1101006084},
    [102001]={102001, 1102001120}, -- UZI Băng Giá
    [101005]={101005, 1101005098}, -- Groza Godzilla Bốc Lửa
    [104003]={104003, 1104003037}, -- S12K Nguyên Tử
    [104004]={104004, 1104004035, 1104004041}, -- DBS Quái Thú & Sandsinger
    [101101]={101101, 1101101007}, --asm
    [101007]={101007, 1101007071,1101007062,1101007046,1101007078,1101007072},  -- QBZ
    [101012]={101012, 1101012033},  -- Honey Badger
    [101002]={101002, 1101002081,1101002056,1101002029,1101002149},  -- M16A4
    [101102]={101102, 1101102049,1101102025,1101102017,1101102007,1101102032},  -- ACE32
    
    [103001]={103001, 1103001202,1103001191,1103001179,1103001146,1103001101,1103001079,1103001202},  -- Kar98k
    [103002]={103002, 1103002113,1103002098,1103002087,1103002060,1103002059,1103002030},  -- M24
    [103003]={103003, 1103003087,1103003079,1103003069,1103003062,1103003055,1103003051,1103003042,1103003030,1103003022,1103003092},  -- AWM
    
}

_G.VehicleSkins = { 
    [1961001] = { 1961151,1961152,1961153,1961147,1961148,1961149,1961144,1961145,1961137,1961138,1961139,1961066,1961067,1961065,1961062,1961063,1961064,1961054,1961055,1961056,1961057,1961051,1961052,1961053,1961048,1961049,1961050,1961044,1961045,1961046,1961047,1961041,1961042,1961043,1961038,1961039,1961040,1961033,1961034,1961035,1961029,1961030,1961031,1961032,1961007,1961010,1961012,1961013,1961014,1961015,1961140,1961141,1961142,1961143,1991023,1991024 }, --cople rb
    [1903001] = { 1903228,1903220,1903221,1903223,1903218,1903219,1903213,1903212,1903202,1908094,1908095,1903193,1903192,1903191,19030790,19030791,19030800,19030801,1903074,1903075,1903076,1903071,1903072,1903073,1903216,1903217,1991001,1991002,1991003,1991004,1903088,1903089,1903090,1903023 }, --dacia
    [1915004] = { 1915021, 1915022, 1915008, 1915009, 1914011 }, -- Mirado open top        
    [1908001] = { 1908108,1908109,19080951,19081080,1908084,1908085,1908075,1908077,1908078,1908070,1908069,1908066,1908086,1908088,1908089,1908018 },  --uaz 
    [1907002] = { 1907058, 1907054, 1907059, 1907053, 1907063, 1907072, 1907040, 1907041, 1907027, 1907047, 1907021} -- Buggy 
}
_G.CustSlotType = { ClothesEquipemtSlot=5, BackpackEquipemtSlot=8, HelmetEquipemtSlot=9, ParachuteEquipemtSlot=11, GlideEquipemtSlot=15 }

-- ====================================================================
-- SKIN SYSTEM: LOGIC FUNCTIONS
-- ====================================================================
local function DownloadGameItem(id)
    local puffer_manager = require('client.slua.logic.download.puffer.puffer_manager')
    local puffer_const = require('client.slua.logic.download.puffer_const')
    if not puffer_manager or not puffer_const then return end
    local state = puffer_manager.GetState(puffer_const.ENUM_DownloadType.ODPTD, {id})
    if state ~= puffer_const.ENUM_DownloadState.Done and state ~= puffer_const.ENUM_DownloadState.Downloading then
        puffer_manager.Download(puffer_const.ENUM_DownloadType.ODPTD, {id})
    end
end
_G.download_item = DownloadGameItem

_G.get_skin_id = function(weaponID)
    if not weaponID then return nil end
    local targetSkinId = _G.WeaponSkinMap and _G.WeaponSkinMap[weaponID]
    if targetSkinId and targetSkinId > 0 then
        if not _G.skinIdCache2[targetSkinId] then
            if _G.download_item then pcall(_G.download_item, targetSkinId) end
            _G.skinIdCache2[targetSkinId] = true
        end
        return targetSkinId
    end
    return weaponID
end

_G.equip_character_avatar = function(Character)
    if not Character or not slua.isValid(Character) or not Character.AvatarComponent2 then return end
    local BackpackUtils = import("BackpackUtils")
    local SlotSyncData = Character.AvatarComponent2.NetAvatarData and Character.AvatarComponent2.NetAvatarData.SlotSyncData
    if not SlotSyncData or not slua.isValid(SlotSyncData) or not BackpackUtils then return end
    
    local function EquipAvatar(ApplyDataIdx, mappedSkin, ApplyEquipSlot, isLevelDependent, levelFunc)
        if not mappedSkin or mappedSkin == 0 then return end
        local slotData = SlotSyncData:Get(ApplyDataIdx)
        if slotData and slotData.SlotID == ApplyEquipSlot then
            local applyItemId = mappedSkin
            if isLevelDependent and type(mappedSkin) == "table" then
                local level = levelFunc(slotData.AdditionalItemID) or 1
                if level < 1 then level = 1 end
                if level > 3 then level = 3 end
                applyItemId = mappedSkin[level] or mappedSkin[1]
            end

            if not applyItemId or applyItemId == 0 or slotData.ItemId == applyItemId then return end

            if not _G.skinIdCache[applyItemId] then
                if _G.download_item then pcall(_G.download_item, applyItemId) end
                _G.skinIdCache[applyItemId] = true
            end

            slotData.ItemId = applyItemId
            SlotSyncData:Set(ApplyDataIdx, slotData)
            Character.AvatarComponent2:OnRep_BodySlotStateChanged()
        end
    end

    local hasGliderSlot = false
    for i = 0, SlotSyncData:Num() - 1 do
        local slotData = SlotSyncData:Get(i)
        if slotData and slotData.SlotID == _G.CustSlotType.GlideEquipemtSlot then 
            hasGliderSlot = true
            break 
        end
    end
    if not hasGliderSlot then SlotSyncData:Add({ SlotID = _G.CustSlotType.GlideEquipemtSlot, ItemId = 0 }) end

    for i = 0, SlotSyncData:Num() - 1 do
        EquipAvatar(i, _G.OutfitMap.Suit or 0, _G.CustSlotType.ClothesEquipemtSlot, false)
        EquipAvatar(i, _G.OutfitMap.Pants or 0, 6, false)
        EquipAvatar(i, _G.OutfitMap.Hair or 0, 7, false)
        EquipAvatar(i, _G.OutfitMap.Bag, _G.CustSlotType.BackpackEquipemtSlot, true, BackpackUtils.GetEquipmentBagLevel)
        EquipAvatar(i, _G.OutfitMap.Helmet, _G.CustSlotType.HelmetEquipemtSlot, true, BackpackUtils.GetEquipmentHelmetLevel)
        EquipAvatar(i, _G.OutfitMap.Parachute or 0, _G.CustSlotType.ParachuteEquipemtSlot, false)
    end
end

_G.ApplyWeaponSkins = function(PlayerCharacter)
    pcall(function()
        local WeaponManager = PlayerCharacter:GetWeaponManager()
        if not slua.isValid(WeaponManager) then return end
        
        for slot = 1, 3 do
            local Weapon = WeaponManager:GetInventoryWeaponByPropSlot(slot)
            if slua.isValid(Weapon) and slua.isValid(Weapon.synData) then
                local WeaponID = Weapon:GetWeaponID()
                local SkinID = _G.get_skin_id(WeaponID) or WeaponID
                local isModified = false
                
                local SkinData = Weapon.synData:Get(7) 
                if SkinData and SkinData.defineID and SkinData.defineID.TypeSpecificID ~= SkinID then
                    SkinData.defineID.TypeSpecificID = SkinID
                    Weapon.synData:Set(7, SkinData)
                    if Weapon.SetWeaponAvatarID then pcall(function() Weapon:SetWeaponAvatarID(SkinID) end) end
                    if not _G.skinIdCache[SkinID] then 
                        _G.download_item(SkinID)
                        _G.skinIdCache[SkinID] = true 
                    end
                    isModified = true
                end
                
                if SkinID >= 10000000 and _G.VIP_Attachments and _G.VIP_Attachments[SkinID] then
                    for AttachIdx = 0, 5 do 
                        local attachData = Weapon.synData:Get(AttachIdx)
                        if attachData then
                            local defineIDRef = slua.IndexReference(attachData, "defineID")
                            if defineIDRef then
                                local attachmentId = defineIDRef.TypeSpecificID
                                if attachmentId and attachmentId > 0 then
                                    local mapIndex = _G.BaseAttachToIndex[attachmentId] or _G.VipAttachToIndex[attachmentId]
                                    if mapIndex and _G.VIP_Attachments[SkinID][mapIndex] and _G.VIP_Attachments[SkinID][mapIndex] > 0 then
                                        local targetAttachId = _G.VIP_Attachments[SkinID][mapIndex]
                                        if targetAttachId ~= attachmentId then
                                            attachData.defineID.TypeSpecificID = targetAttachId
                                            Weapon.synData:Set(AttachIdx, attachData)
                                            if not _G.skinIdCache2[targetAttachId] then 
                                                if _G.download_item then pcall(_G.download_item, targetAttachId) end
                                                _G.skinIdCache2[targetAttachId] = true 
                                            end
                                            isModified = true
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
                
                if _G.apply_attachment and SkinID >= 10000000 then
                    pcall(function() _G.apply_attachment(Weapon, SkinID) end)
                end
                
                if isModified then
                    if Weapon.DelayHandleAvatarMeshChanged then pcall(function() Weapon:DelayHandleAvatarMeshChanged() end) end
                    if Weapon.OnRep_synData then pcall(function() Weapon:OnRep_synData() end) end
                end
            end
        end
    end)
end

-- ====== NO RECOIL SYSTEM ======
_G.recoilOriginalCache = _G.recoilOriginalCache or setmetatable({}, { __mode = "k" })
_G.RECOIL_FIELDS = { "RecoilKick", "RecoilKickADS", "AnimationKick", "GameDeviationFactor", "RecoilModifierStand", "RecoilModifierCrouch", "RecoilModifierProne", "CameraShakeScale", "AimCameraShakeScale", "ShootCameraShakeScale", "FireCameraShakeScale", "GameDeviationAccuracy", "ShotGunHorizontalSpread", "ShotGunVerticalSpread", "DeviationMultiplier" }
_G.RECOIL_TARGET_VALUES = { RecoilKick=0.01, RecoilKickADS=0.01, AnimationKick=0.01, GameDeviationFactor=0.01, RecoilModifierStand=0.01, RecoilModifierCrouch=0.01, RecoilModifierProne=0.01, CameraShakeScale=0.01, AimCameraShakeScale=0.01, ShootCameraShakeScale=0.01, FireCameraShakeScale=0.01, GameDeviationAccuracy=0.01, ShotGunHorizontalSpread=0.01, ShotGunVerticalSpread=0.01, DeviationMultiplier=0.01 }
_G.RECOIL_INFO_FIELDS = { "VerticalRecoilMin", "VerticalRecoilMax", "RecoilSpeedVertical", "RecoilSpeedHorizontal", "VerticalRecoveryMax" }
_G.RECOIL_INFO_TARGET = { VerticalRecoilMin=0.01, VerticalRecoilMax=0.01, RecoilSpeedVertical=0.01, RecoilSpeedHorizontal=0.01, VerticalRecoveryMax=0.01 }

_G.ApplyNoRecoil = function()
    pcall(function()
        local GameplayData = getCachedGameplayData()
        if not GameplayData or not GameplayData.GetPlayerController then return end
        local pc = GameplayData.GetPlayerController()
        if not Valid(pc) then return end
        local char = pc:GetPlayerCharacterSafety()
        if not Valid(char) then return end
        local wm = char.WeaponManagerComponent
        if not wm then return end
        local weapon = wm.CurrentWeaponReplicated
        if not weapon then return end
        local entity = weapon.ShootWeaponEntityComp
        if not Valid(entity) then return end
        if not _G.LexusConfig.NoRecoilEnabled then
            if _G.recoilOriginalCache[entity] then
                local saved = _G.recoilOriginalCache[entity]
                for k, v in pairs(saved) do
                    if k == "RecoilInfo" then
                        if entity.RecoilInfo then for rk, rv in pairs(v) do entity.RecoilInfo[rk] = rv end end
                    elseif k == "ShootCameraShakeScale" then
                        if entity.ShootCameraShake then entity.ShootCameraShake.Scale = v end
                    else entity[k] = v end
                end
                _G.recoilOriginalCache[entity] = nil
            end
            return
        end
        if not _G.recoilOriginalCache[entity] then
            local saved = { RecoilInfo = {} }
            for _, f in ipairs(_G.RECOIL_FIELDS) do if entity[f] ~= nil then saved[f] = entity[f] end end
            if entity.RecoilInfo then for _, f in ipairs(_G.RECOIL_INFO_FIELDS) do if entity.RecoilInfo[f] ~= nil then saved.RecoilInfo[f] = entity.RecoilInfo[f] end end end
            if entity.ShootCameraShake then saved.ShootCameraShakeScale = entity.ShootCameraShake.Scale end
            _G.recoilOriginalCache[entity] = saved
        end
        local orig = _G.recoilOriginalCache[entity]
        local slider = (_G.LexusConfig.RecoilReduction or 100) / 100
        if slider > 1 then slider = 1 end
        for _, f in ipairs(_G.RECOIL_FIELDS) do
            if entity[f] ~= nil and orig[f] ~= nil and _G.RECOIL_TARGET_VALUES[f] then
                entity[f] = orig[f] + (_G.RECOIL_TARGET_VALUES[f] - orig[f]) * slider
            end
        end
        if entity.RecoilInfo then
            for _, f in ipairs(_G.RECOIL_INFO_FIELDS) do
                if entity.RecoilInfo[f] ~= nil and orig.RecoilInfo[f] ~= nil and _G.RECOIL_INFO_TARGET[f] then
                    entity.RecoilInfo[f] = orig.RecoilInfo[f] + (_G.RECOIL_INFO_TARGET[f] - orig.RecoilInfo[f]) * slider
                end
            end
        end
        if entity.ShootCameraShake then
            local origScale = orig.ShootCameraShakeScale or 1.0
            entity.ShootCameraShake.Scale = origScale + (0.01 - origScale) * slider
        end
    end)
end

-- ====== AUTO HEAD / AIMBOT (Scope-Aware) ======
_G.ApplyAutoHead = function()
    pcall(function()
        local GameplayData = getCachedGameplayData()
        if not GameplayData or not GameplayData.GetPlayerController then return end
        local pc = GameplayData.GetPlayerController()
        if not Valid(pc) then return end
        local localChar = pc:GetPlayerCharacterSafety()
        if not Valid(localChar) then return end
        local localLoc = nil
        pcall(function() localLoc = localChar:K2_GetActorLocation() end)
        if not localLoc then return end
        local myTeamID = localChar.TeamID

        local isScoped = false
        pcall(function()
            local cam = localChar.ThirdPersonCameraComponent
            if Valid(cam) and cam.FieldOfView then
                isScoped = cam.FieldOfView < 60
            end
        end)

        local maxDist = isScoped and 500 or 250
        local closestEnemy = nil
        local closestDist = 999999
        local allChars = GameplayData.GetAllPlayerCharacters and GameplayData.GetAllPlayerCharacters() or {}
        for _, enemy in pairs(allChars) do
            if Valid(enemy) and enemy ~= localChar and enemy.TeamID ~= myTeamID then
                local bDead = false
                pcall(function()
                    if type(enemy.IsDead) == "function" then bDead = enemy:IsDead()
                    elseif enemy.bIsDead ~= nil then bDead = enemy.bIsDead end
                end)
                if not bDead then
                    local eLoc = nil
                    pcall(function() eLoc = enemy:K2_GetActorLocation() end)
                    if eLoc then
                        local dx = (eLoc.X or 0) - (localLoc.X or 0)
                        local dy = (eLoc.Y or 0) - (localLoc.Y or 0)
                        local dz = (eLoc.Z or 0) - (localLoc.Z or 0)
                        local dist = math.sqrt(dx*dx + dy*dy + dz*dz)
                        if dist < closestDist then
                            closestDist = dist
                            closestEnemy = enemy
                        end
                    end
                end
            end
        end
        if closestEnemy and closestDist <= maxDist then
            local targetLoc = nil
            pcall(function()
                local mesh = closestEnemy.Mesh
                if Valid(mesh) and type(mesh.GetSocketLocation) == "function" then
                    if isScoped then
                        targetLoc = mesh:GetSocketLocation("head")
                    else
                        targetLoc = mesh:GetSocketLocation("spine_02")
                        if not targetLoc then targetLoc = closestEnemy:K2_GetActorLocation() end
                        if targetLoc then targetLoc.Z = targetLoc.Z + 100 end
                    end
                end
            end)
            if not targetLoc then
                pcall(function() targetLoc = closestEnemy:K2_GetActorLocation() end)
                if targetLoc then targetLoc.Z = targetLoc.Z + (isScoped and 180 or 100) end
            end
            if targetLoc then
                local myCam = localChar.ThirdPersonCameraComponent
                if Valid(myCam) then
                    local camLoc = nil
                    pcall(function() camLoc = myCam:K2_GetComponentLocation() end)
                    if camLoc then
                        local dirX = (targetLoc.X or 0) - (camLoc.X or 0)
                        local dirY = (targetLoc.Y or 0) - (camLoc.Y or 0)
                        local dirZ = (targetLoc.Z or 0) - (camLoc.Z or 0)
                        local len = math.sqrt(dirX*dirX + dirY*dirY + dirZ*dirZ)
                        if len > 0 then
                            local rot = nil
                            pcall(function()
                                local FRotator = import("Rotator")
                                local pitch = math.deg(math.asin(dirZ / len))
                                local yaw = math.deg(math.atan2(dirY, dirX))
                                if isScoped then
                                    rot = FRotator and FRotator(-pitch, yaw, 0) or {Pitch = -pitch, Yaw = yaw, Roll = 0}
                                else
                                    local curRot = pc:GetControlRotation()
                                    if curRot then
                                        local curPitch = curRot.Pitch or 0
                                        local curYaw = curRot.Yaw or 0
                                        local blend = 0.35
                                        local newPitch = curPitch + (-pitch - curPitch) * blend
                                        local newYaw = curYaw + (yaw - curYaw) * blend
                                        rot = FRotator and FRotator(newPitch, newYaw, 0) or {Pitch = newPitch, Yaw = newYaw, Roll = 0}
                                    else
                                        rot = FRotator and FRotator(-pitch, yaw, 0) or {Pitch = -pitch, Yaw = yaw, Roll = 0}
                                    end
                                end
                            end)
                            if rot then
                                pcall(function() pc:SetControlRotation(rot) end)
                            end
                        end
                    end
                end
            end
        end
    end)
end

-- ====== WEAPON AIMBOT (AutoAimingConfig + Head Bones) ======
_G.ApplyWeaponAimbot = function()
    pcall(function()
        local GameplayData = getCachedGameplayData()
        if not GameplayData or not GameplayData.GetPlayerController then return end
        local pc = GameplayData.GetPlayerController()
        if not Valid(pc) then return end
        local char = pc:GetPlayerCharacterSafety()
        if not Valid(char) then return end
        local wm = char.WeaponManagerComponent
        if not slua.isValid(wm) then return end
        local weapon = wm.CurrentWeaponReplicated
        if not slua.isValid(weapon) then return end
        local entity = weapon.ShootWeaponEntityComp
        if slua.isValid(entity) and entity.AutoAimingConfig then
            for _, range in ipairs({"OuterRange", "InnerRange"}) do
                local cfg = entity.AutoAimingConfig[range]
                if cfg then
                    cfg.Speed = 10
                    cfg.RangeRate = 2
                    cfg.SpeedRate = 4
                    cfg.RangeRateSight = 2
                    cfg.SpeedRateSight = 4
                    cfg.CrouchRate = 2
                    cfg.ProneRate = 2
                    cfg.DyingRate = 2
                end
            end
            entity.AutoAimingConfig = entity.AutoAimingConfig
        end
        local aimComp = char.BP_AutoAimingComponent_C or char.BP_AutoAimingComponent
        if slua.isValid(aimComp) and aimComp.Bones then
            aimComp.Bones = {"head", "head", "head"}
        end
    end)
end

_G.ApplyVehicleSkins = function(PlayerCharacter)
    pcall(function()
        local Vehicle = PlayerCharacter:GetCurrentVehicle()
        if not slua.isValid(Vehicle) then 
            _G.LastVehicleEntity = nil
            return 
        end
        
        if _G.LastVehicleEntity == Vehicle and _G.CurrentEquipVehicleID ~= nil then
            return
        end

        local VehicleAvatar = Vehicle.VehicleAvatar or Vehicle.VehicleAvatarComponent_BP or Vehicle:GetAvatarComponent()
        if not slua.isValid(VehicleAvatar) then return end

        local defId = tostring(VehicleAvatar:GetDefaultAvatarID() or Vehicle.VehicleID or "")
        local currentId = tostring(Vehicle:GetAvatarId() or "")
        local applySkinId = 0
        
        for baseMapId, targetSkin in pairs(_G.VehicleSkinMap) do
            if defId:find(tostring(baseMapId)) or currentId:find(tostring(baseMapId)) then 
                applySkinId = targetSkin
                break 
            end
        end

        if applySkinId and applySkinId > 0 then
            _G.skinIdCache = _G.skinIdCache or {}
            if not _G.skinIdCache[applySkinId] then 
                if _G.download_item then pcall(_G.download_item, applySkinId) end
                _G.skinIdCache[applySkinId] = true 
            end

            VehicleAvatar.curSwitchEffectId = 7303001
            if VehicleAvatar.ChangeItemAvatar then VehicleAvatar:ChangeItemAvatar(applySkinId, true) end
            
            _G.CurrentEquipVehicleID = applySkinId
            _G.LastVehicleEntity = Vehicle
        end
    end)
end

_G.HandlePetLogic = function()
    pcall(function()
        local petSkin = _G.OutfitMap.Pet
        if not petSkin or petSkin == 0 or petSkin == 50000 or petSkin == _G.LastAppliedPet then return end
        
        _G.skinIdCache = _G.skinIdCache or {}
        if not _G.skinIdCache[petSkin] then 
            if _G.download_item then pcall(_G.download_item, petSkin) end
            _G.skinIdCache[petSkin] = true 
        end
        
        local ModuleManager = require("client.module_framework.ModuleManager")
        if ModuleManager then
            local logic_pet = ModuleManager.GetModule(ModuleManager.CommonModuleConfig.logic_pet)
            if logic_pet then
                if logic_pet.SetCurPetID then logic_pet:SetCurPetID(petSkin) end
                if logic_pet.EquipPet then logic_pet:EquipPet(petSkin) end
            end
        end
        _G.LastAppliedPet = petSkin
    end)
end

_G.ForceRefreshSkinMaps = function()
    pcall(function()
        if not _G.LexusState or not _G.LexusState.CustomTextData then return end
        local cData = _G.LexusState.CustomTextData

        if _G.OutfitSkins then
            if cData.SkinSuit and _G.OutfitSkins.Suit[cData.SkinSuit] then _G.OutfitMap.Suit = _G.OutfitSkins.Suit[cData.SkinSuit] end
            if cData.SkinBag and _G.OutfitSkins.Bag[cData.SkinBag] then _G.OutfitMap.Bag = _G.OutfitSkins.Bag[cData.SkinBag] end
            if cData.SkinHelmet and _G.OutfitSkins.Helmet[cData.SkinHelmet] then _G.OutfitMap.Helmet = _G.OutfitSkins.Helmet[cData.SkinHelmet] end
        end

        if _G.skinIdMappings then
            if cData.SkinM416 and _G.skinIdMappings[101004] and _G.skinIdMappings[101004][cData.SkinM416] then _G.WeaponSkinMap[101004] = _G.skinIdMappings[101004][cData.SkinM416] end
            if cData.SkinAKM and _G.skinIdMappings[101001] and _G.skinIdMappings[101001][cData.SkinAKM] then _G.WeaponSkinMap[101001] = _G.skinIdMappings[101001][cData.SkinAKM] end
            if cData.SkinSCAR and _G.skinIdMappings[101003] and _G.skinIdMappings[101003][cData.SkinSCAR] then _G.WeaponSkinMap[101003] = _G.skinIdMappings[101003][cData.SkinSCAR] end
            if cData.SkinM762 and _G.skinIdMappings[101008] and _G.skinIdMappings[101008][cData.SkinM762] then _G.WeaponSkinMap[101008] = _G.skinIdMappings[101008][cData.SkinM762] end
            if cData.SkinAUG and _G.skinIdMappings[101006] and _G.skinIdMappings[101006][cData.SkinAUG] then _G.WeaponSkinMap[101006] = _G.skinIdMappings[101006][cData.SkinAUG] end
            if cData.SkinUMP and _G.skinIdMappings[102002] and _G.skinIdMappings[102002][cData.SkinUMP] then _G.WeaponSkinMap[102002] = _G.skinIdMappings[102002][cData.SkinUMP] end
            
            if cData.SkinUZI and _G.skinIdMappings[102001] and _G.skinIdMappings[102001][cData.SkinUZI] then _G.WeaponSkinMap[102001] = _G.skinIdMappings[102001][cData.SkinUZI] end
            if cData.SkinGroza and _G.skinIdMappings[101005] and _G.skinIdMappings[101005][cData.SkinGroza] then _G.WeaponSkinMap[101005] = _G.skinIdMappings[101005][cData.SkinGroza] end
            if cData.SkinS12K and _G.skinIdMappings[104003] and _G.skinIdMappings[104003][cData.SkinS12K] then _G.WeaponSkinMap[104003] = _G.skinIdMappings[104003][cData.SkinS12K] end
            if cData.SkinDBS and _G.skinIdMappings[104004] and _G.skinIdMappings[104004][cData.SkinDBS] then _G.WeaponSkinMap[104004] = _G.skinIdMappings[104004][cData.SkinDBS] end
            if cData.SkinASM and _G.skinIdMappings[101101] and _G.skinIdMappings[101101][cData.SkinASM] then _G.WeaponSkinMap[101101] = _G.skinIdMappings[101101][cData.SkinASM] end
        end

        if _G.VehicleSkins then
            if cData.SkinDacia and _G.VehicleSkins[1903001] and _G.VehicleSkins[1903001][cData.SkinDacia] then _G.VehicleSkinMap[1903001] = _G.VehicleSkins[1903001][cData.SkinDacia] end
            if cData.SkinUAZ and _G.VehicleSkins[1908001] and _G.VehicleSkins[1908001][cData.SkinUAZ] then _G.VehicleSkinMap[1908001] = _G.VehicleSkins[1908001][cData.SkinUAZ] end
            if cData.SkinCoupe and _G.VehicleSkins[1961001] and _G.VehicleSkins[1961001][cData.SkinCoupe] then _G.VehicleSkinMap[1961001] = _G.VehicleSkins[1961001][cData.SkinCoupe] end
            if cData.SkinBuggy and _G.VehicleSkins[1907002] and _G.VehicleSkins[1907002][cData.SkinBuggy] then _G.VehicleSkinMap[1907002] = _G.VehicleSkins[1907002][cData.SkinBuggy] end
            if cData.SkinMirado and _G.VehicleSkins[1915004] and _G.VehicleSkins[1915004][cData.SkinMirado] then _G.VehicleSkinMap[1915004] = _G.VehicleSkins[1915004][cData.SkinMirado] end
            if cData.SkinQBZ and _G.skinIdMappings[101007] and _G.skinIdMappings[101007][cData.SkinQBZ] then _G.WeaponSkinMap[101007] = _G.skinIdMappings[101007][cData.SkinQBZ] end
if cData.SkinHoney and _G.skinIdMappings[101012] and _G.skinIdMappings[101012][cData.SkinHoney] then _G.WeaponSkinMap[101012] = _G.skinIdMappings[101012][cData.SkinHoney] end
if cData.SkinM16A4 and _G.skinIdMappings[101002] and _G.skinIdMappings[101002][cData.SkinM16A4] then _G.WeaponSkinMap[101002] = _G.skinIdMappings[101002][cData.SkinM16A4] end
if cData.SkinACE32 and _G.skinIdMappings[101102] and _G.skinIdMappings[101102][cData.SkinACE32] then _G.WeaponSkinMap[101102] = _G.skinIdMappings[101102][cData.SkinACE32] end
if cData.SkinKar98k and _G.skinIdMappings[103001] and _G.skinIdMappings[103001][cData.SkinKar98k] then _G.WeaponSkinMap[103001] = _G.skinIdMappings[103001][cData.SkinKar98k] end
if cData.SkinM24 and _G.skinIdMappings[103002] and _G.skinIdMappings[103002][cData.SkinM24] then _G.WeaponSkinMap[103002] = _G.skinIdMappings[103002][cData.SkinM24] end
if cData.SkinAWM and _G.skinIdMappings[103003] and _G.skinIdMappings[103003][cData.SkinAWM] then _G.WeaponSkinMap[103003] = _G.skinIdMappings[103003][cData.SkinAWM] end
        end
    end)
end

local cached_GameplayStatics = nil
local cached_PlayerTombBox = nil
local cached_ActorClass = nil
_G.NeedCheckDeadBoxTimer = 100

_G.DeadBox_TemperRequest = function(PlayerController)
    if not _G.LexusConfig.SkinDeadBox then return end
    if _G.NeedCheckDeadBoxTimer <= 0 then return end
    
    local curTime = os.clock()
    if _G.LastCheckDeadBoxTime and (curTime - _G.LastCheckDeadBoxTime) < 2.0 then return end
    _G.LastCheckDeadBoxTime = curTime
    
    _G.NeedCheckDeadBoxTimer = _G.NeedCheckDeadBoxTimer - 1

    local PlayerCharacter = PlayerController:GetPlayerCharacterSafety()
    if not slua.isValid(PlayerCharacter) then return end
    
    if not cached_GameplayStatics then
        cached_GameplayStatics = import("GameplayStatics")
        cached_ActorClass = import("Actor")
        cached_PlayerTombBox = import("PlayerTombBox")
    end
    
    if not _G.CachedActorArray then
        _G.CachedActorArray = slua.Array(UEnums.EPropertyClass.Object, cached_ActorClass)
    end
    
    local UI_Util = require("client.common.ui_util")
    local GameInstance = UI_Util and UI_Util.GetGameInstance()
    if not GameInstance or not cached_GameplayStatics then return end

    local deadBoxes = cached_GameplayStatics.GetAllActorsOfClass(GameInstance, cached_PlayerTombBox, _G.CachedActorArray)
    
    for _, deadBoxActor in pairs(deadBoxes) do
        if slua.isValid(deadBoxActor) and not deadBoxActor.bIsTDSkinApplied then
            local damageCauser = deadBoxActor.DamageCauser
            if damageCauser and damageCauser.PlayerKey == PlayerController.PlayerKey then
                local DeadBoxAvatarComponent = deadBoxActor.DeadBoxAvatarComponent_BP
                if slua.isValid(DeadBoxAvatarComponent) then
                    local currentBoxSkinId = 0
                    if PlayerCharacter.CurrentVehicle and _G.CurrentEquipVehicleID and _G.CurrentEquipVehicleID ~= 0 then
                        currentBoxSkinId = tonumber(tostring(_G.CurrentEquipVehicleID) .. "1") or 0
                    else
                        local currentWeapon = PlayerCharacter:GetCurrentWeapon()
                        if slua.isValid(currentWeapon) and currentWeapon.synData then
                            local weaponSkinData = currentWeapon.synData:Get(7)
                            if weaponSkinData and weaponSkinData.defineID then
                                currentBoxSkinId = weaponSkinData.defineID.TypeSpecificID
                            end
                        end
                    end
                    
                    if currentBoxSkinId ~= 0 then
                        pcall(function()
                            DeadBoxAvatarComponent:ResetItemAvatar()
                            DeadBoxAvatarComponent:PreChangeItemAvatar(currentBoxSkinId)
                            DeadBoxAvatarComponent:SyncChangeItemAvatar(currentBoxSkinId)
                        end)
                    end
                    deadBoxActor.bIsTDSkinApplied = true
                end
            end
        end
    end
end

_G.TDFTDeKillCounts = _G.TDFTDeKillCounts or {}
local CACHED_LinearColor = import("LinearColor")
local CACHED_GoldColor = CACHED_LinearColor and CACHED_LinearColor(1.0, 0.8, 0.0, 1.0) or nil
local CACHED_UI_Manager = nil

_G.ForceEnableKillCounterUI = function()
    pcall(function()
        local KillCounterUISubsystem = package.loaded["GameLua.Mod.BaseMod.Client.KillCounter.KillCounterUISubsystem"] or require("GameLua.Mod.BaseMod.Client.KillCounter.KillCounterUISubsystem")
        if KillCounterUISubsystem and KillCounterUISubsystem.__inner_impl and not _G.KCUISystemHacked2 then
            local kcImpl = KillCounterUISubsystem.__inner_impl
            kcImpl.CheckSupportKCUI = function() return true end
            kcImpl.CheckNeedMainKillCounterUI = function(self, PlayerWeapon, PlayerID)
                if slua.isValid(PlayerWeapon) then
                    local WeaponID = PlayerWeapon:GetWeaponID()
                    self:UpdateMainKillCounterUI(true, WeaponID, _G.get_skin_id(WeaponID) or WeaponID)
                else self:UpdateMainKillCounterUI(false) end
            end
            local originalUpdateMainKillCounterUI = kcImpl.UpdateMainKillCounterUI
            kcImpl.UpdateMainKillCounterUI = function(self, bShow, WeaponID, AvatarID)
                if bShow then AvatarID = _G.get_skin_id(WeaponID) or AvatarID end
                if originalUpdateMainKillCounterUI then originalUpdateMainKillCounterUI(self, bShow, WeaponID, AvatarID) end
            end
            _G.KCUISystemHacked2 = true
        end

        local ModuleManager = require("client.module_framework.ModuleManager")
        if ModuleManager and not _G.KCLogicHacked2 then
            local LogicKillCounter = ModuleManager.GetModule(ModuleManager.CommonModuleConfig.LogicKillCounter)
            if LogicKillCounter then
                LogicKillCounter.CheckSupportKC = function() return true end
                LogicKillCounter.CheckSupportKillCounterAvatar = function() return true end
                LogicKillCounter.CheckHasWeaponKillCounter = function() return true end
                LogicKillCounter.GetBaseKillCounterIdByWeaponId = function() return 2100004 end
                LogicKillCounter.GetEquipedKillCounterId = function() return 2100004 end
                LogicKillCounter.GetMyEquipedKillCounterId = function() return 2100004 end
                LogicKillCounter.GetOneWeaponKillCountInBattle = function(self, uid, weaponId) return _G.TDFTDeKillCounts[weaponId] or 0 end
                LogicKillCounter.GetWeaponKillCountByUid = function(self, uid, weaponId) return _G.TDFTDeKillCounts[weaponId] or 0 end
                _G.KCLogicHacked2 = true
            end
        end

        local killInfoPath = "GameLua.Mod.BaseMod.Client.KillInfoTips.KillInfo"
        local KillInfo = package.loaded[killInfoPath] or require(killInfoPath)
        
        if KillInfo and KillInfo.__inner_impl and not _G.KillInfoCounterHacked then
            local originalFileItem = KillInfo.__inner_impl.FileItem
            KillInfo.__inner_impl.FileItem = function(self, DamageRecordData)
                pcall(function()
                    local LocalPlayer = require("GameLua.GameCore.Data.GameplayData").GetPlayerCharacter()
                    if slua.isValid(LocalPlayer) and DamageRecordData.Causer == LocalPlayer:GetPlayerNameSafety() then 
                        local currentWeapon = LocalPlayer:GetCurrentWeapon()
                        if slua.isValid(currentWeapon) then
                            local weaponID = currentWeapon:GetWeaponID()
                            local skinID = _G.get_skin_id(weaponID)
                            if skinID then DamageRecordData.CauserWeaponAvatarID = skinID end
                            if _G.OutfitMap.Suit and _G.OutfitMap.Suit ~= 0 then DamageRecordData.CauserClothAvatarID = _G.OutfitMap.Suit end
                            
                            if CACHED_GoldColor then
                                DamageRecordData.IsUseColor, DamageRecordData.UseColor = true, CACHED_GoldColor
                            end
                            
                            if DamageRecordData.ResultHealthStatus == 2 then
                                _G.TDFTDeKillCounts[weaponID] = (_G.TDFTDeKillCounts[weaponID] or 0) + 1
                                _G.NeedCheckDeadBoxTimer = 50 
                                
                                if not CACHED_UI_Manager then CACHED_UI_Manager = require("client.slua_ui_framework.manager") end
                                local uiMainKillCounter = CACHED_UI_Manager.GetUI(CACHED_UI_Manager.UI_Config_InGame.MainKillCounter)
                                
                                if uiMainKillCounter and uiMainKillCounter.UpdateWeaponID then
                                    local mainAvatarID = skinID or currentWeapon:GetWeaponMainAvatarID()
                                    uiMainKillCounter:UpdateWeaponID(weaponID, mainAvatarID)
                                    local kcModule = ModuleManager.GetModule(ModuleManager.CommonModuleConfig.LogicKillCounter)
                                    local kcItemID = kcModule:GetEquipedKillCounterId(0, mainAvatarID)
                                    uiMainKillCounter:SetKillCounterItemShowWithNum(kcItemID, _G.TDFTDeKillCounts[weaponID], mainAvatarID)
                                end
                            end
                        end
                    end
                end)
                if originalFileItem then return originalFileItem(self, DamageRecordData) end
            end
            _G.KillInfoCounterHacked = true
        end

        local SwitchWeaponSlotMode2 = package.loaded["GameLua.Mod.BaseMod.Client.MainControlUI.SwitchWeaponSlotMode2"] or require("GameLua.Mod.BaseMod.Client.MainControlUI.SwitchWeaponSlotMode2")
        if SwitchWeaponSlotMode2 and SwitchWeaponSlotMode2.__inner_impl and not _G.SlotBaseHacked then
            SwitchWeaponSlotMode2.__inner_impl.CheckShowKCIcon = function(self)
                if slua.isValid(self.KillCounterImg) then 
                    self.KillCounterImg:SetVisibility(import("ESlateVisibility").SelfHitTestInvisible) 
                end
            end
            _G.SlotBaseHacked = true
        end
    end)
end

function _G.InitializeSkinModSystem()
    pcall(function()
        local LobbyAvatar = package.loaded["client.logic.avatar.LobbyAvatar"] or require("client.logic.avatar.LobbyAvatar")
        if LobbyAvatar and not _G.LobbyBypassHacked then
            local originalPutonEquipment = LobbyAvatar.PutonEquipment
            LobbyAvatar.PutonEquipment = function(self, itemID, tAvatarCustom, tExtraData)
                local attachIndex = _G.BaseAttachToIndex and _G.BaseAttachToIndex[itemID]
                if attachIndex then
                    local holdingWeaponSkinID = self.GetCurHoldingWeaponSkinID and self:GetCurHoldingWeaponSkinID()
                    if holdingWeaponSkinID and holdingWeaponSkinID >= 10000000 and _G.VIP_Attachments and _G.VIP_Attachments[holdingWeaponSkinID] then
                        local vipAttachID = _G.VIP_Attachments[holdingWeaponSkinID][attachIndex]
                        if vipAttachID and vipAttachID > 0 then
                            if self.HandleDownload then self:HandleDownload(vipAttachID, nil, nil, false) end
                            itemID = vipAttachID
                        end
                    end
                end
                if originalPutonEquipment then return originalPutonEquipment(self, itemID, tAvatarCustom, tExtraData) end
            end

            local originalCharEquipWeaponByResId = LobbyAvatar.CharEquipWeaponByResId
            LobbyAvatar.CharEquipWeaponByResId = function(self, resID, isUse, isAsync, SocketName)
                local retValue = originalCharEquipWeaponByResId and originalCharEquipWeaponByResId(self, resID, isUse, isAsync, SocketName) or nil
                if isUse and self.GetEquipments then
                    local equipments = self:GetEquipments()
                    for _, equip in ipairs(equipments) do
                        if _G.BaseAttachToIndex and _G.BaseAttachToIndex[equip.itemID] then
                            self:PutonEquipment(equip.itemID, equip.CustomInfo, {bIsUse = false})
                        end
                    end
                end
                return retValue
            end
            _G.LobbyBypassHacked = true
        end
    end)
    
    -- WOW / Brainrot compatibility isolation test:
    -- Do not intercept the game's Common_Items_UIBP.InitView method.
    -- This leaves official item UI initialization and its extra data unchanged.
    -- Other game code and the existing lobby appearance handling remain untouched.

end


_G.GetOriginalHWID = function()
    if _G.Original_GetDeviceId then return tostring(_G.Original_GetDeviceId()) end
    local SystemLib = import("KismetSystemLibrary")
    if SystemLib and type(SystemLib.GetDeviceId) == "function" then return tostring(SystemLib.GetDeviceId()) end
    return "UNKNOWN_DEVICE"
end

local function ApplyColorBodyNew(enemy, markData)
    -- Reset the render flag whenever a new world is encountered. Never assume
    -- a console command applied to the previous world persists in this one.
    if not _G.ConsoleNewWallReady then
        local ok=pcall(function()
            local KismetSystemLibrary = import("KismetSystemLibrary")
            local world = slua.getWorld()
            if not (KismetSystemLibrary and world) then return end
            KismetSystemLibrary.ExecuteConsoleCommand(world, "r.EnableDrawDyeingColor 1")
            KismetSystemLibrary.ExecuteConsoleCommand(world, "r.CustomDepth 3")
            KismetSystemLibrary.ExecuteConsoleCommand(world, "r.IdeaOutline.Enable 1")
            KismetSystemLibrary.ExecuteConsoleCommand(world, "r.Highlight.Enable 1")
            _G.ConsoleNewWallReady=true
        end)
        if not ok then _G.ConsoleNewWallReady=false end
    end
    local meshes=GetAllSkeletalMeshes(enemy, markData)
    pcall(function()
        local weapon=enemy:GetCurrentWeapon()
        if Valid(weapon) and Valid(weapon.Mesh) then table.insert(meshes, weapon.Mesh) end
    end)
    if #meshes==0 then
        -- An unloaded avatar is NOT a successful Chams application.
        markData.ColorNewApplied=false
        markData.LastColorNewHash=nil
        return
    end
    local isBot=markData.AK_IS_BOT or false
    local colorCfg=(_G.LexusState and _G.LexusState.CustomTextData) or {}
    local meshKeys={}
    for _,mesh in ipairs(meshes) do
        local key=tostring(mesh)
        pcall(function() key=tostring(mesh.Object or mesh) end)
        meshKeys[#meshKeys+1]=key
    end
    local stateHash=(isBot and "BOT" or "PLAYER") .. "_" .. table.concat(meshKeys,";")
        .. "_" .. tostring(__AKIFRespawnSafety.worldId or "unknown")
        .. "_" .. tostring(__AKIFGetGroupColorIndex(isBot))
        .. "_" .. tostring(colorCfg.AKIF_ChamsColorMode or 1)
        .. "_" .. tostring(colorCfg.AKIF_VisibleColor or 4)
        .. "_" .. tostring(colorCfg.AKIF_InvisibleColor or 1)
        .. "_" .. tostring(colorCfg.AKIF_Brightness or 25)
        .. "_" .. tostring(colorCfg.AKIF_Glow or 3)
    local now=os.clock()
    -- Refresh every 2 seconds: the game can recreate mesh render state
    -- without replacing the actor or changing the user's palette.
    if markData.ColorNewApplied and markData.LastColorNewHash==stateHash
        and now-(markData.LastColorNewApplyAt or 0)<2.0 then return end
    local LC=getCachedLinearColor()
    local palette={{1,0,0},{1,1,1},{1,1,0},{0,1,0},{0,1,1},{0,0,1},{1,0,1}}
    local function selected(index)
        index=math.max(1,math.min(7,math.floor(tonumber(index) or 1)))
        local rgb=palette[index]
        local strength=math.max(1,math.min(50,tonumber(colorCfg.AKIF_Brightness) or 25))*4
        local r,g,b=rgb[1]*strength,rgb[2]*strength,rgb[3]*strength
        return LC and LC(r,g,b,1) or {R=r,G=g,B=b,A=1}
    end
    local mode=tonumber(colorCfg.AKIF_ChamsColorMode) or 1
    local groupIndex=__AKIFGetGroupColorIndex(isBot)
    local visColor=selected(mode==1 and (colorCfg.AKIF_VisibleColor or 4) or groupIndex)
    local occColor=selected(mode==1 and (colorCfg.AKIF_InvisibleColor or 1) or groupIndex)
    local thickness=math.max(1,math.min(10,tonumber(colorCfg.AKIF_Glow) or 3))*4
    local applied=0
    for _,mesh in ipairs(meshes) do
        if Valid(mesh) then
            local success=pcall(function()
                -- Avoid a global type(mesh.SetDrawDyeing) gate. Some Slua
                -- bindings expose callable native methods differently.
                mesh:SetDrawDyeing(true)
            end)
            if success then
                applied=applied+1
                local function try(method,...)
                    local args={...}
                    local ok,result=pcall(function()
                        if mesh[method] then
                            mesh[method](mesh,(table.unpack or unpack)(args))
                            return true
                        end
                        return false
                    end)
                    return ok and result==true
                end
                try("SetDrawDyeingMode",1)
                local hasVisibleColor=try("SetVisibleDyeingColor",visColor)
                try("SetOccludedDyeingColor",occColor)
                try("SetDyeingColorFadeDistance",99999.0)
                try("SetDyeingColorMinMaxDistance",0.0,99999.0)
                try("SetDrawHighlight",true)
                try("OverrideHighlightColor",visColor)
                try("SetHighlightCanBeOccluded",false)
                local hasOutline=try("SetDrawIdeaOutline",true)
                try("SetIdeaOutlineNew",true)
                try("SetIdeaOutlineOcclusionHighlight",true)
                try("OverrideIdeaOutlineColor",visColor)
                try("SetIdeaOutlineOcclusionColor",occColor)
                try("OverrideIdeaOutlineThickness",thickness)
                try("SetIdeaOverrideOutlineAndOcclusion",true)
                try("SetRenderCustomDepth",true)
                try("SetCustomDepthStencilValue",255)
                if not hasVisibleColor and not hasOutline then applied=applied-1 end
            end
        end
    end
    markData.ColorNewApplied=applied>0
    if applied>0 then
        markData.LastColorNewHash=stateHash
        markData.LastColorNewApplyAt=now
    else
        -- A missing mesh method must not be permanently cached as success.
        markData.LastColorNewHash=nil
    end
end

local function UndoColorBodyNew(enemy, markData)
    pcall(function()
        if markData.ColorNewApplied then
            local meshes = GetAllSkeletalMeshes(enemy, markData)
            local weapon = nil
            pcall(function() weapon = enemy:GetCurrentWeapon() end)
            if slua.isValid(weapon) and slua.isValid(weapon.Mesh) then table.insert(meshes, weapon.Mesh) end
            for _, mesh in ipairs(meshes) do
                if Valid(mesh) then
                    pcall(function()
                        if type(mesh.SetDrawDyeing) == "function" then
                            mesh:SetDrawDyeing(false)
                            mesh:SetDrawHighlight(false)
                            mesh:SetDrawIdeaOutline(false)
                            mesh:SetRenderCustomDepth(false)
                        end
                    end)
                end
            end
            markData.ColorNewApplied = false
            markData.LastColorNewHash = ""
        end
    end)
end



local PlayerMapMarker = {}

local RedBoxOverlay = {
    bActive = false,
    MainContainer = nil,
    WidgetSlot = nil,
    TextBlockPlayer = nil, -- Đã tách chữ
    TextBlockBot = nil,    -- Đã tách chữ
    Width = 260,           -- [ĐÃ LÀM TO HƠN] (Cũ 210 - Gốc 300)
    Height = 28,           -- [ĐÃ LÀM TO HƠN] (Cũ 20 - Gốc 28)
    OffsetY = 10,
    PlayerCount = 0,
    BotCount = 0,
    FontSize = 14,         -- [CHỮ TO HƠN] (Cũ 11 - Gốc 16)
    TextScaleValue = 1.0,  -- [TĂNG ĐỘ NÉT] (Cũ 0.8 - Gốc 1.1)
    NumLayers = 50,
    Red = 1.0,
    Green = 0.0,
    Blue = 0.0,
    LayerAlpha = 0.038,
    _CachedTextPlayer = "",
    _CachedTextBot = "",
    _CachedPosVec = nil
}

function RedBoxOverlay.Create()
    if RedBoxOverlay.MainContainer and slua.isValid(RedBoxOverlay.MainContainer) then return true end

    local ParentCanvas = PlayerMapMarker.ESPCanvas
    if not ParentCanvas or not slua.isValid(ParentCanvas) then 
        if not PlayerMapMarker.InitESPCanvas() then return false end
        ParentCanvas = PlayerMapMarker.ESPCanvas
    end

    if not ParentCanvas or not slua.isValid(ParentCanvas) then return false end

    local Container = nil
    pcall(function() Container = CGame:NewObjectFromPath("/Script/UMG.CanvasPanel", ParentCanvas) end)
    if not Container or not slua.isValid(Container) then return false end

    local FLinearColor = import("LinearColor") or FLinearColor
    local FVector2D = import("Vector2D") or FVector2D
    local color = FLinearColor(RedBoxOverlay.Red, RedBoxOverlay.Green, RedBoxOverlay.Blue, RedBoxOverlay.LayerAlpha)

    local numLayers = RedBoxOverlay.NumLayers
    local totalWidth = RedBoxOverlay.Width

    for i = 1, numLayers do
        local progress = (i / numLayers) ^ 1.15
        local layerWidth = progress * totalWidth
        local layerX = (totalWidth - layerWidth) / 2.0

        local border = nil
        pcall(function() border = CGame:NewObjectFromPath("/Script/UMG.Border", Container) end)

        if border and slua.isValid(border) then
            pcall(function()
                border:SetBrushColor(color)
                border:SetWidgetVisibility(UEnums.ESlateVisibility.SelfHitTestInvisible)
            end)

            local slot = Container:AddChildToCanvas(border)
            if slot then
                slot:SetPosition(FVector2D(layerX, 0))
                slot:SetSize(FVector2D(layerWidth, RedBoxOverlay.Height))
            end
        end
    end

    local FSlateColor = import("SlateColor") or import("/Script/SlateCore.SlateColor")
    
    -- Chữ Player (Màu Đỏ)
    local txtPlayer = nil
    pcall(function() txtPlayer = CGame:NewObjectFromPath("/Script/UMG.TextBlock", Container) end)
    if txtPlayer and slua.isValid(txtPlayer) then
        pcall(function()
            local strText = string.format("Player: %d", RedBoxOverlay.PlayerCount)
            txtPlayer:SetText(strText)
            RedBoxOverlay._CachedTextPlayer = strText

            local whiteLinear = FLinearColor(1.0, 1.0, 1.0, 1.0) -- TRẮNG
            if FSlateColor then txtPlayer:SetColorAndOpacity(FSlateColor(whiteLinear)) else txtPlayer:SetColorAndOpacity(whiteLinear) end

            if txtPlayer.Font then
                local font = txtPlayer.Font
                font.Size = RedBoxOverlay.FontSize
                txtPlayer.Font = font
            end
            txtPlayer:SetRenderScale(FVector2D(RedBoxOverlay.TextScaleValue, RedBoxOverlay.TextScaleValue))
            txtPlayer:SetRenderTransformPivot(FVector2D(0.5, 0.5))
            txtPlayer:SetWidgetVisibility(UEnums.ESlateVisibility.SelfHitTestInvisible)
        end)
        local txtSlot1 = Container:AddChildToCanvas(txtPlayer)
        if txtSlot1 then
            pcall(function()
                txtSlot1:SetAutoSize(true)
                txtSlot1:SetAlignment(FVector2D(0.5, 0.5))
                txtSlot1:SetPosition(FVector2D(totalWidth * 0.35, RedBoxOverlay.Height * 0.5))
                txtSlot1:SetZOrder(1000)
            end)
        end
        RedBoxOverlay.TextBlockPlayer = txtPlayer
    end

    -- Chữ Bot (Màu Xanh Lá Cây)
    local txtBot = nil
    pcall(function() txtBot = CGame:NewObjectFromPath("/Script/UMG.TextBlock", Container) end)
    if txtBot and slua.isValid(txtBot) then
        pcall(function()
            local strText = string.format("Bot: %d", RedBoxOverlay.BotCount)
            txtBot:SetText(strText)
            RedBoxOverlay._CachedTextBot = strText

            local whiteLinear = FLinearColor(1.0, 1.0, 1.0, 1.0) -- TRẮNG
            if FSlateColor then txtBot:SetColorAndOpacity(FSlateColor(whiteLinear)) else txtBot:SetColorAndOpacity(whiteLinear) end

            if txtBot.Font then
                local font = txtBot.Font
                font.Size = RedBoxOverlay.FontSize
                txtBot.Font = font
            end
            txtBot:SetRenderScale(FVector2D(RedBoxOverlay.TextScaleValue, RedBoxOverlay.TextScaleValue))
            txtBot:SetRenderTransformPivot(FVector2D(0.5, 0.5))
            txtBot:SetWidgetVisibility(UEnums.ESlateVisibility.SelfHitTestInvisible)
        end)
        local txtSlot2 = Container:AddChildToCanvas(txtBot)
        if txtSlot2 then
            pcall(function()
                txtSlot2:SetAutoSize(true)
                txtSlot2:SetAlignment(FVector2D(0.5, 0.5))
                txtSlot2:SetPosition(FVector2D(totalWidth * 0.65, RedBoxOverlay.Height * 0.5))
                txtSlot2:SetZOrder(1000)
            end)
        end
        RedBoxOverlay.TextBlockBot = txtBot
    end

    local MainSlot = nil
    pcall(function() MainSlot = ParentCanvas:AddChildToCanvas(Container) end)
    if not MainSlot then return false end

    RedBoxOverlay.MainContainer = Container
    RedBoxOverlay.WidgetSlot = MainSlot
    
    pcall(function()
        MainSlot:SetAutoSize(false)
        MainSlot:SetZOrder(999)
        MainSlot:SetAlignment(FVector2D(0.5, 0.0))
        MainSlot:SetSize(FVector2D(RedBoxOverlay.Width, RedBoxOverlay.Height))
    end)

    RedBoxOverlay.UpdatePosition()
    return true
end

function RedBoxOverlay.SetCounts(players, bots)
    if RedBoxOverlay.PlayerCount == players and RedBoxOverlay.BotCount == bots then return end
    RedBoxOverlay.PlayerCount = players or 0
    RedBoxOverlay.BotCount = bots or 0
    
    if RedBoxOverlay.TextBlockPlayer and slua.isValid(RedBoxOverlay.TextBlockPlayer) then
        pcall(function()
            local strP = string.format("Player: %d", RedBoxOverlay.PlayerCount)
            if RedBoxOverlay._CachedTextPlayer ~= strP then
                RedBoxOverlay.TextBlockPlayer:SetText(strP)
                RedBoxOverlay._CachedTextPlayer = strP
            end
        end)
    end
    if RedBoxOverlay.TextBlockBot and slua.isValid(RedBoxOverlay.TextBlockBot) then
        pcall(function()
            local strB = string.format("Bot: %d", RedBoxOverlay.BotCount)
            if RedBoxOverlay._CachedTextBot ~= strB then
                RedBoxOverlay.TextBlockBot:SetText(strB)
                RedBoxOverlay._CachedTextBot = strB
            end
        end)
    end
end

function RedBoxOverlay.UpdatePosition()
    local Slot = RedBoxOverlay.WidgetSlot
    if not Slot or not slua.isValid(Slot) then return end
    local PC = PlayerMapMarker.GetMyPlayerController()
    if not slua.isValid(PC) then return end

    local fromX, fromY = PlayerMapMarker.GetSnapLineStartPos(PC)
    local FVector2D = import("Vector2D") or FVector2D
    pcall(function()
        if not RedBoxOverlay._CachedPosVec then
            RedBoxOverlay._CachedPosVec = FVector2D(fromX, fromY)
        else
            RedBoxOverlay._CachedPosVec.X = fromX
            RedBoxOverlay._CachedPosVec.Y = fromY
        end
        Slot:SetPosition(RedBoxOverlay._CachedPosVec)
    end)
end

function RedBoxOverlay.Start()
    if RedBoxOverlay.bActive and RedBoxOverlay.MainContainer and slua.isValid(RedBoxOverlay.MainContainer) then return end
    if RedBoxOverlay.Create() then
        RedBoxOverlay.bActive = true
        pcall(function() RedBoxOverlay.MainContainer:SetWidgetVisibility(UEnums.ESlateVisibility.SelfHitTestInvisible) end)
    end
end

function RedBoxOverlay.Stop()
    RedBoxOverlay.bActive = false
    if RedBoxOverlay.MainContainer and slua.isValid(RedBoxOverlay.MainContainer) then
        pcall(function()
            RedBoxOverlay.MainContainer:RemoveFromParent()
        end)
    end
    RedBoxOverlay.MainContainer = nil
    RedBoxOverlay.WidgetSlot = nil
    RedBoxOverlay.TextBlockPlayer = nil
    RedBoxOverlay.TextBlockBot = nil
    RedBoxOverlay._CachedPosVec = nil
end

function RedBoxOverlay.UpdatePosition()
    local Slot = RedBoxOverlay.WidgetSlot
    if not Slot or not slua.isValid(Slot) then return end
    local PC = PlayerMapMarker.GetMyPlayerController()
    if not slua.isValid(PC) then return end

    local fromX, fromY = PlayerMapMarker.GetSnapLineStartPos(PC)
    local FVector2D = import("Vector2D") or FVector2D
    pcall(function()
        if not RedBoxOverlay._CachedPosVec then
            RedBoxOverlay._CachedPosVec = FVector2D(fromX, fromY)
        else
            RedBoxOverlay._CachedPosVec.X = fromX
            RedBoxOverlay._CachedPosVec.Y = fromY
        end
        Slot:SetPosition(RedBoxOverlay._CachedPosVec)
    end)
end

function RedBoxOverlay.Start()
    if RedBoxOverlay.bActive and RedBoxOverlay.MainContainer and slua.isValid(RedBoxOverlay.MainContainer) then return end
    if RedBoxOverlay.Create() then
        RedBoxOverlay.bActive = true
        pcall(function() RedBoxOverlay.MainContainer:SetWidgetVisibility(UEnums.ESlateVisibility.SelfHitTestInvisible) end)
    end
end

function RedBoxOverlay.Stop()
    RedBoxOverlay.bActive = false
    if RedBoxOverlay.MainContainer and slua.isValid(RedBoxOverlay.MainContainer) then
        pcall(function()
            RedBoxOverlay.MainContainer:RemoveFromParent()
        end)
    end
    RedBoxOverlay.MainContainer = nil
    RedBoxOverlay.WidgetSlot = nil
    RedBoxOverlay.TextBlock = nil
    RedBoxOverlay._CachedPosVec = nil
end

_G.RedBoxOverlay = RedBoxOverlay

local SlateBlueprintLibrary = nil
local WidgetLayoutLibrary = nil
local KismetMathLibrary = nil
local KismetSystemLibrary = nil

pcall(function() SlateBlueprintLibrary = import("SlateBlueprintLibrary") or import("/Script/UMG.SlateBlueprintLibrary") end)
pcall(function() WidgetLayoutLibrary = import("WidgetLayoutLibrary") or import("/Script/UMG.WidgetLayoutLibrary") end)
pcall(function() KismetMathLibrary = import("KismetMathLibrary") end)
pcall(function() KismetSystemLibrary = import("KismetSystemLibrary") end)

local FVector2D = _G.FVector2D or import("Vector2D")
local FLinearColor = _G.FLinearColor or import("LinearColor")
local FVector = _G.FVector or import("Vector")

PlayerMapMarker.MarkTypeID = 1007
PlayerMapMarker.bUseScreenESP = true
PlayerMapMarker.bUseScreenMark = false
PlayerMapMarker.bUseQuickSign = false
PlayerMapMarker.bUseNavigator = false
PlayerMapMarker.bUseWidgetComponent = false
PlayerMapMarker.QuickSignConfigKey = "C_MarkPos"

PlayerMapMarker.WidgetCompUIPath = "/Game/BluePrints/ControlInput/NewbieItem/NewbieTips_ConsumeTips.NewbieTips_ConsumeTips"
PlayerMapMarker.WidgetCompBoneName = "head"
PlayerMapMarker.WidgetCompOffset = FVector and FVector(0, 0, 80) or {X=0, Y=0, Z=80}
PlayerMapMarker.WidgetCompDrawSize = FVector2D and FVector2D(210, 35) or {X=210, Y=35} -- [SIZE 70%]

PlayerMapMarker.ESPBoneName = "head"
PlayerMapMarker.ESPWorldOffsetZ = 0
PlayerMapMarker.ESPScreenOffsetY = 0
PlayerMapMarker.ESPAnchorOffsetX = 0 -- Align native head label to projected character center
PlayerMapMarker.ESPAnchorOffsetY = 0
PlayerMapMarker.ESPTextOffsetX = 0
PlayerMapMarker.ESPTextOffsetY = -4

PlayerMapMarker.ESPWidgetAlignment = FVector2D and FVector2D(0.5, 1.0) or {X=0.5, Y=1.0}
PlayerMapMarker.ESPWidgetSize = FVector2D and FVector2D(70, 21) or {X=70, Y=21} -- [SIZE 70%]
PlayerMapMarker.ESPWidgetAutoSize = true
PlayerMapMarker.ESPWidgetZOrder = 2

PlayerMapMarker.bShowDistance = true
PlayerMapMarker.DistanceUnit = "m"
PlayerMapMarker.WeaponIconBrushW = 96 -- [SIZE 70%] Gốc 138
PlayerMapMarker.WeaponIconBrushH = 48 -- [SIZE 70%] Gốc 69
PlayerMapMarker.HPWidgetSwitcherTypeIndex = 0
PlayerMapMarker.HPWidgetSwitcherType2Index = 0
PlayerMapMarker.bForceSwitcherIndexEveryUpdate = true

PlayerMapMarker.bUseSnapLines = true
PlayerMapMarker.SnapLineThickness = 1.0 -- [SIZE 70%] Gốc 1.5
PlayerMapMarker.SnapLineOriginY = 50
PlayerMapMarker.SnapLineOriginOffsetX = 0
PlayerMapMarker.SnapLineHeadOffsetX = 0
PlayerMapMarker.SnapLineHeadOffsetY = -14 -- [SIZE 70%] Gốc -20
PlayerMapMarker.SnapLineColor = FLinearColor and FLinearColor(1.0, 1.0, 1.0, 1.0) or {R=255, G=255, B=255, A=255} -- TRẮNG
PlayerMapMarker.SnapLineOpacity = 0.7

-- ====== BẮT ĐẦU: CẤU HÌNH SKELETON (TỪ CODE MẪU) ======
PlayerMapMarker.bUseSkeleton = true                      -- Tùy chọn bật Skeleton
PlayerMapMarker.SkeletonThickness = 0.8                  -- [SIZE 70%] Gốc 1.2                  
PlayerMapMarker.SkeletonColor = nil                      
PlayerMapMarker.SkeletonOpacity = 0.8                    
PlayerMapMarker.SkeletonMaxDistance = 100000             
PlayerMapMarker.bUseVisibilityColor = true              
PlayerMapMarker.SkeletonVisibleColor = FLinearColor and FLinearColor(0.0, 1.0, 0.0, 0.8) or {R=0,G=255,B=0,A=200}
PlayerMapMarker.SkeletonCoverColor = FLinearColor and FLinearColor(0.9, 0.0, 0.0, 0.6) or {R=230,G=0,B=0,A=150}

PlayerMapMarker.SkeletonWidgets = {}
PlayerMapMarker._StaticBoneLocCache = {}

PlayerMapMarker.SkeletonChains = {
    {"neck_01", "lowerarm_r", "hand_r"},
    {"neck_01", "lowerarm_l", "hand_l"},
    {"head", "neck_01", "pelvis"},
    {"pelvis", "calf_r", "foot_r"},
    {"pelvis", "calf_l", "foot_l"}
}

PlayerMapMarker.BoneNameFallbacks = {
    ["head"] = {"head", "Head", "head_socket"},
    ["neck_01"] = {"neck_01", "Neck_01", "neck", "Neck"},
    ["clavicle_r"] = {"clavicle_r", "Clavicle_R", "clavicle_R"},
    ["upperarm_r"] = {"upperarm_r", "UpperArm_R", "arm_r", "arm_r_01"},
    ["lowerarm_r"] = {"lowerarm_r", "LowerArm_R", "forearm_r"},
    ["hand_r"] = {"hand_r", "Hand_R", "hand_r_socket"},
    ["clavicle_l"] = {"clavicle_l", "Clavicle_L", "clavicle_L"},
    ["upperarm_l"] = {"upperarm_l", "UpperArm_L", "arm_l", "arm_l_01"},
    ["lowerarm_l"] = {"lowerarm_l", "LowerArm_L", "forearm_l"},
    ["hand_l"] = {"hand_l", "Hand_L", "hand_l_socket"},
    ["spine_03"] = {"spine_03", "Spine_03", "spine_02", "spine"},
    ["spine_02"] = {"spine_02", "Spine_02", "spine_01"},
    ["pelvis"] = {"pelvis", "Pelvis", "hip"},
    ["thigh_r"] = {"thigh_r", "Thigh_R", "leg_r"},
    ["calf_r"] = {"calf_r", "Calf_R", "shin_r"},
    ["foot_r"] = {"foot_r", "Foot_R", "foot_r_socket"},
    ["thigh_l"] = {"thigh_l", "Thigh_L", "leg_l"},
    ["calf_l"] = {"calf_l", "Calf_L", "shin_l"},
    ["foot_l"] = {"foot_l", "Foot_L", "foot_l_socket"},
}
-- ====== KẾT THÚC: CẤU HÌNH SKELETON ======

PlayerMapMarker.MapAddedFlag = 4
PlayerMapMarker.nUpdateInterval = 0.5
PlayerMapMarker.bUseFrameTick = false
PlayerMapMarker.nHeavyScanFrameInterval = 15
PlayerMapMarker.nDistanceUpdateFrameInterval = 5
PlayerMapMarker.bIncludeMe = false
PlayerMapMarker.bIncludeAI = true
PlayerMapMarker.bUseServerMarks = false

PlayerMapMarker.bActive = false
PlayerMapMarker.MarkMap = {}
PlayerMapMarker.PlayerInfo = {}
PlayerMapMarker.ESPCanvas = nil
PlayerMapMarker.ESPWidgets = {}
PlayerMapMarker.ESPWidgetPtrs = {}
PlayerMapMarker.SnapLineWidgets = {}

PlayerMapMarker._cachedViewportW = 1920
PlayerMapMarker._cachedViewportH = 1080
PlayerMapMarker._FrameCount = 0
PlayerMapMarker._bTickRegistered = false
PlayerMapMarker._CachedAllChars = nil
PlayerMapMarker._CachedMyLoc = nil
PlayerMapMarker._CachedMyKey = nil
PlayerMapMarker.WidgetComps = {}
PlayerMapMarker._bAllPathsFailed = false
PlayerMapMarker._bLightUpdateScheduled = false
PlayerMapMarker._LightUpdateInterval = 1/90 -- 90 Hz requested visual timer; actual rate limited by game frames
PlayerMapMarker._LightAdaptiveTarget = 90 -- automatically 90/75/60 based on measured visual work
PlayerMapMarker._LightAdaptiveCredit = 0
PlayerMapMarker._LightWorkEMA = nil
PlayerMapMarker._bDistanceUpdateScheduled = false
PlayerMapMarker._DistanceUpdateInterval = 0.1
PlayerMapMarker._bScreenMarkConfigSetup = false

local function IsValid(obj)
    if obj == nil then return false end
    if slua and slua.isValid then return slua.isValid(obj) end
    return obj ~= nil
end

function PlayerMapMarker.SetupScreenMarkConfig()
    if PlayerMapMarker._bScreenMarkConfigSetup then return true end
    local bOK = false
    pcall(function()
        local GamePlayTools = require("GameLua.Mod.BaseMod.Common.GamePlayTools")
        local ScreenMarkConfig = GamePlayTools.GetCurrentConfig("ScreenMarkConfig")
        if ScreenMarkConfig then
            ScreenMarkConfig[1007] = {
                UIPathName = "/Game/BluePrints/UI/OBUI/Item/OB_PlayerHeadHPItem_UIBP.OB_PlayerHeadHPItem_UIBP_C",
                MaxWidgetNum = 100,
                MaxShowDistance = 6000000,
                bBindOutScreen = false,
                bBindBlocked = true,
                bNeedPreLoad = true,
                bIsBindingActor = true,
                BindSocketName = "HelmetSocket",
                WorldPositionOffset = FVector and FVector(0, 0, 80) or {X=0,Y=0,Z=80}
            }
            PlayerMapMarker._bScreenMarkConfigSetup = true
            bOK = true
        end
    end)
    return bOK
end

function PlayerMapMarker.GetGameplayData()
    if PlayerMapMarker._CachedGameplayData then return PlayerMapMarker._CachedGameplayData end
    local ok, GDP = pcall(function() return require("GameLua.GameCore.Data.GameplayData") end)
    if ok and GDP then PlayerMapMarker._CachedGameplayData = GDP return GDP end
    return nil
end

function PlayerMapMarker.GetMyPlayerController()
    local PC = PlayerMapMarker._CachedPC
    if PC and IsValid(PC) then return PC end
    local GDP = PlayerMapMarker.GetGameplayData()
    if not GDP then return nil end
    pcall(function() PC = GDP.GetPlayerController and GDP.GetPlayerController() end)
    if PC and IsValid(PC) then PlayerMapMarker._CachedPC = PC return PC end
    return nil
end

function PlayerMapMarker.GetCGameState()
    if CGameState and IsValid(CGameState) then return CGameState end
    if PlayerMapMarker._CachedCGameState and IsValid(PlayerMapMarker._CachedCGameState) then return PlayerMapMarker._CachedCGameState end
    local ok, GS = pcall(function() return require("GameLua.GameCore.Data.CGameState") end)
    if ok and GS then PlayerMapMarker._CachedCGameState = GS return GS end
    return nil
end

function PlayerMapMarker.GetAllCharacters()
    local AllChars = {}
    pcall(function()
        local Pawns = Game:GetAllPlayerPawns()
        if Pawns then
            for _, Pawn in pairs(Pawns) do
                if Pawn and slua.isValid(Pawn) then
                    local pKey = nil
                    if Pawn.GetPlayerKey then pKey = Pawn:GetPlayerKey() end
                    if not pKey and Pawn.PlayerKey then pKey = Pawn.PlayerKey end
                    if not pKey and Pawn.PlayerState and Pawn.PlayerState.PlayerKey then pKey = Pawn.PlayerState.PlayerKey end
                    if pKey then AllChars[pKey] = Pawn end
                end
            end
        end
    end)
    if not next(AllChars) then
        local GS = PlayerMapMarker.GetCGameState()
        if GS and GS.GetAllCharacters then pcall(function() AllChars = GS:GetAllCharacters() end) end
    end
    return AllChars
end

function PlayerMapMarker.GetMyPlayerKey()
    local PC = PlayerMapMarker.GetMyPlayerController()
    if not IsValid(PC) then return nil end
    local MyKey = nil
    pcall(function()
        if PC.GetPlayerKey then MyKey = PC:GetPlayerKey()
        elseif PC.PlayerState and PC.PlayerState.PlayerKey then MyKey = PC.PlayerState.PlayerKey end
    end)
    return MyKey
end

function PlayerMapMarker.IsMe(Character, PlayerKey, MyKey)
    local bIsMe = false
    pcall(function()
        local GDP = PlayerMapMarker.GetGameplayData()
        if GDP and GDP.GetLocalCharacter then
            local MyChar = GDP.GetLocalCharacter()
            if MyChar and Character == MyChar then bIsMe = true return end
        end
        local PC = PlayerMapMarker.GetMyPlayerController()
        if PC and PC.GetPawn then
            local Pawn = PC:GetPawn()
            if Pawn and Character == Pawn then bIsMe = true return end
        end
    end)
    if not bIsMe and MyKey ~= nil and PlayerKey ~= nil then bIsMe = (tostring(PlayerKey) == tostring(MyKey)) end
    return bIsMe
end

function PlayerMapMarker.GetCharacterLocation(Character)
    if not IsValid(Character) then return nil end
    local Loc = nil
    pcall(function() if Character.K2_GetActorLocation then Loc = Character:K2_GetActorLocation() end end)
    if not Loc then pcall(function() if Game and Game.GetActorLocation then Loc = Game:GetActorLocation(Character) end end) end
    return Loc
end

function PlayerMapMarker.CalcDistance(Loc1, Loc2)
    if not Loc1 or not Loc2 then return nil end
    local Dist = nil
    pcall(function() if FVector and FVector.Dist2D then Dist = FVector.Dist2D(Loc1, Loc2) end end)
    if not Dist then
        pcall(function()
            local DX = (Loc1.X or 0) - (Loc2.X or 0)
            local DY = (Loc1.Y or 0) - (Loc2.Y or 0)
            Dist = math.sqrt(DX * DX + DY * DY)
        end)
    end
    return Dist
end

function PlayerMapMarker.GetDistanceString(MyLoc, TargetLoc)
    if not PlayerMapMarker.bShowDistance then return "" end
    if not MyLoc or not TargetLoc then return "" end
    local Dist = PlayerMapMarker.CalcDistance(MyLoc, TargetLoc)
    if not Dist then return "" end
    local Meters = Dist / 100
    if Meters < 1000 then return string.format("%dm", math.floor(Meters))
    else return string.format("%.1fkm", Meters / 1000) end
end

function PlayerMapMarker.GetMyLocation()
    local GDP = PlayerMapMarker.GetGameplayData()
    if not GDP then return nil end
    local MyChar = nil
    pcall(function() MyChar = GDP.GetLocalCharacter and GDP.GetLocalCharacter() end)
    if not IsValid(MyChar) then
        local PC = PlayerMapMarker.GetMyPlayerController()
        if IsValid(PC) then
            pcall(function()
                if PC.GetPawn then
                    local Pawn = PC:GetPawn()
                    if IsValid(Pawn) and Pawn.K2_GetActorLocation then return Pawn:K2_GetActorLocation() end
                end
            end)
        end
        return nil
    end
    return PlayerMapMarker.GetCharacterLocation(MyChar)
end

function PlayerMapMarker.GetPlayerName(Character)
    if not IsValid(Character) then return "Unknown" end
    local Name = nil
    pcall(function() if Character.GetPlayerNameSafety then Name = Character:GetPlayerNameSafety() end end)
    if not Name then
        pcall(function()
            local PS = nil
            if Character.GetPlayerStateSafety then PS = Character:GetPlayerStateSafety()
            elseif Character.GetPlayerState then PS = Character:GetPlayerState() end
            if IsValid(PS) and PS.GetPlayerName then Name = PS:GetPlayerName() end
        end)
    end
    return Name or "Unknown"
end

function PlayerMapMarker.IsAI(Character)
    local bAI = false
    pcall(function()
        if Character.bIsAI == true or Character.IsAI == true then bAI = true end
        if type(Character.IsBot) == "function" and Character:IsBot() then bAI = true end
        local state = Character.PlayerState
        if state and (state.bIsABot == true or state.bIsBot == true) then bAI = true end
        if Game and type(Game.IsAI) == "function" and Game:IsAI(Character) then bAI = true end
    end)
    return bAI
end

function PlayerMapMarker.IsAlive(Character)
    if not IsValid(Character) then return false end
    local bAlive = true
    pcall(function()
        if Character.IsAlive and Character:IsAlive() == false then bAlive=false end
        if Character.IsDead and Character:IsDead() == true then bAlive=false end
        if Character.bIsDead == true or Character.HealthStatus == 2 then bAlive=false end
        local hp=tonumber(Character.Health)
        if hp and hp <= 0 then bAlive=false end
    end)
    return bAlive
end

function PlayerMapMarker.IsOurESPWidget(w)
    if not w or not slua.isValid(w) then return false end
    local bIsOurs = false
    pcall(function()
        local wstr = tostring(w)
        for KeyStr, ESPData in pairs(PlayerMapMarker.ESPWidgets) do
            if ESPData and ESPData.Widget and ESPData.Widget.Container then
                local cstr = tostring(ESPData.Widget.Container)
                if cstr == wstr then bIsOurs = true return end
            end
        end
    end)
    if bIsOurs then return true end
    pcall(function()
        if w.GetChildrenCount then
            local n = w:GetChildrenCount()
            for i = 0, n - 1 do
                local child = w:GetChildAt(i)
                if child and slua.isValid(child) then
                    local cstr = tostring(child)
                    if string.find(cstr, "Border") then bIsOurs = true break end
                end
            end
        end
    end)
    if not bIsOurs then
        pcall(function()
            local slot = w.Slot
            if slot and slot.GetPosition then
                local pos = slot:GetPosition()
                if pos and (math.abs(pos.X or 0) > 1 or math.abs(pos.Y or 0) > 1) then bIsOurs = true end
            end
        end)
    end
    return bIsOurs
end

function PlayerMapMarker.ApplyAnchorBasedPosition(Slot, ScreenPos, Canvas)
    if not Slot or not ScreenPos then return false end
    local sx = ScreenPos.X or 0
    local sy = ScreenPos.Y or 0
    local sz = PlayerMapMarker.ESPWidgetSize or (FVector2D and FVector2D(100, 30) or {X=100, Y=30})
    local align = PlayerMapMarker.ESPWidgetAlignment or (FVector2D and FVector2D(0.5, 1.0) or {X=0.5, Y=1.0})

    local canvasW, canvasH = 0, 0
    if PlayerMapMarker._cachedViewportW and PlayerMapMarker._cachedViewportW > 200 then
        canvasW = PlayerMapMarker._cachedViewportW
        canvasH = PlayerMapMarker._cachedViewportH
    end

    if canvasW < 200 then
        pcall(function()
            local PC = PlayerMapMarker.GetMyPlayerController()
            if IsValid(PC) and PC.GetViewportSize then
                local VS = FVector2D and FVector2D(0, 0) or {X=0, Y=0}
                PC:GetViewportSize(VS)
                if VS and VS.X and VS.X > 200 then
                    canvasW = VS.X ; canvasH = VS.Y
                    PlayerMapMarker._cachedViewportW = canvasW ; PlayerMapMarker._cachedViewportH = canvasH
                end
            end
        end)
    end

    if canvasW > 200 and canvasH > 200 then
        local anchorX = (sx + (PlayerMapMarker.ESPAnchorOffsetX or 0)) / canvasW
        local anchorY = (sy + (PlayerMapMarker.ESPAnchorOffsetY or 0)) / canvasH
        anchorX = math.max(0, math.min(1, anchorX))
        anchorY = math.max(0, math.min(1, anchorY))

        local bSuccess = false
        pcall(function()
            local FAnchors = import("Anchors") or import("/Script/SlateCore.Anchors")
            if Slot.SetAnchors and FAnchors then
                local anchors = FAnchors(anchorX, anchorY, anchorX, anchorY)
                if anchors then Slot:SetAnchors(anchors) Slot:SetPosition(FVector2D and FVector2D(0, 0) or {X=0, Y=0}) bSuccess = true end
            end
        end)
        if not bSuccess then
            pcall(function()
                if Slot.SetAnchors then Slot:SetAnchors(anchorX, anchorY, anchorX, anchorY) Slot:SetPosition(FVector2D and FVector2D(0, 0) or {X=0, Y=0}) bSuccess = true end
            end)
        end
        if bSuccess then
            pcall(function() if Slot.SetOffsets and import("Margin") then Slot:SetOffsets(import("Margin")(0, 0, sz.X, sz.Y)) end end)
            pcall(function() Slot:SetSize(sz) end)
            pcall(function() Slot:SetAlignment(align) end)
            pcall(function() if Slot.SetAutoSize then Slot:SetAutoSize(PlayerMapMarker.ESPWidgetAutoSize or true) end end)
            pcall(function() if Slot.SetZOrder then Slot:SetZOrder(PlayerMapMarker.ESPWidgetZOrder or 2) end end)
            return true
        end
    end

    pcall(function()
        Slot:SetPosition(FVector2D and FVector2D(sx, sy) or {X=sx, Y=sy})
        pcall(function() Slot:SetSize(sz) end)
        pcall(function() Slot:SetAlignment(align) end)
        pcall(function() if Slot.SetAutoSize then Slot:SetAutoSize(PlayerMapMarker.ESPWidgetAutoSize or true) end end)
        pcall(function() if Slot.SetZOrder then Slot:SetZOrder(PlayerMapMarker.ESPWidgetZOrder or 2) end end)
    end)
    return false
end

function PlayerMapMarker.InitESPCanvas()
    if PlayerMapMarker.ESPCanvas and Game:IsValid(PlayerMapMarker.ESPCanvas) then return true end
    local InGameUITools = nil
    pcall(function() InGameUITools = require("GameLua.Mod.BaseMod.Common.UI.InGameUITools") end)
    if not InGameUITools then return false end
    local MainControlBaseUI = nil
    pcall(function() MainControlBaseUI = InGameUITools.GetMainControlBaseUI() end)
    if not MainControlBaseUI or not Game:IsValid(MainControlBaseUI) then return false end

    local ParentCanvas = nil
    pcall(function()
        if MainControlBaseUI.CanvasPanel_0 and Game:IsValid(MainControlBaseUI.CanvasPanel_0) then ParentCanvas = MainControlBaseUI.CanvasPanel_0
        elseif MainControlBaseUI.CanvasPanel_42 and Game:IsValid(MainControlBaseUI.CanvasPanel_42) then ParentCanvas = MainControlBaseUI.CanvasPanel_42 end
    end)

    if not ParentCanvas then return false end
    PlayerMapMarker.ESPCanvas = ParentCanvas

    pcall(function()
        local nChildren = ParentCanvas:GetChildrenCount()
        for i = nChildren - 1, 0, -1 do
            local child = ParentCanvas:GetChildAt(i)
            if child and slua.isValid(child) then
                if PlayerMapMarker.IsOurESPWidget(child) then pcall(function() ParentCanvas:RemoveChild(child) end) end
            end
        end
    end)
    return true
end

function PlayerMapMarker.FindProgressBarInWidget(WidgetObj, Depth, MaxDepth)
    if not WidgetObj or not slua.isValid(WidgetObj) then return nil end
    Depth = Depth or 0 ; MaxDepth = MaxDepth or 5
    if Depth > MaxDepth then return nil end

    local bIsPB = false
    pcall(function() if WidgetObj.SetPercent and WidgetObj.SetFillColorAndOpacity then bIsPB = true end end)
    if bIsPB then return WidgetObj end

    local nChildren = 0
    pcall(function() if WidgetObj.GetChildrenCount then nChildren = WidgetObj:GetChildrenCount() end end)

    for i = 0, math.max(nChildren - 1, 0) do
        local child = nil
        pcall(function() child = WidgetObj:GetChildAt(i) end)
        if child and slua.isValid(child) then
            local result = PlayerMapMarker.FindProgressBarInWidget(child, Depth + 1, MaxDepth)
            if result then return result end
        end
    end
    return nil
end

function PlayerMapMarker.GetTeamID(Character)
    if not IsValid(Character) then return nil end
    local TeamID = nil
    pcall(function() if Character.GetTeamID then TeamID = Character:GetTeamID() end end)
    if not TeamID then
        pcall(function()
            local PS = nil
            if Character.GetPlayerStateSafety then PS = Character:GetPlayerStateSafety()
            elseif Character.GetPlayerState then PS = Character:GetPlayerState() end
            if IsValid(PS) and PS.GetTeamID then TeamID = PS:GetTeamID()
            elseif IsValid(PS) and PS.TeamID then TeamID = PS.TeamID end
        end)
    end
    if not TeamID then pcall(function() if Character.TeamID then TeamID = Character.TeamID end end) end
    return TeamID
end

function PlayerMapMarker.GetTeamColor(TeamID, isBot)
    if isBot == nil then
        return FLinearColor and FLinearColor(0.1, 0.4, 1.0, 1.0) or {R=25,G=100,B=255,A=255}
    end
    local c = __AKIFGetGroupColor255(isBot)
    return FLinearColor and FLinearColor(c.R/255, c.G/255, c.B/255, 1.0) or c
end

local _WhiteTexture = nil
local _bWhiteTextureFailed = false
local function GetWhiteTexture()
    if _WhiteTexture then return _WhiteTexture end
    if _bWhiteTextureFailed then return nil end
    pcall(function()
        local paths = { "/Game/BluePrints/UI/Textures/White.White", "/Game/BluePrints/UI/Textures/Common/White.White", "/Engine/EngineResources/WhiteSquareTexture.WhiteSquareTexture" }
        for _, path in ipairs(paths) do
            pcall(function() local tex = import(path); if tex and slua.isValid(tex) then _WhiteTexture = tex return end end)
            if _WhiteTexture then break end
        end
    end)
    if not _WhiteTexture then _bWhiteTextureFailed = true end
    return _WhiteTexture
end

local function SetImageColor(Image, color)
    if not Image or not slua.isValid(Image) then return false end
    local bOK = false
    pcall(function() if Image.SetBrushTintColor then Image:SetBrushTintColor(color); bOK = true end end)
    pcall(function() if Image.SetColorAndOpacity then Image:SetColorAndOpacity(color); bOK = true end end)
    pcall(function()
        if Image.SetBrushFromTexture then
            local whiteTex = GetWhiteTexture()
            if whiteTex then
                Image:SetBrushFromTexture(whiteTex, false)
                if Image.SetColorAndOpacity then Image:SetColorAndOpacity(color) end
                bOK = true
            end
        end
    end)
    pcall(function() Image:SetWidgetVisibility(UEnums.ESlateVisibility.SelfHitTestInvisible); Image:SetRenderOpacity(1.0) end)
    return bOK
end

function PlayerMapMarker._GetWidgetRoot(WidgetObj)
    if not WidgetObj or not slua.isValid(WidgetObj) then return nil end
    local Root = nil
    pcall(function() if WidgetObj.GetRootWidget then Root = WidgetObj:GetRootWidget() end end)
    if Root and slua.isValid(Root) then return Root end
    pcall(function() if WidgetObj.WidgetTree and WidgetObj.WidgetTree.RootWidget then Root = WidgetObj.WidgetTree.RootWidget end end)
    if Root and slua.isValid(Root) then return Root end
    pcall(function() if WidgetObj.RootWidget and slua.isValid(WidgetObj.RootWidget) then Root = WidgetObj.RootWidget end end)
    return Root
end

function PlayerMapMarker._FindNamedWidgetInTree(WidgetObj, TargetName, MaxDepth)
    if not WidgetObj or not slua.isValid(WidgetObj) then return nil end
    MaxDepth = MaxDepth or 8
    local wname = nil
    pcall(function() if WidgetObj.GetName then wname = WidgetObj:GetName() end end)
    if wname and wname == TargetName then return WidgetObj end

    local wstr = tostring(WidgetObj)
    if wstr and string.find(wstr, TargetName, 1, true) then
        if wname and wname == TargetName then return WidgetObj
        elseif not wname or wname == "" then
            local _, endPos = string.find(wstr, TargetName, 1, true)
            if endPos then
                local nextChar = string.sub(wstr, endPos + 1, endPos + 1)
                if nextChar ~= "_" and nextChar ~= "" then return WidgetObj end
            end
        end
    end

    local nChildren = 0
    pcall(function() if WidgetObj.GetChildrenCount then nChildren = WidgetObj:GetChildrenCount() end end)

    if nChildren > 0 then
        for i = 0, nChildren - 1 do
            local child = nil
            pcall(function() child = WidgetObj:GetChildAt(i) end)
            if child and slua.isValid(child) then
                local found = PlayerMapMarker._FindNamedWidgetInTree(child, TargetName, MaxDepth - 1)
                if found then return found end
            end
        end
    else
        local Root = PlayerMapMarker._GetWidgetRoot(WidgetObj)
        if Root and slua.isValid(Root) and Root ~= WidgetObj then
            local found = PlayerMapMarker._FindNamedWidgetInTree(Root, TargetName, MaxDepth - 1)
            if found then return found end
        end
    end
    return nil
end

function PlayerMapMarker.ApplyTeamColor(Widget, TeamID, isBot)
    if not Widget or not Widget.Container then return end
    
    -- [THÊM MỚI] Check công tắc tắt Ô màu team
    if not _G.LexusConfig.Esp9_Team then
        pcall(function()
            local W = Widget.Container
            if W and slua.isValid(W) then
                local img1 = PlayerMapMarker._FindNamedWidgetInTree(W, "Image_TeamBG", 8)
                if img1 and slua.isValid(img1) then img1:SetWidgetVisibility(UEnums.ESlateVisibility.Collapsed) end
                local img2 = PlayerMapMarker._FindNamedWidgetInTree(W, "Image_TeamLogoBG", 8)
                if img2 and slua.isValid(img2) then img2:SetWidgetVisibility(UEnums.ESlateVisibility.Collapsed) end
                if Widget.TeamBgBorder and slua.isValid(Widget.TeamBgBorder) then Widget.TeamBgBorder:SetWidgetVisibility(UEnums.ESlateVisibility.Collapsed) end
            end
        end)
        return
    end

    local color = PlayerMapMarker.GetTeamColor(TeamID, isBot)
    if not color then return end

    pcall(function()
        local W = Widget.Container
        if not W or not slua.isValid(W) then return end

        local bBG = false
        local Image_TeamBG = PlayerMapMarker._FindNamedWidgetInTree(W, "Image_TeamBG", 8)
        if Image_TeamBG and slua.isValid(Image_TeamBG) then
            local dark = FLinearColor and FLinearColor(0.035, 0.04, 0.05, 0.85) or {R=0.035,G=0.04,B=0.05,A=0.85}
            bBG = SetImageColor(Image_TeamBG, dark)
        end

        local Image_TeamLogoBG = PlayerMapMarker._FindNamedWidgetInTree(W, "Image_TeamLogoBG", 8)
        if Image_TeamLogoBG and slua.isValid(Image_TeamLogoBG) then SetImageColor(Image_TeamLogoBG, color) end
        -- Shift the name's dark backing alongside the text when labels overlap.
        local labelShift = AKIFVec2 and AKIFVec2(0, Widget._AKIFNameShiftY or 0) or (FVector2D and FVector2D(0, Widget._AKIFNameShiftY or 0) or {X=0,Y=Widget._AKIFNameShiftY or 0})
        pcall(function() if Image_TeamBG and Image_TeamBG.SetRenderTranslation then Image_TeamBG:SetRenderTranslation(labelShift) end end)
        pcall(function() if Image_TeamLogoBG and Image_TeamLogoBG.SetRenderTranslation then Image_TeamLogoBG:SetRenderTranslation(labelShift) end end)

        -- Native team styling could overwrite the player/bot color selection.
        if isBot == nil and W.SetTeamColor then pcall(function() W:SetTeamColor(TeamID) end) end
        
        if not Widget.TeamBgBorder or not slua.isValid(Widget.TeamBgBorder) then
            pcall(function()
                local Border = CGame:NewObjectFromPath("/Script/UMG.Border", W)
                if Border and slua.isValid(Border) then
                    pcall(function() Border:SetBrushColor(FLinearColor and FLinearColor(0.03, 0.04, 0.05, 0.8) or {R=0.03,G=0.04,B=0.05,A=0.8}) end)
                    pcall(function() Border:SetWidgetVisibility(UEnums.ESlateVisibility.SelfHitTestInvisible) end)
                    pcall(function() Border:SetRenderOpacity(0.7) end)
                    pcall(function() Border:SetDesiredSizeOverride(FVector2D and FVector2D(120, 20) or {X=120, Y=20}) end)
                    pcall(function() if W.AddChild then W:AddChild(Border) end end)
                    pcall(function() if Border.SetZOrder then Border:SetZOrder(-1) end end)
                    pcall(function() if Border.SetRenderTranslation then Border:SetRenderTranslation(FVector2D(0, Widget._AKIFNameShiftY or 0)) end end)
                    Widget.TeamBgBorder = Border
                end
            end)
        else
            pcall(function()
                Widget.TeamBgBorder:SetBrushColor(FLinearColor and FLinearColor(0.03, 0.04, 0.05, 0.8) or {R=0.03,G=0.04,B=0.05,A=0.8})
                Widget.TeamBgBorder:SetWidgetVisibility(UEnums.ESlateVisibility.SelfHitTestInvisible)
                Widget.TeamBgBorder:SetRenderOpacity(0.7)
                if Widget.TeamBgBorder.SetRenderTranslation then Widget.TeamBgBorder:SetRenderTranslation(FVector2D(0, Widget._AKIFNameShiftY or 0)) end
            end)
        end
    end)
end

function PlayerMapMarker.GetCharacterMesh(Character)
    if not IsValid(Character) then return nil end
    local Mesh = nil
    pcall(function() if Character.Mesh and Game:IsValid(Character.Mesh) then Mesh = Character.Mesh end end)
    if not Mesh then pcall(function() local SkeletalMeshCompClass = import("/Script/Engine.SkeletalMeshComponent") Mesh = Character:GetComponentByClass(SkeletalMeshCompClass) end) end
    return Mesh
end

function PlayerMapMarker.GetESPLocation(Character)
    if not IsValid(Character) then return nil end
    local BoneLoc = PlayerMapMarker.GetCharacterLocation(Character)
    if BoneLoc then
        local heightOffset = 85
        pcall(function()
            if Character.bIsCrouched then heightOffset = 60 end
            if Character.IsProne and Character:IsProne() then heightOffset = 30 end
        end)
        pcall(function() BoneLoc.Z = BoneLoc.Z + heightOffset + (PlayerMapMarker.ESPWorldOffsetZ or 0) end)
    end
    return BoneLoc
end

function PlayerMapMarker.GetCharacterWeaponInfo(Character)
    if not IsValid(Character) then return nil end
    local WeaponID, WeaponName, WeaponIconPath, WeaponIconTexture, CurrentWeapon = nil, nil, nil, nil, nil

    pcall(function() if Character.GetCurrentWeapon then CurrentWeapon = Character:GetCurrentWeapon() end end)
    if not CurrentWeapon then pcall(function() CurrentWeapon = Character.CurrentWeapon end) end
    if not CurrentWeapon then pcall(function() if Character.GetWeaponManager then local WM = Character:GetWeaponManager() if WM and WM.GetCurrentWeapon then CurrentWeapon = WM:GetCurrentWeapon() end end end) end

    if CurrentWeapon and IsValid(CurrentWeapon) then
        pcall(function() if CurrentWeapon.GetWeaponID then WeaponID = CurrentWeapon:GetWeaponID() end end)
        if not WeaponID then pcall(function() WeaponID = CurrentWeapon.WeaponID end) end
        if not WeaponID then pcall(function() if CurrentWeapon.GetItemID then WeaponID = CurrentWeapon:GetItemID() end end) end
        pcall(function() if CurrentWeapon.GetWeaponName then WeaponName = CurrentWeapon:GetWeaponName() end end)
        pcall(function() if CurrentWeapon.GetWeaponIconPath then WeaponIconPath = CurrentWeapon:GetWeaponIconPath() end end)
        pcall(function() if CurrentWeapon.GetWeaponIcon then WeaponIconTexture = CurrentWeapon:GetWeaponIcon() end end)
    end

    if not WeaponID then
        pcall(function()
            local PS = nil
            if Character.GetPlayerStateSafety then PS = Character:GetPlayerStateSafety() elseif Character.GetPlayerState then PS = Character:GetPlayerState() end
            if PS and IsValid(PS) then
                if PS.GetCurrentWeaponID then WeaponID = PS:GetCurrentWeaponID() end
                if not WeaponID and PS.CurWeaponID then WeaponID = PS.CurWeaponID end
            end
        end)
    end
    return { WeaponID = WeaponID, WeaponName = WeaponName, WeaponIconPath = WeaponIconPath, WeaponIconTexture = WeaponIconTexture, CurrentWeapon = CurrentWeapon }
end

function PlayerMapMarker.FindWeaponIconInWidget(WidgetObj, Depth, MaxDepth)
    if not WidgetObj or not slua.isValid(WidgetObj) then return nil end
    Depth = Depth or 0 ; MaxDepth = MaxDepth or 8
    local propNames = { "Image_Weapon", "Image_WeaponIcon", "Image_Gun", "Image_Icon", "WeaponIcon", "WeaponImage", "Image_Equip" }
    for _, pname in ipairs(propNames) do
        pcall(function()
            local prop = WidgetObj[pname]
            if prop and slua.isValid(prop) then
                local hasBrush = false
                pcall(function() if prop.Brush then hasBrush = true end end)
                if hasBrush then return prop end
            end
        end)
    end
    if Depth >= MaxDepth then return nil end
    local nChildren = 0
    pcall(function() if WidgetObj.GetChildrenCount then nChildren = WidgetObj:GetChildrenCount() end end)
    for i = 0, math.max(nChildren - 1, 0) do
        local child = nil
        pcall(function() child = WidgetObj:GetChildAt(i) end)
        if child and slua.isValid(child) then
            local result = PlayerMapMarker.FindWeaponIconInWidget(child, Depth + 1, MaxDepth)
            if result then return result end
        end
    end
    if nChildren == 0 then
        local Root = PlayerMapMarker._GetWidgetRoot(WidgetObj)
        if Root and slua.isValid(Root) and Root ~= WidgetObj then
            local result = PlayerMapMarker.FindWeaponIconInWidget(Root, Depth + 1, MaxDepth)
            if result then return result end
        end
    end
    return nil
end

function PlayerMapMarker.FixWeaponIconBrushSize(ImageWidget, DefaultW, DefaultH)
    if not ImageWidget or not slua.isValid(ImageWidget) then return end
    DefaultW = DefaultW or 138 ; DefaultH = DefaultH or 69
    pcall(function()
        local brush = ImageWidget.Brush
        if brush then
            brush.ImageSize = FVector2D and FVector2D(DefaultW, DefaultH) or {X=DefaultW, Y=DefaultH}
            brush.DrawAs = 3
            brush.TintColor = FLinearColor and FLinearColor(1.0, 1.0, 1.0, 1.0) or {R=1,G=1,B=1,A=1}
            if ImageWidget.SetBrush then ImageWidget:SetBrush(brush) end
        end
        if ImageWidget.SetDesiredSizeOverride then ImageWidget:SetDesiredSizeOverride(FVector2D and FVector2D(DefaultW, DefaultH) or {X=DefaultW, Y=DefaultH}) end
        local slot = ImageWidget.Slot
        if slot and slot.SetSize then slot:SetSize(FVector2D and FVector2D(DefaultW, DefaultH) or {X=DefaultW, Y=DefaultH}) end
        ImageWidget:SetWidgetVisibility(UEnums.ESlateVisibility.SelfHitTestInvisible)
        ImageWidget:SetRenderOpacity(1.0)
        ImageWidget:SetColorAndOpacity(FLinearColor and FLinearColor(1.0, 1.0, 1.0, 1.0) or {R=1,G=1,B=1,A=1})
    end)
end

function PlayerMapMarker.ApplyWeaponIconFullOpacity(Container, ourWeaponIcon)
    local fullIcon = FLinearColor and FLinearColor(1.0, 1.0, 1.0, 1.0) or {R=1,G=1,B=1,A=1}
    if not ourWeaponIcon or not slua.isValid(ourWeaponIcon) then return end
    pcall(function() if ourWeaponIcon.SetRenderOpacity then ourWeaponIcon:SetRenderOpacity(1.0) end end)
    pcall(function() if ourWeaponIcon.SetColorAndOpacity then ourWeaponIcon:SetColorAndOpacity(fullIcon) end end)
    pcall(function()
        local brush = ourWeaponIcon.Brush
        if brush then pcall(function() brush.TintColor = fullIcon end) if ourWeaponIcon.SetBrush then ourWeaponIcon:SetBrush(brush) end end
    end)
    local chainNames = {"Border_WeaponColor", "Border_Weapon", "Border_WeaponIcon", "SizeBox_Weapon", "ScaleBox_Weapon", "Switcher_WeaponIcon"}
    for _, pname in ipairs(chainNames) do
        pcall(function()
            local node = Container and Container[pname]
            if node and slua.isValid(node) and node.SetRenderOpacity then node:SetRenderOpacity(1.0) end
            if node and slua.isValid(node) and node.SetColorAndOpacity then node:SetColorAndOpacity(fullIcon) end
        end)
    end
end

function PlayerMapMarker.ApplyWeaponIconToImage(ImageWidget, winfo)
    if not ImageWidget or not slua.isValid(ImageWidget) then return false, "no_widget" end
    if not winfo or not winfo.WeaponID then return false, "no_weapon_id" end

    local iconPath = nil
    local method = "none"
    local bHasAddKnownMissing = false
    local defaultW = 138
    local defaultH = 69

    pcall(function()
        local itemRecord = CDataTable.GetTableData("Item", winfo.WeaponID)
        if itemRecord and itemRecord.KillWhiteIcon and itemRecord.KillWhiteIcon ~= "" then iconPath = itemRecord.KillWhiteIcon method = "KillWhiteIcon" end
        if (not iconPath or iconPath == "") and winfo.WeaponIconPath and winfo.WeaponIconPath ~= "" then iconPath = winfo.WeaponIconPath method = "WeaponIconPath" end
        if (not iconPath or iconPath == "") and winfo.WeaponIconTexture and slua.isValid(winfo.WeaponIconTexture) then
            if ImageWidget.SetBrushFromTexture then ImageWidget:SetBrushFromTexture(winfo.WeaponIconTexture, true) method = "WeaponIconTexture" return end
        end
        if not iconPath or iconPath == "" then
            local UIUtil = require("client.common.ui_util")
            iconPath, bHasAddKnownMissing = UIUtil.GetItemBigIcon(winfo.WeaponID, ImageWidget)
            if iconPath and iconPath ~= "" then method = "GetItemBigIcon" end
        end
        if not iconPath or iconPath == "" then
            local UIUtil = require("client.common.ui_util")
            iconPath = UIUtil.GetItemSmallIcon(winfo.WeaponID, ImageWidget, bHasAddKnownMissing)
            if iconPath and iconPath ~= "" then method = "GetItemSmallIcon" end
        end
    end)

    if method == "WeaponIconTexture" then PlayerMapMarker.FixWeaponIconBrushSize(ImageWidget, defaultW, defaultH) return true, method end
    if not iconPath or iconPath == "" then return false, "no_path" end

    local bOK = false
    pcall(function()
        if ImageWidget.SetBrushResourceFromPathSync then ImageWidget:SetBrushResourceFromPathSync(iconPath, true) bOK = true end
        if not bOK then
            local util = require("client.slua_ui_framework.util")
            local result = util.SetTexture(ImageWidget, iconPath, { sync = true, bMatchSize = true, bIsInCombatState = true, bHasAddKnownMissing = bHasAddKnownMissing })
            bOK = result ~= nil
        end
        if not bOK then
            local tex = import(iconPath)
            if tex and slua.isValid(tex) and ImageWidget.SetBrushFromTexture then ImageWidget:SetBrushFromTexture(tex, true) bOK = true end
        end
        if not bOK then
            local LoadObject = import("LoadObject")
            if LoadObject then
                local tex = LoadObject(iconPath)
                if tex and slua.isValid(tex) and ImageWidget.SetBrushFromTexture then ImageWidget:SetBrushFromTexture(tex, true) bOK = true end
            end
        end
    end)

    if bOK then PlayerMapMarker.FixWeaponIconBrushSize(ImageWidget, defaultW, defaultH) end
    return bOK, method .. ":" .. tostring(iconPath)
end

function PlayerMapMarker.CopyWeaponIconBrushFromNative(ourWeaponIcon, nativeWeaponIcon)
    if not ourWeaponIcon or not slua.isValid(ourWeaponIcon) then return false end
    if not nativeWeaponIcon or not slua.isValid(nativeWeaponIcon) then return false end

    local bCopied = false
    pcall(function()
        local nBrush = nativeWeaponIcon.Brush
        if nBrush then
            local resObj = nil
            pcall(function() resObj = nBrush.ResourceObject end)
            if resObj and slua.isValid(resObj) and ourWeaponIcon.SetBrushFromTexture then
                ourWeaponIcon:SetBrushFromTexture(resObj, true)
                bCopied = true
            end
            if bCopied then
                local imgSize = nil
                pcall(function() imgSize = nBrush.ImageSize end)
                if imgSize then
                    local oBrush = ourWeaponIcon.Brush
                    if oBrush then oBrush.ImageSize = imgSize if ourWeaponIcon.SetBrush then ourWeaponIcon:SetBrush(oBrush) end end
                end
            end
        end
    end)
    return bCopied
end

function PlayerMapMarker.AddWeaponIconToESP(WidgetData, Character)
    if not WidgetData or not WidgetData.Container then return end
    local Container = WidgetData.Container
    if not slua.isValid(Container) then return end

    -- [THÊM MỚI] Check công tắc Tắt Icon Súng
    if not _G.LexusConfig.Esp9_Weapon then
        pcall(function()
            local chainNames = {"Border_WeaponColor", "Border_Weapon", "Border_WeaponIcon", "SizeBox_Weapon", "ScaleBox_Weapon", "Switcher_WeaponIcon"}
            for _, pname in ipairs(chainNames) do
                local node = Container[pname]
                if node and slua.isValid(node) and node.SetWidgetVisibility then node:SetWidgetVisibility(UEnums.ESlateVisibility.Collapsed) end
            end
            local ourWeaponIcon = Container.WeaponIcon or PlayerMapMarker.FindWeaponIconInWidget(Container, 0, 8)
            if ourWeaponIcon and slua.isValid(ourWeaponIcon) then ourWeaponIcon:SetWidgetVisibility(UEnums.ESlateVisibility.Collapsed) end
        end)
        WidgetData._LastWeaponID = 0
        WidgetData._WeaponIconApplied = false
        return
    end

    pcall(function()
        local ourWeaponIcon = Container.WeaponIcon
        if not ourWeaponIcon or not slua.isValid(ourWeaponIcon) then ourWeaponIcon = PlayerMapMarker.FindWeaponIconInWidget(Container, 0, 8) end
        if not ourWeaponIcon or not slua.isValid(ourWeaponIcon) then return end

        local winfo = Character and PlayerMapMarker.GetCharacterWeaponInfo(Character) or nil

        if not winfo or not winfo.WeaponID or winfo.WeaponID == 0 then
            pcall(function() ourWeaponIcon:SetWidgetVisibility(UEnums.ESlateVisibility.Collapsed) end)
            local chainNames = {"Border_WeaponColor", "Border_Weapon", "Border_WeaponIcon", "SizeBox_Weapon", "ScaleBox_Weapon", "Switcher_WeaponIcon"}
            for _, pname in ipairs(chainNames) do
                pcall(function()
                    local node = Container and Container[pname]
                    if node and slua.isValid(node) and node.SetWidgetVisibility then node:SetWidgetVisibility(UEnums.ESlateVisibility.Collapsed) end
                end)
            end
            WidgetData._LastWeaponID = 0
            WidgetData._WeaponIconApplied = false
            return
        end

        if WidgetData._LastWeaponID == winfo.WeaponID and WidgetData._WeaponIconApplied then
            pcall(function() ourWeaponIcon:SetWidgetVisibility(UEnums.ESlateVisibility.SelfHitTestInvisible) end)
            pcall(function() ourWeaponIcon:SetRenderOpacity(1.0) end)
            local chainNames = {"Border_WeaponColor", "Border_Weapon", "Border_WeaponIcon", "SizeBox_Weapon", "ScaleBox_Weapon", "Switcher_WeaponIcon"}
            for _, pname in ipairs(chainNames) do
                pcall(function()
                    local node = Container and Container[pname]
                    if node and slua.isValid(node) and node.SetWidgetVisibility then
                        node:SetWidgetVisibility(UEnums.ESlateVisibility.SelfHitTestInvisible)
                        pcall(function() if node.SetRenderOpacity then node:SetRenderOpacity(1.0) end end)
                    end
                end)
            end
            if WidgetData._CachedSwitcherIndexes then
                for sName, idx in pairs(WidgetData._CachedSwitcherIndexes) do
                    pcall(function()
                        local ws = Container[sName]
                        if ws and slua.isValid(ws) and ws.SetActiveWidgetIndex then ws:SetActiveWidgetIndex(idx) end
                    end)
                end
            end
            if WidgetData._CachedParentSwitchers then
                for _, data in pairs(WidgetData._CachedParentSwitchers) do
                    pcall(function() if data.w and slua.isValid(data.w) and data.w.SetActiveWidgetIndex then data.w:SetActiveWidgetIndex(data.idx) end end)
                end
            end
            return
        end

        local chainNames = {"Border_WeaponColor", "Border_Weapon", "Border_WeaponIcon", "SizeBox_Weapon", "ScaleBox_Weapon", "Switcher_WeaponIcon"}
        for _, pname in ipairs(chainNames) do
            pcall(function()
                local node = Container and Container[pname]
                if node and slua.isValid(node) and node.SetWidgetVisibility then node:SetWidgetVisibility(UEnums.ESlateVisibility.SelfHitTestInvisible) end
            end)
        end

        local bCopied = false
        if winfo and winfo.WeaponID then
            local ok, method = PlayerMapMarker.ApplyWeaponIconToImage(ourWeaponIcon, winfo)
            if ok then bCopied = true end
        end

        local bWeaponIconSet = false
        if Character and winfo then
            if winfo and winfo.WeaponID then
                pcall(function() if Container.SetWeaponIcon then Container:SetWeaponIcon(winfo.WeaponID) bWeaponIconSet = true end end)
                if not bWeaponIconSet then pcall(function() if Container.SetWeaponIconByID then Container:SetWeaponIconByID(winfo.WeaponID) bWeaponIconSet = true end end) end
                if not bWeaponIconSet then pcall(function() if Container.UpdateWeaponIcon then Container:UpdateWeaponIcon(winfo.WeaponID) bWeaponIconSet = true end end) end
                if not bWeaponIconSet then pcall(function() if Container.SetWeaponID then Container:SetWeaponID(winfo.WeaponID) bWeaponIconSet = true end end) end
                pcall(function() if Container.SetData then Container:SetData(Character) end end)
                pcall(function() if Container.SetPlayerInfo then Container:SetPlayerInfo(Character) end end)
                if winfo.CurrentWeapon then pcall(function() if Container.SetCurrentWeapon then Container:SetCurrentWeapon(winfo.CurrentWeapon) end end) end
            end
        end

        if bWeaponIconSet then
            pcall(function()
                local innerIcon = Container.Image_Icon
                if not innerIcon or not slua.isValid(innerIcon) then if Container.CanvasPanel_Type1 then innerIcon = Container.CanvasPanel_Type1.Image_Icon end end
                if not innerIcon or not slua.isValid(innerIcon) then
                    local function findImageIcon(w, depth)
                        if not w or not slua.isValid(w) or depth > 8 then return nil end
                        local prop = w.Image_Icon
                        if prop and slua.isValid(prop) then return prop end
                        local n = 0
                        pcall(function() if w.GetChildrenCount then n = w:GetChildrenCount() end end)
                        for i = 0, math.max(n - 1, 0) do
                            local c = nil
                            pcall(function() c = w:GetChildAt(i) end)
                            if c then local r = findImageIcon(c, depth + 1) if r then return r end end
                        end
                        return nil
                    end
                    innerIcon = findImageIcon(Container, 0)
                end
                if innerIcon and slua.isValid(innerIcon) and innerIcon ~= ourWeaponIcon then
                    pcall(function()
                        local ibrush = innerIcon.Brush
                        if ibrush then
                            local iresObj = nil
                            pcall(function() iresObj = ibrush.ResourceObject end)
                            if iresObj and slua.isValid(iresObj) then
                                if ourWeaponIcon.SetBrushFromAsset then ourWeaponIcon:SetBrushFromAsset(iresObj) bCopied = true end
                                if not bCopied and ourWeaponIcon.SetBrushFromTexture then ourWeaponIcon:SetBrushFromTexture(iresObj) bCopied = true end
                            end
                        end
                    end)
                    if not bCopied then
                        pcall(function()
                            local brush = innerIcon.Brush
                            if brush then
                                local iresObj = nil
                                pcall(function() iresObj = brush.ResourceObject end)
                                if iresObj and slua.isValid(iresObj) and ourWeaponIcon.SetBrushFromTexture then
                                    ourWeaponIcon:SetBrushFromTexture(iresObj, false)
                                    PlayerMapMarker.FixWeaponIconBrushSize(ourWeaponIcon)
                                    bCopied = true
                                end
                            end
                        end)
                    end
                end
            end)
        end

        if not bCopied then
            local nativeWeaponIcon = nil
            if PlayerMapMarker.ESPCanvas and Game:IsValid(PlayerMapMarker.ESPCanvas) then
                local nChildren = 0
                pcall(function() nChildren = PlayerMapMarker.ESPCanvas:GetChildrenCount() end)
                for i = 0, math.max(nChildren - 1, 0) do
                    local child = nil
                    pcall(function() child = PlayerMapMarker.ESPCanvas:GetChildAt(i) end)
                    if child and slua.isValid(child) then
                        local cstr = tostring(child)
                        if string.find(cstr, "OB_PlayerHeadHPItem") then
                            if not PlayerMapMarker.IsOurESPWidget(child) then
                                local nativeIcon = child.WeaponIcon
                                if nativeIcon and slua.isValid(nativeIcon) then nativeWeaponIcon = nativeIcon break end
                            end
                        end
                    end
                end
            end

            if nativeWeaponIcon and slua.isValid(nativeWeaponIcon) then
                local okNative, nativeMethod = PlayerMapMarker.CopyWeaponIconBrushFromNative(ourWeaponIcon, nativeWeaponIcon)
                if okNative then bCopied = true end
            end
        end

        if not bCopied then
            pcall(function()
                local brush = ourWeaponIcon.Brush
                if brush then
                    local resObj = nil
                    pcall(function() resObj = brush.ResourceObject end)
                    if resObj and slua.isValid(resObj) and ourWeaponIcon.SetBrushFromTexture then
                        ourWeaponIcon:SetBrushFromTexture(resObj)
                        bCopied = true
                    end
                end
            end)
        end

        if not bCopied then
            pcall(function()
                local brush = ourWeaponIcon.Brush
                if brush then
                    local imgSize = nil
                    pcall(function() imgSize = brush.ImageSize end)
                    local bZeroSize = false
                    if imgSize then
                        local sx, sy = nil, nil
                        pcall(function() sx = imgSize.X end)
                        pcall(function() sy = imgSize.Y end)
                        if (not sx or sx == 0) and (not sy or sy == 0) then bZeroSize = true end
                    end
                    if bZeroSize then
                        pcall(function() brush.ImageSize = FVector2D and FVector2D(PlayerMapMarker.WeaponIconBrushW or 138, PlayerMapMarker.WeaponIconBrushH or 69) or {X=138, Y=69} end)
                    end
                    pcall(function() brush.DrawAs = 3 end)
                    if ourWeaponIcon.SetBrush then ourWeaponIcon:SetBrush(brush) end
                end
            end)
        end

        pcall(function() ourWeaponIcon:SetWidgetVisibility(UEnums.ESlateVisibility.SelfHitTestInvisible) end)
        PlayerMapMarker.ApplyWeaponIconFullOpacity(Container, ourWeaponIcon)
        PlayerMapMarker.FixWeaponIconBrushSize(ourWeaponIcon)

        pcall(function()
            local function findWidgetInSwitcher(switcher, targetWidget)
                if not switcher or not slua.isValid(switcher) then return nil end
                if not switcher.GetChildrenCount or not switcher.GetChildAt then return nil end
                local nChildren = switcher:GetChildrenCount()
                for i = 0, math.max(nChildren - 1, 0) do
                    local child = switcher:GetChildAt(i)
                    if child and slua.isValid(child) then
                        if child == targetWidget then return i end
                        local function searchDescendant(w, target, depth)
                            if depth > 5 then return false end
                            if w == target then return true end
                            if not w.GetChildrenCount or not w.GetChildAt then return false end
                            local nc = w:GetChildrenCount()
                            for j = 0, math.max(nc - 1, 0) do
                                local c = w:GetChildAt(j)
                                if c and slua.isValid(c) and searchDescendant(c, target, depth + 1) then return true end
                            end
                            return false
                        end
                        if searchDescendant(child, targetWidget, 0) then return i end
                    end
                end
                return nil
            end

            for _, switcherName in ipairs({"Switcher_WeaponIcon", "WidgetSwitcher_Type", "WidgetSwitcher_Type2"}) do
                local ws = Container[switcherName]
                if ws and slua.isValid(ws) and ws.GetChildrenCount and ws.GetChildAt then
                    local foundIdx = findWidgetInSwitcher(ws, ourWeaponIcon)
                    if foundIdx then
                        if ws.SetActiveWidgetIndex then
                            ws:SetActiveWidgetIndex(foundIdx)
                            WidgetData._CachedSwitcherIndexes = WidgetData._CachedSwitcherIndexes or {}
                            WidgetData._CachedSwitcherIndexes[switcherName] = foundIdx
                        end
                    end
                end
            end
        end)

        pcall(function()
            local parent = ourWeaponIcon
            for depth = 0, 8 do
                if not parent or not slua.isValid(parent) then break end
                if parent.GetParent then
                    local p = parent:GetParent()
                    if p and slua.isValid(p) then
                        local pStr = tostring(p)
                        if string.find(pStr, "WidgetSwitcher") then
                            if p.GetChildrenCount and p.GetChildAt then
                                local nCh = p:GetChildrenCount()
                                for i = 0, math.max(nCh - 1, 0) do
                                    local child = p:GetChildAt(i)
                                    if child and slua.isValid(child) then
                                        local function isDescendant(w, target, d)
                                            if d > 5 then return false end
                                            if w == target then return true end
                                            if not w.GetChildrenCount or not w.GetChildAt then return false end
                                            local nc = w:GetChildrenCount()
                                            for j = 0, math.max(nc - 1, 0) do
                                                local c = w:GetChildAt(j)
                                                if c and slua.isValid(c) and isDescendant(c, target, d + 1) then return true end
                                            end
                                            return false
                                        end
                                        if isDescendant(child, ourWeaponIcon, 0) then
                                            if p.SetActiveWidgetIndex then
                                                p:SetActiveWidgetIndex(i)
                                                WidgetData._CachedParentSwitchers = WidgetData._CachedParentSwitchers or {}
                                                WidgetData._CachedParentSwitchers[tostring(p)] = {w = p, idx = i}
                                            end
                                            break
                                        end
                                    end
                                end
                            end
                        end
                        parent = p
                    else
                        break
                    end
                else
                    break
                end
            end
        end)

        pcall(function()
            local parent = ourWeaponIcon
            for depth = 0, 8 do
                pcall(function()
                    if parent.GetParent then
                        local p = parent:GetParent()
                        if p and slua.isValid(p) then
                            if p.SetWidgetVisibility then p:SetWidgetVisibility(UEnums.ESlateVisibility.SelfHitTestInvisible) end
                            pcall(function() if p.SetRenderOpacity then p:SetRenderOpacity(1.0) end end)
                            pcall(function() if p.SetContentColorAndOpacity then p:SetContentColorAndOpacity(FLinearColor and FLinearColor(1.0, 1.0, 1.0, 1.0) or {R=1,G=1,B=1,A=1}) end end)
                            pcall(function() if p.SetColorAndOpacity then p:SetColorAndOpacity(FLinearColor and FLinearColor(1.0, 1.0, 1.0, 1.0) or {R=1,G=1,B=1,A=1}) end end)
                            pcall(function() if p.SetBrushTintColor then p:SetBrushTintColor(FLinearColor and FLinearColor(1.0, 1.0, 1.0, 1.0) or {R=1,G=1,B=1,A=1}) end end)
                            pcall(function()
                                local pBrush = p.Brush
                                if pBrush and pBrush.TintColor then
                                    pBrush.TintColor = FLinearColor and FLinearColor(1.0, 1.0, 1.0, 1.0) or {R=1,G=1,B=1,A=1}
                                    if p.SetBrush then p:SetBrush(pBrush) end
                                end
                            end)
                            pcall(function() if p.InvalidateLayout then p:InvalidateLayout() end end)
                            parent = p
                        end
                    end
                end)
            end
        end)
        pcall(function() if ourWeaponIcon.InvalidateLayout then ourWeaponIcon:InvalidateLayout() end end)

        pcall(function() if Container.UpdateWeapon then Container:UpdateWeapon() end end)
        pcall(function() if Container.RefreshWeapon then Container:RefreshWeapon() end end)
        
        WidgetData._LastWeaponID = winfo.WeaponID
        WidgetData._WeaponIconApplied = true
    end)
end

PlayerMapMarker._OBHeadWidgetClass = nil
PlayerMapMarker._OBHeadWidgetLoadFailed = false
PlayerMapMarker._bDumpedWidgetChildren = false

function PlayerMapMarker.CreateESPWidget()
    if not PlayerMapMarker.ESPCanvas or not Game:IsValid(PlayerMapMarker.ESPCanvas) then return nil end
    if PlayerMapMarker._OBHeadWidgetLoadFailed then return nil end

    if not PlayerMapMarker._OBHeadWidgetClass then
        pcall(function()
            local Path = "/Game/BluePrints/UI/OBUI/Item/OB_PlayerHeadHPItem_UIBP.OB_PlayerHeadHPItem_UIBP"
            local uClass = slua.loadClass(Path)
            if uClass then PlayerMapMarker._OBHeadWidgetClass = uClass end
        end)
        if not PlayerMapMarker._OBHeadWidgetClass then
            PlayerMapMarker._OBHeadWidgetLoadFailed = true
            return nil
        end
    else
        local bValid = false
        pcall(function() bValid = slua.isValid(PlayerMapMarker._OBHeadWidgetClass) end)
        if not bValid then
            PlayerMapMarker._OBHeadWidgetLoadFailed = true
            PlayerMapMarker._OBHeadWidgetClass = nil
            return nil
        end
    end

    local Widget = nil
    pcall(function()
        local STExtraBlueprintFunctionLibrary = import("STExtraBlueprintFunctionLibrary")
        local PC = PlayerMapMarker.GetMyPlayerController()
        local OuterObj = IsValid(PC) and PC.Object or PlayerMapMarker.ESPCanvas
        Widget = STExtraBlueprintFunctionLibrary.CreateWidgetByClass(PlayerMapMarker._OBHeadWidgetClass, OuterObj)
    end)

    if not Widget then return nil end

    pcall(function() Widget:SetWidgetVisibility(UEnums.ESlateVisibility.SelfHitTestInvisible) end)
    pcall(function() Widget:SetRenderOpacity(1.0) end)

    local NameText = nil
    local HealthFill = nil
    local bIsOriginalProgressBar = false

    pcall(function()
        NameText = Widget.TextBlock_TeamName
        if NameText and slua.isValid(NameText) then pcall(function() NameText:SetWidgetVisibility(UEnums.ESlateVisibility.Collapsed) end) end
        if Widget.TextBlock_PlayerName and slua.isValid(Widget.TextBlock_PlayerName) then pcall(function() Widget.TextBlock_PlayerName:SetWidgetVisibility(UEnums.ESlateVisibility.Collapsed) end) end

        local WS_Type = Widget.WidgetSwitcher_Type
        local WS_Type2 = Widget.WidgetSwitcher_Type2
        if WS_Type and slua.isValid(WS_Type) then pcall(function() if WS_Type.SetActiveWidgetIndex then WS_Type:SetActiveWidgetIndex(PlayerMapMarker.HPWidgetSwitcherTypeIndex) end end) end
        if WS_Type2 and slua.isValid(WS_Type2) then pcall(function() if WS_Type2.SetActiveWidgetIndex then WS_Type2:SetActiveWidgetIndex(PlayerMapMarker.HPWidgetSwitcherType2Index) end end) end

        local SizeBox_HP = Widget.SizeBox_HP
        if SizeBox_HP and slua.isValid(SizeBox_HP) then
            pcall(function() SizeBox_HP:SetWidgetVisibility(UEnums.ESlateVisibility.SelfHitTestInvisible) end)
            pcall(function() SizeBox_HP:SetHeightOverride(6) end)
            pcall(function() SizeBox_HP:SetWidthOverride(100) end)

            local ExistingChild = nil
            pcall(function() if SizeBox_HP.GetContent then ExistingChild = SizeBox_HP:GetContent() end end)
            if not ExistingChild then pcall(function() if SizeBox_HP.GetChildAt then ExistingChild = SizeBox_HP:GetChildAt(0) end end) end

            if ExistingChild and slua.isValid(ExistingChild) then
                pcall(function() ExistingChild:SetWidgetVisibility(UEnums.ESlateVisibility.SelfHitTestInvisible) end)
                pcall(function() ExistingChild:SetRenderOpacity(1.0) end)

                local FoundPB = PlayerMapMarker.FindProgressBarInWidget(ExistingChild, 0, 5)
                if FoundPB and slua.isValid(FoundPB) then
                    HealthFill = FoundPB
                    bIsOriginalProgressBar = true
                    pcall(function() FoundPB:SetWidgetVisibility(UEnums.ESlateVisibility.SelfHitTestInvisible) end)
                    pcall(function() FoundPB:SetRenderOpacity(1.0) end)
                else
                    local PB = CGame:NewObjectFromPath("/Script/UMG.ProgressBar", ExistingChild)
                    if PB then
                        pcall(function() PB:SetFillColorAndOpacity(FLinearColor and FLinearColor(1, 1, 1, 1) or {R=1,G=1,B=1,A=1}) end)
                        pcall(function() PB:SetPercent(1.0) end)
                        pcall(function() PB:SetWidgetVisibility(UEnums.ESlateVisibility.SelfHitTestInvisible) end)
                        pcall(function() PB:SetRenderOpacity(1.0) end)
                        pcall(function() PB:SetDesiredSizeOverride(FVector2D and FVector2D(100, 6) or {X=100, Y=6}) end)
                        pcall(function() ExistingChild:AddChild(PB) end)
                        HealthFill = PB
                    end
                end
            else
                local PB = CGame:NewObjectFromPath("/Script/UMG.ProgressBar", SizeBox_HP)
                if PB then
                    pcall(function() PB:SetFillColorAndOpacity(FLinearColor and FLinearColor(1, 1, 1, 1) or {R=1,G=1,B=1,A=1}) end)
                    pcall(function() PB:SetPercent(1.0) end)
                    pcall(function() PB:SetWidgetVisibility(UEnums.ESlateVisibility.SelfHitTestInvisible) end)
                    pcall(function() PB:SetRenderOpacity(1.0) end)
                    pcall(function() PB:SetDesiredSizeOverride(FVector2D and FVector2D(100, 6) or {X=100, Y=6}) end)

                    local bUsedSetContent = false
                    pcall(function() if SizeBox_HP.SetContent then SizeBox_HP:SetContent(PB) bUsedSetContent = true end end)
                    if not bUsedSetContent then pcall(function() SizeBox_HP:AddChild(PB) end) end
                    HealthFill = PB
                end
            end
        end
    end)

    local WidgetData = {
        Container = Widget,
        NameText = NameText,
        HealthFill = HealthFill,
        IsGameWidget = true,
        IsOriginalProgressBar = bIsOriginalProgressBar,
        HasChildren = (NameText ~= nil)
    }
    return WidgetData
end

PlayerMapMarker._CanvasScaleX = 1.0
PlayerMapMarker._CanvasScaleY = 1.0
PlayerMapMarker._CanvasOffsetX = 0.0
PlayerMapMarker._CanvasOffsetY = 0.0

function PlayerMapMarker.UpdateCanvasTransform(PC)
    if not PlayerMapMarker.ESPCanvas or not Game:IsValid(PlayerMapMarker.ESPCanvas) then return end
    local success = false
    pcall(function()
        local SBL = SlateBlueprintLibrary
        if SBL and SBL.AbsoluteToLocal then
            local cg = PlayerMapMarker.ESPCanvas:GetCachedGeometry()
            if cg then
                local pt0 = SBL.AbsoluteToLocal(cg, FVector2D and FVector2D(0, 0) or {X=0, Y=0})
                local pt1 = SBL.AbsoluteToLocal(cg, FVector2D and FVector2D(100, 100) or {X=100, Y=100})
                if pt0 and pt1 then
                    PlayerMapMarker._CanvasScaleX = (pt1.X - pt0.X) / 100
                    PlayerMapMarker._CanvasScaleY = (pt1.Y - pt0.Y) / 100
                    PlayerMapMarker._CanvasOffsetX = pt0.X
                    PlayerMapMarker._CanvasOffsetY = pt0.Y
                    success = true
                end
            end
        end
    end)

    if not success then
        pcall(function()
            local WLL = WidgetLayoutLibrary
            if WLL and WLL.ScreenToWidgetLocal then
                local cg = PlayerMapMarker.ESPCanvas:GetCachedGeometry()
                if cg then
                    local pt0 = FVector2D and FVector2D(0, 0) or {X=0, Y=0}
                    local pt1 = FVector2D and FVector2D(0, 0) or {X=0, Y=0}
                    WLL.ScreenToWidgetLocal(PC, cg, FVector2D and FVector2D(0, 0) or {X=0, Y=0}, pt0)
                    WLL.ScreenToWidgetLocal(PC, cg, FVector2D and FVector2D(100, 100) or {X=100, Y=100}, pt1)
                    PlayerMapMarker._CanvasScaleX = (pt1.X - pt0.X) / 100
                    PlayerMapMarker._CanvasScaleY = (pt1.Y - pt0.Y) / 100
                    PlayerMapMarker._CanvasOffsetX = pt0.X
                    PlayerMapMarker._CanvasOffsetY = pt0.Y
                    success = true
                end
            end
        end)
    end

    if not success then
        local scale = 1.0
        local WLL = WidgetLayoutLibrary
        if WLL and WLL.GetViewportScale then scale = WLL.GetViewportScale(PC) or 1.0 end
        PlayerMapMarker._CanvasScaleX = 1.0 / scale
        PlayerMapMarker._CanvasScaleY = 1.0 / scale
        PlayerMapMarker._CanvasOffsetX = 0
        PlayerMapMarker._CanvasOffsetY = 0
    end
end

function PlayerMapMarker.ScreenPixelToCanvasLocal(PC, ScreenPixelPos)
    if not ScreenPixelPos then return FVector2D and FVector2D(0, 0) or {X=0, Y=0} end
    local scaleX = PlayerMapMarker._CanvasScaleX or 1.0
    local scaleY = PlayerMapMarker._CanvasScaleY or 1.0
    local offsetX = PlayerMapMarker._CanvasOffsetX or 0
    local offsetY = PlayerMapMarker._CanvasOffsetY or 0
    return (FVector2D and FVector2D(ScreenPixelPos.X * scaleX + offsetX, ScreenPixelPos.Y * scaleY + offsetY)) or {X = ScreenPixelPos.X * scaleX + offsetX, Y = ScreenPixelPos.Y * scaleY + offsetY}
end

function PlayerMapMarker.ProjectWorldToCanvasLocal(PC, WorldLoc)
    if not IsValid(PC) or not WorldLoc then return false, (FVector2D and FVector2D(0, 0) or {X=0, Y=0}) end
    local ScreenPixelPos = FVector2D and FVector2D(0, 0) or {X=0, Y=0}
    local bOK = false
    pcall(function()
        local res = PC:ProjectWorldLocationToScreen(WorldLoc, ScreenPixelPos, true)
        if res == true or res == 1 or (ScreenPixelPos and (ScreenPixelPos.X ~= 0 or ScreenPixelPos.Y ~= 0)) then bOK = true end
    end)
    if not bOK or not ScreenPixelPos or (ScreenPixelPos.X == 0 and ScreenPixelPos.Y == 0) then return false, (FVector2D and FVector2D(0, 0) or {X=0, Y=0}) end
    local CanvasLocalPos = PlayerMapMarker.ScreenPixelToCanvasLocal(PC, ScreenPixelPos)
    return true, CanvasLocalPos
end

function PlayerMapMarker.GetDynamicViewportSize(PC)
    local width, height = 0, 0
    if PlayerMapMarker.ESPCanvas and Game:IsValid(PlayerMapMarker.ESPCanvas) then
        pcall(function()
            local cg = PlayerMapMarker.ESPCanvas:GetCachedGeometry()
            if cg and cg.GetLocalSize then
                local sz = cg:GetLocalSize()
                if sz and sz.X and sz.X > 200 then width = sz.X height = sz.Y end
            end
        end)
    end
    if width > 200 then return width, height end
    pcall(function()
        local WLL = WidgetLayoutLibrary
        if WLL and WLL.GetViewportSize then
            local sz = WLL.GetViewportSize(PC or PlayerMapMarker.GetMyPlayerController())
            if sz and sz.X and sz.X > 200 then width = sz.X height = sz.Y end
        end
    end)
    if width > 200 then
        pcall(function()
            local WLL = WidgetLayoutLibrary
            if WLL and WLL.GetViewportScale then
                local scale = WLL.GetViewportScale(PC or PlayerMapMarker.GetMyPlayerController())
                if scale and type(scale) == "number" and scale > 0 and scale ~= 1.0 then width = width / scale height = height / scale end
            end
        end)
        return width, height
    end
    return PlayerMapMarker._cachedViewportW or 1920, PlayerMapMarker._cachedViewportH or 1080
end

function PlayerMapMarker.UpdateESPPositionWithPC(Widget, WorldLoc, PC, CanvasPos)
    if not Widget or not IsValid(PC) then return false end
    local Container = Widget.Container or Widget
    local bOnScreen = true
    if not CanvasPos then
        if not WorldLoc then return false end
        bOnScreen, CanvasPos = PlayerMapMarker.ProjectWorldToCanvasLocal(PC, WorldLoc)
    end

    if not bOnScreen then pcall(function() Container:SetWidgetVisibility(UEnums.ESlateVisibility.Collapsed) end) return false end

    pcall(function()
        if PlayerMapMarker.ESPCanvas and Game:IsValid(PlayerMapMarker.ESPCanvas) then
            local ptr = tostring(Container)
            local Slot = PlayerMapMarker.ESPWidgetPtrs[ptr]

            if not Slot or not slua.isValid(Slot) or type(Slot) == "boolean" then
                local addedSlot = PlayerMapMarker.ESPCanvas:AddChildToCanvas(Container)
                if addedSlot and slua.isValid(addedSlot) then
                    Slot = addedSlot
                    PlayerMapMarker.ESPWidgetPtrs[ptr] = addedSlot
                    if type(Widget) == "table" then Widget.Slot = addedSlot end
                    pcall(function() Slot:SetAutoSize(true) end)
                    pcall(function() Slot.bAutoSize = true end)
                    local align = FVector2D and FVector2D(0.5, 1.0) or {X=0.5, Y=1.0}
                    pcall(function() Slot.Alignment = align end)
                    pcall(function() Slot:SetAlignment(align) end)
                    pcall(function() Slot:SetAlignment(0.5, 1.0) end)
                    pcall(function() Slot:SetZOrder(PlayerMapMarker.ESPWidgetZOrder or 20) end)
                end
            end

            -- [FIX VIP] Xóa vệt đen trên đầu khi tắt hết UI
            local bShowAnyUI = _G.LexusConfig.Esp9_HP or _G.LexusConfig.Esp9_Team or _G.LexusConfig.Esp9_Weapon
            if bShowAnyUI then
                Container:SetWidgetVisibility(UEnums.ESlateVisibility.SelfHitTestInvisible)
            else
                Container:SetWidgetVisibility(UEnums.ESlateVisibility.Collapsed)
            end
            
            if not Widget._OffsetResetDone then
                pcall(function() Container:SetRenderTranslation(FVector2D and FVector2D(0.0, 0.0) or {X=0, Y=0}) end)
                
                -- [SIZE 85% UI UE4] Tăng size to hơn một chút cho dễ nhìn (Gốc là 1.0, cũ là 0.7)
                pcall(function() Container:SetRenderScale(FVector2D and FVector2D(0.90, 0.90) or {X=0.90, Y=0.90}) end)
                
                if Widget and type(Widget) == "table" then
                    if Widget.NameText and slua.isValid(Widget.NameText) then pcall(function() Widget.NameText:SetRenderTranslation(FVector2D and FVector2D(0.0, 0.0) or {X=0, Y=0}) end) end
                    if Widget.HealthFill and slua.isValid(Widget.HealthFill) then pcall(function() Widget.HealthFill:SetRenderTranslation(FVector2D and FVector2D(0.0, 0.0) or {X=0, Y=0}) end) end
                end
                pcall(function() Container.RenderTransformPivot = FVector2D and FVector2D(0.5, 1.0) or {X=0.5, Y=1.0} end)
                pcall(function() Container:SetRenderTransformPivot(FVector2D and FVector2D(0.5, 1.0) or {X=0.5, Y=1.0}) end)
                Widget._OffsetResetDone = true
            end

            -- Keep distant labels readable; mild scaling only (1.0x to 1.08x).
            if Widget._AKIFNameScale and Widget._AKIFLastScale ~= Widget._AKIFNameScale then
                pcall(function() Container:SetRenderScale(FVector2D(Widget._AKIFNameScale, Widget._AKIFNameScale)) end)
                Widget._AKIFLastScale = Widget._AKIFNameScale
            end

            if not Slot or not slua.isValid(Slot) or Slot == PlayerMapMarker.ESPCanvas then
                if Widget and type(Widget) == "table" and Widget.Slot and slua.isValid(Widget.Slot) then Slot = Widget.Slot
                elseif Container.Slot and slua.isValid(Container.Slot) then Slot = Container.Slot end
            end

            if Slot and slua.isValid(Slot) and Slot ~= PlayerMapMarker.ESPCanvas then
                local finalX = CanvasPos.X + (PlayerMapMarker.ESPAnchorOffsetX or 0)
                local finalY = CanvasPos.Y + (PlayerMapMarker.ESPAnchorOffsetY or 0)
                if Widget and type(Widget) == "table" then
                    if not Widget._CachedPosVec then Widget._CachedPosVec = FVector2D and FVector2D(finalX, finalY) or {X=finalX, Y=finalY}
                    else Widget._CachedPosVec.X = finalX Widget._CachedPosVec.Y = finalY end
                    pcall(function() Slot:SetPosition(Widget._CachedPosVec) end)
                else
                    pcall(function() Slot:SetPosition(FVector2D and FVector2D(finalX, finalY) or {X=finalX, Y=finalY}) end)
                end
            end
        end
    end)
    return true
end

-- AKIF ESP READABILITY: per-character lower status panel. No extra timers.
local function AKIFVec2(x, y)
    if FVector2D then return FVector2D(x,y) end
    return {X=x,Y=y}
end
local function AKIFLinearColor(r,g,b,a)
    if FLinearColor then return FLinearColor(r,g,b,a) end
    return {R=r,G=g,B=b,A=a}
end
-- AKIF ESP HP COLORS: same ratio thresholds for native and unified HP bars.
-- Health values are normalized to the 0.0..1.0 range by UpdateESPHealth.
local function AKIFHealthBarColor(ratio)
    if ratio > 0.60 then
        return AKIFLinearColor(0.14, 0.88, 0.29, 1.0) -- green: 61-100%
    elseif ratio > 0.30 then
        return AKIFLinearColor(1.00, 0.82, 0.08, 1.0) -- yellow: 31-60%
    end
    return AKIFLinearColor(0.95, 0.18, 0.18, 1.0) -- red: 0-30%
end
local function AKIFStyleText(tb, size, color)
    if not tb or not slua.isValid(tb) then return end
    pcall(function()
        tb:SetWidgetVisibility(UEnums.ESlateVisibility.SelfHitTestInvisible)
        tb:SetJustification(1)
        local SlateColor = import("SlateColor") or import("/Script/SlateCore.SlateColor")
        if SlateColor then tb:SetColorAndOpacity(SlateColor(color)) else tb:SetColorAndOpacity(color) end
    end)
    pcall(function()
        local font = tb.Font
        if font then
            font.Size = size
            if font.OutlineSettings then font.OutlineSettings.OutlineSize = 1 end
            if tb.SetFont then tb:SetFont(font) else tb.Font = font end
        end
    end)
    pcall(function() if tb.SetShadowOffset then tb:SetShadowOffset(AKIFVec2(1,1)) end end)
    pcall(function() if tb.SetShadowColorAndOpacity then tb:SetShadowColorAndOpacity(AKIFLinearColor(0,0,0,1)) end end)
end

-- AKIF ESP HEAD/FOOT SYNC: sample bones in the normal scan, reproject
-- their offsets from current character origin on the existing light update.
-- This keeps BOTH labels in the same camera frame without extra timers.
local function AKIFOffsetWorld(origin, offset)
    if not origin or not offset then return nil end
    return FVector and FVector((origin.X or 0)+(offset.X or 0),
                              (origin.Y or 0)+(offset.Y or 0),
                              (origin.Z or 0)+(offset.Z or 0)) or
           {X=(origin.X or 0)+(offset.X or 0),
            Y=(origin.Y or 0)+(offset.Y or 0),
            Z=(origin.Z or 0)+(offset.Z or 0)}
end

function PlayerMapMarker.GetAKIFWorldAnchors(widget, character, refreshBones)
    if not widget or not IsValid(character) then return nil,nil end
    local root=PlayerMapMarker.GetCharacterLocation(character)
    if not root then return nil,nil end
    if refreshBones or not widget._AKIFHeadOffset or not widget._AKIFFootOffset then
        local head, foot
        pcall(function() head=PlayerMapMarker.GetBoneLocationWithFallback(character,"head") end)
        pcall(function() foot=PlayerMapMarker.GetBoneLocationWithFallback(character,"foot_l") end)
        -- Invalidate implausible socket results; never anchor to world origin.
        local function relative(bone, fallbackZ)
            local dz=fallbackZ
            local dx,dy=0,0
            if bone and bone.X and bone.Y and bone.Z then
                local x=bone.X-root.X; local y=bone.Y-root.Y; local z=bone.Z-root.Z
                if math.abs(x)<150 and math.abs(y)<150 and math.abs(z)<250 then
                    dx,dy,dz=x,y,z
                end
            end
            return {X=dx,Y=dy,Z=dz}
        end
        local headFallback,footFallback=85,-84
        pcall(function()
            if character.bIsCrouched then headFallback=60 footFallback=-54 end
            if character.IsProne and character:IsProne() then headFallback=30 footFallback=-28 end
        end)
        widget._AKIFHeadOffset=relative(head,headFallback)
        widget._AKIFFootOffset=relative(foot,footFallback)
    end
    return AKIFOffsetWorld(root, widget._AKIFHeadOffset),
           AKIFOffsetWorld(root, widget._AKIFFootOffset)
end

-- AKIF UNIFIED NAME/HEALTH LABEL: one head-anchored widget, no detached native bar.
-- This replaces the previous separate native background + text widgets.
function PlayerMapMarker.CreateAKIFNamePanel()
    local canvas=PlayerMapMarker.ESPCanvas
    if not canvas or not Game:IsValid(canvas) then return nil end
    -- An unpainted outer vertical stack anchors BOTH the weapon icon and the
    -- boxed name/HP together. Only the name/HP row uses a dark Border.
    local outerStack, border, stack, text, progress, progressHolder, slot
    pcall(function() outerStack=CGame:NewObjectFromPath("/Script/UMG.VerticalBox",canvas) end)
    if not outerStack or not slua.isValid(outerStack) then return nil end
    pcall(function() border=CGame:NewObjectFromPath("/Script/UMG.Border",outerStack) end)
    if not border or not slua.isValid(border) then return nil end
    pcall(function() stack=CGame:NewObjectFromPath("/Script/UMG.VerticalBox",border) end)
    if not stack or not slua.isValid(stack) then return nil end
    pcall(function() text=CGame:NewObjectFromPath("/Script/UMG.TextBlock",stack) end)
    if not text or not slua.isValid(text) then return nil end

    local contentOK=false
    pcall(function()
        if border.SetContent then border:SetContent(stack);contentOK=true
        elseif border.AddChild then border:AddChild(stack);contentOK=true end
    end)
    if not contentOK then return nil end
    local nameSlot
    pcall(function() nameSlot=stack:AddChild(text) end)
    if not nameSlot then return nil end
    pcall(function()
        if nameSlot.SetHorizontalAlignment then nameSlot:SetHorizontalAlignment(2) end
        if nameSlot.SetVerticalAlignment then nameSlot:SetVerticalAlignment(2) end
    end)
    AKIFStyleText(text,16,AKIFLinearColor(1,1,1,1))
    pcall(function() text:SetJustification(1) end)

    -- Transparent, independent weapon/icon row ABOVE the name panel.
    -- The icon is NOT a child of the dark Border and cannot inherit its brush.
    local weaponHolder,weaponIcon
    pcall(function()
        weaponHolder=CGame:NewObjectFromPath("/Script/UMG.SizeBox",outerStack)
        if weaponHolder and slua.isValid(weaponHolder) then
            weaponIcon=CGame:NewObjectFromPath("/Script/UMG.Image",weaponHolder)
            if weaponIcon and slua.isValid(weaponIcon) then
                weaponHolder:SetWidthOverride(92)
                weaponHolder:SetHeightOverride(42)
                weaponHolder:SetContent(weaponIcon)
                local iconSlot=outerStack:AddChild(weaponHolder)
                if iconSlot and iconSlot.SetHorizontalAlignment then iconSlot:SetHorizontalAlignment(2) end
                weaponHolder:SetWidgetVisibility(UEnums.ESlateVisibility.Collapsed)
            end
        end
    end)

    -- Match the original dark box + slim health strip, now in the SAME widget.
    pcall(function() progressHolder=CGame:NewObjectFromPath("/Script/UMG.SizeBox",stack) end)
    if progressHolder and slua.isValid(progressHolder) then
        pcall(function() progress=CGame:NewObjectFromPath("/Script/UMG.ProgressBar",progressHolder) end)
        if progress and slua.isValid(progress) then
            pcall(function()
                if progressHolder.SetWidthOverride then progressHolder:SetWidthOverride(128) end
                if progressHolder.SetHeightOverride then progressHolder:SetHeightOverride(5) end
                if progressHolder.SetContent then progressHolder:SetContent(progress)
                elseif progressHolder.AddChild then progressHolder:AddChild(progress) end
                local hs=stack:AddChild(progressHolder)
                if hs and hs.SetHorizontalAlignment then hs:SetHorizontalAlignment(2) end
                progress:SetPercent(1.0)
                progress:SetFillColorAndOpacity(AKIFHealthBarColor(1.0))
            end)
        end
    end
    pcall(function() border:SetBrushColor(AKIFLinearColor(0.025,0.03,0.04,0.85)) end)
    pcall(function() if border.SetPadding then border:SetPadding(4) end end)
    -- Weapon row first, boxed name and health strip second. The single
    -- canvas anchor keeps them centered above the same character head.
    local borderSlot=nil
    pcall(function() borderSlot=outerStack:AddChild(border) end)
    if not borderSlot then return nil end
    pcall(function() if borderSlot.SetHorizontalAlignment then borderSlot:SetHorizontalAlignment(2) end end)
    pcall(function() slot=canvas:AddChildToCanvas(outerStack) end)
    if not slot then return nil end
    pcall(function()
        slot:SetAutoSize(true)
        slot:SetAlignment(AKIFVec2(0.5,1.0))
        slot:SetZOrder(27)
    end)
    return {Container=outerStack,NameBorder=border,Text=text,Health=progress,HealthHolder=progressHolder,
            WeaponHolder=weaponHolder,WeaponImage=weaponIcon,
            LastWeaponID=nil,IconOK=false,Slot=slot,LastName=nil}
end

function PlayerMapMarker.UpdateAKIFWeaponBadge(widget, character)
    if not widget or not widget.AKIFNamePanel then return end
    local panel=widget.AKIFNamePanel
    local holder=panel.WeaponHolder
    local icon=panel.WeaponImage
    if not holder or not icon or not slua.isValid(holder) or not slua.isValid(icon) then return end
    if not (_G.LexusConfig and _G.LexusConfig.Esp9_Weapon) or not PlayerMapMarker.IsAlive(character) then
        pcall(function() holder:SetWidgetVisibility(UEnums.ESlateVisibility.Collapsed) end)
        panel.LastWeaponID=nil
        panel.IconOK=false
        return
    end
    local winfo=PlayerMapMarker.GetCharacterWeaponInfo(character)
    local id=winfo and winfo.WeaponID
    if not id or id==0 then
        pcall(function() holder:SetWidgetVisibility(UEnums.ESlateVisibility.Collapsed) end)
        panel.LastWeaponID=nil
        panel.IconOK=false
        return
    end
    if id~=panel.LastWeaponID or not panel.IconOK then
        local ok=false
        pcall(function() ok=PlayerMapMarker.ApplyWeaponIconToImage(icon,winfo) end)
        if not ok and widget.Container and slua.isValid(widget.Container) then
            pcall(function()
                local native=widget.Container.WeaponIcon or PlayerMapMarker.FindWeaponIconInWidget(widget.Container,0,8)
                ok=PlayerMapMarker.CopyWeaponIconBrushFromNative(icon,native)
            end)
        end
        if ok then
            pcall(function()
                if icon.SetDesiredSizeOverride then icon:SetDesiredSizeOverride(AKIFVec2(92,42)) end
                if icon.SetColorAndOpacity then icon:SetColorAndOpacity(AKIFLinearColor(1,1,1,1)) end
            end)
        end
        panel.LastWeaponID=id
        panel.IconOK=ok
    end
    pcall(function() holder:SetWidgetVisibility(panel.IconOK and UEnums.ESlateVisibility.SelfHitTestInvisible or UEnums.ESlateVisibility.Collapsed) end)
end

function PlayerMapMarker.HideAKIFNamePanel(widget)
    if widget and widget.AKIFNamePanel then
        pcall(function() widget.AKIFNamePanel.Container:SetWidgetVisibility(UEnums.ESlateVisibility.Collapsed) end)
    end
end

function PlayerMapMarker.UpdateAKIFNamePanel(widget, name, pos, onScreen)
    if not widget then return end
    if not (_G.LexusConfig and _G.LexusConfig.Esp9_Name) or not onScreen or not pos then
        PlayerMapMarker.HideAKIFNamePanel(widget)
        return
    end
    local vw,vh=PlayerMapMarker.GetDynamicViewportSize()
    if pos.X<0 or pos.X>vw or pos.Y<24 or pos.Y>vh then
        PlayerMapMarker.HideAKIFNamePanel(widget)
        return
    end
    if not widget.AKIFNamePanel then widget.AKIFNamePanel=PlayerMapMarker.CreateAKIFNamePanel() end
    local panel=widget.AKIFNamePanel
    if not panel then return end
    local txt=tostring(name or "")
    if txt=="" then PlayerMapMarker.HideAKIFNamePanel(widget);return end
    if txt~=panel.LastName then
        pcall(function() panel.Text:SetText(txt) end)
        panel.LastName=txt
    end
    -- Same projected head anchor for the box and its text: no left-floating bar.
    -- Move the entire existing name/HP/weapon-icon stack above the head (18px extra).
    -- The footer, snap line, skeleton and styling are not changed.
    pcall(function() panel.Slot:SetPosition(AKIFVec2(pos.X, pos.Y-26)) end)
    pcall(function() panel.Container:SetWidgetVisibility(UEnums.ESlateVisibility.SelfHitTestInvisible) end)
    -- Old OB head widget is the stray grey rectangle in the screenshot.
    -- Hide it only when the replacement label was successfully created.
    if widget.Container and slua.isValid(widget.Container) then
        pcall(function() widget.Container:SetWidgetVisibility(UEnums.ESlateVisibility.Collapsed) end)
    end
end

function PlayerMapMarker.CreateAKIFFootPanel()
    local canvas=PlayerMapMarker.ESPCanvas
    if not canvas or not Game:IsValid(canvas) then return nil end
    -- Text-only footer: NO Border and NO background brush. Preserve the
    -- yellow meter value and green/red visibility colors, plus dark shadows.
    local stack,meters,status
    pcall(function() stack=CGame:NewObjectFromPath("/Script/UMG.VerticalBox",canvas) end)
    if not stack or not slua.isValid(stack) then return nil end
    pcall(function() meters=CGame:NewObjectFromPath("/Script/UMG.TextBlock",stack) end)
    pcall(function() status=CGame:NewObjectFromPath("/Script/UMG.TextBlock",stack) end)
    if not meters or not status or not slua.isValid(meters) or not slua.isValid(status) then return nil end
    local added=false
    pcall(function()
        if stack.AddChild then
            local s1=stack:AddChild(meters)
            local s2=stack:AddChild(status)
            if s1 and s1.SetHorizontalAlignment then s1:SetHorizontalAlignment(2) end
            if s2 and s2.SetHorizontalAlignment then s2:SetHorizontalAlignment(2) end
            added=true
        end
    end)
    if not added then return nil end
    AKIFStyleText(meters,15,AKIFLinearColor(1,0.86,0.18,1))
    AKIFStyleText(status,14,AKIFLinearColor(0.33,1,0.48,1))
    pcall(function() stack:SetWidgetVisibility(UEnums.ESlateVisibility.SelfHitTestInvisible) end)
    local slot
    pcall(function() slot=canvas:AddChildToCanvas(stack) end)
    if not slot then return nil end
    pcall(function()
        slot:SetAutoSize(true)
        slot:SetAlignment(AKIFVec2(0.5,0.0))
        slot:SetZOrder(25)
    end)
    return {Container=stack,Slot=slot,Meters=meters,Status=status,lastMeters=nil,lastStatus=nil}
end

function PlayerMapMarker.HideAKIFFootPanel(widget)
    if not widget or not widget.AKIFFootPanel then return end
    local panel = widget.AKIFFootPanel
    pcall(function() panel.Container:SetWidgetVisibility(UEnums.ESlateVisibility.Collapsed) end)
end

function PlayerMapMarker.UpdateAKIFFootPanel(widget, character, pc, distanceText, onlyPosition, footCanvasPos, footOnScreen)
    if not widget or not IsValid(character) or not IsValid(pc) then return end
    -- The position is projected on each existing light update (no 80ms throttle).
    -- Bone samples are cached by the normal scan, not read on every light tick.
    local showDist = _G.LexusConfig.Esp9_Distance == true
    local showVis = _G.LexusConfig.Esp9_Visibility == true
    if not (showDist or showVis) then PlayerMapMarker.HideAKIFFootPanel(widget); return end
    if not PlayerMapMarker.ESPCanvas or not Game:IsValid(PlayerMapMarker.ESPCanvas) then return end
    -- Text updates run at 10 Hz, but only the existing light/visual pass owns
    -- the footer's screen position. Two independent position writers caused
    -- camera-rotation jitter as their projections disagreed between ticks.
    local textOnly = onlyPosition == "textOnly"
    if not widget.AKIFFootPanel then
        if textOnly then return end
        widget.AKIFFootPanel = PlayerMapMarker.CreateAKIFFootPanel()
    end
    local panel = widget.AKIFFootPanel
    if not panel then return end
    if not textOnly then
        local onscreen,pos=footOnScreen,footCanvasPos
        if pos==nil then
            local _, foot=PlayerMapMarker.GetAKIFWorldAnchors(widget,character,false)
            if foot then onscreen,pos=PlayerMapMarker.ProjectWorldToCanvasLocal(pc,foot) end
        end
        if not onscreen or not pos then PlayerMapMarker.HideAKIFFootPanel(widget);return end
        local vw,vh=PlayerMapMarker.GetDynamicViewportSize(pc)
        -- HIDE off-screen labels instead of clamping and leaving an orphan at screen edge.
        if pos.X<0 or pos.X>vw or pos.Y<0 or pos.Y+48>vh then
            PlayerMapMarker.HideAKIFFootPanel(widget)
            return
        end
        local x = math.max(38, math.min(vw-38, pos.X))
        local y = pos.Y+10
        pcall(function() panel.Slot:SetPosition(AKIFVec2(x, y)) end)
        pcall(function() panel.Container:SetWidgetVisibility(UEnums.ESlateVisibility.SelfHitTestInvisible) end)
    end
    if onlyPosition == true then return end
    local visible = false
    if showVis then pcall(function() visible=PlayerMapMarker.IsPlayerVisible(pc,character) end) end
    local status = showVis and (visible and "VISIBLE" or "HIDDEN") or ""
    local meters = (showDist and distanceText) or ""
    local mode = (_G.LexusState and _G.LexusState.CustomTextData and _G.LexusState.CustomTextData.AKIF_ESPLayoutMode) or 2
    if mode == 1 then
        local compact = meters
        if status ~= "" then compact = (compact ~= "" and (compact .. " | " .. status)) or status end
        pcall(function() panel.Status:SetWidgetVisibility(UEnums.ESlateVisibility.Collapsed) end)
        if compact == "" then
            pcall(function() panel.Meters:SetWidgetVisibility(UEnums.ESlateVisibility.Collapsed) end)
        else
            pcall(function() panel.Meters:SetWidgetVisibility(UEnums.ESlateVisibility.SelfHitTestInvisible) end)
            if panel.lastMeters ~= compact or panel._LastMode ~= mode then
                pcall(function() panel.Meters:SetText(compact) end)
                AKIFStyleText(panel.Meters, 14, AKIFLinearColor(1,1,1,1))
                panel.lastMeters = compact
            end
        end
    else
        if meters == "" then
            pcall(function() panel.Meters:SetWidgetVisibility(UEnums.ESlateVisibility.Collapsed) end)
        else
            pcall(function() panel.Meters:SetWidgetVisibility(UEnums.ESlateVisibility.SelfHitTestInvisible) end)
            if meters ~= panel.lastMeters or panel._LastMode ~= mode then
                pcall(function() panel.Meters:SetText(meters) end)
                AKIFStyleText(panel.Meters, 15, AKIFLinearColor(1,0.86,0.18,1))
                panel.lastMeters = meters
            end
        end
        if status == "" then
            pcall(function() panel.Status:SetWidgetVisibility(UEnums.ESlateVisibility.Collapsed) end)
        else
            pcall(function() panel.Status:SetWidgetVisibility(UEnums.ESlateVisibility.SelfHitTestInvisible) end)
            if status ~= panel.lastStatus or panel._LastMode ~= mode then
                pcall(function() panel.Status:SetText(status) end)
                local col = visible and AKIFLinearColor(0.35,1,0.42,1) or AKIFLinearColor(1,0.32,0.30,1)
                AKIFStyleText(panel.Status, 14, col)
                panel.lastStatus = status
            end
        end
    end
    panel._LastMode = mode
end

function PlayerMapMarker.UpdateESPText(Widget, Text)
    if not Widget then return end
    -- The separate AKIF head panel is the ONLY name renderer. The original
    -- OB head widget remains for its health bar and weapon icon, never names.
    -- Do not skip this suppression on identical text: the game widget may
    -- repopulate its TextBlocks after a UI refresh / match transition.
    Widget._LastESPText = ""
    local function hideNativeName(w)
        if not w or not slua.isValid(w) then return end
        pcall(function() if w.SetText then w:SetText("") end end)
        pcall(function() w:SetWidgetVisibility(UEnums.ESlateVisibility.Collapsed) end)
    end
    hideNativeName(Widget.NameText)
    if Widget.IsGameWidget and Widget.Container then
        local W=Widget.Container
        if not slua.isValid(W) then return end
        hideNativeName(W.TextBlock_TeamName)
        hideNativeName(W.TextBlock_PlayerName)
        -- The original OB UI includes a name group in different game builds.
        -- Hide only TextBlocks, not their parents (the health bar shares them).
        local function clearTextChildren(boxName, cacheName)
            pcall(function()
                if not Widget[cacheName] then
                    local entries={}
                    local group=PlayerMapMarker._FindNamedWidgetInTree(W,boxName,8)
                    if group and slua.isValid(group) and group.GetChildrenCount then
                        for i=0,group:GetChildrenCount()-1 do
                            local child=group:GetChildAt(i)
                            if child and slua.isValid(child) and child.SetText then
                                entries[#entries+1]=child
                            end
                        end
                    end
                    Widget[cacheName]=entries
                end
                for _, child in ipairs(Widget[cacheName]) do hideNativeName(child) end
            end)
        end
        clearTextChildren("VerticalBox_0","_AKIFNativeNameTextVB")
        clearTextChildren("HorizontalBox_TeamName","_AKIFNativeNameTextHB")
    end
end

function PlayerMapMarker.UpdateESPHealth(Widget, pct)
    if not Widget then return end
    -- Keep both existing health bars in sync with the same normalized ratio.
    pct = tonumber(pct) or 0
    if pct < 0 then pct = 0 elseif pct > 1 then pct = 1 end
    Widget.LastPct = pct
    local hpColor = AKIFHealthBarColor(pct)

    local bShowHP = _G.LexusConfig.Esp9_HP
    -- Unified head label owns the visible health strip when name is enabled.
    if Widget.AKIFNamePanel then
        local panel=Widget.AKIFNamePanel
        if panel.Health and slua.isValid(panel.Health) then
            pcall(function()
                panel.Health:SetPercent(pct)
                if panel.Health.SetFillColorAndOpacity then
                    panel.Health:SetFillColorAndOpacity(hpColor)
                end
            end)
        end
        if panel.HealthHolder and slua.isValid(panel.HealthHolder) then
            pcall(function()
                panel.HealthHolder:SetWidgetVisibility(bShowHP and UEnums.ESlateVisibility.SelfHitTestInvisible or UEnums.ESlateVisibility.Collapsed)
            end)
        end
    end

    if PlayerMapMarker.bForceSwitcherIndexEveryUpdate and Widget.Container then
        pcall(function()
            local W = Widget.Container
            if W and slua.isValid(W) then
                if W.WidgetSwitcher_Type and slua.isValid(W.WidgetSwitcher_Type) then pcall(function() if W.WidgetSwitcher_Type.SetActiveWidgetIndex then W.WidgetSwitcher_Type:SetActiveWidgetIndex(PlayerMapMarker.HPWidgetSwitcherTypeIndex) end end) end
                if W.WidgetSwitcher_Type2 and slua.isValid(W.WidgetSwitcher_Type2) then pcall(function() if W.WidgetSwitcher_Type2.SetActiveWidgetIndex then W.WidgetSwitcher_Type2:SetActiveWidgetIndex(PlayerMapMarker.HPWidgetSwitcherType2Index) end end) end
                
                -- Cập nhật ẩn/hiện Box chứa thanh máu
                if W.SizeBox_HP and slua.isValid(W.SizeBox_HP) then 
                    if bShowHP then
                        W.SizeBox_HP:SetWidgetVisibility(UEnums.ESlateVisibility.SelfHitTestInvisible)
                    else
                        W.SizeBox_HP:SetWidgetVisibility(UEnums.ESlateVisibility.Collapsed)
                    end
                end
            end
        end)
    end

    -- Suppress the original box if the new centered name panel is active.
    if Widget.AKIFNamePanel and _G.LexusConfig.Esp9_Name and Widget.Container then
        pcall(function() Widget.Container:SetWidgetVisibility(UEnums.ESlateVisibility.Collapsed) end)
    end

    -- Chặn đoạn code cập nhật màu bên dưới nếu công tắc tắt
    if not bShowHP then return end

    if Widget.HealthFill then
        local bValid = false
        pcall(function() bValid = slua.isValid(Widget.HealthFill) end)
        if bValid then
            local bHasSetPercent = false
            pcall(function() bHasSetPercent = (Widget.HealthFill.SetPercent ~= nil) end)
            if not bHasSetPercent then
                local PB = PlayerMapMarker.FindProgressBarInWidget(Widget.HealthFill, 0, 5)
                if PB and slua.isValid(PB) then Widget.HealthFill = PB else return end
            end

            pcall(function()
                if Widget.HealthFill.SetWidgetVisibility then Widget.HealthFill:SetWidgetVisibility(UEnums.ESlateVisibility.SelfHitTestInvisible) end
                if Widget.HealthFill.SetRenderOpacity then Widget.HealthFill:SetRenderOpacity(1.0) end
                if Widget.HealthFill.SetPercent then
                    Widget.HealthFill:SetPercent(pct)
                    
                    -- Color reflects the target's current health ratio.
                    local color = hpColor
                    
                    -- 1. Ép màu bằng hàm chuẩn
                    if Widget.HealthFill.SetFillColorAndOpacity then 
                        Widget.HealthFill:SetFillColorAndOpacity(color) 
                    end
                    
                    -- 2. Ép màu sâu vào Style (Khắc phục triệt để lỗi màu trắng xám của UI gốc UE4)
                    pcall(function()
                        if Widget.IsOriginalProgressBar then
                            local style = Widget.HealthFill.WidgetStyle
                            if style and style.FillImage then
                                style.FillImage.TintColor = color
                                Widget.HealthFill:SetWidgetStyle(style)
                            end
                        end
                    end)
                end
            end)
        end
        return
    end
end

function PlayerMapMarker.RemoveESPWidget(Widget, KeyStr)
    if not Widget then return end
    if Widget.AKIFNamePanel then
        pcall(function() Widget.AKIFNamePanel.Container:RemoveFromParent() end)
        Widget.AKIFNamePanel=nil
    end
    if Widget.AKIFFootPanel then
        pcall(function() Widget.AKIFFootPanel.Container:RemoveFromParent() end)
        Widget.AKIFFootPanel = nil
    end
    local Container = Widget.Container or Widget
    pcall(function()
        local ptr = tostring(Container)
        PlayerMapMarker.ESPWidgetPtrs[ptr] = nil
        Container:RemoveFromParent()
        Container:RemoveFromParent()
    end)
    if KeyStr then
        PlayerMapMarker.RemoveSnapLine(KeyStr)
        if PlayerMapMarker.RemoveSkeletonLines then
            PlayerMapMarker.RemoveSkeletonLines(KeyStr)
        end
    end
end

function PlayerMapMarker.CreateSnapLine()
    if not PlayerMapMarker.ESPCanvas or not Game:IsValid(PlayerMapMarker.ESPCanvas) then return nil end
    local Border = nil
    pcall(function() Border = CGame:NewObjectFromPath("/Script/UMG.Border", PlayerMapMarker.ESPCanvas) end)
    if not Border or not slua.isValid(Border) then return nil end

    local color = PlayerMapMarker.SnapLineColor or (FLinearColor and FLinearColor(1.0, 1.0, 1.0, PlayerMapMarker.SnapLineOpacity or 0.9) or {R=1,G=1,B=1,A=PlayerMapMarker.SnapLineOpacity or 0.9})
    pcall(function() Border:SetBrushColor(color) end)
    pcall(function() Border:SetWidgetVisibility(UEnums.ESlateVisibility.SelfHitTestInvisible) end)
    pcall(function() Border.RenderTransformPivot = FVector2D and FVector2D(0.0, 0.5) or {X=0,Y=0.5} end)
    pcall(function() Border:SetRenderTransformPivot(FVector2D and FVector2D(0.0, 0.5) or {X=0,Y=0.5}) end)

    local Slot = nil
    pcall(function()
        Slot = PlayerMapMarker.ESPCanvas:AddChildToCanvas(Border)
        if Slot then Slot:SetAutoSize(false) Slot:SetZOrder(1) end
    end)
    return { Widget = Border, Slot = Slot }
end

function PlayerMapMarker.GetSnapLineStartPos(PC)
    local screenPixelW, screenPixelH = 0, 0
    local scale = 1.0

    pcall(function()
        if PC and PC.GetViewportSize then
            local vs = FVector2D and FVector2D(0, 0) or {X=0,Y=0}
            PC:GetViewportSize(vs)
            if vs and vs.X and vs.X > 200 then screenPixelW = vs.X screenPixelH = vs.Y end
        end
    end)
    if screenPixelW <= 200 then
        pcall(function()
            local WLL = WidgetLayoutLibrary
            if WLL and WLL.GetViewportSize then
                local vs = WLL.GetViewportSize(PC)
                if vs and vs.X and vs.X > 200 then screenPixelW = vs.X screenPixelH = vs.Y end
            end
        end)
    end
    pcall(function()
        local WLL = WidgetLayoutLibrary
        if WLL and WLL.GetViewportScale then
            local s = WLL.GetViewportScale(PC)
            if s and type(s) == "number" and s > 0 then scale = s end
        end
    end)
    if screenPixelW <= 200 then
        screenPixelW = (PlayerMapMarker._cachedViewportW or 1920) * scale
        screenPixelH = (PlayerMapMarker._cachedViewportH or 1080) * scale
    end

    if not PlayerMapMarker._CachedTopCenterPixel then PlayerMapMarker._CachedTopCenterPixel = FVector2D and FVector2D(0, 0) or {X=0,Y=0} end
    PlayerMapMarker._CachedTopCenterPixel.X = screenPixelW / 2.0
    PlayerMapMarker._CachedTopCenterPixel.Y = (PlayerMapMarker.SnapLineOriginY or 50) * scale

    local fromCanvasPos = PlayerMapMarker.ScreenPixelToCanvasLocal(PC, PlayerMapMarker._CachedTopCenterPixel)
    local fromX = fromCanvasPos.X + (PlayerMapMarker.SnapLineOriginOffsetX or 0)
    local fromY = fromCanvasPos.Y

    return fromX, fromY
end

function PlayerMapMarker.UpdateSnapLine(KeyStr, CanvasPos, bOnScreen, fromX, fromY, isBot)
    if not PlayerMapMarker.bUseSnapLines then return end
    if not PlayerMapMarker.ESPCanvas or not Game:IsValid(PlayerMapMarker.ESPCanvas) then return end

    local LineData = PlayerMapMarker.SnapLineWidgets[KeyStr]

    if not bOnScreen or not CanvasPos then
        if LineData and LineData.Widget and slua.isValid(LineData.Widget) then
            pcall(function() LineData.Widget:SetWidgetVisibility(UEnums.ESlateVisibility.Collapsed) end)
        end
        return
    end

    local bIsNew = false
    if not LineData then
        LineData = PlayerMapMarker.CreateSnapLine()
        if not LineData or not LineData.Widget or not LineData.Slot then return end
        PlayerMapMarker.SnapLineWidgets[KeyStr] = LineData
        bIsNew = true
    end

    local Widget = LineData.Widget
    local Slot = LineData.Slot
    -- Recolor only on creation / classification change, never every 90Hz frame.
    if LineData._AKIFBotLineState ~= (isBot == true) then
        local r, g, b = 1.0, (isBot and 1.0 or 0.0), (isBot and 1.0 or 0.0)
        local color = FLinearColor and FLinearColor(r, g, b, 1.0) or {R=r,G=g,B=b,A=1.0}
        pcall(function() Widget:SetBrushColor(color) end)
        LineData._AKIFBotLineState = (isBot == true)
    end

    pcall(function() Widget:SetWidgetVisibility(UEnums.ESlateVisibility.SelfHitTestInvisible) end)
    
    if not LineData._PivotSet then
        pcall(function() Widget.RenderTransformPivot = FVector2D and FVector2D(0.0, 0.5) or {X=0,Y=0.5} end)
        pcall(function() Widget:SetRenderTransformPivot(FVector2D and FVector2D(0.0, 0.5) or {X=0,Y=0.5}) end)
        LineData._PivotSet = true
    end

    local toX = CanvasPos.X + (PlayerMapMarker.SnapLineHeadOffsetX or 0)
    local toY = CanvasPos.Y + (PlayerMapMarker.SnapLineHeadOffsetY or 0)
    local dx = toX - fromX
    local dy = toY - fromY
    local length = math.sqrt(dx * dx + dy * dy)
    local thickness = PlayerMapMarker.SnapLineThickness or 1.65

    local angle_rad = 0
    if math.atan2 then angle_rad = math.atan2(dy, dx) else angle_rad = math.atan(dy, dx) end
    local angle = angle_rad * (180.0 / math.pi)

    if not LineData._CachedPosVec then
        LineData._CachedPosVec = FVector2D and FVector2D(fromX, fromY - thickness / 2.0) or {X=fromX, Y=fromY - thickness / 2.0}
        LineData._CachedSizeVec = FVector2D and FVector2D(length, thickness) or {X=length, Y=thickness}
    else
        LineData._CachedPosVec.X = fromX ; LineData._CachedPosVec.Y = fromY - thickness / 2.0
        LineData._CachedSizeVec.X = length ; LineData._CachedSizeVec.Y = thickness
    end

    pcall(function() 
        Slot:SetPosition(LineData._CachedPosVec) 
        Slot:SetSize(LineData._CachedSizeVec)
        if bIsNew then Slot:SetZOrder(1) end
    end)
    pcall(function() Widget:SetRenderAngle(angle) end)
end

function PlayerMapMarker.RemoveSnapLine(KeyStr)
    local LineData = PlayerMapMarker.SnapLineWidgets[KeyStr]
    if LineData and LineData.Widget and slua.isValid(LineData.Widget) then
        pcall(function() LineData.Widget:RemoveFromParent() end)
        PlayerMapMarker.SnapLineWidgets[KeyStr] = nil
    end
end

function PlayerMapMarker.ClearAllSnapLines()
    for KeyStr, LineData in pairs(PlayerMapMarker.SnapLineWidgets) do
        if LineData and LineData.Widget and slua.isValid(LineData.Widget) then
            pcall(function() LineData.Widget:RemoveFromParent() end)
        end
    end
    PlayerMapMarker.SnapLineWidgets = {}
end

-- ====== BẮT ĐẦU: LOGIC SKELETON TỪ CODE MẪU ======
function PlayerMapMarker.ScreenPixelToCanvasLocalRaw(PC, screenX, screenY)
    local scaleX = PlayerMapMarker._CanvasScaleX or 1.0
    local scaleY = PlayerMapMarker._CanvasScaleY or 1.0
    local offsetX = PlayerMapMarker._CanvasOffsetX or 0
    local offsetY = PlayerMapMarker._CanvasOffsetY or 0
    return screenX * scaleX + offsetX, screenY * scaleY + offsetY
end

function PlayerMapMarker.ProjectWorldToCanvasLocalRaw(PC, WorldLoc)
    if not IsValid(PC) or not WorldLoc then return false, 0, 0 end
    if not PlayerMapMarker._tempScreenPixelPos then
        PlayerMapMarker._tempScreenPixelPos = FVector2D and FVector2D(0, 0) or {X=0, Y=0}
    end
    local tempPos = PlayerMapMarker._tempScreenPixelPos
    local bOK = false
    pcall(function()
        local res = PC:ProjectWorldLocationToScreen(WorldLoc, tempPos, true)
        if res == true or res == 1 then bOK = true end
    end)
    if not bOK or (tempPos.X == 0 and tempPos.Y == 0) then return false, 0, 0 end
    local canvasX, canvasY = PlayerMapMarker.ScreenPixelToCanvasLocalRaw(PC, tempPos.X, tempPos.Y)
    return true, canvasX, canvasY
end

function PlayerMapMarker.GetBoneLocationWithFallback(Character, PrimaryBoneName)
    if not IsValid(Character) or not PrimaryBoneName then return nil end
    if Character._cachedBoneNames and Character._cachedBoneNames[PrimaryBoneName] then
        local cachedName = Character._cachedBoneNames[PrimaryBoneName]
        local loc = nil
        pcall(function()
            local Mesh = PlayerMapMarker.GetCharacterMesh(Character)
            if Mesh and Game:IsValid(Mesh) then
                if Mesh.GetSocketLocation then loc = Mesh:GetSocketLocation(cachedName)
                elseif Mesh.GetBoneLocation then loc = Mesh:GetBoneLocation(cachedName) end
            end
        end)
        if loc then return loc end
    end
    local fallbacks = PlayerMapMarker.BoneNameFallbacks[PrimaryBoneName] or {PrimaryBoneName}
    for _, bname in ipairs(fallbacks) do
        local loc = nil
        pcall(function()
            local Mesh = PlayerMapMarker.GetCharacterMesh(Character)
            if Mesh and Game:IsValid(Mesh) then
                if Mesh.GetSocketLocation then loc = Mesh:GetSocketLocation(bname)
                elseif Mesh.GetBoneLocation then loc = Mesh:GetBoneLocation(bname) end
            end
        end)
        if loc then
            if not Character._cachedBoneNames then Character._cachedBoneNames = {} end
            Character._cachedBoneNames[PrimaryBoneName] = bname
            return loc
        end
    end
    return nil
end

function PlayerMapMarker.IsPlayerVisible(PC, Character)
    if not IsValid(PC) or not IsValid(Character) then return false end
    local now = os.clock()
    if Character._lastVisTime and (now - Character._lastVisTime) < 0.15 then
        return Character._cachedIsVisible or false
    end
    Character._lastVisTime = now
    local bVis = false
    pcall(function()
        if PC.LineOfSightTo then
            if not PlayerMapMarker._ZeroVector then
                local VT = FVector or import("/Script/CoreUObject.Vector")
                if VT then PlayerMapMarker._ZeroVector = VT(0, 0, 0) end
            end
            bVis = PC:LineOfSightTo(Character, PlayerMapMarker._ZeroVector, false)
        end
    end)
    if not bVis then
        local KismetSystemLibrary = import("KismetSystemLibrary")
        if KismetSystemLibrary and KismetSystemLibrary.LineTraceSingle then
            pcall(function()
                local camMgr = nil
                local GameplayStatics = import("GameplayStatics")
                if GameplayStatics and GameplayStatics.GetPlayerCameraManager then
                    camMgr = GameplayStatics.GetPlayerCameraManager(PC, 0)
                end
                local startLoc = camMgr and camMgr:GetCameraLocation() or PlayerMapMarker.GetMyLocation()
                local headLoc = PlayerMapMarker.GetBoneLocationWithFallback(Character, "head")
                if startLoc and headLoc then
                    if not PlayerMapMarker._CachedHitResult then
                        local HitResultClass = import("HitResult") or import("/Script/Engine.HitResult")
                        PlayerMapMarker._CachedHitResult = HitResultClass and HitResultClass() or {}
                    end
                    local bHit = KismetSystemLibrary.LineTraceSingle(PC, startLoc, headLoc, 0, false, nil, 0, PlayerMapMarker._CachedHitResult, true)
                    if bHit then
                        local hitActor = nil
                        if type(PlayerMapMarker._CachedHitResult.GetActor) == "function" then hitActor = PlayerMapMarker._CachedHitResult:GetActor()
                        elseif PlayerMapMarker._CachedHitResult.Actor then hitActor = PlayerMapMarker._CachedHitResult.Actor end
                        if hitActor and (hitActor == Character or (type(hitActor.IsChildOf) == "function" and hitActor:IsChildOf(Character))) then
                            bVis = true
                        end
                    else
                        bVis = true
                    end
                end
            end)
        end
    end
    Character._cachedIsVisible = bVis
    return bVis
end

function PlayerMapMarker.CreateSkeletonLineWidget()
    if not PlayerMapMarker.ESPCanvas or not Game:IsValid(PlayerMapMarker.ESPCanvas) then return nil end
    local Border = nil
    pcall(function() Border = CGame:NewObjectFromPath("/Script/UMG.Border", PlayerMapMarker.ESPCanvas) end)
    if not Border or not slua.isValid(Border) then return nil end
    pcall(function() Border.RenderTransformPivot = FVector2D and FVector2D(0.0, 0.5) or {X=0, Y=0.5} end)
    pcall(function() Border:SetRenderTransformPivot(FVector2D and FVector2D(0.0, 0.5) or {X=0, Y=0.5}) end)
    local Slot = nil
    pcall(function()
        Slot = PlayerMapMarker.ESPCanvas:AddChildToCanvas(Border)
        if Slot then Slot:SetAutoSize(false) Slot:SetZOrder(5) end
    end)
    return { 
        Widget = Border, Slot = Slot,
        posVec = FVector2D and FVector2D(0, 0) or {X=0, Y=0},
        sizeVec = FVector2D and FVector2D(0, 0) or {X=0, Y=0},
        lastFromX = -99999, lastFromY = -99999,
        lastToX = -99999, lastToY = -99999
    }
end

function PlayerMapMarker.UpdateSkeletonLines(KeyStr, Character, PC, bVisible, TeamColor, bPlayerOnScreen, charLoc)
    if not PlayerMapMarker.bUseSkeleton then return end
    if not PlayerMapMarker.ESPCanvas or not Game:IsValid(PlayerMapMarker.ESPCanvas) then return end
    local PlayerBones = PlayerMapMarker.SkeletonWidgets[KeyStr]
    if not bVisible or not IsValid(Character) or not IsValid(PC) then
        if PlayerBones then
            for _, LineData in ipairs(PlayerBones) do
                if LineData and LineData.Widget and slua.isValid(LineData.Widget) then
                    LineData.Widget:SetWidgetVisibility(UEnums.ESlateVisibility.Collapsed)
                    LineData.Widget._isSelfHitTestVisible = false
                end
            end
        end
        return
    end

    if not charLoc then charLoc = PlayerMapMarker.GetESPLocation(Character) end
    if not charLoc then return end

    if bPlayerOnScreen == nil then
        local bOnScreen, _, _ = PlayerMapMarker.ProjectWorldToCanvasLocalRaw(PC, charLoc)
        bPlayerOnScreen = bOnScreen
    end
    if not bPlayerOnScreen then
        if PlayerBones then
            for _, LineData in ipairs(PlayerBones) do
                if LineData and LineData.Widget and slua.isValid(LineData.Widget) then
                    LineData.Widget:SetWidgetVisibility(UEnums.ESlateVisibility.Collapsed)
                    LineData.Widget._isSelfHitTestVisible = false
                end
            end
        end
        return
    end

    local dist = 0
    local myLoc = PlayerMapMarker._CachedMyLoc or PlayerMapMarker.GetMyLocation()
    if myLoc and charLoc then
        local dx = (charLoc.X or 0) - (myLoc.X or 0)
        local dy = (charLoc.Y or 0) - (myLoc.Y or 0)
        local dz = (charLoc.Z or 0) - (myLoc.Z or 0)
        dist = math.sqrt(dx * dx + dy * dy + dz * dz)
    end

    if PlayerMapMarker.SkeletonMaxDistance and PlayerMapMarker.SkeletonMaxDistance > 0 then
        if dist > PlayerMapMarker.SkeletonMaxDistance then
            if PlayerBones then
                for _, LineData in ipairs(PlayerBones) do
                    if LineData and LineData.Widget and slua.isValid(LineData.Widget) then
                        LineData.Widget:SetWidgetVisibility(UEnums.ESlateVisibility.Collapsed)
                        LineData.Widget._isSelfHitTestVisible = false
                    end
                end
            end
            return
        end
    end

    if not PlayerBones then
        PlayerBones = {}
        PlayerMapMarker.SkeletonWidgets[KeyStr] = PlayerBones
    end

    local lineColor = nil
    if PlayerMapMarker.bUseVisibilityColor then
        local bTargetVisible = PlayerMapMarker.IsPlayerVisible(PC, Character)
        if bTargetVisible then lineColor = FLinearColor(1.0, 1.0, 1.0, 0.9)
        else lineColor = FLinearColor(1.0, 1.0, 1.0, 0.9) end
    else
        lineColor = FLinearColor(1.0, 1.0, 1.0, PlayerMapMarker.SkeletonOpacity or 0.9)
    end

    local cache = PlayerMapMarker._StaticBoneLocCache
    for k in pairs(cache) do cache[k] = nil end
    local lineIndex = 0
    local thickness = PlayerMapMarker.SkeletonThickness or 1.32
    if not Character._cachedBones3D then Character._cachedBones3D = {} end

    for _, chain in ipairs(PlayerMapMarker.SkeletonChains) do
        local lastCanvasX, lastCanvasY = nil, nil
        for _, boneName in ipairs(chain) do
            local boneWorldLoc = cache[boneName]
            if boneWorldLoc == nil then
                boneWorldLoc = PlayerMapMarker.GetBoneLocationWithFallback(Character, boneName) or false
                cache[boneName] = boneWorldLoc
            end
            if boneWorldLoc == false then boneWorldLoc = nil end

            local currentCanvasX, currentCanvasY = nil, nil
            if boneWorldLoc then
                local bOnScreen, cX, cY = PlayerMapMarker.ProjectWorldToCanvasLocalRaw(PC, boneWorldLoc)
                if bOnScreen then
                    currentCanvasX = cX
                    currentCanvasY = cY
                end
            end

            if lastCanvasX and currentCanvasX then
                lineIndex = lineIndex + 1
                local LineData = PlayerBones[lineIndex]
                if not LineData or not LineData.Widget or not slua.isValid(LineData.Widget) then
                    LineData = PlayerMapMarker.CreateSkeletonLineWidget()
                    if LineData then PlayerBones[lineIndex] = LineData end
                end

                if LineData and LineData.Widget and LineData.Slot then
                    local Widget = LineData.Widget
                    local Slot = LineData.Slot

                    if Widget._cachedColor ~= lineColor then
                        Widget:SetBrushColor(lineColor)
                        Widget._cachedColor = lineColor
                    end
                    if not Widget._isSelfHitTestVisible then
                        Widget:SetWidgetVisibility(UEnums.ESlateVisibility.SelfHitTestInvisible)
                        Widget._isSelfHitTestVisible = true
                    end

                    local fromX = lastCanvasX
                    local fromY = lastCanvasY
                    local toX = currentCanvasX
                    local toY = currentCanvasY

                    local threshold = 0.15
                    if dist > 8000 then threshold = 0.8 elseif dist > 4000 then threshold = 0.4 end

                    if math.abs(fromX - LineData.lastFromX) > threshold or
                       math.abs(fromY - LineData.lastFromY) > threshold or
                       math.abs(toX - LineData.lastToX) > threshold or
                       math.abs(toY - LineData.lastToY) > threshold then

                        LineData.lastFromX = fromX
                        LineData.lastFromY = fromY
                        LineData.lastToX = toX
                        LineData.lastToY = toY

                        local dx = toX - fromX
                        local dy = toY - fromY
                        local length = math.sqrt(dx * dx + dy * dy)
                        local angle_rad = (math.atan2 and math.atan2(dy, dx)) or math.atan(dy, dx)
                        local angle = angle_rad * 57.29577951308232

                        local pVec = LineData.posVec
                        pVec.X = fromX ; pVec.Y = fromY - thickness / 2.0
                        Slot:SetPosition(pVec)

                        local sVec = LineData.sizeVec
                        sVec.X = length ; sVec.Y = thickness
                        Slot:SetSize(sVec)
                        Widget:SetRenderAngle(angle)
                    end
                end
            end
            lastCanvasX = currentCanvasX
            lastCanvasY = currentCanvasY
        end
    end

    for i = lineIndex + 1, #PlayerBones do
        local LineData = PlayerBones[i]
        if LineData and LineData.Widget and slua.isValid(LineData.Widget) then
            LineData.Widget:SetWidgetVisibility(UEnums.ESlateVisibility.Collapsed)
            LineData.Widget._isSelfHitTestVisible = false
        end
    end
end

function PlayerMapMarker.RemoveSkeletonLines(KeyStr)
    local PlayerBones = PlayerMapMarker.SkeletonWidgets[KeyStr]
    if PlayerBones then
        for _, LineData in ipairs(PlayerBones) do
            if LineData and LineData.Widget and slua.isValid(LineData.Widget) then
                pcall(function()
                    LineData.Widget:RemoveFromParent()
                end)
            end
        end
        PlayerMapMarker.SkeletonWidgets[KeyStr] = nil
    end
end

function PlayerMapMarker.ClearAllSkeletonLines()
    for KeyStr, PlayerBones in pairs(PlayerMapMarker.SkeletonWidgets) do
        for _, LineData in ipairs(PlayerBones) do
            if LineData and LineData.Widget and slua.isValid(LineData.Widget) then
                pcall(function()
                    LineData.Widget:RemoveFromParent()
                end)
            end
        end
    end
    PlayerMapMarker.SkeletonWidgets = {}
end
-- ====== KẾT THÚC: LOGIC SKELETON ======

-- AKIF AIM WARNING: conservative visual estimate; needs ADS flag, facing and LOS.
-- It does not know the enemy's exact crosshair target and may miss events.
function PlayerMapMarker.IsPossibleEnemyAim(character, myLoc, pc)
    if not IsValid(character) or not myLoc or not IsValid(pc) then return false end
    local aiming=false
    pcall(function()
        aiming = (character.bIsGunADS == true) or (character.bIsADS == true) or
                 (character.bIsAiming == true) or (character.bIsFiring == true)
        if not aiming and type(character.IsAiming) == "function" then aiming=(character:IsAiming()==true) end
        if not aiming and type(character.IsFiring) == "function" then aiming=(character:IsFiring()==true) end
    end)
    if not aiming then return false end
    local loc = PlayerMapMarker.GetCharacterLocation(character)
    if not loc then return false end
    local dx=(myLoc.X or 0)-(loc.X or 0)
    local dy=(myLoc.Y or 0)-(loc.Y or 0)
    local d2=dx*dx+dy*dy
    if d2 < 100 or d2 > (22000*22000) then return false end
    local rot=nil
    pcall(function()
        if character.GetBaseAimRotation then rot=character:GetBaseAimRotation() end
        if not rot and character.K2_GetActorRotation then rot=character:K2_GetActorRotation() end
    end)
    if not rot or type(rot.Yaw)~="number" then return false end
    local rad=math.rad(rot.Yaw)
    local cosAngle=(math.cos(rad)*dx + math.sin(rad)*dy)/math.sqrt(d2)
    -- Approximate horizontal facing direction, not a precise crosshair test.
    if cosAngle < 0.96 then return false end
    local visible=false
    pcall(function() visible=PlayerMapMarker.IsPlayerVisible(pc,character) end)
    return visible
end

function PlayerMapMarker.UpdateAKIFAimWarning(pc, active)
    if not (_G.LexusConfig and _G.LexusConfig.Esp9_AimAlert) then active=false end
    local banner=PlayerMapMarker.AKIFAimWarning
    if not active then
        if banner then pcall(function() banner.Container:SetWidgetVisibility(UEnums.ESlateVisibility.Collapsed) end) end
        return
    end
    if not banner then
        local canvas=PlayerMapMarker.ESPCanvas
        if not canvas or not Game:IsValid(canvas) then return end
        local border, label, slot
        pcall(function() border=CGame:NewObjectFromPath("/Script/UMG.Border",canvas) end)
        if not border or not slua.isValid(border) then return end
        pcall(function() label=CGame:NewObjectFromPath("/Script/UMG.TextBlock",border) end)
        if not label or not slua.isValid(label) then return end
        pcall(function() border:SetContent(label) end)
        pcall(function() slot=canvas:AddChildToCanvas(border) end)
        if not slot then return end
        pcall(function() slot:SetAutoSize(true);slot:SetAlignment(AKIFVec2(0.5,0.5));slot:SetZOrder(40) end)
        pcall(function() border:SetBrushColor(AKIFLinearColor(0.35,0.02,0.025,0.89)) end)
        pcall(function() label:SetText("! POSSIBLE ENEMY AIM !") end)
        AKIFStyleText(label,20,AKIFLinearColor(1,0.95,0.3,1))
        banner={Container=border,Slot=slot,Label=label}
        PlayerMapMarker.AKIFAimWarning=banner
    end
    local width=PlayerMapMarker.GetDynamicViewportSize(pc)
    pcall(function() banner.Slot:SetPosition(AKIFVec2(width*0.5, 151)) end)
    pcall(function() banner.Container:SetWidgetVisibility(UEnums.ESlateVisibility.SelfHitTestInvisible) end)
end

function PlayerMapMarker.ClearAllESP()
    if PlayerMapMarker.AKIFAimWarning then
        pcall(function() PlayerMapMarker.AKIFAimWarning.Container:RemoveFromParent() end)
        PlayerMapMarker.AKIFAimWarning=nil
    end
    RedBoxOverlay.Stop()
    for KeyStr, Data in pairs(PlayerMapMarker.ESPWidgets) do
        PlayerMapMarker.RemoveESPWidget(Data.Widget, KeyStr)
    end
    PlayerMapMarker.ESPWidgets = {}
    PlayerMapMarker.ESPWidgetPtrs = {}
    PlayerMapMarker.ClearAllSnapLines()
    PlayerMapMarker.ClearAllSkeletonLines()
    if PlayerMapMarker.ESPCanvas and Game:IsValid(PlayerMapMarker.ESPCanvas) then
        pcall(function()
            local n = PlayerMapMarker.ESPCanvas:GetChildrenCount()
            for i = n - 1, 0, -1 do
                local child = PlayerMapMarker.ESPCanvas:GetChildAt(i)
                if child and slua.isValid(child) then
                    if PlayerMapMarker.IsOurESPWidget(child) then PlayerMapMarker.ESPCanvas:RemoveChild(child) end
                end
            end
        end)
    end
    PlayerMapMarker.ESPCanvas = nil
    PlayerMapMarker._OBHeadWidgetClass = nil
    PlayerMapMarker._OBHeadWidgetLoadFailed = false
    PlayerMapMarker._bDumpedWidgetChildren = false
    PlayerMapMarker._cachedViewportW = 1920
    PlayerMapMarker._cachedViewportH = 1080
end

function PlayerMapMarker.AKIFAllocateHeadLabel(occupied, position)
    if not position then return 0 end
    local row=0
    for candidate=0,3 do
        local y=position.Y - candidate*20
        local blocked=false
        for _,other in ipairs(occupied) do
            if math.abs(other.x-position.X) < 110 and math.abs(other.y-y) < 22 then
                blocked=true
                break
            end
        end
        if not blocked then row=candidate; break end
        row=candidate
    end
    occupied[#occupied+1]={x=position.X, y=position.Y-row*20}
    return -(row*20)
end

function PlayerMapMarker.GetMaxESPRangeMeters()
    local settings = _G.LexusState and _G.LexusState.CustomTextData or {}
    local meters = tonumber(settings.AKIF_ESPRangeMeters) or 300
    return math.max(100, math.min(600, meters))
end

function PlayerMapMarker.UpdateESP(AllPlayers, MyLoc)
    if not PlayerMapMarker.bUseScreenESP then return end
    -- Enforce the configurable display radius in the existing slow scan.
    -- This controls only already-streamed characters; it cannot load distant actors.
    local espLimitCm = PlayerMapMarker.GetMaxESPRangeMeters() * 100
    
    -- Đồng bộ Config Dây và Xương
    PlayerMapMarker.bUseSnapLines = _G.LexusConfig.Esp9_Line
    PlayerMapMarker.bUseSkeleton = _G.LexusConfig.Esp9_Skeleton

    if not PlayerMapMarker.InitESPCanvas() then
        return
    end

    if PlayerMapMarker._OBHeadWidgetLoadFailed then return end

    local PC = PlayerMapMarker.GetMyPlayerController()
    if IsValid(PC) then
        PlayerMapMarker.UpdateCanvasTransform(PC)
    end

    local fromX, fromY = 0, 0
    if PlayerMapMarker.bUseSnapLines and IsValid(PC) then
        fromX, fromY = PlayerMapMarker.GetSnapLineStartPos(PC)
    end

    local MyKey = PlayerMapMarker.GetMyPlayerKey()
    local SeenKeys = {}
    local AKIFOccupiedHeadLabels = {}
    local AKIFPossibleAim = false
    
    local MyChar = nil
    pcall(function()
        local GDP = PlayerMapMarker.GetGameplayData()
        if GDP and GDP.GetLocalCharacter then
            MyChar = GDP.GetLocalCharacter()
        else
            if PC and PC.GetPawn then MyChar = PC:GetPawn() end
        end
    end)
    local MyTeamID = PlayerMapMarker.GetTeamID(MyChar)

    for PlayerKey, Character in pairs(AllPlayers) do
        if IsValid(Character) then
            local bIsMe = PlayerMapMarker.IsMe(Character, PlayerKey, MyKey)
            local bIsAI = PlayerMapMarker.IsAI(Character)
            local KeyStr = tostring(PlayerKey)
            local Name = PlayerMapMarker.GetPlayerName(Character)
            -- Keep classification consistent with the existing enemy counter.
            local DisplayName = tostring(Name) .. (bIsAI and " [BOT]" or " [PLAYER]")

            local Loc = PlayerMapMarker.GetESPLocation(Character)

            local DistStr = ""
            local distanceCm = nil
            if MyLoc and Loc then
                distanceCm = PlayerMapMarker.CalcDistance(MyLoc, Loc)
                if distanceCm and PlayerMapMarker.bShowDistance then
                    local meters = distanceCm / 100
                    if meters < 1000 then DistStr = string.format("%dm", math.floor(meters))
                    else DistStr = string.format("%.1fkm", meters / 1000) end
                end
            end

            local bSkip = false
            if distanceCm and distanceCm > espLimitCm then bSkip = true end
            if bIsMe and not PlayerMapMarker.bIncludeMe then bSkip = true end
            if bIsAI and not PlayerMapMarker.bIncludeAI then bSkip = true end
            
            local TeamID = PlayerMapMarker.GetTeamID(Character)
            if MyTeamID ~= nil and TeamID == MyTeamID and not bIsMe then
                bSkip = true
            end

            local bIsAlive = PlayerMapMarker.IsAlive(Character)

            if not bSkip and Loc and bIsAlive then
                if _G.LexusConfig.Esp9_AimAlert and bIsAlive and MyLoc and not AKIFPossibleAim then
                    AKIFPossibleAim=PlayerMapMarker.IsPossibleEnemyAim(Character,MyLoc,PC)
                end
                SeenKeys[KeyStr] = true
                local ESPData = PlayerMapMarker.ESPWidgets[KeyStr]

                -- Native head widget retains the health bar; a separate black-backed
                -- name box is anchored to the real head instead of a fixed +Z label.
                local Text = (_G.LexusConfig.Esp9_Name and DisplayName) or ""
                local anchor=ESPData and ESPData.Widget or {}
                local headWorld,footWorld=PlayerMapMarker.GetAKIFWorldAnchors(anchor,Character,true)
                local drawLoc=headWorld or Loc
                local bOnScreen,CanvasPos=PlayerMapMarker.ProjectWorldToCanvasLocal(PC,drawLoc)
                local footOnScreen,footCanvasPos=false,nil
                if footWorld then footOnScreen,footCanvasPos=PlayerMapMarker.ProjectWorldToCanvasLocal(PC,footWorld) end
                local labelShift=0
                local meters = tonumber((DistStr or ""):match("[%d%.]+")) or 0
                local nameScale = math.max(1.0, math.min(1.08, 1.08 - meters/2500))

                if not ESPData then
                    local Widget = PlayerMapMarker.CreateESPWidget()
                    if Widget then
                        PlayerMapMarker.ESPWidgets[KeyStr] = {
                            Widget = Widget,
                            Character = Character,
                            Name = Text,
                            LastDistStr = DistStr,
                            TeamID = TeamID,
                            IsBot = bIsAI,
                        }
                        Widget._AKIFIsBot = bIsAI
                        Widget._AKIFNameShiftY = labelShift
                        Widget._AKIFNameScale = nameScale
                        Widget._AKIFHeadOffset=anchor._AKIFHeadOffset
                        Widget._AKIFFootOffset=anchor._AKIFFootOffset
                        PlayerMapMarker.UpdateESPText(Widget, "") -- hide duplicate native text
                        if bIsAlive then
                            PlayerMapMarker.UpdateESPPositionWithPC(Widget, drawLoc, PC, CanvasPos)
                            PlayerMapMarker.UpdateAKIFNamePanel(Widget, Text, CanvasPos, bOnScreen)
                            PlayerMapMarker.UpdateAKIFFootPanel(Widget, Character, PC, DistStr, false, footCanvasPos, footOnScreen)
                            PlayerMapMarker.ApplyTeamColor(Widget, TeamID, bIsAI)
                            local HP = Character.Health or 0
                            local MaxHP = Character.MaxHealth or 120
                            local pct = 0
                            if HP > 0 and MaxHP > 0 then
                                pct = HP / MaxHP
                                if pct > 1 then pct = 1 end
                                if pct < 0 then pct = 0 end
                            end
                            PlayerMapMarker.UpdateESPHealth(Widget, pct)
                            PlayerMapMarker.AddWeaponIconToESP(Widget, Character)
                            PlayerMapMarker.UpdateAKIFWeaponBadge(Widget, Character)

                            if PlayerMapMarker.bUseSnapLines then
                                PlayerMapMarker.UpdateSnapLine(KeyStr, CanvasPos, bOnScreen, fromX, fromY, bIsAI)
                            else
                                PlayerMapMarker.RemoveSnapLine(KeyStr)
                            end

                            if PlayerMapMarker.bUseSkeleton then
                                PlayerMapMarker.UpdateSkeletonLines(KeyStr, Character, PC, true, PlayerMapMarker.GetTeamColor(TeamID, bIsAI), bOnScreen, Loc)
                            else
                                PlayerMapMarker.RemoveSkeletonLines(KeyStr)
                            end
                        else
                            local Container = Widget.Container or Widget
                            pcall(function() Container:SetWidgetVisibility(UEnums.ESlateVisibility.Collapsed) end)
                            PlayerMapMarker.UpdateESPHealth(Widget, 0)
                            PlayerMapMarker.HideAKIFFootPanel(Widget)
                            PlayerMapMarker.HideAKIFNamePanel(Widget)
                            PlayerMapMarker.RemoveSnapLine(KeyStr)
                            PlayerMapMarker.RemoveSkeletonLines(KeyStr)
                        end
                    end
                else
                    ESPData.Character = Character
                    ESPData.Name = Text
                    ESPData.LastDistStr = DistStr
                    if bIsAlive then
                        -- Xóa chữ "if TeamID ~= ESPData.TeamID" để nó quét màu Team liên tục, ăn công tắc lập tức
                        ESPData.TeamID = TeamID
                        ESPData.IsBot = bIsAI
                        ESPData.Widget._AKIFIsBot = bIsAI
                        ESPData.Widget._AKIFNameShiftY = labelShift
                        ESPData.Widget._AKIFNameScale = nameScale
                        PlayerMapMarker.ApplyTeamColor(ESPData.Widget, TeamID, bIsAI)
                        PlayerMapMarker.UpdateESPText(ESPData.Widget, "")
                        PlayerMapMarker.UpdateESPPositionWithPC(ESPData.Widget, drawLoc, PC, CanvasPos)
                        PlayerMapMarker.UpdateAKIFNamePanel(ESPData.Widget, Text, CanvasPos, bOnScreen)
                        PlayerMapMarker.UpdateAKIFFootPanel(ESPData.Widget, Character, PC, DistStr, false, footCanvasPos, footOnScreen)
                        local HP = Character.Health or 0
                        local MaxHP = Character.MaxHealth or 120
                        local pct = 0
                        if HP > 0 and MaxHP > 0 then
                            pct = HP / MaxHP
                            if pct > 1 then pct = 1 end
                            if pct < 0 then pct = 0 end
                        end
                        PlayerMapMarker.UpdateESPHealth(ESPData.Widget, pct)
                        PlayerMapMarker.AddWeaponIconToESP(ESPData.Widget, Character)
                        PlayerMapMarker.UpdateAKIFWeaponBadge(ESPData.Widget, Character)

                        if PlayerMapMarker.bUseSnapLines then
                            PlayerMapMarker.UpdateSnapLine(KeyStr, CanvasPos, bOnScreen, fromX, fromY, bIsAI)
                        else
                            PlayerMapMarker.RemoveSnapLine(KeyStr)
                        end

                        if PlayerMapMarker.bUseSkeleton then
                            PlayerMapMarker.UpdateSkeletonLines(KeyStr, Character, PC, true, PlayerMapMarker.GetTeamColor(TeamID, bIsAI), bOnScreen, Loc)
                        else
                            PlayerMapMarker.RemoveSkeletonLines(KeyStr)
                        end
                    else
                        local Container = ESPData.Widget.Container or ESPData.Widget
                        pcall(function() Container:SetWidgetVisibility(UEnums.ESlateVisibility.Collapsed) end)
                        PlayerMapMarker.UpdateESPHealth(ESPData.Widget, 0)
                        PlayerMapMarker.HideAKIFFootPanel(ESPData.Widget)
                        PlayerMapMarker.HideAKIFNamePanel(ESPData.Widget)
                        PlayerMapMarker.RemoveSnapLine(KeyStr)
                        PlayerMapMarker.RemoveSkeletonLines(KeyStr)
                    end
                end
            end
        end
    end

    for KeyStr, Data in pairs(PlayerMapMarker.ESPWidgets) do
        if not SeenKeys[KeyStr] then
            PlayerMapMarker.RemoveESPWidget(Data.Widget, KeyStr)
            PlayerMapMarker.ESPWidgets[KeyStr] = nil
        end
    end
    PlayerMapMarker.UpdateAKIFAimWarning(PC, AKIFPossibleAim)
end

function PlayerMapMarker.UpdateESPLight()
    if _G.AKIFV2PresentationSafe~=true then return end
    if RedBoxOverlay and RedBoxOverlay.bActive then RedBoxOverlay.UpdatePosition() end
    if not PlayerMapMarker.bUseScreenESP then return end
    
    -- Đồng bộ Config Dây và Xương
    PlayerMapMarker.bUseSnapLines = _G.LexusConfig.Esp9_Line
    PlayerMapMarker.bUseSkeleton = _G.LexusConfig.Esp9_Skeleton
    if not PlayerMapMarker.ESPCanvas or not Game:IsValid(PlayerMapMarker.ESPCanvas) then return end
    local PC = PlayerMapMarker.GetMyPlayerController()
    if not IsValid(PC) then return end

    PlayerMapMarker.UpdateCanvasTransform(PC)

    local fromX, fromY = 0, 0
    if PlayerMapMarker.bUseSnapLines then fromX, fromY = PlayerMapMarker.GetSnapLineStartPos(PC) end

    for KeyStr, ESPData in pairs(PlayerMapMarker.ESPWidgets) do
        local Widget = ESPData.Widget
        local Character = ESPData.Character
        local Container = Widget and (Widget.Container or Widget)
        local bWidgetValid = false
        pcall(function() bWidgetValid = Container and slua.isValid(Container) end)

        if Widget and bWidgetValid and Character and IsValid(Character) then
            local bIsAlive = PlayerMapMarker.IsAlive(Character)
            if not bIsAlive then
                pcall(function() Container:SetWidgetVisibility(UEnums.ESlateVisibility.Collapsed) end)
                PlayerMapMarker.HideAKIFFootPanel(Widget)
                PlayerMapMarker.HideAKIFNamePanel(Widget)
                PlayerMapMarker.RemoveSnapLine(KeyStr)
                PlayerMapMarker.RemoveSkeletonLines(KeyStr)
            else
                -- [FIX VIP] Xóa vệt đen trên vòng lặp Light
                local bShowAnyUI = _G.LexusConfig.Esp9_HP or _G.LexusConfig.Esp9_Team or _G.LexusConfig.Esp9_Weapon
                if bShowAnyUI then
                    pcall(function() Container:SetWidgetVisibility(UEnums.ESlateVisibility.SelfHitTestInvisible) end)
                else
                    pcall(function() Container:SetWidgetVisibility(UEnums.ESlateVisibility.Collapsed) end)
                end
                pcall(function() Container:SetRenderOpacity(1.0) end)

                local Loc = PlayerMapMarker.GetESPLocation(Character)
                if Loc then
                    local headWorld,footWorld=PlayerMapMarker.GetAKIFWorldAnchors(Widget,Character,false)
                    local drawLoc=headWorld or Loc
                    local bOnScreen, CanvasPos = PlayerMapMarker.ProjectWorldToCanvasLocal(PC, drawLoc)
                    local footOnScreen,footCanvasPos=false,nil
                    if footWorld then footOnScreen,footCanvasPos=PlayerMapMarker.ProjectWorldToCanvasLocal(PC,footWorld) end
                    PlayerMapMarker.UpdateESPPositionWithPC(Widget, drawLoc, PC, CanvasPos)
                    PlayerMapMarker.UpdateAKIFNamePanel(Widget, (_G.LexusConfig.Esp9_Name and ESPData.Name) or "", CanvasPos, bOnScreen)
                    PlayerMapMarker.UpdateAKIFFootPanel(Widget, Character, PC, ESPData.LastDistStr or "", true, footCanvasPos, footOnScreen)
                    if PlayerMapMarker.bUseSnapLines then PlayerMapMarker.UpdateSnapLine(KeyStr, CanvasPos, bOnScreen, fromX, fromY, ESPData.IsBot)
                    else PlayerMapMarker.RemoveSnapLine(KeyStr) end

                    if PlayerMapMarker.bUseSkeleton then
                        PlayerMapMarker.UpdateSkeletonLines(KeyStr, Character, PC, true, PlayerMapMarker.GetTeamColor(ESPData.TeamID, ESPData.IsBot), bOnScreen, Loc)
                    else
                        PlayerMapMarker.RemoveSkeletonLines(KeyStr)
                    end
                else 
                    PlayerMapMarker.RemoveSnapLine(KeyStr)
                    PlayerMapMarker.RemoveSkeletonLines(KeyStr)
                end
            end
        else
            -- Dead or invalid actors must not leave text widgets visible until
            -- the slower full scan runs; remove them on the existing light tick.
            if Widget then PlayerMapMarker.RemoveESPWidget(Widget,KeyStr) end
            PlayerMapMarker.ESPWidgets[KeyStr]=nil
            PlayerMapMarker.RemoveSnapLine(KeyStr)
            PlayerMapMarker.RemoveSkeletonLines(KeyStr)
        end
    end
    -- Draw thrown-explosive warning positions in the SAME camera/canvas pass
    -- as the player labels. Projectile discovery remains throttled to 0.4s.
    if _G.AKIFBombWarningsTick then
        local ok, err = pcall(_G.AKIFBombWarningsTick)
        if ok then
            _G.AKIFBombLastVisualTick = os.clock()
        elseif _G.AKIFRecordDiagnostic then
            _G.AKIFRecordDiagnostic("Explosive warning display", err)
        end
    end
end

function PlayerMapMarker.UpdateESPDistances()
    if _G.AKIFV2PresentationSafe~=true then return end
    if not PlayerMapMarker.bUseScreenESP then return end
    local MyLoc = PlayerMapMarker.GetMyLocation()
    if not MyLoc then return end
    local PC = PlayerMapMarker.GetMyPlayerController()
    if not IsValid(PC) then return end
    -- Do not alter the active canvas transform in the slower text-refresh
    -- callback; the visual pass projects and positions the footer each tick.

    for KeyStr, ESPData in pairs(PlayerMapMarker.ESPWidgets) do
        local Character = ESPData.Character
        local Widget = ESPData.Widget
        local Container = Widget and (Widget.Container or Widget)
        local bWidgetValid = false
        pcall(function() bWidgetValid = Container and slua.isValid(Container) end)
        if Character and IsValid(Character) and Widget and bWidgetValid and PlayerMapMarker.IsAlive(Character) then
            local Loc = PlayerMapMarker.GetESPLocation(Character)
            if Loc then
                local Dist = PlayerMapMarker.CalcDistance(MyLoc, Loc)
                ESPData.LastDistance = Dist

                if PlayerMapMarker.bShowDistance then
                    local DistStr = ""
                    local Meters = 0
                    if Dist then
                        Meters = Dist / 100
                        if Meters < 1000 then DistStr = string.format("%dm", math.floor(Meters))
                        else DistStr = string.format("%.1fkm", Meters / 1000) end
                    end

                    ESPData.LastDistStr = DistStr
                    -- Never write the old game-widget name back during distance
                    -- refresh: it created the duplicate, left-shifted labels.
                    PlayerMapMarker.UpdateESPText(Widget, "")
                    PlayerMapMarker.UpdateAKIFFootPanel(Widget, Character, PC, DistStr, "textOnly")
                end
            end
        elseif Widget then
            PlayerMapMarker.HideAKIFFootPanel(Widget)
            PlayerMapMarker.HideAKIFNamePanel(Widget)
        end
    end
end

function PlayerMapMarker.ScanAndUpdate()
    if _G.AKIFV2PresentationSafe~=true then return 0 end
    local AllChars = PlayerMapMarker.GetAllCharacters()
    if not AllChars then RedBoxOverlay.SetCounts(0, 0) return 0 end

    local MyKey = PlayerMapMarker.GetMyPlayerKey()
    local MyLoc = PlayerMapMarker.GetMyLocation()

    local MyChar = nil
    pcall(function()
        local GDP = PlayerMapMarker.GetGameplayData()
        if GDP and GDP.GetLocalCharacter then MyChar = GDP.GetLocalCharacter()
        else local PC = PlayerMapMarker.GetMyPlayerController() if PC and PC.GetPawn then MyChar = PC:GetPawn() end end
    end)
    local MyTeamID = PlayerMapMarker.GetTeamID(MyChar)

    local realPlayers = 0
    local botPlayers = 0

    for PlayerKey, Character in pairs(AllChars) do
        if IsValid(Character) then
            local bIsMe = PlayerMapMarker.IsMe(Character, PlayerKey, MyKey)
            local bIsAI = PlayerMapMarker.IsAI(Character)
            local bIsAlive = PlayerMapMarker.IsAlive(Character)

            if bIsAlive and not bIsMe then
                local bIsMyTeam = false
                if MyTeamID ~= nil then
                    local targetTeamID = PlayerMapMarker.GetTeamID(Character)
                    if targetTeamID == MyTeamID then bIsMyTeam = true end
                end
                
                if not bIsMyTeam then
                    if bIsAI then botPlayers = botPlayers + 1
                    else realPlayers = realPlayers + 1 end
                end
            end
        end
    end

    -- [THÊM MỚI] Bật Tắt Bảng Đếm Người
    if _G.LexusConfig.Esp9_Count then
        if RedBoxOverlay.bActive then RedBoxOverlay.SetCounts(realPlayers, botPlayers)
        else RedBoxOverlay.Start() end
    else
        if RedBoxOverlay.bActive then RedBoxOverlay.Stop() end
    end

    if PlayerMapMarker.bUseScreenESP then
        PlayerMapMarker.UpdateESP(AllChars, MyLoc)
        return 0
    end
    return 0
end

function PlayerMapMarker.AttachTimers()
    pcall(function()
        local generation = PlayerMapMarker._TimerGeneration or 0
        local pc = PlayerMapMarker.GetMyPlayerController()
        if not slua.isValid(pc) or not pc.AddGameTimer then
            local now = os.time()
            if PlayerMapMarker._AttachPending then if PlayerMapMarker._AttachPendingTime and (now - PlayerMapMarker._AttachPendingTime) < 2 then return end end
            PlayerMapMarker._AttachPending = true ; PlayerMapMarker._AttachPendingTime = now
            pcall(function() require("timer").SetGameTimer(1.0, false, function()
                if generation ~= (PlayerMapMarker._TimerGeneration or 0) then return end
                PlayerMapMarker._AttachPending = nil ; PlayerMapMarker._AttachPendingTime = nil
                PlayerMapMarker.AttachTimers()
            end) end)
            return
        end

        PlayerMapMarker._AttachPending = nil ; PlayerMapMarker._AttachPendingTime = nil
        local now = os.time()
        local lastPC = PlayerMapMarker._ActiveTimerPC
        local lastTick = PlayerMapMarker._ActiveTimerTick
        if lastPC and slua.isValid(lastPC) and lastPC == pc then if lastTick and (now - lastTick) < 5 then return end end

        PlayerMapMarker._ActiveTimerPC = pc ; PlayerMapMarker._ActiveTimerTick = now
        PlayerMapMarker._LightAdaptiveTarget = 90
        PlayerMapMarker._LightAdaptiveCredit = 0
        PlayerMapMarker._LightWorkEMA = nil
        local function IsCurrentMatchTimer()
            return generation == (PlayerMapMarker._TimerGeneration or 0) and PlayerMapMarker._ActiveTimerPC == pc
        end
        pcall(function() pc:AddGameTimer(PlayerMapMarker.nUpdateInterval or 0.5, true, function()
            if not IsCurrentMatchTimer() then return end
            PlayerMapMarker._ActiveTimerTick = os.time()
            if PlayerMapMarker.bActive then pcall(PlayerMapMarker.ScanAndUpdate) end
        end) end)
        pcall(function() pc:AddGameTimer(PlayerMapMarker._LightUpdateInterval or 0.02, true, function()
            if not IsCurrentMatchTimer() then return end
            PlayerMapMarker._ActiveTimerTick = os.time()
            if PlayerMapMarker.bActive then
                -- The single existing visual timer runs at <=90 Hz. Under sustained
                -- high rendering cost, use a fractional-credit gate for 75/60 Hz.
                local target = PlayerMapMarker._LightAdaptiveTarget or 90
                local credit = (PlayerMapMarker._LightAdaptiveCredit or 0) + (target / 90)
                if credit >= 1 then
                    PlayerMapMarker._LightAdaptiveCredit = math.min(1, credit - 1)
                    local before = (os and os.clock and os.clock()) or 0
                    local ok = pcall(PlayerMapMarker.UpdateESPLight)
                    local after = (os and os.clock and os.clock()) or before
                    if ok and after > before then
                        local cost = math.min(0.1, after - before)
                        local ema = PlayerMapMarker._LightWorkEMA
                        ema = ema and (ema * 0.94 + cost * 0.06) or cost
                        PlayerMapMarker._LightWorkEMA = ema
                        PlayerMapMarker._LightAdaptiveTarget = (ema >= 0.008) and 60 or ((ema >= 0.005) and 75 or 90)
                    end
                else
                    PlayerMapMarker._LightAdaptiveCredit = credit
                end
            end
        end) end)
        pcall(function() pc:AddGameTimer(PlayerMapMarker._DistanceUpdateInterval or 0.1, true, function()
            if not IsCurrentMatchTimer() then return end
            PlayerMapMarker._ActiveTimerTick = os.time()
            if PlayerMapMarker.bActive and PlayerMapMarker.bUseScreenESP and PlayerMapMarker.bShowDistance then
                pcall(PlayerMapMarker.UpdateESPDistances)
            end
        end) end)
        pcall(function() require("timer").SetGameTimer(5.0, false, function()
            if IsCurrentMatchTimer() then PlayerMapMarker.AttachTimers() end
        end) end)
    end)
end

function PlayerMapMarker.Start()
    if PlayerMapMarker.bActive then return end
    PlayerMapMarker.bActive = true
    PlayerMapMarker._FrameCount = 0
    -- An incomplete landing/HUD must not prevent the retry timers attaching.
    local ok,err=pcall(PlayerMapMarker.ScanAndUpdate)
    if not ok and _G.AKIFRecordDiagnostic then _G.AKIFRecordDiagnostic("ESP initial scan",err) end
    PlayerMapMarker.AttachTimers()
end

function PlayerMapMarker.Stop()
    PlayerMapMarker.bActive = false
    PlayerMapMarker._FrameCount = 0
    -- Old controller-bound timer closures must never re-enter this overlay.
    PlayerMapMarker._TimerGeneration=(PlayerMapMarker._TimerGeneration or 0)+1
    PlayerMapMarker._ActiveTimerPC=nil
    PlayerMapMarker._ActiveTimerTick=nil
    PlayerMapMarker.ClearAllESP()
end

_G.PlayerMapMarker = PlayerMapMarker

_G.ApplyWeaponGlow = function(PlayerCharacter)
    pcall(function()
        local WeaponManager = PlayerCharacter:GetWeaponManager()
        if not slua.isValid(WeaponManager) then return end
        local isGlowEnabled = _G.LexusConfig.WeaponGlow
        local LC = getCachedLinearColor()
        local glowIntensity = 80.0
        local thickness = _G.LexusState.CustomTextData and _G.LexusState.CustomTextData.WeaponGlowThickness or 3
        local colorMode = _G.LexusState.CustomTextData and _G.LexusState.CustomTextData.WeaponGlowColor or 5
        local r, g, b = 1.0, 1.0, 0.0
        if colorMode == 1 then r, g, b = 1.0, 0.0, 0.0
        elseif colorMode == 2 then r, g, b = 0.0, 1.0, 0.0
        elseif colorMode == 3 then r, g, b = 0.0, 0.0, 1.0
        elseif colorMode == 4 then r, g, b = 1.0, 1.0, 0.0
        elseif colorMode == 5 then
            local time = os.clock() * 2.0
            r = (math.sin(time) + 1) / 2
            g = (math.sin(time + 2) + 1) / 2
            b = (math.sin(time + 4) + 1) / 2
        end
        local finalColor = LC and LC(r * glowIntensity, g * glowIntensity, b * glowIntensity, 1.0) or { R = r * 255 * glowIntensity, G = g * 255 * glowIntensity, B = b * 255 * glowIntensity, A = 255 }
        for slot = 1, 3 do
            local Weapon = WeaponManager:GetInventoryWeaponByPropSlot(slot)
            if slua.isValid(Weapon) then
                local ok, meshComponent = pcall(function() return import("/Script/Engine.MeshComponent") end)
                if ok then
                    local ok2, components = pcall(function() return Weapon:GetComponentsByClass(meshComponent) end)
                    if ok2 and components then
                        local count = type(components.Num) == "function" and components:Num() or #components
                        for i = 1, count do
                            local comp = type(components.Get) == "function" and components:Get(i-1) or components[i]
                            if slua.isValid(comp) then
                                if isGlowEnabled then
                                    pcall(function()
                                        comp.UseScopeDistanceCulling = false
                                        comp.PrimitiveShadingStrategy = 1
                                        comp.ShadingRate = 6
                                        if comp.SetDrawIdeaOutline then
                                            comp:SetDrawIdeaOutline(true)
                                            if comp.OverrideIdeaOutlineColor then comp:OverrideIdeaOutlineColor(true, finalColor) end
                                            if comp.OverrideIdeaOutlineThickness then comp:OverrideIdeaOutlineThickness(true, thickness) end
                                        end
                                    end)
                                else
                                    pcall(function()
                                        if comp.SetDrawIdeaOutline then comp:SetDrawIdeaOutline(false) end
                                    end)
                                end
                            end
                        end
                    end
                end
            end
        end
    end)
end

local __AKIFNativeESPLastWarning = 0
local function InitializeNativeESP()
    if _G.LexusState.NativeESPReady then return true end
    local applied = false
    local ok, err = pcall(function()
        local GamePlayTools2 = require("GameLua.Mod.BaseMod.Common.GamePlayTools")
        local currentMarkCfg = GamePlayTools2.GetCurrentConfig("ScreenMarkConfig")
        local function ApplyCfg(cfg)
            if not cfg then return end
            applied = true
            if cfg[1006] then
                cfg[1006].bBindBlocked = true
                cfg[1006].bBindOutScreen = true
                cfg[1006].MaxWidgetNum = 99
                cfg[1006].MaxShowDistance = 6000000
                cfg[1006].bScaleByDistance = false
                cfg[1006].BindSocketName = "root"
                cfg[1006].bUseLuaWorldSocketName = true
                cfg[1006].WorldPositionOffset = FVector(0, 0, -30)
            end
            cfg[8888] = {
                UIPathName = "/Game/Mod/EvoBase/BluePrints/UIBP/QuickSign/QuickSign_TipHitEnemy_UIBP_New.QuickSign_TipHitEnemy_UIBP_New_C",
                MaxWidgetNum = 99, MaxShowDistance = 6000000, bBindOutScreen = true, bBindBlocked = true,
                bIsBindingActor = true, BindSocketName = "head", bUseLuaWorldSocketName = true,
                WorldPositionOffset = FVector(0, 0, 30), bNeedPreLoad = true, Priority = 2
            }
            cfg[9999] = {
                UIPathName = "/Game/Mod/EvoBase/BluePrints/UIBP/QuickSign/QuickSign_TipHitEnemy_UIBP_New.QuickSign_TipHitEnemy_UIBP_New_C",
                MaxWidgetNum = 99, MaxShowDistance = 6000000, bBindOutScreen = true, bBindBlocked = true,
                bIsBindingActor = true, BindSocketName = "head", bUseLuaWorldSocketName = true,
                WorldPositionOffset = FVector(0, 0, 50), bNeedPreLoad = true, Priority = 2
            }
        end
        ApplyCfg(currentMarkCfg)
        for k, cfg in pairs(package.loaded) do
            if type(k) == "string" and string.find(k, "ScreenMarkConfig") and type(cfg) == "table" then
                ApplyCfg(cfg)
            end
        end
    end)
    if not ok or not applied then
        local now = os.time()
        if now - __AKIFNativeESPLastWarning >= 10 then
            __AKIFNativeESPLastWarning = now
            print("[AKIF MatchFix] NativeESP not ready; will retry: " .. tostring(err or "ScreenMarkConfig unavailable"))
        end
        return false
    end
    _G.LexusState.NativeESPReady = true
    Notify("Native ESP Initialized")
    return true
end

local Cached_MyHUD = nil
local myToken = 0
local __AKIFCameraFOV={pawn=nil,original=nil,applied=false}

local function MainLoop()
    pcall(function()
        local GD = getCachedGameplayData()
        if not GD then return end
        local pc = GD.GetPlayerController and GD.GetPlayerController()
        local localPlayer = nil
        if Valid(pc) then localPlayer = pc:GetPlayerCharacterSafety() end
        if not Valid(localPlayer) then
            for eKey, markData in pairs(_G.LexusState.EnemyMarks) do
            end
            return
        end

        if not Valid(Cached_MyHUD) then
            pcall(function()
                local GD2 = getCachedGameplayData()
                if GD2 then
                    local MyHUD = GD2.GetMyHUD and GD2.GetMyHUD()
                    if Valid(MyHUD) then Cached_MyHUD = MyHUD end
                end
            end)
        end

        if not _G.LexusState.NativeESPReady then InitializeNativeESP() end
        InitFakeHWID()

        -- Only override the gameplay camera when iPad View is ON.
        pcall(function()
            if __AKIFCameraFOV.pawn~=localPlayer then
                __AKIFCameraFOV={pawn=localPlayer,original=nil,applied=false}
            end
            local cam=localPlayer.ThirdPersonCameraComponent
            if Valid(cam) then
                if _G.LexusConfig.IpadView and _G.LexusState.CustomTextData then
                    if not __AKIFCameraFOV.applied then
                        __AKIFCameraFOV.original=cam.FieldOfView
                        __AKIFCameraFOV.applied=true
                    end
                    local wanted=_G.LexusState.CustomTextData.IpadViewFOV or 120
                    if cam.FieldOfView~=wanted then cam.FieldOfView=wanted end
                elseif __AKIFCameraFOV.applied then
                    if __AKIFCameraFOV.original then cam.FieldOfView=__AKIFCameraFOV.original end
                    __AKIFCameraFOV.original=nil
                    __AKIFCameraFOV.applied=false
                end
            end
        end)

        -- NO RECOIL
        if _G.LexusConfig.NoRecoilEnabled and _G.ApplyNoRecoil then
            pcall(function() _G.ApplyNoRecoil() end)
        end

        -- AUTO HEAD / AIMBOT
        if _G.LexusConfig.AutoHead and _G.ApplyAutoHead then
            pcall(function() _G.ApplyAutoHead() end)
        end
        -- WEAPON AIMBOT
        if _G.LexusConfig.WeaponAimbot and _G.ApplyWeaponAimbot then
            pcall(function() _G.ApplyWeaponAimbot() end)
        end

        -- KILL COUNTER (independent of ModSkin)
        if not _G.KillInfoCounterHacked and _G.ForceEnableKillCounterUI then
            pcall(function() _G.ForceEnableKillCounterUI() end)
        end

        -- DEAD BOX SKIN
        if _G.DeadBox_TemperRequest then
            pcall(function() _G.DeadBox_TemperRequest(PC) end)
        end

        -- MOD SKIN LOGIC
        if _G.LexusConfig.ModSkin then
            if not _G.TDSkinLoopStarted then
                if _G.InitializeSkinModSystem then _G.InitializeSkinModSystem() end
                if _G.ForceRefreshSkinMaps then _G.ForceRefreshSkinMaps() end
                _G.TDSkinLoopStarted = true
            end
            
            _G.LexusState.SkinWasApplied = true
            local curTime = os.clock()
            
            if not _G.LastSkinUpdateTime or (curTime - _G.LastSkinUpdateTime) > 1.5 then
                _G.LastSkinUpdateTime = curTime
                
                pcall(function()
                    local isAlive = type(localPlayer.IsAlive) == "function" and localPlayer:IsAlive() or true
                    if isAlive then
                        if _G.ReadLiveConfig then _G.ReadLiveConfig() end
                        if not _G.KillInfoCounterHacked and _G.ForceEnableKillCounterUI then _G.ForceEnableKillCounterUI() end
                        if _G.equip_character_avatar then _G.equip_character_avatar(localPlayer) end
                        if _G.ApplyWeaponSkins then _G.ApplyWeaponSkins(localPlayer) end
                        if _G.ApplyVehicleSkins then _G.ApplyVehicleSkins(localPlayer) end
                        if _G.HandlePetLogic then _G.HandlePetLogic(localPlayer) end
                    end
                end)
            end
        else
            if _G.LexusState.SkinWasApplied then
                _G.OutfitMap = {}
                _G.WeaponSkinMap = {}
                _G.VehicleSkinMap = {}
                
                pcall(function()
                    local WeaponManager = localPlayer:GetWeaponManager()
                    if Valid(WeaponManager) then
                        for slot = 1, 3 do
                            local Weapon = WeaponManager:GetInventoryWeaponByPropSlot(slot)
                            if Valid(Weapon) and Valid(Weapon.synData) then
                                local WeaponID = Weapon:GetWeaponID()
                                local SkinData = Weapon.synData:Get(7)
                                if SkinData and SkinData.defineID then
                                    SkinData.defineID.TypeSpecificID = WeaponID
                                    Weapon.synData:Set(7, SkinData)
                                    if Weapon.SetWeaponAvatarID then pcall(function() Weapon:SetWeaponAvatarID(WeaponID) end) end
                                    if Weapon.DelayHandleAvatarMeshChanged then pcall(function() Weapon:DelayHandleAvatarMeshChanged() end) end
                                end
                            end
                        end
                    end
                    
                    local Vehicle = localPlayer:GetCurrentVehicle()
                    if Valid(Vehicle) then
                        local VehicleAvatar = Vehicle.VehicleAvatar or Vehicle.VehicleAvatarComponent_BP or Vehicle:GetAvatarComponent()
                        if Valid(VehicleAvatar) and type(VehicleAvatar.GetDefaultAvatarID) == "function" then
                            local defId = VehicleAvatar:GetDefaultAvatarID()
                            if VehicleAvatar.ChangeItemAvatar then VehicleAvatar:ChangeItemAvatar(defId, true) end
                        end
                    end
                    
                    if localPlayer.AvatarComponent2 and type(localPlayer.AvatarComponent2.OnRep_BodySlotStateChanged) == "function" then
                        localPlayer.AvatarComponent2:OnRep_BodySlotStateChanged()
                    end
                end)
                
                _G.LexusState.SkinWasApplied = false
            end
            _G.TDSkinLoopStarted = false
        end

        -- Do not alter internal game replication/network component flags.

        pcall(function()
            local autoComp = localPlayer.AutoAimComp
            if Valid(autoComp) then
                if not _G.LexusState.OrigAutoAimCompCached then
                    _G.LexusState.OrigAutoAimCompCached = {
                        bOnlyHitHead = autoComp.bOnlyHitHead,
                        HeadBoneName = autoComp.HeadBoneName,
                        Bones = autoComp.Bones,
                        ChestBoneName = autoComp.ChestBoneName,
                        PelvisBoneName = autoComp.PelvisBoneName,
                    }
                end
                if _G.LexusConfig.AutoHead then
                    autoComp.bOnlyHitHead = true
                    autoComp.HeadBoneName = "Head"
                    pcall(function() autoComp.Bones = {"Head"} end)
                    autoComp.ChestBoneName = "Head"
                    autoComp.PelvisBoneName = "Head"
                else
                    local orig = _G.LexusState.OrigAutoAimCompCached
                    autoComp.bOnlyHitHead = orig.bOnlyHitHead
                    autoComp.HeadBoneName = orig.HeadBoneName
                    pcall(function() autoComp.Bones = orig.Bones or {"Spine_01", "Pelvis", "Head"} end)
                    autoComp.ChestBoneName = orig.ChestBoneName
                    autoComp.PelvisBoneName = orig.PelvisBoneName
                end
            end
        end)

        if _G.LexusConfig.EspLoai9 then
            if _G.PlayerMapMarker and not _G.PlayerMapMarker.bActive then
                _G.PlayerMapMarker.Start()
            end
        else
            if _G.PlayerMapMarker and _G.PlayerMapMarker.bActive then
                _G.PlayerMapMarker.Stop()
            end
        end

        local allCharacters = {}
        pcall(function()
            if GD.GetAllPlayerCharacters then
                allCharacters = GD.GetAllPlayerCharacters()
            elseif GD.GameCharacters then
                for _, char in pairs(GD.GameCharacters) do table.insert(allCharacters, char) end
            end
        end)

        local currentValidKeys = {}
        for _, enemy in pairs(allCharacters) do
            if Valid(enemy) and enemy ~= localPlayer and enemy.TeamID ~= localPlayer.TeamID then
                local bIsReallyDead = false
                pcall(function()
                    if type(enemy.IsDead) == "function" then bIsReallyDead = enemy:IsDead()
                    elseif enemy.bIsDead ~= nil then bIsReallyDead = enemy.bIsDead end
                    if enemy.HealthStatus ~= nil and enemy.HealthStatus == 2 then bIsReallyDead = true end
                end)
                if not bIsReallyDead then
                    local eKey = GetSafeEnemyKey(enemy)
                    currentValidKeys[eKey] = true
                end
            end
        end

        for eKey, markData in pairs(_G.LexusState.EnemyMarks) do
            if not currentValidKeys[eKey] then
                if markData.MIDs then markData.MIDs = nil end
                if markData.MIDs_V3 then markData.MIDs_V3 = nil end
                _G.LexusState.EnemyMarks[eKey] = nil
            end
        end

        local aiCount = 0
        local realCount = 0

        for _, enemy in pairs(allCharacters) do
            if Valid(enemy) and enemy ~= localPlayer and enemy.TeamID ~= localPlayer.TeamID then
                local bIsReallyDead = false
                pcall(function()
                    if type(enemy.IsDead) == "function" then bIsReallyDead = enemy:IsDead()
                    elseif enemy.bIsDead ~= nil then bIsReallyDead = enemy.bIsDead end
                    if enemy.HealthStatus ~= nil and enemy.HealthStatus == 2 then bIsReallyDead = true end
                end)

                local eKey = GetSafeEnemyKey(enemy)
                _G.LexusState.EnemyMarks[eKey] = _G.LexusState.EnemyMarks[eKey] or { enemy = enemy }
                local markData = _G.LexusState.EnemyMarks[eKey]
                markData.enemy = enemy

                if not bIsReallyDead then
                    if markData.lastEnemyActor ~= enemy then
                        markData.lastEnemyActor = enemy
                        markData.CachedMeshes=nil
                        markData.CachedMeshTime=nil
                        markData.LastColorNewHash=nil
                        markData.ColorNewApplied=false
                        markData.OutlineState=nil
                    end

                    local eMesh = nil
                    pcall(function() eMesh = enemy.Mesh or (type(enemy.getAvatarComponent2) == "function" and enemy:getAvatarComponent2() or nil) end)
                    local aLoc = nil
                    pcall(function() if type(enemy.K2_GetActorLocation) == "function" then aLoc = enemy:K2_GetActorLocation() end end)

                    local isBotResult = CheckIsAI(enemy, markData)

                    if _G.LexusConfig.ColorBodyNew then ApplyColorBodyNew(enemy, markData)
                    else UndoColorBodyNew(enemy, markData) end

                    local distM = 0
                    pcall(function() distM = localPlayer:GetDistanceTo(enemy) / 100 end)

                    local currentHp, maxHp = 100, 100
                    pcall(function()
                        if enemy.Health then currentHp = enemy.Health elseif type(enemy.GetHealth) == "function" then currentHp = enemy:GetHealth() end
                        if enemy.HealthMax then maxHp = enemy.HealthMax elseif type(enemy.GetHealthMax) == "function" then maxHp = enemy:GetHealthMax() end
                    end)
                    if maxHp <= 0 then maxHp = 100 end
                    local hpRatio = currentHp / maxHp

                    if _G.LexusConfig.EspAntenna then
                        pcall(function()
                            if Valid(Cached_MyHUD) and distM <= 400 then
                                for i = 1, 8 do
                                    local zOffset = 105 + (i * 1000)
                                    Cached_MyHUD:AddDebugText("|", enemy, 0.06, {X=0, Y=0, Z=zOffset}, {X=0, Y=0, Z=zOffset}, C_GREEN, true, false, true, nil, 1.2, true)
                                end
                                Cached_MyHUD:AddDebugText("I", enemy, 0.06, {X=0, Y=0, Z=9060}, {X=0, Y=0, Z=9060}, C_GREEN, true, false, true, nil, 1.5, true)
                            end
                        end)
                    end

                    if _G.LexusConfig.EspLoai6 then
                        pcall(function()
                            local curTime = os.clock()
                            if markData.LastEsp6Time == nil or (curTime - markData.LastEsp6Time) >= 0.05 then
                                markData.LastEsp6Time = curTime
                                if Valid(Cached_MyHUD) and Valid(eMesh) and aLoc and distM <= 250 then
                                    if type(eMesh.GetSocketLocation) == "function" then
                                        for _, bName in ipairs(GLOBAL_BONE_LIST) do
                                            if distM > 50 and (bName ~= "head" and bName ~= "pelvis" and bName ~= "neck_01") then
                                            else
                                                local wLoc = eMesh:GetSocketLocation(bName)
                                                if wLoc then
                                                    local offset = {X = wLoc.X - aLoc.X, Y = wLoc.Y - aLoc.Y, Z = wLoc.Z - aLoc.Z}
                                                    local mark = "â–ª"
                                                    local fixedSize = 0.25
                                                    local color = C_CYAN
                                                    if bName == "head" then mark = "â—"; fixedSize = 0.45; color = C_RED
                                                    elseif bName == "pelvis" or bName == "neck_01" then mark = "â–ª"; fixedSize = 0.35; color = C_YELLOW end
                                                    Cached_MyHUD:AddDebugText(mark, enemy, 0.06, offset, offset, color, true, false, true, nil, fixedSize, true)
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                        end)
                    end

                    if _G.LexusConfig.EspLoai7 then
                        pcall(function()
                            if Valid(Cached_MyHUD) then
                                if distM <= 600 then if isBotResult then aiCount = aiCount + 1 else realCount = realCount + 1 end end
                                if distM <= 400 then
                                    local stateText = ""
                                    if _G.LexusConfig.Esp7_TuThe then
                                        local pose = enemy.PoseState or (type(enemy.GetPoseState) == "function" and enemy:GetPoseState())
                                        if pose == 0 or pose == "Stand" then stateText = "Stand"
                                        elseif pose == 1 or pose == "Crouch" then stateText = "Crouch"
                                        elseif pose == 2 or pose == "Prone" then stateText = "Prone"
                                        else stateText = "Stand" end
                                    end
                                    if _G.LexusConfig.Esp7_VuKhi then
                                        local curTime = os.clock()
                                        if markData.AK_LAST_WEP_TIME == nil or curTime > markData.AK_LAST_WEP_TIME + 1.5 then
                                            local eWeapon = enemy.CurrentWeapon or (type(enemy.GetCurrentWeapon) == "function" and enemy:GetCurrentWeapon())
                                            local weaponName = "Fists"
                                            if Valid(eWeapon) and type(eWeapon.GetWeaponName) == "function" then weaponName = eWeapon:GetWeaponName() end
                                            markData.AK_CACHED_WEP_NAME = tostring(weaponName)
                                            markData.AK_LAST_WEP_TIME = curTime
                                        end
                                        if stateText ~= "" then stateText = stateText .. " - " .. (markData.AK_CACHED_WEP_NAME or "Fists")
                                        else stateText = markData.AK_CACHED_WEP_NAME or "Fists" end
                                    end
                                    if stateText ~= "" then
                                        local textColor = isBotResult and C_CYAN or C_YELLOW
                                        local dynamicScale = math.max(0.5, 0.8 - (distM / 400))
                                        Cached_MyHUD:AddDebugText(stateText, enemy, 0.06, {X=0, Y=0, Z=100}, {X=0, Y=0, Z=100}, textColor, true, false, true, nil, dynamicScale, true)
                                    end
                                end
                            end
                        end)
                    end

                    if _G.LexusConfig.EspVipPro then
                        pcall(function()
                            if Valid(Cached_MyHUD) and distM <= 400 then
                                local dynamicScale = math.max(0.55, 0.95 - (distM / 400))
                                local hpColor = C_WHITE
                                local isKnock = (currentHp <= 0 and enemy.HealthStatus == 1)
                                if isKnock then hpColor = C_RED end
                                if _G.LexusConfig.Esp3ShowName then
                                    local enemyName = "Enemy"
                                    pcall(function() if enemy.PlayerName then enemyName = enemy.PlayerName elseif type(enemy.GetPlayerName) == "function" then enemyName = enemy:GetPlayerName() end end)
                                    if enemyName == "" then enemyName = "Enemy" end
                                    if isKnock then enemyName = "KNOCK: " .. enemyName end
                                    Cached_MyHUD:AddDebugText(enemyName, enemy, 0.06, {X=0, Y=0, Z=-370}, {X=0, Y=0, Z=-370}, C_WHITE, true, false, true, nil, dynamicScale * 1.1, true)
                                end
                                if _G.LexusConfig.Esp3ShowHP and not isKnock then
                                    local segments = 6
                                    local filled = math.floor(hpRatio * segments)
                                    local startZ = 20
                                    local spacing = 10.0 * dynamicScale
                                    for j = 1, segments do
                                        local color = (j <= filled) and hpColor or {R=30,G=30,B=30,A=180}
                                        Cached_MyHUD:AddDebugText("â–ˆ", enemy, 0.06, {X=0, Y=-115, Z=startZ + (j * spacing)}, {X=0, Y=-115, Z=startZ + (j * spacing)}, color, true, false, true, nil, dynamicScale * 1.2, true)
                                    end
                                    Cached_MyHUD:AddDebugText(string.format("%d%%", math.floor(hpRatio * 100)), enemy, 0.06, {X=0, Y=-60, Z=startZ - 12}, {X=0, Y=-60, Z=startZ - 12}, hpColor, true, false, true, nil, dynamicScale * 0.8, true)
                                elseif isKnock then
                                    Cached_MyHUD:AddDebugText("DOWN", enemy, 0.06, {X=0, Y=-115, Z=50}, {X=0, Y=-115, Z=50}, C_RED, true, false, true, nil, dynamicScale * 1.0, true)
                                end
                            end
                        end)
                    end

                    if _G.LexusConfig.EspDistance then
                        pcall(function()
                            if Valid(Cached_MyHUD) and distM <= 400 then
                                local dynamicScale = math.max(0.55, 0.95 - (distM / 400))
                                Cached_MyHUD:AddDebugText(string.format("[%dm]", math.floor(distM)), enemy, 0.06, {X=0, Y=115, Z=20}, {X=0, Y=115, Z=20}, C_BLUE_TEXT, true, false, true, nil, dynamicScale * 1.5, true)
                            end
                        end)
                    end

                    if _G.LexusConfig.EspOutline and not _G.LexusConfig.ColorBodyNew then
                        pcall(function()
                            local outColorChoice = _G.LexusState.CustomTextData and _G.LexusState.CustomTextData.OutlineColor or 4
                            local outlineHash = string.format("%d_%d", _G.LexusConfig.OutlineThickness or 10, outColorChoice)
                            local meshes = GetAllSkeletalMeshes(enemy, markData)
                            if markData.OutlineState ~= outlineHash then
                                local r, g, b = 255, 255, 0
                                if outColorChoice == 1 then r, g, b = 255, 0, 0
                                elseif outColorChoice == 2 then r, g, b = 0, 255, 0
                                elseif outColorChoice == 3 then r, g, b = 0, 0, 255
                                elseif outColorChoice == 5 then r, g, b = 255, 0, 255
                                elseif outColorChoice == 6 then r, g, b = 255, 255, 255 end
                                local glowIntensity = 80.0
                                local LC = getCachedLinearColor()
                                local glowDynamic = LC and LC((r/255) * glowIntensity, (g/255) * glowIntensity, (b/255) * glowIntensity, 1.0) or { R = r * glowIntensity, G = g * glowIntensity, B = b * glowIntensity, A = 255 }
                                for _, comp in ipairs(meshes) do
                                    if Valid(comp) then
                                        pcall(function()
                                            comp.UseScopeDistanceCulling = false
                                            comp.PrimitiveShadingStrategy = 1
                                            comp.ShadingRate = 6
                                        end)
                                        if comp.SetDrawIdeaOutline then
                                            comp:SetDrawIdeaOutline(true)
                                            if comp.OverrideIdeaOutlineColor then comp:OverrideIdeaOutlineColor(true, glowDynamic) end
                                            if comp.OverrideIdeaOutlineThickness then comp:OverrideIdeaOutlineThickness(true, _G.LexusConfig.OutlineThickness) end
                                        end
                                    end
                                end
                                markData.OutlineState = outlineHash
                            end
                        end)
                    else
                        pcall(function()
                            if markData.OutlineState ~= "OFF" and not _G.LexusConfig.ColorBodyNew then
                                local meshes = GetAllSkeletalMeshes(enemy, markData)
                                for _, comp in ipairs(meshes) do
                                    if Valid(comp) then
                                        pcall(function() comp.PrimitiveShadingStrategy = 0; comp.ShadingRate = 1 end)
                                        if comp.SetDrawIdeaOutline then comp:SetDrawIdeaOutline(false) end
                                    end
                                end
                                markData.OutlineState = "OFF"
                            end
                        end)
                    end

                else
                    if not markData.IsCleanedUp then
                        if markData.MIDs then markData.MIDs = nil end
                        if markData.MIDs_V3 then markData.MIDs_V3 = nil end
                        markData.IsCleanedUp = true
                    end
                end
            end
        end

        if _G.LexusConfig.WeaponGlow then
            if not _G.LastGlowTime or (os.clock() - _G.LastGlowTime) > 0.5 then
                _G.LastGlowTime = os.clock()
                if _G.ApplyWeaponGlow then _G.ApplyWeaponGlow(localPlayer) end
            end
        else
            if _G.LastGlowRemoveTime == nil or (os.clock() - _G.LastGlowRemoveTime) > 1.0 then
                _G.LastGlowRemoveTime = os.clock()
                if _G.ApplyWeaponGlow then _G.ApplyWeaponGlow(localPlayer) end
            end
        end
    end)
end

-- AKIF_SPEED_BOOST_ISOLATED_FROM_FLESH_V1
-- Only the Speed Boost feature is adapted from FLESH.lua. The source's
-- anti-cheat, packet, report, integrity and other memory-feature code is excluded.
-- Uses the existing authorized 0.1s FastTick; no additional timer is created.
_G.AKIFSpeedBoostState = _G.AKIFSpeedBoostState or {
    actor = nil, modifyId = nil, ticks = 0, lastPercent = nil, lastError = "",
    updates = 0
}
local __AKIFSpeedState = _G.AKIFSpeedBoostState

local function __AKIFSpeedIsValid(obj)
    if obj == nil or not (slua and type(slua.isValid) == "function") then return false end
    local ok, value = pcall(slua.isValid, obj)
    return ok and value == true
end

local function __AKIFSpeedRemove()
    local actor, id = __AKIFSpeedState.actor, __AKIFSpeedState.modifyId
    __AKIFSpeedState.actor = nil
    __AKIFSpeedState.modifyId = nil
    __AKIFSpeedState.lastPercent = nil
    if actor ~= nil and id ~= nil and __AKIFSpeedIsValid(actor) then
        local ok, err = pcall(function()
            local comp = actor.AttrModifyComp
            if comp and comp.RemoveModifyItemFromCache then
                comp:RemoveModifyItemFromCache(id)
            end
        end)
        if not ok then __AKIFSpeedState.lastError = tostring(err) end
    end
end

_G.AKIFSpeedBoostReset = __AKIFSpeedRemove
_G.AKIFSetSpeedBoost = function(enabled)
    if not _G.LexusConfig then return false end
    _G.LexusConfig.AKIFSpeedBoost = (enabled == true)
    if enabled ~= true then __AKIFSpeedRemove() end
    return true
end
_G.AKIFSetSpeedPercent = function(value)
    local n = tonumber(value) or 250
    if n ~= n then n = 250 end
    n = math.max(100, math.min(500, math.floor(n + 0.5)))
    _G.LexusState.CustomTextData = _G.LexusState.CustomTextData or {}
    _G.LexusState.CustomTextData.AKIFSpeedPercent = n
    -- Replace the old modifier on the next tick; never accumulate modifiers.
    if __AKIFSpeedState.modifyId ~= nil then __AKIFSpeedRemove() end
    return true
end

local function __AKIFSpeedGetActor()
    local pc
    pcall(function()
        if slua_GameFrontendHUD and type(slua_GameFrontendHUD.GetPlayerController) == "function" then
            pc = slua_GameFrontendHUD:GetPlayerController()
        end
    end)
    if not __AKIFSpeedIsValid(pc) then
        pcall(function()
            local data = getCachedGameplayData()
            if data and data.GetPlayerController then pc = data.GetPlayerController() end
        end)
    end
    if not __AKIFSpeedIsValid(pc) then return nil end
    local actor
    pcall(function()
        if pc.GetPlayerCharacterSafety then actor = pc:GetPlayerCharacterSafety() end
    end)
    if not __AKIFSpeedIsValid(actor) then return nil end
    return actor
end

_G.AKIFSpeedBoostTick = function()
    if not (_G.LexusConfig and _G.LexusConfig.AKIFSpeedBoost == true) then
        if __AKIFSpeedState.actor ~= nil then __AKIFSpeedRemove() end
        return
    end
    if _G._LICENSE_OK ~= true or _G._MOD_EXPIRED then
        __AKIFSpeedRemove()
        return
    end
    -- FLESH used a dedicated 0.3s timer. Here three existing fast ticks
    -- produce the same approximate interval without additional timers.
    __AKIFSpeedState.ticks = __AKIFSpeedState.ticks + 1
    if __AKIFSpeedState.ticks % 3 ~= 1 then return end
    local actor = __AKIFSpeedGetActor()
    if actor == nil then
        if __AKIFSpeedState.actor ~= nil then __AKIFSpeedRemove() end
        return
    end
    local percent = tonumber((_G.LexusState.CustomTextData or {}).AKIFSpeedPercent) or 250
    percent = math.max(100, math.min(500, percent))
    if actor ~= __AKIFSpeedState.actor or __AKIFSpeedState.modifyId ~= nil then
        __AKIFSpeedRemove()
    end
    local ok, modId = pcall(function()
        local comp = actor.AttrModifyComp
        if not comp or not comp.AddModifyItemAndCache then return nil end
        return comp:AddModifyItemAndCache("SpeedRate", 0, (percent / 100.0) - 1.0, true, actor, false)
    end)
    if ok and modId ~= nil then
        __AKIFSpeedState.actor = actor
        __AKIFSpeedState.modifyId = modId
        __AKIFSpeedState.lastPercent = percent
        __AKIFSpeedState.updates = __AKIFSpeedState.updates + 1
        __AKIFSpeedState.lastError = ""
    else
        __AKIFSpeedState.lastError = ok and "SpeedRate modifier not available" or tostring(modId)
    end
end


-- ============================================================================
-- AKIF EXPLOSIVE WARNINGS: isolated grenade / Molotov display adapter.
-- Adapted from friend's thrown-explosive detection patterns (602004/602003,
-- STExtraGrenadeBase/STProjectileBase). No throwing, vehicle, input, anti-cheat,
-- or projectile-state hooks are installed by this module.
-- Uses the existing FastTick (~0.1s) for display; actor scans are capped at 0.4s.
-- ============================================================================
local AKIFBomb = {
    Records = {}, Classes = nil, NextScan = 0, Canvas = nil, Controller = nil,
    WorldKey = nil, ScanInterval = 0.4, MaxDistance = 250,
    TextInterval = 0.1, NextTextRefresh = 0,
}
_G.AKIFBombWarnings = AKIFBomb

local function AKIFBombValid(v)
    if not v then return false end
    local ok, result = pcall(function() return slua.isValid(v) end)
    return ok and result == true
end
local function AKIFBombNow()
    if os and os.clock then return os.clock() end
    return 0
end
local function AKIFBombClassName(actor)
    local ok, name = pcall(function() return actor:GetClass():GetName() end)
    if ok and name then return string.lower(tostring(name)) end
    return string.lower(tostring(actor))
end
local function AKIFBombKind(actor)
    local id
    pcall(function()
        local define = actor.GetItemDefineID and actor:GetItemDefineID() or actor.ItemDefineID
        id = tonumber((define and define.TypeSpecificID) or actor.CurGrenadeID or actor.ItemID or actor.ItemId or actor.GrenadeID)
    end)
    local name = AKIFBombClassName(actor)
    -- Never treat ground pickups or attachment meshes as active hazards.
    if name:find('pickup',1,true) or name:find('wrapper',1,true) or
       name:find('ground',1,true) or name:find('scope',1,true) then return nil end
    if name:find('stun',1,true) or name:find('flash',1,true) then return nil end
    if id == 602002 or name:find('smokegrenade',1,true) or
       name:find('smokebomb',1,true) or name:find('smokeprojectile',1,true) then
        return 'Smoke'
    end
    if id == 602003 or name:find('molotov',1,true) or
       name:find('burngrenade',1,true) or name:find('firebottle',1,true) then
        return 'Molotov'
    end
    if id == 602004 or name:find('fraggrenade',1,true) or
       name:find('grenade',1,true) or name:find('frag',1,true) then
        return 'Grenade'
    end
    return nil
end
local function AKIFBombIsActive(actor)
    -- Attached or unthrown held objects are not active world hazards.
    local attached = false
    pcall(function()
        if actor.GetAttachParentActor then
            local parent = actor:GetAttachParentActor()
            attached = AKIFBombValid(parent)
        end
    end)
    if attached then return false end
    local hidden = false
    pcall(function() hidden = actor.bHidden == true or actor.bHidden == 1 or actor.bTearOff == true or actor.bTearOff == 1 end)
    return not hidden
end
local function AKIFBombLocation(actor)
    local loc
    pcall(function()
        if actor.K2_GetActorLocation then loc=actor:K2_GetActorLocation()
        elseif actor.GetActorLocation then loc=actor:GetActorLocation() end
    end)
    return loc
end
local function AKIFBombTimeLeft(actor)
    -- Display only native remaining time; don't invent a fuse countdown.
    for _, method in ipairs({'GetRemainingTimeBeforeExplode','GetGrenadeRemainingTime'}) do
        local value
        pcall(function()
            if type(actor[method]) == 'function' then value=tonumber(actor[method](actor)) end
        end)
        if value and value > 0.01 and value <= 60 then return value end
    end
    return nil
end
function AKIFBomb:Remove(key)
    local item=self.Records[key]
    if not item then return end
    if AKIFBombValid(item.Widget) then
        pcall(function() item.Widget:RemoveFromParent() end)
    end
    self.Records[key]=nil
end
function AKIFBomb:Clear()
    for key in pairs(self.Records) do self:Remove(key) end
    self.Canvas=nil
    self.Controller=nil
    self.WorldKey=nil
    self.NextScan=0
    self.NextTextRefresh=0
end
local function AKIFBombCreateWidget(canvas,kind)
    local label, slot
    pcall(function() label=CGame:NewObjectFromPath('/Script/UMG.TextBlock',canvas) end)
    if not AKIFBombValid(label) then return nil end
    local color = (kind=='Molotov') and AKIFLinearColor(1.0,0.62,0.14,1.0)
        or ((kind=='Smoke') and AKIFLinearColor(0.65,0.85,0.95,1.0)
        or AKIFLinearColor(1.0,0.20,0.20,1.0))
    AKIFStyleText(label,17,color)
    pcall(function() label:SetJustification(1) end)
    pcall(function() slot=canvas:AddChildToCanvas(label) end)
    if not slot then return nil end
    pcall(function()
        slot:SetAutoSize(true)
        slot:SetAlignment(AKIFVec2(0.5,1.0))
        slot:SetZOrder(65)
    end)
    return label,slot
end
function AKIFBomb:EnsureClasses()
    -- A class may not be registered in the lobby; retry on a later scan.
    if self.Classes and #self.Classes > 0 then return end
    self.Classes={}
    for _, name in ipairs({'STExtraGrenadeBase','STProjectileBase'}) do
        local ok, class=pcall(import,name)
        if ok and class then
            local arr
            pcall(function() arr=slua.Array(class) end)
            self.Classes[#self.Classes+1]={Class=class,Array=arr}
        end
    end
end
-- Inspect only already tracked enemy characters; no game input, throw, or
-- projectile-state hooks. Unknown pin/fuse state is displayed as HELD only.
local function AKIFBombHeldWeaponInfo(character)
    if not AKIFBombValid(character) then return nil end
    local weapon, id
    pcall(function()
        if character.GetCurrentWeapon then weapon=character:GetCurrentWeapon() end
        if not AKIFBombValid(weapon) and character.GetWeaponManager then
            local wm=character:GetWeaponManager()
            if AKIFBombValid(wm) then
                if wm.GetCurrentUsingWeapon then weapon=wm:GetCurrentUsingWeapon() end
                if not AKIFBombValid(weapon) and wm.GetCurrentWeapon then weapon=wm:GetCurrentWeapon() end
            end
        end
    end)
    if not AKIFBombValid(weapon) then return nil end
    pcall(function()
        local def=weapon.GetItemDefineID and weapon:GetItemDefineID()
        id=tonumber(def and def.TypeSpecificID)
        if not id and weapon.GetItemID then id=tonumber(weapon:GetItemID()) end
        if not id and weapon.GetWeaponID then id=tonumber(weapon:GetWeaponID()) end
        if not id then id=tonumber(weapon.CurGrenadeID or weapon.ItemID or weapon.WeaponID) end
    end)
    if id ~= 602004 then return nil end -- frag grenade, not a gun or other item
    local cooking=false
    pcall(function()
        for _,field in ipairs({'bIsPinPulled','bPinPulled','IsPinPulled','bIsCooking','IsCooking'}) do
            local v=weapon[field]
            if type(v)=='function' then v=v(weapon) end
            if v==true or v==1 then cooking=true; break end
        end
    end)
    local nativeTime=AKIFBombTimeLeft(weapon)
    if nativeTime then cooking=true end
    return weapon,cooking,nativeTime
end
function AKIFBomb:ScanHeld(now,seen)
    local cfg=_G.LexusConfig
    if not cfg or not cfg.AKIFWarnHeldGrenade then return end
    local items=PlayerMapMarker.ESPWidgets or {}
    local number=0
    for key,esp in pairs(items) do
        if number>=30 then break end
        local char=esp and esp.Character
        if AKIFBombValid(char) and PlayerMapMarker.IsAlive(char) then
            local weapon,cooking,remaining=AKIFBombHeldWeaponInfo(char)
            if weapon then
                local heldKey='held:'..tostring(key)
                local rec=self.Records[heldKey] or {}
                rec.Actor=char
                rec.Weapon=weapon
                rec.IsHeld=true
                rec.Kind='HeldGrenade'
                rec.Cooking=cooking
                rec.Remaining=remaining
                rec.LastSeen=now
                self.Records[heldKey]=rec
                seen[heldKey]=true
                number=number+1
            end
        end
    end
end
function AKIFBomb:Scan(now)
    self:EnsureClasses()
    local seen={}
    local num=0
    for _, entry in ipairs(self.Classes or {}) do
        local actors
        local ok=pcall(function()
            if Game and Game.GetActorsByClass then
                actors=Game:GetActorsByClass(entry.Class)
            else
                local statics=import('GameplayStatics')
                actors=statics.GetAllActorsOfClass(slua.getWorld(),entry.Class,entry.Array)
            end
        end)
        if ok and actors then
            local count=0
            pcall(function() count=(actors.Num and actors:Num()) or #actors end)
            for i=1,math.min(count or 0,160) do
                local actor
                pcall(function() actor=(actors.Get and actors:Get(i-1)) or actors[i] end)
                if AKIFBombValid(actor) and AKIFBombIsActive(actor) then
                    local kind=AKIFBombKind(actor)
                    if kind and num < 48 then
                        local key=tostring(actor)
                        if not seen[key] then
                            seen[key]=true
                            num=num+1
                            local record=self.Records[key] or {}
                            record.Actor=actor
                            record.Kind=kind
                            record.LastSeen=now
                            self.Records[key]=record
                        end
                    end
                end
            end
        end
    end
    self:ScanHeld(now,seen)
    for key,rec in pairs(self.Records) do
        -- A weapon no longer equipped should disappear at the next scan.
        local expiry=rec.IsHeld and 0.45 or 0.9
        if not seen[key] and now-(rec.LastSeen or 0)>expiry then self:Remove(key) end
    end
end
function AKIFBomb:Tick()
    local cfg=_G.LexusConfig
    if not cfg or not (cfg.AKIFWarnGrenade or cfg.AKIFWarnMolotov or cfg.AKIFWarnSmoke or cfg.AKIFWarnHeldGrenade) then
        if self.Canvas then self:Clear() end
        return
    end
    local pc=PlayerMapMarker.GetMyPlayerController()
    local canvas=PlayerMapMarker.ESPCanvas
    local location=PlayerMapMarker.GetMyLocation()
    if not AKIFBombValid(pc) or not AKIFBombValid(canvas) or not location then
        if self.Canvas then self:Clear() end
        return
    end
    local world
    pcall(function() world=slua.getWorld() end)
    local worldKey=world and tostring(world) or "unknown"
    if self.Controller~=pc or self.Canvas~=canvas or self.WorldKey~=worldKey then
        self:Clear()
        self.Controller=pc
        self.Canvas=canvas
        self.WorldKey=worldKey
    end
    local now=AKIFBombNow()
    if now>=self.NextScan then
        self.NextScan=now+self.ScanInterval
        self:Scan(now)
    end
    local refreshText = now >= (self.NextTextRefresh or 0)
    if refreshText then self.NextTextRefresh = now + self.TextInterval end
    local visible=0
    local w,h=PlayerMapMarker.GetDynamicViewportSize(pc)
    for key,record in pairs(self.Records) do
        local enabled=(record.Kind=='Molotov' and cfg.AKIFWarnMolotov) or
                      (record.Kind=='Grenade' and cfg.AKIFWarnGrenade) or
                      (record.Kind=='Smoke' and cfg.AKIFWarnSmoke) or
                      (record.IsHeld and cfg.AKIFWarnHeldGrenade)
        local actor=record.Actor
        local active=(record.IsHeld and AKIFBombValid(actor) and PlayerMapMarker.IsAlive(actor))
            or (not record.IsHeld and AKIFBombValid(actor) and AKIFBombIsActive(actor))
        if not enabled or not active then
            self:Remove(key)
        else
            local where=record.IsHeld and PlayerMapMarker.GetESPLocation(actor) or AKIFBombLocation(actor)
            local distance=where and PlayerMapMarker.CalcDistance(location,where)
            local meters=distance and (distance/100)
            if not meters or meters > self.MaxDistance then
                if record.Widget then pcall(function() record.Widget:SetWidgetVisibility(UEnums.ESlateVisibility.Collapsed) end) end
            else
                local on,pos=PlayerMapMarker.ProjectWorldToCanvasLocal(pc,where)
                if not on or not pos or pos.X<0 or pos.X>w or pos.Y<0 or pos.Y>h then
                    if record.Widget then pcall(function() record.Widget:SetWidgetVisibility(UEnums.ESlateVisibility.Collapsed) end) end
                elseif visible < 24 then
                    visible=visible+1
                    if not AKIFBombValid(record.Widget) or not record.Slot then
                        record.Widget,record.Slot=AKIFBombCreateWidget(canvas,record.Kind)
                    end
                    if record.Widget and record.Slot then
                        -- Text changes at 10 Hz; the screen position updates
                        -- every visual tick, without adding another timer.
                        if refreshText or record.LastText == nil then
                            local title=(record.Kind=='Molotov') and 'MOLOTOV WARNING'
                                or ((record.Kind=='Smoke') and 'SMOKE WARNING'
                                or (record.IsHeld and (record.Cooking and 'GRENADE COOKING' or 'GRENADE HELD') or 'GRENADE WARNING'))
                            local seconds=record.IsHeld and (AKIFBombTimeLeft(record.Weapon) or record.Remaining)
                                or AKIFBombTimeLeft(actor)
                            local timerText=seconds and ('  ['..string.format('%.1f',seconds)..'s]') or ''
                            local text=title..timerText..'\n'..math.floor(meters+0.5)..'m'
                            if text ~= record.LastText then
                                pcall(function() record.Widget:SetText(text) end)
                                record.LastText=text
                            end
                        end
                        pcall(function()
                            record.Slot:SetPosition(AKIFVec2(pos.X,pos.Y-12))
                            record.Widget:SetWidgetVisibility(UEnums.ESlateVisibility.SelfHitTestInvisible)
                        end)
                    end
                elseif record.Widget then
                    pcall(function() record.Widget:SetWidgetVisibility(UEnums.ESlateVisibility.Collapsed) end)
                end
            end
        end
    end
end
_G.AKIFBombWarningsTick=function() AKIFBomb:Tick() end
_G.AKIFBombWarningsClear=function() AKIFBomb:Clear() end
-- End isolated explosive warnings.

-- A timer from a previous world must never compete with a recovered ticker.
-- Do not change the VIP/OTA LoopToken when recovering presentation work.
local __AKIFOverlayRunnerEpoch = 0
local __AKIFOverlayDriverHasStarted = false
local function FastTick(generation, runnerEpoch)
    generation = generation or myToken
    runnerEpoch = runnerEpoch or __AKIFOverlayRunnerEpoch
    if runnerEpoch ~= __AKIFOverlayRunnerEpoch then return end
    if generation ~= _G.LexusState.LoopToken then return end
    if _G._LICENSE_OK ~= true or _G._MOD_EXPIRED then
        if _G.AKIFSpeedBoostReset then pcall(_G.AKIFSpeedBoostReset) end
        return
    end
    _G.AKIFV2FastTickLastGood = os.time()
    local guardOK,ready=pcall(__AKIFV2LifecycleTick)
    if not guardOK then
        __AKIFV2PauseUI("lifecycle error")
        if _G.AKIFRecordDiagnostic then _G.AKIFRecordDiagnostic("Recall safety",ready) end
        ready=false
    end
    -- Early ESP path: valid-pawn presentation only, without Chams, camera,
    -- mesh, respawn or other MainLoop mutations during sensitive transitions.
    if _G.AKIFV2PresentationSafe==true and _G.LexusConfig and _G.LexusConfig.EspLoai9 then
        local esp=_G.PlayerMapMarker
        if esp and not esp.bActive then
            local ok,err=pcall(esp.Start)
            if not ok and _G.AKIFRecordDiagnostic then _G.AKIFRecordDiagnostic("Early ESP start",err) end
        end
    end
    if ready then
    local okMain, errMain = pcall(MainLoop)
    if not okMain and _G.AKIFRecordDiagnostic then _G.AKIFRecordDiagnostic("MainLoop", errMain) end
    if _G.AKIFApplyVisualPreferences then
        local ok, err = pcall(_G.AKIFApplyVisualPreferences)
        if not ok and _G.AKIFRecordDiagnostic then _G.AKIFRecordDiagnostic("Visual loop", err) end
    end
    if _G.AKIFRequest165FPS then
        local ok, err = pcall(_G.AKIFRequest165FPS)
        if not ok and _G.AKIFRecordDiagnostic then _G.AKIFRecordDiagnostic("FPS loop", err) end
    end
    if _G.AKIFMagicTick then
        local ok, err = pcall(_G.AKIFMagicTick)
        if not ok and _G.AKIFRecordDiagnostic then _G.AKIFRecordDiagnostic("Magic loop", err) end
    end
    if _G.AKIFSpeedBoostTick then
        local ok, err = pcall(_G.AKIFSpeedBoostTick)
        if not ok and _G.AKIFRecordDiagnostic then _G.AKIFRecordDiagnostic("Speed boost", err) end
    end
    -- Fallback when the visual ESP updater has stopped or is not active.
    -- Avoid a second, 10 Hz writer fighting the high-frequency warning label.
    local lastVisual = _G.AKIFBombLastVisualTick
    local nowVisual = os.clock()
    if _G.AKIFBombWarningsTick and (not lastVisual or nowVisual - lastVisual > 0.15) then
        local ok, err = pcall(_G.AKIFBombWarningsTick)
        if not ok and _G.AKIFRecordDiagnostic then _G.AKIFRecordDiagnostic("Explosive warnings", err) end
    end
    end -- Keep the 0.1s scheduler alive while overlay work is paused.
    local okTicker, ticker = pcall(require, "common.time_ticker")
    if okTicker and ticker and ticker.AddTimerOnce then
        local okScheduled, err = pcall(ticker.AddTimerOnce, 0.1, function()
            FastTick(generation, runnerEpoch)
        end)
        if not okScheduled then print("[AKIF MatchFix] FastTick timer: " .. tostring(err)) end
    end
end

-- NEW-MATCH OVERLAY RESUME: restart only a STALE presentation ticker.
-- The original recall safety guard remains responsible for all pawn/plane checks.
-- This does not restart VIP authentication, game hooks, network handling, or menus.
local __AKIFOverlayLastWakeAt = 0
local __AKIFOverlayWakeTicket = 0
_G.AKIFV2ResumeOverlayIfStale = function(reason)
    if _G._LICENSE_OK ~= true or _G._MOD_EXPIRED or not _G._AKIF_V2_MainLoopsStarted then return false end
    local now = os.time()
    local last = tonumber(_G.AKIFV2FastTickLastGood) or 0
    if last > 0 and now - last < 5 then return false end
    if now - __AKIFOverlayLastWakeAt < 5 then return false end
    __AKIFOverlayLastWakeAt = now
    __AKIFOverlayRunnerEpoch = __AKIFOverlayRunnerEpoch + 1
    __AKIFOverlayDriverHasStarted = true
    local runner = __AKIFOverlayRunnerEpoch
    local ok, err = pcall(FastTick, myToken, runner)
    if not ok then
        if _G.AKIFRecordDiagnostic then pcall(_G.AKIFRecordDiagnostic, "Overlay wake", err) end
        return false
    end
    print("[AKIF MatchFix] Resumed stale overlay ticker: " .. tostring(reason))
    return true
end

_G.AKIFV2ScheduleOverlayResume = function(reason)
    if _G._LICENSE_OK ~= true or _G._MOD_EXPIRED or not _G._AKIF_V2_MainLoopsStarted then return false end
    local okTicker, ticker = pcall(require, "common.time_ticker")
    if not okTicker or not ticker or type(ticker.AddTimerOnce) ~= "function" then return false end
    -- Coalesce BeginPlay, landing and watchdog notifications into one attempt.
    __AKIFOverlayWakeTicket = __AKIFOverlayWakeTicket + 1
    local ticket = __AKIFOverlayWakeTicket
    local ok, err = pcall(ticker.AddTimerOnce, 3.0, function()
        if ticket ~= __AKIFOverlayWakeTicket then return end
        if _G.AKIFV2ResumeOverlayIfStale then
            _G.AKIFV2ResumeOverlayIfStale(reason)
        end
    end)
    if not ok and _G.AKIFRecordDiagnostic then pcall(_G.AKIFRecordDiagnostic, "Overlay wake schedule", err) end
    return ok
end

local function GetConfigPaths(fileName)
    local paths = {
        "//storage/emulated/0/Android/data/com.tencent.ig/files/UE4Game/ShadowTrackerExtra/ShadowTrackerExtra/Saved/Paks/" .. fileName,
        "//storage/emulated/0/Android/data/com.vng.pubgmobile/files/UE4Game/ShadowTrackerExtra/ShadowTrackerExtra/Saved/Paks/" .. fileName,
        "//storage/emulated/0/Android/data/com.pubg.krmobile/files/UE4Game/ShadowTrackerExtra/ShadowTrackerExtra/Saved/Paks/" .. fileName,
        "//storage/emulated/0/Android/data/com.rekoo.pubgm/files/UE4Game/ShadowTrackerExtra/ShadowTrackerExtra/Saved/Paks/" .. fileName,
        "//storage/emulated/0/Android/data/com.pubg.imobile/files/UE4Game/ShadowTrackerExtra/ShadowTrackerExtra/Saved/Paks/" .. fileName,
        "/Documents/ShadowTrackerExtra/Saved/Paks/" .. fileName,
        "/Documents/ShadowTrackerExtra/Saved/Paks/puffer_temp/" .. fileName,
        "/com.tencent.ig/Documents/ShadowTrackerExtra/Saved/Paks/" .. fileName,
        "/com.vng.pubgmobile/Documents/ShadowTrackerExtra/Saved/Paks/" .. fileName,
        "/com.pubg.krmobile/Documents/ShadowTrackerExtra/Saved/Paks/" .. fileName,
        "/com.rekoo.pubgm/Documents/ShadowTrackerExtra/Saved/Paks/" .. fileName,
        "/com.pubg.imobile/Documents/ShadowTrackerExtra/Saved/Paks/" .. fileName,
        "ShadowTrackerExtra/Saved/Paks/" .. fileName,
        "../../ShadowTrackerExtra/Saved/Paks/" .. fileName,
        "../../../ShadowTrackerExtra/Saved/Paks/" .. fileName,
        "../../../../ShadowTrackerExtra/Saved/Paks/" .. fileName,
        fileName
    }
    pcall(function()
        if os and os.getenv then
            local homeDir = os.getenv("HOME")
            if homeDir and homeDir ~= "" then
                table.insert(paths, 1, homeDir .. "/Documents/ShadowTrackerExtra/Saved/Paks/" .. fileName)
                table.insert(paths, 2, homeDir .. "/Documents/ShadowTrackerExtra/Saved/Paks/puffer_temp/" .. fileName)
            end
        end
    end)
    return paths
end

-- AKIF_CONTROL_CENTER_V1_TEST
-- Timer-free support tools; no game/network state is modified by these functions.
-- No new analytics requests, background timers, or VIP credential storage.
_G.AKIFControlCenter = _G.AKIFControlCenter or {
    version = "AKIF V2 - Control Center TEST 1.0",
    events = {}, lastAction = "Ready", profileSlot = 1, profileLastError = "",
    launchAt = os.time(), copyMethod = "unavailable"
}
local __AKIFCenter = _G.AKIFControlCenter

local function __AKIFCenterClean(value)
    local text = tostring(value or "")
    -- Never include a full key, device ID or authorization parameter in diagnostics.
    text = text:gsub("[%a_]*[Kk][Ee][Yy]%s*[:=]%s*[%w%-%_]+", "key=[REDACTED]")
    text = text:gsub("[%a_]*[Ss][Ee][Rr][Ii][Aa][Ll]%s*[:=]%s*[%w%-%_]+", "serial=[REDACTED]")
    text = text:gsub("[%a_]*[Hh][Ww][Ii][Dd]%s*[:=]%s*[%w%-%_]+", "hwid=[REDACTED]")
    text = text:gsub("[%a_]*[Tt][Oo][Kk][Ee][Nn]%s*[:=]%s*[%w%-%_]+", "token=[REDACTED]")
    text = text:gsub("https?://[^%s]+", "[URL]")
    text = text:gsub("[\r\n]", " ")
    return text:sub(1, 180)
end

_G.AKIFRecordDiagnostic = function(code, detail)
    local event = string.format("[%s] %s: %s", os.date("%H:%M:%S"),
        __AKIFCenterClean(code), __AKIFCenterClean(detail))
    local events = __AKIFCenter.events
    events[#events + 1] = event
    if #events > 25 then table.remove(events, 1) end
    __AKIFCenter.lastAction = __AKIFCenterClean(code)
    return event
end

local function __AKIFCenterTime(value)
    local n = tonumber(value)
    if not n or n <= 0 then return "Not yet" end
    local ok, output = pcall(os.date, "%Y-%m-%d %H:%M:%S", n)
    return (ok and output) and output or "Unavailable"
end

local function __AKIFCenterMaskedKey()
    local key = _G._LICENSE_KEY
    -- The key is NOT included in diagnostics; only VIP dashboard shows masked suffix.
    if type(key) ~= "string" or #key < 4 then return "Not available" end
    return string.rep("*", math.min(#key-3, 12)) .. key:sub(-3)
end

_G.AKIFGetSystemStatus = function()
    local session = _G.AKIFV2MatchLifecycleStatus or {}
    local license = _G.AKIFLicenseSchedulerStatus or {}
    local now = os.time()
    local lastTick = tonumber(_G.AKIFV2FastTickLastGood) or 0
    local tickAge = lastTick > 0 and (now - lastTick) or -1
    local running = _G._AKIF_V2_MainLoopsStarted == true
    local healthy = running and tickAge >= 0 and tickAge <= 15
    local verified = _G._LICENSE_OK == true and not _G._MOD_EXPIRED
    local expiry = tonumber(_G.AKIFVIPExpiryDays)
    return table.concat({
        "AKIF CONTROL CENTER | " .. __AKIFCenter.version,
        "License: " .. (verified and "ACTIVE" or "NOT VERIFIED"),
        "VIP module: " .. __AKIFCenterClean(_G.AKIFVIPModuleStatus or "unknown"),
        "Main loop: " .. (healthy and "HEALTHY" or (running and "STALE / CHECK" or "NOT STARTED")),
        "Last main tick: " .. (tickAge >= 0 and (tostring(tickAge) .. " sec ago") or "Not yet"),
        "Heartbeat scheduler: " .. (license.heartbeatStarted and "ACTIVE" or (license.fallbackHeartbeat and "FALLBACK" or "NOT STARTED")),
        "Verification scheduler: " .. (license.verifyStarted and "ACTIVE" or (license.fallbackVerify and "FALLBACK" or "NOT STARTED")),
        "Last heartbeat: " .. __AKIFCenterTime(license.lastHeartbeat),
        "Last verification request: " .. __AKIFCenterTime(license.lastVerification),
        "License time left: " .. (expiry and (tostring(expiry) .. " days (last response)") or "Not provided by panel"),
        "Match recoveries: " .. tostring(session.recoveries or 0),
        "Recall safety: " .. tostring((_G.AKIFV2RespawnSafetyStatus or {}).reason or "unknown"),
        "Recall safety resets: " .. tostring((_G.AKIFV2RespawnSafetyStatus or {}).resets or 0),
        "Match state: " .. __AKIFCenterClean(session.lastReason or "none"),
        "Last runtime error: " .. __AKIFCenterClean(
            (session.lastError and session.lastError ~= "" and session.lastError) or
            (license.lastError and license.lastError ~= "" and license.lastError) or "none")
    }, "\n")
end

_G.AKIFGetVIPDashboard = function()
    local verified = _G._LICENSE_OK == true and not _G._MOD_EXPIRED
    local expiry = tonumber(_G.AKIFVIPExpiryDays)
    return table.concat({
        "TEAM ESP VIP | AKIF", "----------------------------",
        "Status: " .. (verified and "ACTIVE" or "NOT VERIFIED"),
        "Key: " .. __AKIFCenterMaskedKey(),
        "Device binding: " .. (_G._LICENSE_UID and "BOUND / VERIFIED THIS SESSION" or "NOT VERIFIED"),
        "Days left: " .. (expiry and tostring(expiry) or "Not provided by panel"),
        "Last verification: " .. __AKIFCenterTime((_G.AKIFLicenseSchedulerStatus or {}).lastVerification),
        "Support: wa.me/923157744430", "Website: teamespvip.com",
        "No full key or device ID is shown."
    }, "\n")
end

_G.AKIFGetDiagnosticReport = function()
    local status = _G.AKIFGetSystemStatus()
    local events = __AKIFCenter.events
    local tail = {}
    for i = math.max(1, #events - 9), #events do tail[#tail + 1] = events[i] end
    return status .. "\n----------------------------\nRecent errors/events (last 10):\n" ..
        (#tail > 0 and table.concat(tail, "\n") or "None recorded") ..
        "\nPrivacy: no license keys, serial numbers, or device IDs."
end

_G.AKIFGetLocalAnalytics = function()
    local l = _G.AKIFLicenseSchedulerStatus or {}
    local s = _G.AKIFV2MatchLifecycleStatus or {}
    return table.concat({
        "AKIF LOCAL SESSION ANALYTICS", "----------------------------",
        "Session start: " .. __AKIFCenterTime(__AKIFCenter.launchAt),
        "License active: " .. tostring(_G._LICENSE_OK == true),
        "Heartbeat attempts: " .. tostring(l.heartbeatsSent or 0),
        "Verification attempts: " .. tostring(l.verificationsSent or 0),
        "Match observations: " .. tostring(s.polls or 0),
        "Match recoveries: " .. tostring(s.recoveries or 0),
        "Recent events stored: " .. tostring(#__AKIFCenter.events),
        "----------------------------",
        "LOCAL ONLY. No new telemetry sent to the panel.",
        "Live admin-wide analytics require server API access."
    }, "\n")
end

local function __AKIFCenterLocalize(title, message)
    local mode = (_G.LexusState and _G.LexusState.CustomTextData and
                  _G.LexusState.CustomTextData.AKIFControlLanguage) or 1
    if mode ~= 2 then return title, message end
    local dictionary = {
        {"License:", "\216\167\217\132\216\170\216\177\216\174\217\138\216\181\058"},
        {"Status:", "\216\167\217\132\216\173\216\167\217\132\216\169\058"},
        {"Main loop:", "\216\167\217\132\216\173\217\132\217\130\216\169\032\216\167\217\132\216\177\216\166\217\138\216\179\217\138\216\169\058"},
        {"Last heartbeat:", "\216\162\216\174\216\177\032\216\167\216\170\216\181\216\167\217\132\058"},
        {"Days left:", "\216\167\217\132\216\163\217\138\216\167\217\133\032\216\167\217\132\217\133\216\170\216\168\217\130\217\138\216\169\058"},
        {"Key:", "\216\167\217\132\217\133\217\129\216\170\216\167\216\173\058"},
        {"Device binding:", "\216\177\216\168\216\183\032\216\167\217\132\216\172\217\135\216\167\216\178\058"},
        {"Last verification:", "\216\162\216\174\216\177\032\216\170\216\173\217\130\217\130\058"},
    }
    for _, entry in ipairs(dictionary) do
        message = message:gsub(entry[1], entry[2])
    end
    return title .. " / " .. "\216\167\217\132\216\185\216\177\216\168\217\138\216\169", message
end

local function __AKIFCenterShow(title, message)
    title, message = __AKIFCenterLocalize(tostring(title), tostring(message))
    local ok, Msg = pcall(require, "client.slua.logic.common.logic_common_msg_box")
    if ok and Msg and type(Msg.Show) == "function" then
        local shown, err = pcall(Msg.Show, 1, tostring(title), tostring(message),
            function() end, nil, "OK")
        if shown then return true end
        _G.AKIFRecordDiagnostic("Popup", err)
    end
    print("[AKIF Center] " .. tostring(title) .. "\n" .. tostring(message))
    return false
end

-- New profiles have a fixed-line format and never evaluate executable Lua.
-- Only primitive menu values are included; VIP keys/OTA state are not stored.
local function __AKIFProfileFile(slot)
    return "AKIF_menu_profile_" .. tostring(slot) .. ".txt"
end
local function __AKIFValidSlot(slot)
    local n = tonumber(slot)
    if n then n = math.floor(n) end
    if not n or n < 1 or n > 3 then return nil end
    return n
end

_G.AKIFSaveProfile = function(slot)
    local n = __AKIFValidSlot(slot)
    if not n then return false, "Invalid slot" end
    local out = {"AKIF_MENU_PROFILE_V1"}
    local function append(section, values)
        for key, value in pairs(values or {}) do
            if type(key) == "string" and key:match("^[%a_][%w_]*$") then
                local kind = type(value)
                if kind == "boolean" then
                    out[#out+1] = section .. "\t" .. key .. "\tB\t" .. tostring(value)
                elseif kind == "number" and value == value and math.abs(value) < 100000000 then
                    out[#out+1] = section .. "\t" .. key .. "\tN\t" .. tostring(value)
                end
            end
        end
    end
    append("C", _G.LexusConfig)
    append("D", (_G.LexusState or {}).CustomTextData)
    table.sort(out, function(a,b) if a == "AKIF_MENU_PROFILE_V1" then return true end
        if b == "AKIF_MENU_PROFILE_V1" then return false end
        return a < b end)
    local payload = table.concat(out, "\n") .. "\n"
    for _, path in ipairs(GetConfigPaths(__AKIFProfileFile(n))) do
        local ok, written = pcall(function()
            local f = io.open(path, "w")
            if not f then return false end
            f:write(payload)
            f:close()
            return true
        end)
        if ok and written then
            __AKIFCenter.lastAction = "Saved profile " .. n
            _G.AKIFRecordDiagnostic("Profile saved", n)
            return true, path
        end
    end
    __AKIFCenter.profileLastError = "No writable profile path"
    _G.AKIFRecordDiagnostic("Profile save failed", "No writable path")
    return false, __AKIFCenter.profileLastError
end

_G.AKIFLoadProfile = function(slot)
    local n = __AKIFValidSlot(slot)
    if not n then return false, "Invalid slot" end
    local content = nil
    for _, path in ipairs(GetConfigPaths(__AKIFProfileFile(n))) do
        local ok, data = pcall(function()
            local f = io.open(path, "r")
            if not f then return nil end
            local value = f:read("*a")
            f:close()
            return value
        end)
        if ok and data then content = data; break end
    end
    if not content or #content > 120000 or not content:match("^AKIF_MENU_PROFILE_V1[\r\n]") then
        return false, "Profile not found or unsupported"
    end
    local changed = 0
    local cfg = _G.LexusConfig or {}
    local custom = (_G.LexusState or {}).CustomTextData or {}
    for line in content:gmatch("[^\r\n]+") do
        local section, key, kind, raw = line:match("^([CD])\t([%a_][%w_]*)\t([BN])\t([%w%.%+%-]+)$")
        if section and key and kind and raw then
            local dst = (section == "C") and cfg or custom
            -- Only restore already-known menu fields (never add arbitrary globals).
            local current = dst[key]
            local parsed = nil
            if kind == "B" and type(current) == "boolean" and (raw == "true" or raw == "false") then
                parsed = (raw == "true")
            elseif kind == "N" and type(current) == "number" then
                local val = tonumber(raw)
                if val and val == val and math.abs(val) < 100000000 then parsed = val end
            end
            if parsed ~= nil then dst[key] = parsed; changed = changed + 1 end
        end
    end
    __AKIFCenter.lastAction = "Loaded profile " .. n
    _G.AKIFRecordDiagnostic("Profile loaded", tostring(n) .. ", fields=" .. changed)
    if _G.LexusState then _G.LexusState.DirtyConfig = true end
    if _G.SaveModSettings then pcall(_G.SaveModSettings) end
    return true, changed
end

_G.AKIFResetProfile = function(slot)
    local n = __AKIFValidSlot(slot)
    if not n then return false end
    local removed = 0
    for _, path in ipairs(GetConfigPaths(__AKIFProfileFile(n))) do
        pcall(function()
            if os and os.remove and os.remove(path) then removed = removed + 1 end
        end)
    end
    _G.AKIFRecordDiagnostic("Profile reset", n)
    return removed > 0
end

_G.AKIFCenterGetSlot = function()
    return __AKIFValidSlot(__AKIFCenter.profileSlot) or 1
end
_G.AKIFCenterSetSlot = function(v)
    local n = __AKIFValidSlot(v)
    if n then __AKIFCenter.profileSlot = n end
end

_G.AKIFCenterConfirmAction = function(operation)
    local n = _G.AKIFCenterGetSlot()
    local actions = {
        Save = _G.AKIFSaveProfile,
        Load = _G.AKIFLoadProfile,
        Reset = _G.AKIFResetProfile
    }
    local fn = actions[operation]
    if not fn then return false end
    local ok, Msg = pcall(require, "client.slua.logic.common.logic_common_msg_box")
    if ok and Msg and type(Msg.Show) == "function" then
        local accepted = pcall(Msg.Show, 1, "AKIF PROFILE " .. tostring(n),
            operation .. " Profile " .. tostring(n) .. "?\nThis changes menu preferences only; VIP key is unaffected.",
            function()
                local success, reason = fn(n)
                __AKIFCenterShow("AKIF PROFILES", success and (operation .. " completed") or (operation .. " failed: " .. tostring(reason)))
            end,
            function() end, "CONFIRM", "CANCEL")
        return accepted
    end
    _G.AKIFRecordDiagnostic("Profile dialog", "Confirmation unavailable")
    return false
end

_G.AKIFCopyDiagnostics = function()
    local report = _G.AKIFGetDiagnosticReport()
    local copied = false
    -- Clipboard APIs vary across game runtimes; feature-detect, never assume.
    if Client and type(Client.CopyStringToClipboard) == "function" then
        copied = pcall(Client.CopyStringToClipboard, report)
    end
    if not copied and _G.PlatformMisc and type(_G.PlatformMisc.ClipboardCopy) == "function" then
        copied = pcall(_G.PlatformMisc.ClipboardCopy, report)
    end
    if copied then
        __AKIFCenter.copyMethod = "clipboard"
        __AKIFCenterShow("AKIF DIAGNOSTICS", "Copied a privacy-safe diagnostic report.")
        return true
    end
    local written = false
    for _, path in ipairs(GetConfigPaths("AKIF_Diagnostics_Report.txt")) do
        local ok, result = pcall(function()
            local f = io.open(path, "w")
            if not f then return false end
            f:write(report); f:close(); return true
        end)
        if ok and result then written = true; break end
    end
    __AKIFCenter.copyMethod = written and "saved-file" or "popup-only"
    __AKIFCenterShow("AKIF DIAGNOSTICS", report:sub(1, 850) ..
        (written and "\nFull report saved: AKIF_Diagnostics_Report.txt" or "\nClipboard unavailable"))
    return written
end

_G.AKIFCenterShowSystem = function()
    return __AKIFCenterShow("AKIF LIVE SYSTEM", _G.AKIFGetSystemStatus())
end
_G.AKIFCenterShowVIP = function()
    return __AKIFCenterShow("AKIF VIP DASHBOARD", _G.AKIFGetVIPDashboard())
end
_G.AKIFCenterShowAnalytics = function()
    return __AKIFCenterShow("AKIF ANALYTICS (LOCAL)", _G.AKIFGetLocalAnalytics())
end
_G.AKIFExportLocalAnalytics = function()
    local l = _G.AKIFLicenseSchedulerStatus or {}
    local st = _G.AKIFV2MatchLifecycleStatus or {}
    local function safeNum(v)
        local n = tonumber(v) or 0
        if n < 0 or n ~= n or n > 100000000 then n = 0 end
        return math.floor(n)
    end
    local json = string.format(
        '{"schema":1,"version":"AKIF Control Center 1.0","heartbeat_attempts":%d,"verification_attempts":%d,"match_observations":%d,"match_recoveries":%d,"recent_events":%d,"license_active":%s}',
        safeNum(l.heartbeatsSent), safeNum(l.verificationsSent),
        safeNum(st.polls), safeNum(st.recoveries),
        safeNum(#__AKIFCenter.events), tostring(_G._LICENSE_OK == true and not _G._MOD_EXPIRED))
    for _, path in ipairs(GetConfigPaths("AKIF_Local_Analytics.json")) do
        local ok, result = pcall(function()
            local f = io.open(path, "w")
            if not f then return false end
            f:write(json); f:close(); return true
        end)
        if ok and result then
            __AKIFCenterShow("AKIF ANALYTICS", "Local JSON snapshot saved to AKIF_Local_Analytics.json. No data sent to the website.")
            return true
        end
    end
    __AKIFCenterShow("AKIF ANALYTICS", "Cannot save snapshot: no writable path.")
    return false
end

_G.AKIFCenterShowSupport = function()
    return __AKIFCenterShow("AKIF SUPPORT", "WhatsApp: wa.me/923157744430\nWebsite: teamespvip.com")
end


local ConfigFileName = "CHEN_TOOL2_settings.txt"
-- Cache the path containing a VALID file so future writes go back to that file.
-- This prevents a writable Android path from shadowing a user's iOS Documents file.
_G._AKIFConfigLoadedPath = _G._AKIFConfigLoadedPath or nil
_G._AKIFSettingsInitialized = _G._AKIFSettingsInitialized or false
_G.LastConfigSaveStr = _G.LastConfigSaveStr or ""

local function __AKIFSettingsEncodeSection(values)
    local lines = {}
    for k, v in pairs(values or {}) do
        if type(k) == "string" and k:match("^[%a_][%w_]*$") then
            local kind = type(v)
            if kind == "boolean" then
                lines[#lines+1] = string.format("  [%q] = %s,", k, tostring(v))
            elseif kind == "number" and v == v and v ~= math.huge and v ~= -math.huge then
                lines[#lines+1] = string.format("  [%q] = %s,", k, tostring(v))
            elseif kind == "string" and #v < 2048 then
                lines[#lines+1] = string.format("  [%q] = %q,", k, v)
            end
        end
    end
    table.sort(lines)
    return table.concat(lines, "\n")
end

_G.SaveModSettings = function()
    if not _G._AKIFSettingsInitialized then return false, "preferences have not been loaded" end
    local data = "return {\nLexusConfig = {\n" ..
        __AKIFSettingsEncodeSection(_G.LexusConfig) ..
        "\n},\nCustomTextData = {\n" ..
        __AKIFSettingsEncodeSection((_G.LexusState or {}).CustomTextData) ..
        "\n}\n}"
    if data == _G.LastConfigSaveStr then return true, _G._AKIFConfigLoadedPath end

    local paths = GetConfigPaths(ConfigFileName)
    if _G._AKIFConfigLoadedPath then table.insert(paths, 1, _G._AKIFConfigLoadedPath) end
    local seen = {}
    for _, path in ipairs(paths) do
        if not seen[path] then
            seen[path] = true
            local ok, written = pcall(function()
                local f = io.open(path, "w")
                if not f then return false end
                local success, value = pcall(function() return f:write(data) end)
                local closed, closeResult = pcall(function() return f:close() end)
                return success and value ~= nil and closed and closeResult ~= nil
            end)
            if ok and written then
                _G._AKIFConfigLoadedPath = path
                _G.LastConfigSaveStr = data  -- Only report saved after a confirmed write.
                return true, path
            end
        end
    end
    -- Keep the file dirty so the next 3-second auto-save tries again.
    if _G.AKIFRecordDiagnostic then _G.AKIFRecordDiagnostic("Settings write", "No writable settings path") end
    return false, "No writable settings path"
end

_G.LoadModSettings = function()
    -- Loading twice in the same VM could overwrite changes the user just made.
    if _G._AKIFSettingsInitialized then return true, "already initialized" end
    local paths = GetConfigPaths(ConfigFileName)
    local found, loaded = false, false
    for _, path in ipairs(paths) do
        local ok, content = pcall(function()
            local file = io.open(path, "r")
            if not file then return nil end
            local text = file:read("*a")
            file:close()
            return text
        end)
        if ok and type(content) == "string" and #content > 0 and #content <= 200000 then
            found = true
            -- Legacy CHEN_TOOL2 files are Lua tables. Compile as data, not with globals.
            -- Never execute methods or expressions via the saved file's environment.
            local compiled = nil
            local parsed, chunk = pcall(load, content, "@AKIF-preferences", "t", {})
            if parsed and type(chunk) == "function" then compiled = chunk end
            if compiled then
                local success, values = pcall(compiled)
                if success and type(values) == "table" and type(values.LexusConfig) == "table" then
                    local config = _G.LexusConfig or {}
                    local custom = (_G.LexusState or {}).CustomTextData or {}
                    for k, v in pairs(values.LexusConfig) do
                        -- Restore known switches/values only, never create runtime globals.
                        if config[k] ~= nil and type(config[k]) == type(v) then config[k] = v end
                    end
                    if type(values.CustomTextData) == "table" then
                        for k, v in pairs(values.CustomTextData) do
                            if type(k) == "string" and k:match("^[%a_][%w_]*$") and
                                (type(v) == "boolean" or type(v) == "string" or type(v) == "number") then
                                custom[k] = v
                            end
                        end
                    end
                    _G.LexusState.CustomTextData = custom
                    _G._AKIFConfigLoadedPath = path
                    loaded = true
                    break
                end
            end
        end
    end
    _G._AKIFSettingsInitialized = true
    -- First-install defaults are already established above. Do not force
    -- Chams, ESP, color mode, or recoil to fixed values after a successful load.
    if not loaded and found and _G.AKIFRecordDiagnostic then
        _G.AKIFRecordDiagnostic("Settings load", "Saved file invalid; retained in-memory defaults")
    end
    if loaded and _G.AKIFRecordDiagnostic then
        _G.AKIFRecordDiagnostic("Settings load", "Preferences restored")
    end
    -- Do not overwrite the user's existing file merely by reading it.
    -- The next genuine menu change triggers the existing periodic auto-save.
    return loaded, loaded and _G._AKIFConfigLoadedPath or "No valid saved settings"
end

-- AKIF_MENU_V3: reset preference file without modifying VIP key/HWID/OTA storage.
_G.AKIFResetSavedMenuSettings = function()
    _G.AKIFApplyMenuDefaults(true)
    if _G.LexusState then _G.LexusState.DirtyConfig = true end
    local paths = GetConfigPaths(ConfigFileName)
    local removed = 0
    for _, path in ipairs(paths) do
        local ok = pcall(function()
            local check = io.open(path, "r")
            if check then
                check:close()
                if os and type(os.remove) == "function" then
                    local result = os.remove(path)
                    if result then removed = removed + 1 end
                end
            end
        end)
    end
    -- Auto-save writes a clean defaults-only file. No VIP credentials are removed.
    _G.LastConfigSaveStr = ""
    _G._AKIFSettingsInitialized = true -- explicit user-triggered reset is allowed to persist
    if _G.SaveModSettings then _G.SaveModSettings() end
    print("[AKIF Settings] Defaults restored; preferences cleaned: " .. tostring(removed))
    return true
end

_G.AKIFConfirmResetMenuSettings = function()
    local ok, Msg = pcall(require, "client.slua.logic.common.logic_common_msg_box")
    if ok and Msg and type(Msg.Show) == "function" then
        local shown, err = pcall(Msg.Show, 1, "AKIF - RESET SAVED SETTINGS",
            "Clear saved menu preferences and restore defaults?\n\nESP VIP: ON\nChams: ON (Visible/Hidden)\nOther optional features: OFF\nVIP key and OTA will NOT be deleted.",
            function()
                _G.AKIFResetSavedMenuSettings()
                print("[AKIF Settings] User confirmed menu reset")
            end,
            function() print("[AKIF Settings] Reset cancelled") end,
            "RESET", "CANCEL")
        if shown then return true end
        print("[AKIF Settings] Reset dialog failed: " .. tostring(err))
    end
    -- Never erase preferences without a working confirmation dialog.
    print("[AKIF Settings] Cannot show confirmation; no settings were changed")
    return false
end

local function AutoSaveLoop()
    pcall(function() if _G.SaveModSettings then _G.SaveModSettings() end end)
    pcall(function()
        local okTicker, ticker = pcall(require, "common.time_ticker")
        if okTicker and ticker and ticker.AddTimerOnce then
            ticker.AddTimerOnce(3.0, AutoSaveLoop)
        end
    end)
end

_G.ReadLiveConfig = function()
    if _G.SaveModSettings then _G.SaveModSettings() end
end

function _G.InitModMenuTab()
    if _G.ModMenuInitialized then return end
    _G.ModMenuInitialized = true

    local function T(vnText, enText)
        return enText or vnText
    end

    _G.LexusState.CustomTextData = _G.LexusState.CustomTextData or {
        OuterSpeed = 10, InnerSpeed = 10, OuterRecoil = 0, HRecoil = 0.3, VRecoil = 0.3, MagicHead = 1.0, MagicBody = 1.0, MagicLegs = 1.0, IpadViewFOV = 120,
        AimTouchHipPrio = 1, AimTouchHipBone = 1, AimTouchHipCond = 1, AimTouchHipSpeed = 50, AimTouchHipFOV = 30, AimTouchHipDist = 250,
        AimTouchSGPrio = 1, AimTouchSGBone = 2, AimTouchSGCond = 1, AimTouchSGSpeed = 80, AimTouchSGFOV = 40, AimTouchSGDist = 30,
        AimTouchScopePrio = 1, AimTouchScopeBone = 2, AimTouchScopeCond = 1, AimTouchScopeSpeed = 40, AimTouchScopeFOV = 20, AimTouchScopeDist = 300, AimTouchScopePred = 0, AimTouchScopeRecoil = 3,
        AimTouchSniperPrio = 1, AimTouchSniperBone = 1, AimTouchSniperCond = 2, AimTouchSniperSpeed = 30, AimTouchSniperFOV = 20, AimTouchSniperDist = 400, AimTouchSniperPred = 0,
        AimTouchMortarPred = 0, AimTouchMortarFOV = 360,
        BugManRatio = 133, FastCarSpeed = 2000, AKIFSpeedPercent = 250,
        WeaponGlowThickness = 3, WeaponGlowColor = 5,
        ColorV3Hidden = 1, ColorV3Visible = 2, ColorV3Thickness = 4, OutlineColor = 4
    }

    local LocUtil = _G.LocUtil
    if not LocUtil and package.loaded["client.common.LocUtil"] then
        LocUtil = require("client.common.LocUtil")
    end

    local FakeTextMap = {
        [999000] = T("AKIF"),
        [999001] = T("{AKIF} ESP"),
        [999003] = T("WEAPON SETTINGS"),
        [999004] = T("{AKIF} SKIN"),
        [999005] = T("V2 WH NEW"),
        [999006] = T("TOUCH AIMBOT"),
        [999007] = T("BRUTAL MOD"),
        [999008] = T("IPAD VIEW/FPS"),
        [999009] = T("AKIF CENTER"),
    }

    if LocUtil and not LocUtil._IsModMenuHooked_V2 then
        local hookFuncs = {"GetLocalizeResStr", "GetText", "GetTextByID", "GetLocalText", "GetLocalizeStr"}
        for _, funcName in ipairs(hookFuncs) do
            if LocUtil[funcName] then
                local old_func = LocUtil[funcName]
                LocUtil[funcName] = function(id)
                    if FakeTextMap[id] then
                        return FakeTextMap[id]
                    end
                    if type(id) == "string" and not tonumber(id) then
                        return id
                    end
                    if old_func then
                        return old_func(id)
                    end
                    return ""
                end
            end
        end
        LocUtil._IsModMenuHooked_V2 = true
    end

    local SettingPageDefine = require("client.logic.NewSetting.SettingPageDefine")
    local SettingCatalog = require("client.logic.NewSetting.SettingCatalog")

    if not SettingPageDefine.ModMenu then
        local AliasMap = require("client.slua.umg.NewSetting.Item.AliasMap")

        local StackESP = {
            { Key = "ModMenu_ESP9_Ex", UI = AliasMap.TitleSwitcher, Text = T("ESP VIP (RedBox + Marker)"), ExpandIndex = 0, GetFunc = function() return _G.LexusConfig.EspLoai9 end, SetFunc = function(c,v) _G.LexusConfig.EspLoai9 = v return true end },
            { Key = "ModMenu_ESP9_Count", UI = AliasMap.Switcher, Text = T("   Show Player Count"), ExpandHandle = "ModMenu_ESP9_Ex", GetFunc = function() return _G.LexusConfig.Esp9_Count end, SetFunc = function(c,v) _G.LexusConfig.Esp9_Count = v return true end },
            { Key = "ModMenu_ESP9_Name", UI = AliasMap.Switcher, Text = T("   Show Player Name"), ExpandHandle = "ModMenu_ESP9_Ex", GetFunc = function() return _G.LexusConfig.Esp9_Name end, SetFunc = function(c,v) _G.LexusConfig.Esp9_Name = v return true end },
            { Key = "ModMenu_ESP9_Dist", UI = AliasMap.Switcher, Text = T("   Show Distance Below Feet"), ExpandHandle = "ModMenu_ESP9_Ex", GetFunc = function() return _G.LexusConfig.Esp9_Distance end, SetFunc = function(c,v) _G.LexusConfig.Esp9_Distance = v return true end },
            { Key = "AKIF_ESP9_Visibility", UI = AliasMap.Switcher, Text = T("   Show Visibility Below Feet"), ExpandHandle = "ModMenu_ESP9_Ex", GetFunc = function() return _G.LexusConfig.Esp9_Visibility end, SetFunc = function(_,v) _G.LexusConfig.Esp9_Visibility = v return true end },
            { Key = "AKIF_ESP9_AimAlert", UI = AliasMap.Switcher, Text = T("   Possible Enemy Aim Warning (Experimental)"), ExpandHandle = "ModMenu_ESP9_Ex", GetFunc = function() return _G.LexusConfig.Esp9_AimAlert end, SetFunc = function(_,v) _G.LexusConfig.Esp9_AimAlert = v return true end },
            { Key = "AKIF_ESP_GrenadeWarning", UI = AliasMap.Switcher, Text = T("   Grenade Warning (Thrown)"), ExpandHandle = "ModMenu_ESP9_Ex", GetFunc = function() return _G.LexusConfig.AKIFWarnGrenade == true end, SetFunc = function(_,v) _G.LexusConfig.AKIFWarnGrenade=(v == true or v == 1); return true end },
            { Key = "AKIF_ESP_MolotovWarning", UI = AliasMap.Switcher, Text = T("   Molotov Warning (Thrown)"), ExpandHandle = "ModMenu_ESP9_Ex", GetFunc = function() return _G.LexusConfig.AKIFWarnMolotov == true end, SetFunc = function(_,v) _G.LexusConfig.AKIFWarnMolotov=(v == true or v == 1); return true end },
            { Key = "AKIF_ESP_SmokeWarning", UI = AliasMap.Switcher, Text = T("   Smoke Warning (Thrown)"), ExpandHandle = "ModMenu_ESP9_Ex", GetFunc = function() return _G.LexusConfig.AKIFWarnSmoke == true end, SetFunc = function(_,v) _G.LexusConfig.AKIFWarnSmoke=(v == true or v == 1); return true end },
            { Key = "AKIF_ESP_HeldGrenade", UI = AliasMap.Switcher, Text = T("   Grenade Held / Cooking Warning"), ExpandHandle = "ModMenu_ESP9_Ex", GetFunc = function() return _G.LexusConfig.AKIFWarnHeldGrenade == true end, SetFunc = function(_,v) _G.LexusConfig.AKIFWarnHeldGrenade=(v == true or v == 1); return true end },
            { Key = "AKIF_ESP9_Layout", UI = AliasMap.Switcher, Text = T("   ESP Footer Layout"), ExpandHandle = "ModMenu_ESP9_Ex",
              SwitcherText = {"Compact", "Detailed"}, SwitcherValue = {1, 2},
              GetFunc = function() return (_G.LexusState.CustomTextData or {}).AKIF_ESPLayoutMode or 2 end,
              SetFunc = function(_,v) _G.LexusState.CustomTextData.AKIF_ESPLayoutMode=v; return true end },
            { Key = "ModMenu_ESP9_HP", UI = AliasMap.Switcher, Text = T("   Show Health Bar"), ExpandHandle = "ModMenu_ESP9_Ex", GetFunc = function() return _G.LexusConfig.Esp9_HP end, SetFunc = function(c,v) _G.LexusConfig.Esp9_HP = v return true end },
            { Key = "ModMenu_ESP9_Team", UI = AliasMap.Switcher, Text = T("   Show Team Color Box"), ExpandHandle = "ModMenu_ESP9_Ex", GetFunc = function() return _G.LexusConfig.Esp9_Team end, SetFunc = function(c,v) _G.LexusConfig.Esp9_Team = v return true end },
            { Key = "ModMenu_ESP9_Line", UI = AliasMap.Switcher, Text = T("   Show Snapline"), ExpandHandle = "ModMenu_ESP9_Ex", GetFunc = function() return _G.LexusConfig.Esp9_Line end, SetFunc = function(c,v) _G.LexusConfig.Esp9_Line = v return true end },
            { Key = "AKIF_ESP_RangeMeters", UI = AliasMap.Slider, Text = T("   ESP Range (100 - 600m)"), ExpandHandle = "ModMenu_ESP9_Ex",
              MinValue = 100, MaxValue = 600, Min = 100, Max = 600,
              GetFunc = function() return (_G.LexusState.CustomTextData or {}).AKIF_ESPRangeMeters or 300 end,
              SetFunc = function(_,v)
                  _G.LexusState.CustomTextData.AKIF_ESPRangeMeters = math.max(100, math.min(600, tonumber(v) or 300))
                  _G.LexusState.DirtyConfig = true
                  return true
              end },
            { Key = "ModMenu_ESP9_Skeleton", UI = AliasMap.Switcher, Text = T("   Show Skeleton (may lag)"), ExpandHandle = "ModMenu_ESP9_Ex", GetFunc = function() return _G.LexusConfig.Esp9_Skeleton end, SetFunc = function(c,v) _G.LexusConfig.Esp9_Skeleton = v return true end },
            { Key = "AKIF_ESP_PlayerColor", UI = AliasMap.Switcher,
              Text = T("Player ESP Color (Default: Red)"),
              SwitcherText = {"Red","White","Yellow","Green","Cyan","Blue","Purple"},
              SwitcherValue = {1,2,3,4,5,6,7},
              GetFunc = function() return (_G.LexusState.CustomTextData and _G.LexusState.CustomTextData.AKIF_PlayerESPColor) or 1 end,
              SetFunc = function(_,v) _G.LexusState.CustomTextData.AKIF_PlayerESPColor = v return true end },
            { Key = "AKIF_ESP_BotColor", UI = AliasMap.Switcher,
              Text = T("Bot ESP Color (Default: Green)"),
              SwitcherText = {"Red","White","Yellow","Green","Cyan","Blue","Purple"},
              SwitcherValue = {1,2,3,4,5,6,7},
              GetFunc = function() return (_G.LexusState.CustomTextData and _G.LexusState.CustomTextData.AKIF_BotESPColor) or 4 end,
              SetFunc = function(_,v) _G.LexusState.CustomTextData.AKIF_BotESPColor = v return true end },
            { Key = "AKIF_Tools_Header", UI = AliasMap.Title, Text = T("- AKIF SETTINGS") },
            { Key = "AKIF_ResetSavedSettings", UI = AliasMap.Switcher,
              Text = T("RESET SAVED SETTINGS (confirmation)"),
              GetFunc = function() return false end,
              SetFunc = function(_,v)
                  if v then _G.AKIFConfirmResetMenuSettings() end
                  return true
              end },
            { Key = "ModMenu_ESP7_Ex", UI = AliasMap.TitleSwitcher, Text = T("ESP (Enemy Info)"), ExpandIndex = 0, GetFunc = function() return _G.LexusConfig.EspLoai7 end, SetFunc = function(c,v) _G.LexusConfig.EspLoai7 = v return true end },
            { Key = "ModMenu_ESP7_SoLuong", UI = AliasMap.Switcher, Text = T("   Enemy Range"), ExpandHandle = "ModMenu_ESP7_Ex", GetFunc = function() return _G.LexusConfig.Esp7_SoLuong end, SetFunc = function(c,v) _G.LexusConfig.Esp7_SoLuong = v return true end },
            { Key = "ModMenu_ESP5", UI = AliasMap.Switcher, Text = T("ESP BOX"), GetFunc = function() return _G.LexusConfig.EspLoai5 end, SetFunc = function(c,v) _G.LexusConfig.EspLoai5 = v return true end },
            { Key = "ModMenu_ColorBodyNew", UI = AliasMap.Switcher, Text = T("ENGINE CHAMS (Red/Green)"), GetFunc = function() return _G.LexusConfig.ColorBodyNew end, SetFunc = function(c,v) _G.LexusConfig.ColorBodyNew = v return true end },
        }

        local StackCombat = {
            { Key = "ModMenu_FakeHWID", UI = AliasMap.Switcher, Text = T("Fake HWID (Anti-Ban)"), GetFunc = function() return _G.LexusConfig.FakeHWID end, SetFunc = function(c,v) _G.LexusConfig.FakeHWID = v return true end },
            { Key = "ModMenu_Ipad_Ex", UI = AliasMap.TitleSwitcher, Text = T("IPAD VIEW"), ExpandIndex = 0, GetFunc = function() return _G.LexusConfig.IpadView end, SetFunc = function(c,v) _G.LexusConfig.IpadView = v return true end },
            { Key = "ModMenu_Ipad_FOV", UI = AliasMap.Slider, Text = T("   FOV"), ExpandHandle = "ModMenu_Ipad_Ex", MinValue = 1, MaxValue = 100, min = 1, max = 100, GetFunc = function() return (_G.LexusState.CustomTextData.IpadViewFOV or 120) - 90 end, SetFunc = function(c,v) _G.LexusState.CustomTextData.IpadViewFOV = 90 + v return true end },

            { Key = "ModMenu_NoRecoil", UI = AliasMap.TitleSwitcher, Text = T("NO RECOIL"), ExpandIndex = 0, GetFunc = function() return _G.LexusConfig.NoRecoilEnabled end, SetFunc = function(c,v) _G.LexusConfig.NoRecoilEnabled = v; _G.LastRecoilState = nil return true end },
            { Key = "ModMenu_RecoilReduction", UI = AliasMap.Slider, Text = T("   Recoil Reduction"), ExpandHandle = "ModMenu_NoRecoil", MinValue = 0, MaxValue = 100, GetFunc = function() return _G.LexusConfig.RecoilReduction or 100 end, SetFunc = function(c,v) _G.LexusConfig.RecoilReduction = v; _G.LastRecoilState = nil return true end },
        }

        local StackSkin = {
            { Key = "ModMenu_ModSkin", UI = AliasMap.TitleSwitcher, Text = T("MOD SKIN ON/OFF"), ExpandIndex = 0, GetFunc = function() return _G.LexusConfig.ModSkin end, SetFunc = function(c,v) _G.LexusConfig.ModSkin = v return true end },

            { Key = "ModMenu_Skin_Suit", UI = AliasMap.Slider, Text = T("   Suit Skin"), ExpandHandle = "ModMenu_ModSkin", MinValue = 1, MaxValue = 80, GetFunc = function() return _G.LexusState.CustomTextData.SkinSuit or 1 end, SetFunc = function(c,v) _G.LexusState.CustomTextData.SkinSuit = v; if _G.OutfitSkins and _G.OutfitSkins.Suit[v] then _G.OutfitMap.Suit = _G.OutfitSkins.Suit[v] end; _G.LexusState.DirtyConfig = true return true end },
            { Key = "ModMenu_Skin_Bag", UI = AliasMap.Slider, Text = T("   Bag Skin"), ExpandHandle = "ModMenu_ModSkin", MinValue = 1, MaxValue = 15, GetFunc = function() return _G.LexusState.CustomTextData.SkinBag or 1 end, SetFunc = function(c,v) _G.LexusState.CustomTextData.SkinBag = v; if _G.OutfitSkins and _G.OutfitSkins.Bag[v] then _G.OutfitMap.Bag = _G.OutfitSkins.Bag[v] end; _G.LexusState.DirtyConfig = true return true end },
            { Key = "ModMenu_Skin_Helmet", UI = AliasMap.Slider, Text = T("   Helmet Skin"), ExpandHandle = "ModMenu_ModSkin", MinValue = 1, MaxValue = 11, GetFunc = function() return _G.LexusState.CustomTextData.SkinHelmet or 1 end, SetFunc = function(c,v) _G.LexusState.CustomTextData.SkinHelmet = v; if _G.OutfitSkins and _G.OutfitSkins.Helmet[v] then _G.OutfitMap.Helmet = _G.OutfitSkins.Helmet[v] end; _G.LexusState.DirtyConfig = true return true end },

            { Key = "ModMenu_Skin_M416", UI = AliasMap.Slider, Text = T("   M416 Skin"), ExpandHandle = "ModMenu_ModSkin", MinValue = 1, MaxValue = 8, GetFunc = function() return _G.LexusState.CustomTextData.SkinM416 or 1 end, SetFunc = function(c,v) _G.LexusState.CustomTextData.SkinM416 = v; if _G.skinIdMappings[101004] and _G.skinIdMappings[101004][v] then _G.WeaponSkinMap[101004] = _G.skinIdMappings[101004][v] end; _G.LexusState.DirtyConfig = true return true end },
            { Key = "ModMenu_Skin_AKM", UI = AliasMap.Slider, Text = T("   AKM Skin"), ExpandHandle = "ModMenu_ModSkin", MinValue = 1, MaxValue = 8, GetFunc = function() return _G.LexusState.CustomTextData.SkinAKM or 1 end, SetFunc = function(c,v) _G.LexusState.CustomTextData.SkinAKM = v; if _G.skinIdMappings[101001] and _G.skinIdMappings[101001][v] then _G.WeaponSkinMap[101001] = _G.skinIdMappings[101001][v] end; _G.LexusState.DirtyConfig = true return true end },
            { Key = "ModMenu_Skin_SCAR", UI = AliasMap.Slider, Text = T("   SCAR Skin"), ExpandHandle = "ModMenu_ModSkin", MinValue = 1, MaxValue = 8, GetFunc = function() return _G.LexusState.CustomTextData.SkinSCAR or 1 end, SetFunc = function(c,v) _G.LexusState.CustomTextData.SkinSCAR = v; if _G.skinIdMappings[101003] and _G.skinIdMappings[101003][v] then _G.WeaponSkinMap[101003] = _G.skinIdMappings[101003][v] end; _G.LexusState.DirtyConfig = true return true end },
            { Key = "ModMenu_Skin_M762", UI = AliasMap.Slider, Text = T("   M762 Skin"), ExpandHandle = "ModMenu_ModSkin", MinValue = 1, MaxValue = 8, GetFunc = function() return _G.LexusState.CustomTextData.SkinM762 or 1 end, SetFunc = function(c,v) _G.LexusState.CustomTextData.SkinM762 = v; if _G.skinIdMappings[101008] and _G.skinIdMappings[101008][v] then _G.WeaponSkinMap[101008] = _G.skinIdMappings[101008][v] end; _G.LexusState.DirtyConfig = true return true end },
            { Key = "ModMenu_Skin_AUG", UI = AliasMap.Slider, Text = T("   AUG Skin"), ExpandHandle = "ModMenu_ModSkin", MinValue = 1, MaxValue = 7, GetFunc = function() return _G.LexusState.CustomTextData.SkinAUG or 1 end, SetFunc = function(c,v) _G.LexusState.CustomTextData.SkinAUG = v; if _G.skinIdMappings[101006] and _G.skinIdMappings[101006][v] then _G.WeaponSkinMap[101006] = _G.skinIdMappings[101006][v] end; _G.LexusState.DirtyConfig = true return true end },
            { Key = "ModMenu_Skin_UMP", UI = AliasMap.Slider, Text = T("   UMP Skin"), ExpandHandle = "ModMenu_ModSkin", MinValue = 1, MaxValue = 5, GetFunc = function() return _G.LexusState.CustomTextData.SkinUMP or 1 end, SetFunc = function(c,v) _G.LexusState.CustomTextData.SkinUMP = v; if _G.skinIdMappings[102002] and _G.skinIdMappings[102002][v] then _G.WeaponSkinMap[102002] = _G.skinIdMappings[102002][v] end; _G.LexusState.DirtyConfig = true return true end },
            { Key = "ModMenu_Skin_UZI", UI = AliasMap.Slider, Text = T("   UZI Skin"), ExpandHandle = "ModMenu_ModSkin", MinValue = 1, MaxValue = 2, GetFunc = function() return _G.LexusState.CustomTextData.SkinUZI or 1 end, SetFunc = function(c,v) _G.LexusState.CustomTextData.SkinUZI = v; if _G.skinIdMappings[102001] and _G.skinIdMappings[102001][v] then _G.WeaponSkinMap[102001] = _G.skinIdMappings[102001][v] end; _G.LexusState.DirtyConfig = true return true end },
            { Key = "ModMenu_Skin_Groza", UI = AliasMap.Slider, Text = T("   Groza Skin"), ExpandHandle = "ModMenu_ModSkin", MinValue = 1, MaxValue = 2, GetFunc = function() return _G.LexusState.CustomTextData.SkinGroza or 1 end, SetFunc = function(c,v) _G.LexusState.CustomTextData.SkinGroza = v; if _G.skinIdMappings[101005] and _G.skinIdMappings[101005][v] then _G.WeaponSkinMap[101005] = _G.skinIdMappings[101005][v] end; _G.LexusState.DirtyConfig = true return true end },
            { Key = "ModMenu_Skin_S12K", UI = AliasMap.Slider, Text = T("   S12K Skin"), ExpandHandle = "ModMenu_ModSkin", MinValue = 1, MaxValue = 2, GetFunc = function() return _G.LexusState.CustomTextData.SkinS12K or 1 end, SetFunc = function(c,v) _G.LexusState.CustomTextData.SkinS12K = v; if _G.skinIdMappings[104003] and _G.skinIdMappings[104003][v] then _G.WeaponSkinMap[104003] = _G.skinIdMappings[104003][v] end; _G.LexusState.DirtyConfig = true return true end },
            { Key = "ModMenu_Skin_DBS", UI = AliasMap.Slider, Text = T("   DBS Skin"), ExpandHandle = "ModMenu_ModSkin", MinValue = 1, MaxValue = 3, GetFunc = function() return _G.LexusState.CustomTextData.SkinDBS or 1 end, SetFunc = function(c,v) _G.LexusState.CustomTextData.SkinDBS = v; if _G.skinIdMappings[104004] and _G.skinIdMappings[104004][v] then _G.WeaponSkinMap[104004] = _G.skinIdMappings[104004][v] end; _G.LexusState.DirtyConfig = true return true end },
            { Key = "ModMenu_Skin_ASM", UI = AliasMap.Slider, Text = T("   ASM Gen8 Skin"), ExpandHandle = "ModMenu_ModSkin", MinValue = 1, MaxValue = 2, GetFunc = function() return _G.LexusState.CustomTextData.SkinASM or 1 end, SetFunc = function(c,v) _G.LexusState.CustomTextData.SkinASM = v; if _G.skinIdMappings[101101] and _G.skinIdMappings[101101][v] then _G.WeaponSkinMap[101101] = _G.skinIdMappings[101101][v] end; _G.LexusState.DirtyConfig = true return true end },
            { Key = "ModMenu_Skin_QBZ", UI = AliasMap.Slider, Text = T("   QBZ Skin"), ExpandHandle = "ModMenu_ModSkin", MinValue = 1, MaxValue = 2, GetFunc = function() return _G.LexusState.CustomTextData.SkinQBZ or 1 end, SetFunc = function(c,v) _G.LexusState.CustomTextData.SkinQBZ = v; if _G.skinIdMappings[101007] and _G.skinIdMappings[101007][v] then _G.WeaponSkinMap[101007] = _G.skinIdMappings[101007][v] end; _G.LexusState.DirtyConfig = true return true end },
            { Key = "ModMenu_Skin_Honey", UI = AliasMap.Slider, Text = T("   Honey Badger Skin"), ExpandHandle = "ModMenu_ModSkin", MinValue = 1, MaxValue = 2, GetFunc = function() return _G.LexusState.CustomTextData.SkinHoney or 1 end, SetFunc = function(c,v) _G.LexusState.CustomTextData.SkinHoney = v; if _G.skinIdMappings[101012] and _G.skinIdMappings[101012][v] then _G.WeaponSkinMap[101012] = _G.skinIdMappings[101012][v] end; _G.LexusState.DirtyConfig = true return true end },
            { Key = "ModMenu_Skin_M16A4", UI = AliasMap.Slider, Text = T("   M16A4 Skin"), ExpandHandle = "ModMenu_ModSkin", MinValue = 1, MaxValue = 2, GetFunc = function() return _G.LexusState.CustomTextData.SkinM16A4 or 1 end, SetFunc = function(c,v) _G.LexusState.CustomTextData.SkinM16A4 = v; if _G.skinIdMappings[101002] and _G.skinIdMappings[101002][v] then _G.WeaponSkinMap[101002] = _G.skinIdMappings[101002][v] end; _G.LexusState.DirtyConfig = true return true end },
            { Key = "ModMenu_Skin_ACE32", UI = AliasMap.Slider, Text = T("   ACE32 Skin"), ExpandHandle = "ModMenu_ModSkin", MinValue = 1, MaxValue = 2, GetFunc = function() return _G.LexusState.CustomTextData.SkinACE32 or 1 end, SetFunc = function(c,v) _G.LexusState.CustomTextData.SkinACE32 = v; if _G.skinIdMappings[101102] and _G.skinIdMappings[101102][v] then _G.WeaponSkinMap[101102] = _G.skinIdMappings[101102][v] end; _G.LexusState.DirtyConfig = true return true end },
            { Key = "ModMenu_Skin_Kar98k", UI = AliasMap.Slider, Text = T("   Kar98k Skin"), ExpandHandle = "ModMenu_ModSkin", MinValue = 1, MaxValue = 2, GetFunc = function() return _G.LexusState.CustomTextData.SkinKar98k or 1 end, SetFunc = function(c,v) _G.LexusState.CustomTextData.SkinKar98k = v; if _G.skinIdMappings[103001] and _G.skinIdMappings[103001][v] then _G.WeaponSkinMap[103001] = _G.skinIdMappings[103001][v] end; _G.LexusState.DirtyConfig = true return true end },
            { Key = "ModMenu_Skin_M24", UI = AliasMap.Slider, Text = T("   M24 Skin"), ExpandHandle = "ModMenu_ModSkin", MinValue = 1, MaxValue = 2, GetFunc = function() return _G.LexusState.CustomTextData.SkinM24 or 1 end, SetFunc = function(c,v) _G.LexusState.CustomTextData.SkinM24 = v; if _G.skinIdMappings[103002] and _G.skinIdMappings[103002][v] then _G.WeaponSkinMap[103002] = _G.skinIdMappings[103002][v] end; _G.LexusState.DirtyConfig = true return true end },
            { Key = "ModMenu_Skin_AWM", UI = AliasMap.Slider, Text = T("   AWM Skin"), ExpandHandle = "ModMenu_ModSkin", MinValue = 1, MaxValue = 2, GetFunc = function() return _G.LexusState.CustomTextData.SkinAWM or 1 end, SetFunc = function(c,v) _G.LexusState.CustomTextData.SkinAWM = v; if _G.skinIdMappings[103003] and _G.skinIdMappings[103003][v] then _G.WeaponSkinMap[103003] = _G.skinIdMappings[103003][v] end; _G.LexusState.DirtyConfig = true return true end },

            { Key = "ModMenu_Skin_Dacia", UI = AliasMap.Slider, Text = T("   Dacia Skin"), ExpandHandle = "ModMenu_ModSkin", MinValue = 1, MaxValue = 34, GetFunc = function() return _G.LexusState.CustomTextData.SkinDacia or 1 end, SetFunc = function(c,v) _G.LexusState.CustomTextData.SkinDacia = v; if _G.VehicleSkins[1903001] and _G.VehicleSkins[1903001][v] then _G.VehicleSkinMap[1903001] = _G.VehicleSkins[1903001][v] end; _G.LexusState.DirtyConfig = true return true end },
            { Key = "ModMenu_Skin_UAZ", UI = AliasMap.Slider, Text = T("   UAZ Skin"), ExpandHandle = "ModMenu_ModSkin", MinValue = 1, MaxValue = 16, GetFunc = function() return _G.LexusState.CustomTextData.SkinUAZ or 1 end, SetFunc = function(c,v) _G.LexusState.CustomTextData.SkinUAZ = v; if _G.VehicleSkins[1908001] and _G.VehicleSkins[1908001][v] then _G.VehicleSkinMap[1908001] = _G.VehicleSkins[1908001][v] end; _G.LexusState.DirtyConfig = true return true end },
            { Key = "ModMenu_Skin_Coupe", UI = AliasMap.Slider, Text = T("   Coupe Skin"), ExpandHandle = "ModMenu_ModSkin", MinValue = 1, MaxValue = 55, GetFunc = function() return _G.LexusState.CustomTextData.SkinCoupe or 1 end, SetFunc = function(c,v) _G.LexusState.CustomTextData.SkinCoupe = v; if _G.VehicleSkins[1961001] and _G.VehicleSkins[1961001][v] then _G.VehicleSkinMap[1961001] = _G.VehicleSkins[1961001][v] end; _G.LexusState.DirtyConfig = true return true end },
            { Key = "ModMenu_Skin_Buggy", UI = AliasMap.Slider, Text = T("   Buggy Skin"), ExpandHandle = "ModMenu_ModSkin", MinValue = 1, MaxValue = 11, GetFunc = function() return _G.LexusState.CustomTextData.SkinBuggy or 1 end, SetFunc = function(c,v) _G.LexusState.CustomTextData.SkinBuggy = v; if _G.VehicleSkins[1907002] and _G.VehicleSkins[1907002][v] then _G.VehicleSkinMap[1907002] = _G.VehicleSkins[1907002][v] end; _G.LexusState.DirtyConfig = true return true end },
            { Key = "ModMenu_Skin_Mirado", UI = AliasMap.Slider, Text = T("   Mirado Skin"), ExpandHandle = "ModMenu_ModSkin", MinValue = 1, MaxValue = 5, GetFunc = function() return _G.LexusState.CustomTextData.SkinMirado or 1 end, SetFunc = function(c,v) _G.LexusState.CustomTextData.SkinMirado = v; if _G.VehicleSkins[1915004] and _G.VehicleSkins[1915004][v] then _G.VehicleSkinMap[1915004] = _G.VehicleSkins[1915004][v] end; _G.LexusState.DirtyConfig = true return true end },

            { Key = "ModMenu_SkinDeadBox", UI = AliasMap.TitleSwitcher, Text = T("DeadBox Skin"), ExpandIndex = 0, GetFunc = function() return _G.LexusConfig.SkinDeadBox end, SetFunc = function(c,v) _G.LexusConfig.SkinDeadBox = v return true end },
            { Key = "ModMenu_SkinAttachment", UI = AliasMap.TitleSwitcher, Text = T("Attachment Skin"), ExpandIndex = 0, GetFunc = function() return _G.LexusConfig.SkinAttachment end, SetFunc = function(c,v) _G.LexusConfig.SkinAttachment = v return true end },
        }

        SettingPageDefine.ModMenu = {
            Key = "ModMenu",
            Text = 999000,
            UIKey = "Setting_Page_Privacy",
            Category = {
                { Key = "Cat_ESP", Text = 999001, Stack = StackESP },
                { Key = "Cat_Combat", Text = 999003, Stack = StackCombat },
            }
        }

        table.insert(SettingCatalog, 1, SettingPageDefine.ModMenu)
    end

    local UIManager = _G.UIManager
    if UIManager and not UIManager._IsModMenuHooked then
        local old_ShowUI = UIManager.ShowUI
        UIManager.ShowUI = function(config, ...)
            local args = {...}
            local n = select('#', ...)
            if config and config.keyName then
                local lowerKeyName = string.lower(config.keyName)
                if string.find(lowerKeyName, "setting_main") and not string.find(lowerKeyName, "custom") then
                    local catalog = args[1]
                    if type(catalog) == "table" and catalog[1] and type(catalog[1]) == "table" and catalog[1].Key then
                        local hasModMenu = false
                        for _, page in ipairs(catalog) do
                            if type(page) == "table" and page.Key == "ModMenu" then
                                hasModMenu = true
                                break
                            end
                        end
                        if not hasModMenu then
                            table.insert(catalog, 1, SettingPageDefine.ModMenu)
                        end
                    end
                end
            end
            local table_unpack = table.unpack or unpack
            return old_ShowUI(config, table_unpack(args, 1, n))
        end
        UIManager._IsModMenuHooked = true
    end
end


-- ESPAKIF: isolated four-category UI adapter.
-- Keep the working V2 menu initialization and startup unchanged.
-- Missing gameplay implementations are not installed by this adapter.
local __V2OriginalInitModMenuTab = _G.InitModMenuTab
local function __AddFourLegacyCategories()
    local PageDefine = require("client.logic.NewSetting.SettingPageDefine")
    local Page = PageDefine and PageDefine.ModMenu
    if not Page or type(Page.Category) ~= "table" then
        error("ModMenu page was not created by the base initializer")
    end
    for _, cat in ipairs(Page.Category) do
        if cat.Key == "Cat_AKIF_OLD_V2_WH" then return true end
    end
    local AliasMap = require("client.slua.umg.NewSetting.Item.AliasMap")
    _G.LexusConfig = _G.LexusConfig or {}
    _G.LexusState = _G.LexusState or {}
    _G.LexusState.CustomTextData = _G.LexusState.CustomTextData or {}

        -- Ported legacy menu preferences (UI configuration only).
        -- These do not install the legacy game hooks or security bypasses.
        if _G.LexusConfig.AKIF_WeaponMod_101001_FastScope == nil then _G.LexusConfig.AKIF_WeaponMod_101001_FastScope = false end
        if _G.LexusConfig.AKIF_WeaponMod_101001_FastSwitch == nil then _G.LexusConfig.AKIF_WeaponMod_101001_FastSwitch = false end
        if _G.LexusConfig.AKIF_WeaponMod_101001_FireSpeed == nil then _G.LexusConfig.AKIF_WeaponMod_101001_FireSpeed = false end
        if _G.LexusConfig.AKIF_WeaponMod_101001_InstanHit == nil then _G.LexusConfig.AKIF_WeaponMod_101001_InstanHit = false end
        if _G.LexusConfig.AKIF_WeaponMod_101004_FastScope == nil then _G.LexusConfig.AKIF_WeaponMod_101004_FastScope = false end
        if _G.LexusConfig.AKIF_WeaponMod_101004_FastSwitch == nil then _G.LexusConfig.AKIF_WeaponMod_101004_FastSwitch = false end
        if _G.LexusConfig.AKIF_WeaponMod_101004_FireSpeed == nil then _G.LexusConfig.AKIF_WeaponMod_101004_FireSpeed = false end
        if _G.LexusConfig.AKIF_WeaponMod_101004_InstanHit == nil then _G.LexusConfig.AKIF_WeaponMod_101004_InstanHit = false end
        if _G.LexusConfig.AKIF_WeaponMod_101008_FastScope == nil then _G.LexusConfig.AKIF_WeaponMod_101008_FastScope = false end
        if _G.LexusConfig.AKIF_WeaponMod_101008_FastSwitch == nil then _G.LexusConfig.AKIF_WeaponMod_101008_FastSwitch = false end
        if _G.LexusConfig.AKIF_WeaponMod_101008_FireSpeed == nil then _G.LexusConfig.AKIF_WeaponMod_101008_FireSpeed = false end
        if _G.LexusConfig.AKIF_WeaponMod_101008_InstanHit == nil then _G.LexusConfig.AKIF_WeaponMod_101008_InstanHit = false end
        if _G.LexusConfig.AntiOverheadScopeAll == nil then _G.LexusConfig.AntiOverheadScopeAll = false end
        if _G.LexusConfig.EnableWeaponMod == nil then _G.LexusConfig.EnableWeaponMod = false end
        if _G.LexusConfig.ExpertEnabled == nil then _G.LexusConfig.ExpertEnabled = false end
        if _G.LexusConfig.Wallhack == nil then _G.LexusConfig.Wallhack = false end
        if _G.LexusState.CustomTextData.AKIF_VisibleColor == nil then _G.LexusState.CustomTextData.AKIF_VisibleColor = 4 end
        if _G.LexusState.CustomTextData.AKIF_InvisibleColor == nil then _G.LexusState.CustomTextData.AKIF_InvisibleColor = 1 end
        if _G.LexusState.CustomTextData.AKIF_Brightness == nil then _G.LexusState.CustomTextData.AKIF_Brightness = 25 end
        if _G.LexusState.CustomTextData.AKIF_Glow == nil then _G.LexusState.CustomTextData.AKIF_Glow = 3.0 end

        local StackAKIFOldColor = {
                    { Key = "AKIF_OLD_ModMenu_Skin_Glider_TITLE1", UI = AliasMap.Title, Text = "- Chams Settings" },
                    { Key = "AKIF_OLD_ModMenu_WallColor", UI = AliasMap.Switcher, Text = "Chams (Different colors for visible/hidden)", GetFunc = function() return _G.LexusConfig.Wallhack end, SetFunc = function(c,v)
                        _G.LexusConfig.Wallhack = v
                        _G.LexusConfig.ColorBodyNew = v
                        return true
                    end },
                    { Key = "AKIF_OLD_ModMenu_Skin_Glider_TITLE2", UI = AliasMap.Title, Text = "- Color Settings" },
                    { Key = "AKIF_ChamsColorMode", UI = AliasMap.Switcher, Text = "Chams Color Mode",
                      SwitcherText = {"Visible/Hidden", "Player/Bot"}, SwitcherValue = {1,2},
                      GetFunc = function() return _G.LexusState.CustomTextData.AKIF_ChamsColorMode or 1 end,
                      SetFunc = function(_,v) _G.LexusState.CustomTextData.AKIF_ChamsColorMode = v return true end },
                    { Key = "AKIF_OLD_COLOR_Visible", UI = AliasMap.Switcher, Text = "Visible Color (ESP & Chams)",
                      SwitcherText = {"Red","White","Yellow","Green","Cyan","Blue","Purple"},
                      SwitcherValue = {1,2,3,4,5,6,7},
                      GetFunc = function() return _G.LexusState.CustomTextData.AKIF_VisibleColor end,
                      SetFunc = function(_, v) _G.LexusState.CustomTextData.AKIF_VisibleColor = v; _G.SaveModSettings(); return true end },
                    { Key = "AKIF_OLD_COLOR_Invisible", UI = AliasMap.Switcher, Text = "Hidden Color (ESP & Chams)",
                      SwitcherText = {"Red","White","Yellow","Green","Cyan","Blue","Purple"},
                      SwitcherValue = {1,2,3,4,5,6,7},
                      GetFunc = function() return _G.LexusState.CustomTextData.AKIF_InvisibleColor end,
                      SetFunc = function(_, v) _G.LexusState.CustomTextData.AKIF_InvisibleColor = v; _G.SaveModSettings(); return true end },
                    { Key = "AKIF_OLD_COLOR_Brightness", UI = AliasMap.Slider, Text = "Brightness (1-50)", Min = 1, Max = 50, Step = 1,
                      GetFunc = function() return _G.LexusState.CustomTextData.AKIF_Brightness end,
                      SetFunc = function(_, v) _G.LexusState.CustomTextData.AKIF_Brightness = v; _G.SaveModSettings(); return true end },
                    { Key = "AKIF_OLD_ModMenu_Skin_Glider_TITLE3", UI = AliasMap.Title, Text = "- Other Colors" },
                    { Key = "AKIF_OLD_COLOR_Glow", UI = AliasMap.Slider, Text = "Glow Intensity (0-10) (Chams)", Min = 0, Max = 10, Step = 0.5,
                      GetFunc = function() return _G.LexusState.CustomTextData.AKIF_Glow end,
                      SetFunc = function(_, v) _G.LexusState.CustomTextData.AKIF_Glow = v; _G.SaveModSettings(); return true end },
                    { Key = "AKIF_OLD_ModMenu_WhiteBody", UI = AliasMap.Switcher, Text = "White Body", GetFunc = function() return _G.LexusConfig.WhiteBody end, SetFunc = function(c,v) _G.LexusConfig.WhiteBody = v return true end },
                    { Key = "AKIF_OLD_ModMenu_BlackSky", UI = AliasMap.Switcher, Text = "Black Sky", GetFunc = function() return _G.LexusConfig.BlackSky end, SetFunc = function(c,v) _G.LexusConfig.BlackSky = v return true end }
                }

        local StackAKIFOldAim = {
                    { Key = "AKIF_OLD_ModMenu_Skin_Glider_TITLE5", UI = AliasMap.Title, Text = "- SETTING AIMBOT (NO AIM ASIST)" },
                    { Key = "AKIF_OLD_ModMenu_AT_Ex", UI = AliasMap.TitleSwitcher, Text = "> TOUCH AIMBOT", ExpandIndex = 0, GetFunc = function() return _G.LexusConfig.AimTouchEnable end, SetFunc = function(c,v) _G.LexusConfig.AimTouchEnable = v return true end },
                    -- HIPFIRE
                     { Key = "AKIF_OLD_ModMenu_AT_Hip_Ex", UI = AliasMap.TitleSwitcher, Text = "   > Hipfire Aimbot", ExpandHandle = "AKIF_OLD_ModMenu_AT_Ex", ExpandIndex = 0, GetFunc = function() return _G.LexusConfig.AimTouchHipfire end, SetFunc = function(c,v) _G.LexusConfig.AimTouchHipfire = v return true end },
                    { Key = "AKIF_OLD_ModMenu_AT_Hip_IgKnock", UI = AliasMap.Switcher, Text = "      Ignore Knocked Enemies", ExpandHandle = "AKIF_OLD_ModMenu_AT_Hip_Ex", GetFunc = function() return _G.LexusConfig.AimTouchHipIgKnock end, SetFunc = function(c,v) _G.LexusConfig.AimTouchHipIgKnock = v return true end },
                    { Key = "AKIF_OLD_ModMenu_AT_Hip_IgBot", UI = AliasMap.Switcher, Text = "      Ignore Bots", ExpandHandle = "AKIF_OLD_ModMenu_AT_Hip_Ex", GetFunc = function() return _G.LexusConfig.AimTouchHipIgBot end, SetFunc = function(c,v) _G.LexusConfig.AimTouchHipIgBot = v return true end },
                    { Key = "AKIF_OLD_ModMenu_AT_Hip_Vis", UI = AliasMap.Switcher, Text = "      Visibility Check", ExpandHandle = "AKIF_OLD_ModMenu_AT_Hip_Ex", GetFunc = function() return _G.LexusConfig.AimTouchHipVisCheck end, SetFunc = function(c,v) _G.LexusConfig.AimTouchHipVisCheck = v return true end },
                    { Key = "AKIF_OLD_ModMenu_AT_Hip_Prio", UI = AliasMap.Switcher, Text = "      Aim Terget", ExpandHandle = "AKIF_OLD_ModMenu_AT_Hip_Ex", SwitcherText = {"Crosshair","Distance","HP","HP%"}, SwitcherValue = {1,2,3,4}, GetFunc = function() return _G.LexusState.CustomTextData.AimTouchHipPrio or 1 end, SetFunc = function(c,v) _G.LexusState.CustomTextData.AimTouchHipPrio = v return true end },
                    { Key = "AKIF_OLD_ModMenu_AT_Hip_Bone", UI = AliasMap.Switcher, Text = "      Bone Target", ExpandHandle = "AKIF_OLD_ModMenu_AT_Hip_Ex", SwitcherText = {"Head","Chest","Stomach","Pelvis"}, SwitcherValue = {1,2,3,4}, GetFunc = function() return _G.LexusState.CustomTextData.AimTouchHipBone or 1 end, SetFunc = function(c,v) _G.LexusState.CustomTextData.AimTouchHipBone = v return true end },
                    { Key = "AKIF_OLD_ModMenu_AT_Hip_Cond", UI = AliasMap.Slider, Text = "      Condition ( - 1:Aim when firing 2:Always aim)", ExpandHandle = "AKIF_OLD_ModMenu_AT_Hip_Ex", MinValue = 1, MaxValue = 2, min = 1, max = 2, Min = 1, Max = 2, GetFunc = function() return _G.LexusState.CustomTextData.AimTouchHipCond or 1 end, SetFunc = function(c,v) local val = math.floor(v+0.5); if val < 1 then val = 1 end; if val > 2 then val = 2 end; _G.LexusState.CustomTextData.AimTouchHipCond = val return true end },
                    { Key = "AKIF_OLD_ModMenu_AT_Hip_Spd", UI = AliasMap.Slider, Text = "      Aim / Speed Smooth  (60 perfect)", ExpandHandle = "AKIF_OLD_ModMenu_AT_Hip_Ex", MinValue = 1, MaxValue = 100, min = 1, max = 100, GetFunc = function() return _G.LexusState.CustomTextData.AimTouchHipSpeed or 50 end, SetFunc = function(c,v) _G.LexusState.CustomTextData.AimTouchHipSpeed = v return true end },
                    { Key = "AKIF_OLD_ModMenu_AT_Hip_FOV", UI = AliasMap.Slider, Text = "      FOV Range (20 perfect)", ExpandHandle = "AKIF_OLD_ModMenu_AT_Hip_Ex", MinValue = 1, MaxValue = 100, min = 1, max = 100, GetFunc = function() return _G.LexusState.CustomTextData.AimTouchHipFOV or 30 end, SetFunc = function(c,v) _G.LexusState.CustomTextData.AimTouchHipFOV = v return true end },
                    { Key = "AKIF_OLD_ModMenu_AT_Hip_Dist", UI = AliasMap.Slider, Text = "      Distance (40 safe)", ExpandHandle = "AKIF_OLD_ModMenu_AT_Hip_Ex", MinValue = 1, MaxValue = 100, min = 1, max = 100, GetFunc = function() return math.floor((_G.LexusState.CustomTextData.AimTouchHipDist or 250) / 5) end, SetFunc = function(c,v) _G.LexusState.CustomTextData.AimTouchHipDist = v * 5 return true end },
                    -- SCOPE ALL
                    { Key = "AKIF_OLD_ModMenu_AT_ScopeAll_Ex", UI = AliasMap.TitleSwitcher, Text = "   > Scoped Aimbot (All Weapons - Set up, toggle scope off/on)", ExpandHandle = "AKIF_OLD_ModMenu_AT_Ex", ExpandIndex = 0, GetFunc = function() return _G.LexusConfig.AimTouchScopeAll end, SetFunc = function(c,v) _G.LexusConfig.AimTouchScopeAll = v return true end },
                    { Key = "AKIF_OLD_ModMenu_AT_ScopeAll_IgKnock", UI = AliasMap.Switcher, Text = "      Ignore Knocked Enemies", ExpandHandle = "AKIF_OLD_ModMenu_AT_ScopeAll_Ex", GetFunc = function() return _G.LexusConfig.AimTouchScopeIgKnock end, SetFunc = function(c,v) _G.LexusConfig.AimTouchScopeIgKnock = v return true end },
                    { Key = "AKIF_OLD_ModMenu_AT_ScopeAll_IgBot", UI = AliasMap.Switcher, Text = "      Ignore Bots", ExpandHandle = "AKIF_OLD_ModMenu_AT_ScopeAll_Ex", GetFunc = function() return _G.LexusConfig.AimTouchScopeIgBot end, SetFunc = function(c,v) _G.LexusConfig.AimTouchScopeIgBot = v return true end },
                    { Key = "AKIF_OLD_ModMenu_AT_ScopeAll_Vis", UI = AliasMap.Switcher, Text = "      Visibility Check", ExpandHandle = "AKIF_OLD_ModMenu_AT_ScopeAll_Ex", GetFunc = function() return _G.LexusConfig.AimTouchScopeVisCheck end, SetFunc = function(c,v) _G.LexusConfig.AimTouchScopeVisCheck = v return true end },
                    { Key = "AKIF_OLD_ModMenu_AT_ScopeAll_Prio", UI = AliasMap.Switcher, Text = "      Scope Terget", ExpandHandle = "AKIF_OLD_ModMenu_AT_ScopeAll_Ex", SwitcherText = {"Crosshair","Distance","HP","HP%"}, SwitcherValue = {1,2,3,4}, GetFunc = function() return _G.LexusState.CustomTextData.AimTouchScopePrio or 1 end, SetFunc = function(c,v) _G.LexusState.CustomTextData.AimTouchScopePrio = v return true end },
                    { Key = "AKIF_OLD_ModMenu_AT_ScopeAll_Bone", UI = AliasMap.Switcher, Text = "      Bone Target ", ExpandHandle = "AKIF_OLD_ModMenu_AT_ScopeAll_Ex", SwitcherText = {"Head","Chest","Stomach","Pelvis"}, SwitcherValue = {1,2,3,4}, GetFunc = function() return _G.LexusState.CustomTextData.AimTouchScopeBone or 2 end, SetFunc = function(c,v) _G.LexusState.CustomTextData.AimTouchScopeBone = v return true end },
                    { Key = "AKIF_OLD_ModMenu_AT_ScopeAll_Cond", UI = AliasMap.Slider, Text = "      Condition (1:Aim when firing 2:Always aim)", ExpandHandle = "AKIF_OLD_ModMenu_AT_ScopeAll_Ex", MinValue = 1, MaxValue = 2, min = 1, max = 2, Min = 1, Max = 2, GetFunc = function() return _G.LexusState.CustomTextData.AimTouchScopeCond or 1 end, SetFunc = function(c,v) local val = math.floor(v+0.5); if val < 1 then val = 1 end; if val > 2 then val = 2 end; _G.LexusState.CustomTextData.AimTouchScopeCond = val return true end },
                    { Key = "AKIF_OLD_ModMenu_AT_ScopeAll_Spd", UI = AliasMap.Slider, Text = "      Scope Aim/ Speed (70 perfect)", ExpandHandle = "AKIF_OLD_ModMenu_AT_ScopeAll_Ex", MinValue = 1, MaxValue = 100, min = 1, max = 100, GetFunc = function() return _G.LexusState.CustomTextData.AimTouchScopeSpeed or 40 end, SetFunc = function(c,v) _G.LexusState.CustomTextData.AimTouchScopeSpeed = v return true end },
                    { Key = "AKIF_OLD_ModMenu_AT_ScopeAll_FOV", UI = AliasMap.Slider, Text = "      FOV Range (20 safe)", ExpandHandle = "AKIF_OLD_ModMenu_AT_ScopeAll_Ex", MinValue = 1, MaxValue = 100, min = 1, max = 100, GetFunc = function() return _G.LexusState.CustomTextData.AimTouchScopeFOV or 20 end, SetFunc = function(c,v) _G.LexusState.CustomTextData.AimTouchScopeFOV = v return true end },
                    { Key = "AKIF_OLD_ModMenu_AT_ScopeAll_Dist", UI = AliasMap.Slider, Text = "      Distance (50 safe)", ExpandHandle = "AKIF_OLD_ModMenu_AT_ScopeAll_Ex", MinValue = 1, MaxValue = 100, min = 1, max = 100, GetFunc = function() return math.floor((_G.LexusState.CustomTextData.AimTouchScopeDist or 300) / 5) end, SetFunc = function(c,v) _G.LexusState.CustomTextData.AimTouchScopeDist = v * 5 return true end },
                    { Key = "AKIF_OLD_ModMenu_AT_ScopeAll_Pred", UI = AliasMap.Slider, Text = "      Scope Movement Prediction ", ExpandHandle = "AKIF_OLD_ModMenu_AT_ScopeAll_Ex", MinValue = 0, MaxValue = 100, min = 0, max = 100, GetFunc = function() return _G.LexusState.CustomTextData.AimTouchScopePred or 0 end, SetFunc = function(c,v) _G.LexusState.CustomTextData.AimTouchScopePred = v return true end },
                    { Key = "AKIF_OLD_ModMenu_AT_ScopeAll_Recoil", UI = AliasMap.Slider, Text = "      Recoil level (set 3-4% is good for long range)", ExpandHandle = "AKIF_OLD_ModMenu_AT_ScopeAll_Ex", MinValue = 0, MaxValue = 50, min = 0, max = 50, GetFunc = function() return _G.LexusState.CustomTextData.AimTouchScopeRecoil or 3 end, SetFunc = function(c,v) _G.LexusState.CustomTextData.AimTouchScopeRecoil = v return true end },
                    { Key = "AKIF_OLD_ModMenu_AT_ScopeAll_VerticalFix", UI = AliasMap.Slider, Text = "      Long Range Vertical Fix (50=Normal, lower=Down)", ExpandHandle = "AKIF_OLD_ModMenu_AT_ScopeAll_Ex", MinValue = 0, MaxValue = 100, min = 0, max = 100, GetFunc = function() return _G.LexusState.CustomTextData.AimTouchLongRangeVerticalFix or 50 end, SetFunc = function(c,v) _G.LexusState.CustomTextData.AimTouchLongRangeVerticalFix = math.max(0, math.min(100, math.floor(v+0.5))); return true end },
                    { Key = "AKIF_OLD_ModMenu_AT_ScopeAll_AntiOverhead", UI = AliasMap.Switcher, Text = "      Anti Overhead (No Recoil/Shake)", ExpandHandle = "AKIF_OLD_ModMenu_AT_ScopeAll_Ex", GetFunc = function() return _G.LexusConfig.AntiOverheadScopeAll end, SetFunc = function(c,v) _G.LexusConfig.AntiOverheadScopeAll = v return true end },
                      -- SHOTGUN
                    { Key = "AKIF_OLD_ModMenu_AT_SG_Ex", UI = AliasMap.TitleSwitcher, Text = "   > Shotgun Aimbot ", ExpandHandle = "AKIF_OLD_ModMenu_AT_Ex", ExpandIndex = 0, GetFunc = function() return _G.LexusConfig.AimTouchSG end, SetFunc = function(c,v) _G.LexusConfig.AimTouchSG = v return true end },
                    { Key = "AKIF_OLD_ModMenu_AT_SG_AutoFire", UI = AliasMap.Switcher, Text = "      Auto Fire (may cause damage bug if not firing manually)", ExpandHandle = "AKIF_OLD_ModMenu_AT_SG_Ex", GetFunc = function() return _G.LexusConfig.AimTouchSGAutoFire end, SetFunc = function(c,v) _G.LexusConfig.AimTouchSGAutoFire = v return true end },
                    { Key = "AKIF_OLD_ModMenu_AT_SG_IgKnock", UI = AliasMap.Switcher, Text = "      Ignore Knocked Enemies", ExpandHandle = "AKIF_OLD_ModMenu_AT_SG_Ex", GetFunc = function() return _G.LexusConfig.AimTouchSGIgKnock end, SetFunc = function(c,v) _G.LexusConfig.AimTouchSGIgKnock = v return true end },
                    { Key = "AKIF_OLD_ModMenu_AT_SG_IgBot", UI = AliasMap.Switcher, Text = "      Ignore Bots", ExpandHandle = "AKIF_OLD_ModMenu_AT_SG_Ex", GetFunc = function() return _G.LexusConfig.AimTouchSGIgBot end, SetFunc = function(c,v) _G.LexusConfig.AimTouchSGIgBot = v return true end },
                    { Key = "AKIF_OLD_ModMenu_AT_SG_Vis", UI = AliasMap.Switcher, Text = "      Visibility Check", ExpandHandle = "AKIF_OLD_ModMenu_AT_SG_Ex", GetFunc = function() return _G.LexusConfig.AimTouchSGVisCheck end, SetFunc = function(c,v) _G.LexusConfig.AimTouchSGVisCheck = v return true end },
                    { Key = "AKIF_OLD_ModMenu_AT_SG_Prio", UI = AliasMap.Switcher, Text = "      Priority (Prioritas)", ExpandHandle = "AKIF_OLD_ModMenu_AT_SG_Ex", SwitcherText = {"Center","Distance","HP","HP%"}, SwitcherValue = {1,2,3,4}, GetFunc = function() return _G.LexusState.CustomTextData.AimTouchSGPrio or 1 end, SetFunc = function(c,v) _G.LexusState.CustomTextData.AimTouchSGPrio = v return true end },
                    { Key = "AKIF_OLD_ModMenu_AT_SG_Bone", UI = AliasMap.Switcher, Text = "      Bone Target", ExpandHandle = "AKIF_OLD_ModMenu_AT_SG_Ex", SwitcherText = {"Head","Chest","Stomach","Pelvis"}, SwitcherValue = {1,2,3,4}, GetFunc = function() return _G.LexusState.CustomTextData.AimTouchSGBone or 2 end, SetFunc = function(c,v) _G.LexusState.CustomTextData.AimTouchSGBone = v return true end },
                    { Key = "AKIF_OLD_ModMenu_AT_SG_Cond", UI = AliasMap.Slider, Text = "      Condition (1:Aim when firing 2:Always aim)", ExpandHandle = "AKIF_OLD_ModMenu_AT_SG_Ex", MinValue = 1, MaxValue = 2, min = 1, max = 2, Min = 1, Max = 2, GetFunc = function() return _G.LexusState.CustomTextData.AimTouchSGCond or 1 end, SetFunc = function(c,v) local val = math.floor(v+0.5); if val < 1 then val = 1 end; if val > 2 then val = 2 end; _G.LexusState.CustomTextData.AimTouchSGCond = val return true end },
                    { Key = "AKIF_OLD_ModMenu_AT_SG_Spd", UI = AliasMap.Slider, Text = "      Smoothing / Speed (1-100)", ExpandHandle = "AKIF_OLD_ModMenu_AT_SG_Ex", MinValue = 1, MaxValue = 100, min = 1, max = 100, GetFunc = function() return _G.LexusState.CustomTextData.AimTouchSGSpeed or 80 end, SetFunc = function(c,v) _G.LexusState.CustomTextData.AimTouchSGSpeed = v return true end },
                    { Key = "AKIF_OLD_ModMenu_AT_SG_FOV", UI = AliasMap.Slider, Text = "      FOV Range (1-100)", ExpandHandle = "AKIF_OLD_ModMenu_AT_SG_Ex", MinValue = 1, MaxValue = 100, min = 1, max = 100, GetFunc = function() return _G.LexusState.CustomTextData.AimTouchSGFOV or 40 end, SetFunc = function(c,v) _G.LexusState.CustomTextData.AimTouchSGFOV = v return true end },
                    { Key = "AKIF_OLD_ModMenu_AT_SG_Dist", UI = AliasMap.Slider, Text = "      Distance (1-100m)", ExpandHandle = "AKIF_OLD_ModMenu_AT_SG_Ex", MinValue = 1, MaxValue = 100, min = 1, max = 100, GetFunc = function() return _G.LexusState.CustomTextData.AimTouchSGDist or 30 end, SetFunc = function(c,v) _G.LexusState.CustomTextData.AimTouchSGDist = v return true end },
                    -- SNIPER
                    { Key = "AKIF_OLD_ModMenu_AT_Sniper_Ex", UI = AliasMap.TitleSwitcher, Text = "   > Scoped Aimbot (Sniper Rifles Only)", ExpandHandle = "AKIF_OLD_ModMenu_AT_Ex", ExpandIndex = 0, GetFunc = function() return _G.LexusConfig.AimTouchScopeSniper end, SetFunc = function(c,v) _G.LexusConfig.AimTouchScopeSniper = v return true end },
                    { Key = "AKIF_OLD_ModMenu_AT_Sniper_IgKnock", UI = AliasMap.Switcher, Text = "      Ignore Knocked Enemies", ExpandHandle = "AKIF_OLD_ModMenu_AT_Sniper_Ex", GetFunc = function() return _G.LexusConfig.AimTouchSniperIgKnock end, SetFunc = function(c,v) _G.LexusConfig.AimTouchSniperIgKnock = v return true end },
                    { Key = "AKIF_OLD_ModMenu_AT_Sniper_IgBot", UI = AliasMap.Switcher, Text = "      Ignore Bots", ExpandHandle = "AKIF_OLD_ModMenu_AT_Sniper_Ex", GetFunc = function() return _G.LexusConfig.AimTouchSniperIgBot end, SetFunc = function(c,v) _G.LexusConfig.AimTouchSniperIgBot = v return true end },
                    { Key = "AKIF_OLD_ModMenu_AT_Sniper_Vis", UI = AliasMap.Switcher, Text = "      Visibility Check", ExpandHandle = "AKIF_OLD_ModMenu_AT_Sniper_Ex", GetFunc = function() return _G.LexusConfig.AimTouchSniperVisCheck end, SetFunc = function(c,v) _G.LexusConfig.AimTouchSniperVisCheck = v return true end },
                    { Key = "AKIF_OLD_ModMenu_AT_Sniper_Prio", UI = AliasMap.Switcher, Text = "      Priority (Prioritas)", ExpandHandle = "AKIF_OLD_ModMenu_AT_Sniper_Ex", SwitcherText = {"Center","Distance","HP","HP%"}, SwitcherValue = {1,2,3,4}, GetFunc = function() return _G.LexusState.CustomTextData.AimTouchSniperPrio or 1 end, SetFunc = function(c,v) _G.LexusState.CustomTextData.AimTouchSniperPrio = v return true end },
                    { Key = "AKIF_OLD_ModMenu_AT_Sniper_Bone", UI = AliasMap.Switcher, Text = "      Bone Target", ExpandHandle = "AKIF_OLD_ModMenu_AT_Sniper_Ex", SwitcherText = {"Head","Chest","Stomach","Pelvis"}, SwitcherValue = {1,2,3,4}, GetFunc = function() return _G.LexusState.CustomTextData.AimTouchSniperBone or 1 end, SetFunc = function(c,v) _G.LexusState.CustomTextData.AimTouchSniperBone = v return true end },
                    { Key = "AKIF_OLD_ModMenu_AT_Sniper_Cond", UI = AliasMap.Slider, Text = "      Condition (1:Aim when firing 2:Always aim)", ExpandHandle = "AKIF_OLD_ModMenu_AT_Sniper_Ex", MinValue = 1, MaxValue = 2, min = 1, max = 2, Min = 1, Max = 2, GetFunc = function() return _G.LexusState.CustomTextData.AimTouchSniperCond or 2 end, SetFunc = function(c,v) local val = math.floor(v+0.5); if val < 1 then val = 1 end; if val > 2 then val = 2 end; _G.LexusState.CustomTextData.AimTouchSniperCond = val return true end },
                    { Key = "AKIF_OLD_ModMenu_AT_Sniper_Spd", UI = AliasMap.Slider, Text = "      Smoothing / Speed (1-100)", ExpandHandle = "AKIF_OLD_ModMenu_AT_Sniper_Ex", MinValue = 1, MaxValue = 100, min = 1, max = 100, GetFunc = function() return _G.LexusState.CustomTextData.AimTouchSniperSpeed or 30 end, SetFunc = function(c,v) _G.LexusState.CustomTextData.AimTouchSniperSpeed = v return true end },
                    { Key = "AKIF_OLD_ModMenu_AT_Sniper_FOV", UI = AliasMap.Slider, Text = "      FOV Range (1-100)", ExpandHandle = "AKIF_OLD_ModMenu_AT_Sniper_Ex", MinValue = 1, MaxValue = 100, min = 1, max = 100, GetFunc = function() return _G.LexusState.CustomTextData.AimTouchSniperFOV or 20 end, SetFunc = function(c,v) _G.LexusState.CustomTextData.AimTouchSniperFOV = v return true end },
                    { Key = "AKIF_OLD_ModMenu_AT_Sniper_Dist", UI = AliasMap.Slider, Text = "      Distance (1-500m)", ExpandHandle = "AKIF_OLD_ModMenu_AT_Sniper_Ex", MinValue = 1, MaxValue = 100, min = 1, max = 100, GetFunc = function() return math.floor((_G.LexusState.CustomTextData.AimTouchSniperDist or 400) / 5) end, SetFunc = function(c,v) _G.LexusState.CustomTextData.AimTouchSniperDist = v * 5 return true end },
                    { Key = "AKIF_OLD_ModMenu_AT_Sniper_VerticalFix", UI = AliasMap.Slider, Text = "      Long Range Vertical Fix (50=Normal, lower=Down)", ExpandHandle = "AKIF_OLD_ModMenu_AT_Sniper_Ex", MinValue = 0, MaxValue = 100, min = 0, max = 100, GetFunc = function() return _G.LexusState.CustomTextData.AimTouchLongRangeVerticalFix or 50 end, SetFunc = function(c,v) _G.LexusState.CustomTextData.AimTouchLongRangeVerticalFix = math.max(0, math.min(100, math.floor(v+0.5))); return true end },
                    { Key = "AKIF_OLD_ModMenu_AT_Sniper_Pred", UI = AliasMap.Slider, Text = "      Movement Prediction (0-100)", ExpandHandle = "AKIF_OLD_ModMenu_AT_Sniper_Ex", MinValue = 0, MaxValue = 100, min = 0, max = 100, GetFunc = function() return _G.LexusState.CustomTextData.AimTouchSniperPred or 0 end, SetFunc = function(c,v) _G.LexusState.CustomTextData.AimTouchSniperPred = v return true end }
                }
        
        -- MAGIC BULLET ====================
                

        local StackAKIFOldExpert = {
            { Key = "AKIF_Brutal_Warning1", UI = AliasMap.Title, Text = "WARNING: BRUTAL MOD - ACCOUNT RISK" },
            { Key = "AKIF_Brutal_Warning2", UI = AliasMap.Title, Text = "USE AT YOUR OWN RISK. FEATURES MAY RESULT IN A BAN." },
            -- Self-contained Speed Boost control; OFF on each fresh launch.
            { Key = "AKIF_Brutal_SpeedBoost", UI = AliasMap.TitleSwitcher,
              Text = "Speed Boost (HIGH RISK)", ExpandIndex = 0,
              GetFunc = function() return _G.LexusConfig.AKIFSpeedBoost == true end,
              SetFunc = function(_, value) return _G.AKIFSetSpeedBoost(value) end },
            { Key = "AKIF_Brutal_SpeedPercent", UI = AliasMap.Slider,
              Text = "   Speed % (100-500)", ExpandHandle = "AKIF_Brutal_SpeedBoost",
              MinValue = 100, MaxValue = 500, min = 100, max = 500,
              Min = 100, Max = 500, Step = 1,
              GetFunc = function() return (_G.LexusState.CustomTextData or {}).AKIFSpeedPercent or 250 end,
              SetFunc = function(_, value) return _G.AKIFSetSpeedPercent(value) end },
            { 
                Key = "AKIF_OLD_ModMenu_Expert_Active", 
                UI = AliasMap.TitleSwitcher,          -- <-- GANTI dari Switcher ke TitleSwitcher
                Text = " BRUTAL FEATURE ACTIVE ?", 
                ExpandIndex = 0,                       -- <-- TAMBAHKAN agar submenu bisa muncul
                GetFunc = function() 
                    return _G.LexusConfig.ExpertEnabled or false 
                end,
                SetFunc = function(c, v)
                    _G.LexusConfig.ExpertEnabled = (v == true)
                    return true
                end
            },
        
            { 
                Key = "AKIF_OLD_ModMenu_Magic_Ex", 
                UI = AliasMap.TitleSwitcher, 
                Text = "> MAGIC +HEADSHOT (Head 40% )", 
                ExpandHandle = "AKIF_OLD_ModMenu_Expert_Active",   -- parent key
                ExpandIndex = 0, 
                GetFunc = function() return _G.LexusConfig.CustomMagicBullet end, 
                SetFunc = function(c,v)
                    _G.LexusConfig.CustomMagicBullet = (v == true)
                    if v == true then
                        _G.LexusConfig.AKIFImportedMagicBullet130 = false
                        _G.LexusConfig.AKIFImportedMagicBullet200 = false
                        _G.LexusConfig.AKIFImportedMagicSilent3x = false
                    end
                    return true
                end 
            },
            { 
                Key = "AKIF_OLD_ModMenu_Magic_Head", 
                UI = AliasMap.Slider, 
                Text = "   Head Damage (40 safe)", 
                ExpandHandle = "AKIF_OLD_ModMenu_Expert_Active", 
                MinValue = 0, MaxValue = 100, min = 0, max = 100, 
                GetFunc = function() return math.floor(((_G.LexusState.CustomTextData.MagicHead or 1.0) / 5.0) * 100 + 0.5) end, 
                SetFunc = function(c,v) _G.LexusState.CustomTextData.MagicHead = (v / 100.0) * 5.0 return true end 
            },
            { 
                Key = "AKIF_OLD_ModMenu_Magic_Body", 
                UI = AliasMap.Slider, 
                Text = "   Body Damage (30 safe) (Over 30 will hit behind the cover)", 
                ExpandHandle = "AKIF_OLD_ModMenu_Expert_Active", 
                MinValue = 0, MaxValue = 100, min = 0, max = 100, 
                GetFunc = function() return math.floor(((_G.LexusState.CustomTextData.MagicBody or 1.0) / 5.0) * 100 + 0.5) end, 
                SetFunc = function(c,v) _G.LexusState.CustomTextData.MagicBody = (v / 100.0) * 5.0 return true end 
            },
            { 
                Key = "AKIF_OLD_ModMenu_Magic_Legs", 
                UI = AliasMap.Slider, 
                Text = "   Legs Damage (No need to change) @espakif", 
                ExpandHandle = "AKIF_OLD_ModMenu_Expert_Active", 
                MinValue = 0, MaxValue = 100, min = 0, max = 100, 
                GetFunc = function() return math.floor(((_G.LexusState.CustomTextData.MagicLegs or 1.0) / 5.0) * 100 + 0.5) end, 
                SetFunc = function(c,v) _G.LexusState.CustomTextData.MagicLegs = (v / 100.0) * 5.0 return true end 
            },
        
            { 
                Key = "AKIF_OLD_ModMenu_Weapon_Ex", 
                UI = AliasMap.TitleSwitcher, 
                Text = "> WEAPON MOD", 
                ExpandHandle = "AKIF_OLD_ModMenu_Expert_Active", 
                ExpandIndex = 0, 
                GetFunc = function() return _G.LexusConfig.EnableWeaponMod end, 
                SetFunc = function(c,v) _G.LexusConfig.EnableWeaponMod = v return true end 
            },
            { Key = "AKIF_OLD_ModMenu_W101001_Title", UI = AliasMap.Title, Text = "   AKM", ExpandHandle = "AKIF_OLD_ModMenu_Expert_Active" },
            { Key = "AKIF_OLD_ModMenu_W101001_F", UI = AliasMap.Switcher, Text = "      Fire Speed", ExpandHandle = "AKIF_OLD_ModMenu_Expert_Active", GetFunc = function() return _G.LexusConfig.AKIF_WeaponMod_101001_FireSpeed end, SetFunc = function(c,v) _G.LexusConfig.AKIF_WeaponMod_101001_FireSpeed = v return true end },
            { Key = "AKIF_OLD_ModMenu_W101001_I", UI = AliasMap.Switcher, Text = "      Instan Hit", ExpandHandle = "AKIF_OLD_ModMenu_Expert_Active", GetFunc = function() return _G.LexusConfig.AKIF_WeaponMod_101001_InstanHit end, SetFunc = function(c,v) _G.LexusConfig.AKIF_WeaponMod_101001_InstanHit = v return true end },
            { Key = "AKIF_OLD_ModMenu_W101001_S", UI = AliasMap.Switcher, Text = "      Fast Switch", ExpandHandle = "AKIF_OLD_ModMenu_Expert_Active", GetFunc = function() return _G.LexusConfig.AKIF_WeaponMod_101001_FastSwitch end, SetFunc = function(c,v) _G.LexusConfig.AKIF_WeaponMod_101001_FastSwitch = v return true end },
            { Key = "AKIF_OLD_ModMenu_W101001_O", UI = AliasMap.Switcher, Text = "      Fast Open Scope", ExpandHandle = "AKIF_OLD_ModMenu_Expert_Active", GetFunc = function() return _G.LexusConfig.AKIF_WeaponMod_101001_FastScope end, SetFunc = function(c,v) _G.LexusConfig.AKIF_WeaponMod_101001_FastScope = v return true end },
            { Key = "AKIF_OLD_ModMenu_W101004_Title", UI = AliasMap.Title, Text = "   M416", ExpandHandle = "AKIF_OLD_ModMenu_Expert_Active" },
            { Key = "AKIF_OLD_ModMenu_W101004_F", UI = AliasMap.Switcher, Text = "      Fire Speed", ExpandHandle = "AKIF_OLD_ModMenu_Expert_Active", GetFunc = function() return _G.LexusConfig.AKIF_WeaponMod_101004_FireSpeed end, SetFunc = function(c,v) _G.LexusConfig.AKIF_WeaponMod_101004_FireSpeed = v return true end },
            { Key = "AKIF_OLD_ModMenu_W101004_I", UI = AliasMap.Switcher, Text = "      Instan Hit", ExpandHandle = "AKIF_OLD_ModMenu_Expert_Active", GetFunc = function() return _G.LexusConfig.AKIF_WeaponMod_101004_InstanHit end, SetFunc = function(c,v) _G.LexusConfig.AKIF_WeaponMod_101004_InstanHit = v return true end },
            { Key = "AKIF_OLD_ModMenu_W101004_S", UI = AliasMap.Switcher, Text = "      Fast Switch", ExpandHandle = "AKIF_OLD_ModMenu_Expert_Active", GetFunc = function() return _G.LexusConfig.AKIF_WeaponMod_101004_FastSwitch end, SetFunc = function(c,v) _G.LexusConfig.AKIF_WeaponMod_101004_FastSwitch = v return true end },
            { Key = "AKIF_OLD_ModMenu_W101004_O", UI = AliasMap.Switcher, Text = "      Fast Open Scope", ExpandHandle = "AKIF_OLD_ModMenu_Expert_Active", GetFunc = function() return _G.LexusConfig.AKIF_WeaponMod_101004_FastScope end, SetFunc = function(c,v) _G.LexusConfig.AKIF_WeaponMod_101004_FastScope = v return true end },
            { Key = "AKIF_OLD_ModMenu_W101008_Title", UI = AliasMap.Title, Text = "   Beryl M762", ExpandHandle = "AKIF_OLD_ModMenu_Expert_Active" },
            { Key = "AKIF_OLD_ModMenu_W101008_F", UI = AliasMap.Switcher, Text = "      Fire Speed", ExpandHandle = "AKIF_OLD_ModMenu_Expert_Active", GetFunc = function() return _G.LexusConfig.AKIF_WeaponMod_101008_FireSpeed end, SetFunc = function(c,v) _G.LexusConfig.AKIF_WeaponMod_101008_FireSpeed = v return true end },
            { Key = "AKIF_OLD_ModMenu_W101008_I", UI = AliasMap.Switcher, Text = "      Instan Hit", ExpandHandle = "AKIF_OLD_ModMenu_Expert_Active", GetFunc = function() return _G.LexusConfig.AKIF_WeaponMod_101008_InstanHit end, SetFunc = function(c,v) _G.LexusConfig.AKIF_WeaponMod_101008_InstanHit = v return true end },
            { Key = "AKIF_OLD_ModMenu_W101008_S", UI = AliasMap.Switcher, Text = "      Fast Switch", ExpandHandle = "AKIF_OLD_ModMenu_Expert_Active", GetFunc = function() return _G.LexusConfig.AKIF_WeaponMod_101008_FastSwitch end, SetFunc = function(c,v) _G.LexusConfig.AKIF_WeaponMod_101008_FastSwitch = v return true end },
            { Key = "AKIF_OLD_ModMenu_W101008_O", UI = AliasMap.Switcher, Text = "      Fast Open Scope", ExpandHandle = "AKIF_OLD_ModMenu_Expert_Active", GetFunc = function() return _G.LexusConfig.AKIF_WeaponMod_101008_FastScope end, SetFunc = function(c,v) _G.LexusConfig.AKIF_WeaponMod_101008_FastScope = v return true end },

            -- AKIF IMPORTED MAGIC PROFILES (independent toggles, one active at a time).
            -- Adapted from MagicBullet.lua, MagicBullet(1).lua, MagicSilent.lua.
            { Key = "AKIF_MagicBullet130", UI = AliasMap.Switcher,
              Text = "   MAGIC BULLET (STANDARD)", ExpandHandle = "AKIF_OLD_ModMenu_Expert_Active",
              GetFunc = function() return _G.LexusConfig.AKIFImportedMagicBullet130 == true end,
              SetFunc = function(c,v)
                  _G.LexusConfig.AKIFImportedMagicBullet130 = (v == true)
                  if v == true then
                      _G.LexusConfig.CustomMagicBullet = false
                      _G.LexusConfig.AKIFImportedMagicBullet200 = false
                      _G.LexusConfig.AKIFImportedMagicSilent3x = false
                  end
                  return true
              end },
            { Key = "AKIF_MagicBullet200", UI = AliasMap.Switcher,
              Text = "   MAGIC BULLET (ENLARGED)", ExpandHandle = "AKIF_OLD_ModMenu_Expert_Active",
              GetFunc = function() return _G.LexusConfig.AKIFImportedMagicBullet200 == true end,
              SetFunc = function(c,v)
                  _G.LexusConfig.AKIFImportedMagicBullet200 = (v == true)
                  if v == true then
                      _G.LexusConfig.CustomMagicBullet = false
                      _G.LexusConfig.AKIFImportedMagicBullet130 = false
                      _G.LexusConfig.AKIFImportedMagicSilent3x = false
                  end
                  return true
              end },
            { Key = "AKIF_MagicSilent3x", UI = AliasMap.Switcher,
              Text = "   MAGIC SILENT (3X BODY)", ExpandHandle = "AKIF_OLD_ModMenu_Expert_Active",
              GetFunc = function() return _G.LexusConfig.AKIFImportedMagicSilent3x == true end,
              SetFunc = function(c,v)
                  _G.LexusConfig.AKIFImportedMagicSilent3x = (v == true)
                  if v == true then
                      _G.LexusConfig.CustomMagicBullet = false
                      _G.LexusConfig.AKIFImportedMagicBullet130 = false
                      _G.LexusConfig.AKIFImportedMagicBullet200 = false
                  end
                  return true
              end },
        }

        local StackAKIFOldIpad = {
                    { Key = "AKIF_OLD_ModMenu_Skin_Glider_TITLE6", UI = AliasMap.Title, Text = "- LUA PAK MOD DEVELOPMENT BY @espakif" },
                    { Key = "AKIF_OLD_ModMenu_165FPS", UI = AliasMap.Switcher, Text = "165 FPS Request (Device Dependent)", GetFunc = function() return _G.LexusConfig.UnlockFPS end, SetFunc = function(c,v) _G.LexusConfig.UnlockFPS = v; if v then _G.LexusState.GraphicsUnlocked = false end return true end },
                }


    -- Preserve the original iPad implementation and settings value scale.
    -- The new tab owns the same controls that originally lived in COMBAT.
    local combatStack = nil
    for _, cat in ipairs(Page.Category) do
        if cat.Key == "Cat_Combat" then combatStack = cat.Stack end
    end
    if combatStack then
        local ipadParent, ipadFov
        for i = #combatStack, 1, -1 do
            local entry = combatStack[i]
            if entry.Key == "ModMenu_Ipad_Ex" then
                ipadParent = entry
                table.remove(combatStack, i)
            elseif entry.Key == "ModMenu_Ipad_FOV" then
                ipadFov = entry
                table.remove(combatStack, i)
            end
        end
        if ipadParent then
            ipadParent.Text = "> iPad View"
            table.insert(StackAKIFOldIpad, 2, ipadParent)
        end
        if ipadFov then
            ipadFov.Text = "   FOV Angle"
            table.insert(StackAKIFOldIpad, 3, ipadFov)
        end
    end

    -- Insert categories before the retained skin section.
    -- AKIF Control Center: uses existing menu widgets and no new timers.
    local function centerAction(key, label, callback)
        return { Key = key, UI = AliasMap.Switcher, Text = label,
            GetFunc = function() return false end,
            SetFunc = function(_, value)
                if value then
                    local ok, err = pcall(callback)
                    if not ok and _G.AKIFRecordDiagnostic then _G.AKIFRecordDiagnostic(key, err) end
                end
                return true
            end }
    end
    local StackAKIFCenter = {
        { Key = "AKIF_CC_Heading", UI = AliasMap.Title, Text = "AKIF CONTROL CENTER | VIP V2" },
        { Key = "AKIF_CC_SystemHeading", UI = AliasMap.Title, Text = "-- LIVE SYSTEM / RUNTIME HEALTH --" },
        centerAction("AKIF_CC_System", "VIEW LIVE SYSTEM STATUS", _G.AKIFCenterShowSystem),
        { Key = "AKIF_CC_VIPHeading", UI = AliasMap.Title, Text = "-- VIP ACCOUNT --" },
        centerAction("AKIF_CC_VIP", "VIP LICENSE DASHBOARD (MASKED)", _G.AKIFCenterShowVIP),
        { Key = "AKIF_CC_ProfileHeading", UI = AliasMap.Title, Text = "-- 3 SETTINGS PROFILES (MANUAL ONLY) --" },
        { Key = "AKIF_CC_ProfileSlot", UI = AliasMap.Switcher,
          Text = "Select Profile", SwitcherText = {"Profile 1", "Profile 2", "Profile 3"},
          SwitcherValue = {1, 2, 3}, GetFunc = _G.AKIFCenterGetSlot,
          SetFunc = function(_,value) _G.AKIFCenterSetSlot(value); return true end },
        centerAction("AKIF_CC_Save", "SAVE SELECTED PROFILE", function() _G.AKIFCenterConfirmAction("Save") end),
        centerAction("AKIF_CC_Load", "LOAD SELECTED PROFILE", function() _G.AKIFCenterConfirmAction("Load") end),
        centerAction("AKIF_CC_Reset", "DELETE SELECTED PROFILE", function() _G.AKIFCenterConfirmAction("Reset") end),
        { Key = "AKIF_CC_DiagnosticsHeading", UI = AliasMap.Title, Text = "-- ERRORS & SUPPORT --" },
        centerAction("AKIF_CC_Diagnostics", "COPY / SAVE DIAGNOSTIC REPORT", _G.AKIFCopyDiagnostics),
        centerAction("AKIF_CC_Analytics", "LOCAL SESSION ANALYTICS", _G.AKIFCenterShowAnalytics),
        centerAction("AKIF_CC_AnalyticsExport", "EXPORT LOCAL ANALYTICS JSON", _G.AKIFExportLocalAnalytics),
        centerAction("AKIF_CC_Support", "SUPPORT CONTACT / WEBSITE", _G.AKIFCenterShowSupport),
        { Key = "AKIF_CC_StyleHeading", UI = AliasMap.Title, Text = "-- QUICK SETTINGS / FAVORITES --" },
        { Key = "AKIF_CC_Language", UI = AliasMap.Switcher,
          Text = "Popup Language (English / Arabic)",
          SwitcherText = {"English", "Arabic"}, SwitcherValue = {1,2},
          GetFunc = function() return (_G.LexusState.CustomTextData.AKIFControlLanguage or 1) end,
          SetFunc = function(_,v)
              _G.LexusState.CustomTextData.AKIFControlLanguage = (v == 2) and 2 or 1
              return true
          end },
        { Key = "AKIF_CC_FavESP", UI = AliasMap.Switcher, Text = "Favorite: ESP VIP",
          GetFunc = function() return _G.LexusConfig.EspLoai9 end,
          SetFunc = function(_,v) _G.LexusConfig.EspLoai9 = v; return true end },
        { Key = "AKIF_CC_FavRecoil", UI = AliasMap.Switcher, Text = "Favorite: NO RECOIL",
          GetFunc = function() return _G.LexusConfig.NoRecoilEnabled end,
          SetFunc = function(_,v) _G.LexusConfig.NoRecoilEnabled = v; _G.LastRecoilState = nil; return true end },
        { Key = "AKIF_CC_FavIpad", UI = AliasMap.Switcher, Text = "Favorite: IPAD VIEW",
          GetFunc = function() return _G.LexusConfig.IpadView end,
          SetFunc = function(_,v) _G.LexusConfig.IpadView = v; return true end },
        { Key = "AKIF_CC_Version", UI = AliasMap.Title, Text = "AKIF V2 | CONTROL CENTER TEST 1.0" },
    }

    local categories = {
        { Key = "Cat_AKIF_OLD_V2_WH", Text = 999005, Stack = StackAKIFOldColor },
        { Key = "Cat_AKIF_OLD_AIM_TOUCH", Text = 999006, Stack = StackAKIFOldAim },
        { Key = "Cat_AKIF_OLD_BRUTAL", Text = 999007, Stack = StackAKIFOldExpert },
        { Key = "Cat_AKIF_OLD_IPAD_FPS", Text = 999008, Stack = StackAKIFOldIpad },
        { Key = "Cat_AKIF_CONTROL_CENTER", Text = 999009, Stack = StackAKIFCenter },
    }
    local beforeSkin = #Page.Category + 1
    for i, cat in ipairs(Page.Category) do
        if cat.Key == "Cat_Skin" then beforeSkin = i; break end
    end
    for i, cat in ipairs(categories) do
        table.insert(Page.Category, beforeSkin + i - 1, cat)
    end
    return true
end

-- Errors in the additional UI must not interrupt original initialization or popup.
_G.InitModMenuTab = function(...)
    local result = __V2OriginalInitModMenuTab(...)
    local ok, err = pcall(__AddFourLegacyCategories)
    _G.ESPAKIF_FourMenusStatus = ok and "added" or tostring(err)
    if not ok then print("[ESPAKIF] FourMenus: " .. tostring(err)) end
    return result
end


-- ESPAKIF_RUNTIME_BRIDGE_V1
-- Features here are limited to the old TouchAim module, user-visible graphics
-- preferences, and an FPS cap request. No anti-cheat/integrity hooks are imported.
_G.GetEnemyTargetsFromActors = function(radius)
    local result = {}
    local player = GameplayData.GetPlayerCharacter()

    if not slua.isValid(player) then
        return result
    end

    local allCharacters = {}
    if GameplayData.GetAllPlayerCharacters then
        allCharacters = GameplayData.GetAllPlayerCharacters()
    elseif GameplayData.GameCharacters then
        for _, char in pairs(GameplayData.GameCharacters) do table.insert(allCharacters, char) end
    end

    local myTeam = player:GetTeamID()

    for _, actor in pairs(allCharacters) do
        if slua.isValid(actor) and actor ~= player and actor.GetTeamID and actor:IsAlive() then
            if actor:GetTeamID() ~= myTeam then
                local dist = player:GetDistanceTo(actor)
                if dist <= radius then
                    table.insert(result, actor)
                end
            end
        end
    end
    return result
end

_G.AimTouch = function()
    pcall(function()
        if not _G.LexusConfig.AimTouchEnable then return end
        
        local player = GameplayData.GetPlayerCharacter()
        if not slua.isValid(player) then return end
        
        local pc = player:GetPlayerControllerSafety()
        if not slua.isValid(pc) then return end
        
        local isFiring = player.bIsWeaponFiring
        local isADS = player.bIsGunADS
        
        local weapon = player.WeaponManagerComponent and player.WeaponManagerComponent.CurrentWeaponReplicated
        if not weapon and type(player.GetCurrentShootWeapon) == "function" then
            weapon = player:GetCurrentShootWeapon()
        end
        
        local isShotgun = false
        local isSniper = false
        local currentAmmo = 1
        
        if slua.isValid(weapon) then
            local wID = type(weapon.GetWeaponID) == "function" and weapon:GetWeaponID() or 0
            local wName = type(weapon.GetWeaponName) == "function" and weapon:GetWeaponName() or ""
            
            if (wID >= 1030000 and wID < 1040000) or wName:find("S686") or wName:find("S1897") or wName:find("S12") or wName:find("DBS") or wName:find("M1014") then 
                isShotgun = true 
            end
            
            if wName:find("Kar98") or wName:find("M24") or wName:find("AWM") or wName:find("Mosin") or wName:find("Win94") or wName:find("AMR") or wName:find("SKS") or wName:find("SLR") or wName:find("Mini") or wName:find("Mk14") or wName:find("QBU") or wName:find("Mk12") or wName:find("VSS") then
                isSniper = true
            end
            
            if type(weapon.GetCurrentAmmo) == "function" then
                currentAmmo = weapon:GetCurrentAmmo()
            elseif weapon.ShootWeaponComponent and type(weapon.ShootWeaponComponent.GetCurrentAmmo) == "function" then
                currentAmmo = weapon.ShootWeaponComponent:GetCurrentAmmo()
            elseif weapon.CurrentAmmo ~= nil then
                currentAmmo = weapon.CurrentAmmo
            end
        end

        if _G.LexusState.IsAutoFiring then
            pcall(function()
                player.bIsWeaponFiring = false
                if type(player.SetIsWeaponFiring) == "function" then player:SetIsWeaponFiring(false) end
                if slua.isValid(pc) and type(pc.SetIsWeaponFiring) == "function" then pc:SetIsWeaponFiring(false) end
                local wepMgr = player.WeaponManagerComponent
                if slua.isValid(wepMgr) then wepMgr.bIsWeaponFiring = false end
            end)
            _G.LexusState.IsAutoFiring = false
        end

        if isShotgun and currentAmmo <= 0 then
            return
        end

        local cond = 2
        local prioMode = 1
        local boneIdx = 1
        local speedVal = 50
        local fovVal = 30
        local maxDistMeters = 50
        local useVisCheck = false
        local igKnock = false
        local igBot = false
        
        local predVal = 0 
        local recoilCompVal = 0 

        if isShotgun and _G.LexusConfig.AimTouchSG then
            cond = _G.LexusState.CustomTextData.AimTouchSGCond or 1
            if _G.LexusConfig.AimTouchSGAutoFire then cond = 2 end
            if cond == 1 and not isFiring then return end
            prioMode = _G.LexusState.CustomTextData.AimTouchSGPrio or 1
            boneIdx = _G.LexusState.CustomTextData.AimTouchSGBone or 2
            speedVal = _G.LexusState.CustomTextData.AimTouchSGSpeed or 80
            fovVal = _G.LexusState.CustomTextData.AimTouchSGFOV or 40
            maxDistMeters = _G.LexusState.CustomTextData.AimTouchSGDist or 30
            useVisCheck = _G.LexusConfig.AimTouchSGVisCheck
            igKnock = _G.LexusConfig.AimTouchSGIgKnock
            igBot = _G.LexusConfig.AimTouchSGIgBot
            
        elseif isADS then
            if isSniper and _G.LexusConfig.AimTouchScopeSniper then
                cond = _G.LexusState.CustomTextData.AimTouchSniperCond or 2
                if cond == 1 and not isFiring then return end
                prioMode = _G.LexusState.CustomTextData.AimTouchSniperPrio or 1
                boneIdx = _G.LexusState.CustomTextData.AimTouchSniperBone or 1
                speedVal = _G.LexusState.CustomTextData.AimTouchSniperSpeed or 30
                fovVal = _G.LexusState.CustomTextData.AimTouchSniperFOV or 20
                maxDistMeters = _G.LexusState.CustomTextData.AimTouchSniperDist or 400
                useVisCheck = _G.LexusConfig.AimTouchSniperVisCheck
                igKnock = _G.LexusConfig.AimTouchSniperIgKnock
                igBot = _G.LexusConfig.AimTouchSniperIgBot
                predVal = _G.LexusState.CustomTextData.AimTouchSniperPred or 0
            elseif _G.LexusConfig.AimTouchScopeAll then
                cond = _G.LexusState.CustomTextData.AimTouchScopeCond or 1
                if cond == 1 and not isFiring then return end
                prioMode = _G.LexusState.CustomTextData.AimTouchScopePrio or 1
                boneIdx = _G.LexusState.CustomTextData.AimTouchScopeBone or 2
                speedVal = _G.LexusState.CustomTextData.AimTouchScopeSpeed or 40
                fovVal = _G.LexusState.CustomTextData.AimTouchScopeFOV or 20
                maxDistMeters = _G.LexusState.CustomTextData.AimTouchScopeDist or 300
                useVisCheck = _G.LexusConfig.AimTouchScopeVisCheck
                igKnock = _G.LexusConfig.AimTouchScopeIgKnock
                igBot = _G.LexusConfig.AimTouchScopeIgBot
                predVal = _G.LexusState.CustomTextData.AimTouchScopePred or 0
                recoilCompVal = _G.LexusState.CustomTextData.AimTouchScopeRecoil or 3
            else
                return
            end
        else
            if not _G.LexusConfig.AimTouchHipfire then return end
            cond = _G.LexusState.CustomTextData.AimTouchHipCond or 1
            if cond == 1 and not isFiring then return end 
            prioMode = _G.LexusState.CustomTextData.AimTouchHipPrio or 1
            boneIdx = _G.LexusState.CustomTextData.AimTouchHipBone or 1
            speedVal = _G.LexusState.CustomTextData.AimTouchHipSpeed or 50
            fovVal = _G.LexusState.CustomTextData.AimTouchHipFOV or 30
            maxDistMeters = _G.LexusState.CustomTextData.AimTouchHipDist or 250
            useVisCheck = _G.LexusConfig.AimTouchHipVisCheck
            igKnock = _G.LexusConfig.AimTouchHipIgKnock
            igBot = _G.LexusConfig.AimTouchHipIgBot
        end

        local currentMaxDist = maxDistMeters * 100 

        local enemies = _G.GetEnemyTargetsFromActors(currentMaxDist)
        if not enemies or #enemies == 0 then return end
        
        local FVector2D = import("Vector2D")
        local UGameplayStatics = import("GameplayStatics")
        local KismetMathLibrary = import("KismetMathLibrary")
        
        local camManager = UGameplayStatics.GetPlayerCameraManager(pc, 0)
        if not slua.isValid(camManager) then return end
        
        local camLoc = camManager:GetCameraLocation()
        if not camLoc then return end
        
        local ui_util = require("client.common.ui_util")
        if not ui_util then return end
        
        local viewportSize = ui_util.GetViewportSize()
        if not viewportSize then return end
        
        local centerX = viewportSize.X * 0.5
        local centerY = viewportSize.Y * 0.5
        
        local FOV_RADIUS = (fovVal / 100.0) * (viewportSize.X / 2.0)
        
        local bestTarget = nil
        local bestScore = 99999999 
        
        local selBoneName = "head"
        if boneIdx == 1 then selBoneName = "head"
        elseif boneIdx == 2 then selBoneName = "spine_03"
        elseif boneIdx == 3 then selBoneName = "spine_01"
        elseif boneIdx == 4 then selBoneName = "pelvis" end

        for i, target in ipairs(enemies) do
            if not slua.isValid(target) then goto continue end
            
            pcall(function()
                if slua.isValid(target.Mesh) then
                    target.Mesh.MeshComponentUpdateFlag = 0
                end
            end)
            
            if igKnock and target.HealthStatus == 1 then goto continue end
            
            if igBot then
                local tIsBot = false
                if target.bIsAI == true or target.IsAI == true then tIsBot = true end
                local pState = target.PlayerState
                if slua.isValid(pState) and (pState.bIsABot or pState.bIsBot) then tIsBot = true end
                if tIsBot then goto continue end
            end
            
            if useVisCheck then
                local curTime = os.clock()
                local tId = type(target.GetUniqueID) == "function" and target:GetUniqueID() or tostring(target)
                _G.AimTouchVisCache = _G.AimTouchVisCache or {}
                if not _G.AimTouchVisCache[tId] or (curTime - _G.AimTouchVisCache[tId].time) > 0.2 then
                    local isHidden = true
                    pcall(function() if pc:LineOfSightTo(target) then isHidden = false end end)
                    _G.AimTouchVisCache[tId] = { hidden = isHidden, time = curTime }
                end
                if _G.AimTouchVisCache[tId].hidden then goto continue end
            end
            
            local tPos = target:GetBonePos(selBoneName, {X=0, Y=0, Z=0})
            if not tPos or (tPos.X == 0 and tPos.Y == 0 and tPos.Z == 0) then
                if type(target.GetSocketLocation) == "function" then
                    tPos = target:GetSocketLocation(selBoneName)
                end
            end
            if not tPos or (tPos.X == 0 and tPos.Y == 0 and tPos.Z == 0) then
                if type(target.K2_GetActorLocation) == "function" then
                    tPos = target:K2_GetActorLocation()
                    if tPos then
                        if boneIdx == 1 then tPos.Z = tPos.Z + 70
                        elseif boneIdx == 2 then tPos.Z = tPos.Z + 40
                        elseif boneIdx == 3 then tPos.Z = tPos.Z + 20 end
                    end
                end
            end
            if not tPos or (tPos.X == 0 and tPos.Y == 0 and tPos.Z == 0) then goto continue end
            
            local screen = FVector2D()
            local success = pc:ProjectWorldLocationToScreen(tPos, screen, false)
            if not success or screen.X <= 0 or screen.Y <= 0 then goto continue end
            
            local dx = screen.X - centerX
            local dy = screen.Y - centerY
            local distScreen = math.sqrt(dx*dx + dy*dy)
            
            if distScreen > FOV_RADIUS then goto continue end
            
            local currentScore = distScreen
            if prioMode == 2 then currentScore = player:GetDistanceTo(target)
            elseif prioMode == 3 then currentScore = target.Health or 100
            elseif prioMode == 4 then 
                local hp = target.Health or 100
                local maxhp = target.HealthMax or 100
                if maxhp <= 0 then maxhp = 100 end
                currentScore = hp / maxhp
            end
            
            if currentScore < bestScore then
                bestScore = currentScore
                bestTarget = target
            end
            
            ::continue::
        end
        
        if not slua.isValid(bestTarget) then return end
        
        local finalBonePos = bestTarget:GetBonePos(selBoneName, {X=0, Y=0, Z=0})
        if not finalBonePos or (finalBonePos.X == 0 and finalBonePos.Y == 0 and finalBonePos.Z == 0) then
            if type(bestTarget.GetSocketLocation) == "function" then
                finalBonePos = bestTarget:GetSocketLocation(selBoneName)
            end
        end
        if not finalBonePos or (finalBonePos.X == 0 and finalBonePos.Y == 0 and finalBonePos.Z == 0) then
            if type(bestTarget.K2_GetActorLocation) == "function" then
                finalBonePos = bestTarget:K2_GetActorLocation()
                if finalBonePos then
                    if boneIdx == 1 then finalBonePos.Z = finalBonePos.Z + 70
                    elseif boneIdx == 2 then finalBonePos.Z = finalBonePos.Z + 40
                    elseif boneIdx == 3 then finalBonePos.Z = finalBonePos.Z + 20 end
                end
            end
        end
        if not finalBonePos or (finalBonePos.X == 0 and finalBonePos.Y == 0 and finalBonePos.Z == 0) then return end
        
        if predVal > 0 then
            pcall(function()
                local tVelocity = nil
                if type(bestTarget.GetVelocity) == "function" then
                    tVelocity = bestTarget:GetVelocity()
                end
                
                if tVelocity and (tVelocity.X ~= 0 or tVelocity.Y ~= 0) then
                    local distToEnemy = player:GetDistanceTo(bestTarget) / 100.0
                    local ToF = (distToEnemy / 800.0) * (predVal / 50.0) 
                    finalBonePos.X = finalBonePos.X + (tVelocity.X * ToF)
                    finalBonePos.Y = finalBonePos.Y + (tVelocity.Y * ToF)
                end
            end)
        end

        local rot = KismetMathLibrary.FindLookAtRotation(camLoc, finalBonePos)
        if not rot then return end
        
        local currentRot = pc:GetControlRotation()
        if not currentRot then return end
        
        local deltaYaw = rot.Yaw - currentRot.Yaw
        local deltaPitch = rot.Pitch - currentRot.Pitch
        
        if isADS then
            local camRot = nil
            if type(camManager.GetCameraRotation) == "function" then
                camRot = camManager:GetCameraRotation()
            end
            if camRot then
                deltaYaw = deltaYaw - (camRot.Yaw - currentRot.Yaw)
                deltaPitch = deltaPitch - (camRot.Pitch - currentRot.Pitch)
            end
        end

        if deltaYaw > 180 then deltaYaw = deltaYaw - 360 end
        if deltaYaw < -180 then deltaYaw = deltaYaw + 360 end
        if deltaPitch > 180 then deltaPitch = deltaPitch - 360 end
        if deltaPitch < -180 then deltaPitch = deltaPitch + 360 end

        -- Optional ADS-only vertical calibration. Neutral at 50. At <=50m
        -- it does nothing, preserving the previously working close-range aim.
        -- 50..110m fades the correction in; it reaches full effect at 110m.
        -- Apply to the TARGET ERROR before smoothing; applying to finalPitch
        -- instead would accumulate/drift due to the feedback loop.
        if isADS then
            local calibration = tonumber(_G.LexusState.CustomTextData.AimTouchLongRangeVerticalFix) or 50
            calibration = math.max(0, math.min(100, calibration))
            if calibration ~= 50 then
                local distanceM = 0
                pcall(function() distanceM = player:GetDistanceTo(bestTarget) / 100.0 end)
                local fade = math.max(0, math.min(1, (distanceM - 50) / 60))
                local pitchCorrection = (calibration - 50) * 0.06 * fade
                deltaPitch = deltaPitch + pitchCorrection
            end
        end

        local smoothFactor = 0.0
        if speedVal >= 100 then
            smoothFactor = 1.0
        else
            smoothFactor = (speedVal / 100.0) * 0.3
            if smoothFactor < 0.01 then smoothFactor = 0.01 end
        end
        
        local finalPitch = currentRot.Pitch + (deltaPitch * smoothFactor)
        local finalYaw = currentRot.Yaw + (deltaYaw * smoothFactor)
        
        if recoilCompVal > 0 and isFiring then
            local pullDownForce = (recoilCompVal / 50.0) * 1.5
            finalPitch = finalPitch - pullDownForce
        end

        local finalRot = { Pitch = finalPitch, Yaw = finalYaw, Roll = 0 }
        pc:SetControlRotation(finalRot, "AimTouch")
        
        if isShotgun and _G.LexusConfig.AimTouchSGAutoFire then
            pcall(function()
                local distToTarget = player:GetDistanceTo(bestTarget) / 100
                if distToTarget <= maxDistMeters then
                    player.bIsWeaponFiring = true
                    if type(player.SetIsWeaponFiring) == "function" then player:SetIsWeaponFiring(true) end
                    if slua.isValid(pc) and type(pc.SetIsWeaponFiring) == "function" then pc:SetIsWeaponFiring(true) end
                    local wepMgr = player.WeaponManagerComponent
                    if slua.isValid(wepMgr) then wepMgr.bIsWeaponFiring = true end
                    
                    local currentWep = player:GetCurrentWeapon()
                    if slua.isValid(currentWep) and type(currentWep.StartFire) == "function" then 
                        currentWep:StartFire() 
                    end
                    _G.LexusState.IsAutoFiring = true
                end
            end)
        end

    end)
end

local function __AKIFLegacyGraphicsUnlock() 
    if _G.LexusState.GraphicsUnlocked then return end

    pcall(function()
        local SettingCfg = require("client.logic.setting.setting_config")
        local GraphicSettingDB = require("client.slua.umg.NewSetting.GraphicsNew.GraphicSettingDB")
        if SettingCfg then
            if SettingCfg.TpViewValue then SettingCfg.TpViewValue.max = 160 end
            if SettingCfg.FpViewValue then SettingCfg.FpViewValue.max = 160 end
        end
        if GraphicSettingDB then
            if GraphicSettingDB.TpViewValue then GraphicSettingDB.TpViewValue.max = 160 end
        end
    end)

    pcall(function()
        local logic_setting_graphics = require("client.slua.logic.setting.logic_setting_graphics")
        local GSC_FPS = require("client.slua.umg.NewSetting.GraphicsNew.Comps.GSC_FPS")
        local GSC_FPSFT = require("client.slua.umg.NewSetting.GraphicsNew.Comps.GSC_FPSFT")
        local GraphicSettingDB = require("client.slua.umg.NewSetting.GraphicsNew.GraphicSettingDB")
        
        local KismetMathLibrary = import("KismetMathLibrary") or _G.KismetMathLibrary
        local FLinearColor = import("LinearColor") or _G.FLinearColor

        if logic_setting_graphics then
            local old_SetFPS = logic_setting_graphics.SetFPS
            function logic_setting_graphics.SetFPS(gameInstance, FPSLevel)
                if old_SetFPS then old_SetFPS(gameInstance, FPSLevel) end
                if FPSLevel == 8 then 
                    gameInstance:ExecuteCMD("t.MaxFPS", "165")
                    gameInstance:ExecuteCMD("r.FrameRateLimit", "165")
                end
            end
        end

        if GSC_FPS and GSC_FPS.__inner_impl then
            local fps_impl = GSC_FPS.__inner_impl
            function fps_impl:GetMaxFPSLevel() return 8, 8 end
            function fps_impl:InitRealSupportFPS()
                local RealSupportFPS = {}
                for i = 1, 8 do RealSupportFPS[i] = {true, true} end
                if GraphicSettingDB then GraphicSettingDB:UpdateUIData(GraphicSettingDB.RealSupportFPS, RealSupportFPS, false) end
                return RealSupportFPS
            end
            function fps_impl:UpdateSelectedFPSState(selectedLevel)
                if not slua.isValid(self.UIRoot) then return end
                for level = 2, 8 do
                    local name = "NodeFps" .. (({[2]=20,[3]=25,[4]=30,[5]=40,[6]=60,[7]=90,[8]=120})[level] or 120)
                    local widget = self.UIRoot[name]
                    if slua.isValid(widget) then
                        widget:SetIsEnabled(true) 
                        pcall(function() widget:SetRenderOpacity(1.0) end)
                        local switcher = self.UIRoot["WidgetSwitcher_" .. level]
                        if slua.isValid(switcher) then 
                            switcher:SetActiveWidgetIndex(level == selectedLevel and 0 or 1) 
                        end
                    end
                end
            end
        end

        if GSC_FPSFT and GSC_FPSFT.__inner_impl then
            local ft_impl = GSC_FPSFT.__inner_impl
            local NMinFPS, NStep = 90, 5
            local function clamp(value, min, max)
                if value < min then return min end
                if max < value then return max end
                return value
            end
            local function lerp(a, b, t) return a + (b - a) * t end
            local function _getColorByPercent(start, finish, percent)
                if not FLinearColor then return nil end
                return FLinearColor(lerp(start.R, finish.R, percent), lerp(start.G, finish.G, percent), lerp(start.B, finish.B, percent), lerp(start.A, finish.A, percent))
            end
            
            ft_impl.ShowOrHide = function(self)
                self:SelfHitTestInvisible()
                if self.InitFPSFTSwitch then self:InitFPSFTSwitch() end
            end

            ft_impl.InitFPSFTSwitch = function(self)
                local FPSFineTuneSwitch = GraphicSettingDB:GetUIData(GraphicSettingDB.FPSFineTuneSwitch)
                if self.UIRoot.Setting_Switch then self.UIRoot.Setting_Switch:SetSwitcherEnable2(FPSFineTuneSwitch, true) end
                if self.UIRoot.CanvasPanel_8 then self:SetWidgetVisible(self.UIRoot.CanvasPanel_8, FPSFineTuneSwitch) end
                if self.UIRoot.WidgetSwitcher_0 then self.UIRoot.WidgetSwitcher_0:SetActiveWidgetIndex(2) end
                if self.InitFPSFTValue165 then self:InitFPSFTValue165() end
            end

            ft_impl.InitFPSFTValue165 = function(self)
                local itemRoot = self.UIRoot
                local FPSFineTuneSwitch = GraphicSettingDB:GetUIData(GraphicSettingDB.FPSFineTuneSwitch)
                local FPSFineTuneNum = 165
                if FPSFineTuneSwitch then
                    FPSFineTuneNum = GraphicSettingDB:GetUIData(GraphicSettingDB.FPSFineTuneNum) or 165
                    itemRoot.Slider_screen3:SetLocked(false)
                    if FLinearColor then
                        itemRoot.ProgressBar_screen3:SetFillColorAndOpacity(FLinearColor(1.0, 1.0, 1.0, 1.0))
                        itemRoot.Slider_screen3:SetSliderHandleColor(FLinearColor(1.0, 1.0, 1.0, 1.0))
                    end
                else
                    itemRoot.Slider_screen3:SetLocked(true)
                    if FLinearColor then
                        itemRoot.ProgressBar_screen3:SetFillColorAndOpacity(FLinearColor(1.0, 0.625, 0.6, 1))
                        itemRoot.Slider_screen3:SetSliderHandleColor(FLinearColor(1.0, 0.625, 0.6, 1.0))
                    end
                end
                local FPSFineTunePer = (FPSFineTuneNum - NMinFPS) / (165 - NMinFPS)
                
                itemRoot.Veihclescreen3:SetText(tostring(FPSFineTuneNum))
                itemRoot.Slider_screen3:SetValue(FPSFineTunePer)
                itemRoot.ProgressBar_screen3:SetPercent(FPSFineTunePer)
                
                if FLinearColor then
                    local startColor = FLinearColor(1.0, 1.0, 1.0, 1.0)
                    local midColor = FLinearColor(1.0, 0.54, 0.11, 1.0)
                    local endColor = FLinearColor(1.0, 0.23, 0.15, 1.0)
                    local sliderColor = FPSFineTunePer < 0.4 and startColor or _getColorByPercent(midColor, endColor, (FPSFineTunePer - 0.4) / 0.6)
                    itemRoot.Slider_screen3:SetSliderHandleColor(sliderColor)
                end
            end

            ft_impl.OnFPSFTValueChange3 = function(self, FPSFineTuneNum)
                GraphicSettingDB:UpdateUIData(GraphicSettingDB.FPSFineTuneNum, FPSFineTuneNum)
                if self.InitFPSFTValue165 then self:InitFPSFTValue165() end
                if self:GetParentUI() then self:GetParentUI():SetDirty(true) end
                local gameInstance = GraphicSettingDB.GetGameInstance and GraphicSettingDB.GetGameInstance()
                if gameInstance then
                    gameInstance:ExecuteCMD("t.MaxFPS", tostring(FPSFineTuneNum))
                    gameInstance:ExecuteCMD("r.FrameRateLimit", tostring(FPSFineTuneNum))
                end
            end

            ft_impl.OnFPSFTSliderValueChange3 = function(self, value)
                if GraphicSettingDB:GetUIData(GraphicSettingDB.FPSFineTuneSwitch) and KismetMathLibrary then
                    local FPSFineTuneNum = KismetMathLibrary.FCeil(value * (165 - NMinFPS) / NStep) * NStep + NMinFPS
                    self:OnFPSFTValueChange3(clamp(FPSFineTuneNum, NMinFPS, 165))
                end
            end
            
            ft_impl.OnFPSFTAdd = ft_impl.OnFPSFTAdd3
            ft_impl.OnFPSFTMinus = ft_impl.OnFPSFTMinus3
            ft_impl.OnFPSFTAdd2 = ft_impl.OnFPSFTAdd3
            ft_impl.OnFPSFTMinus2 = ft_impl.OnFPSFTMinus3
            ft_impl.OnFPSFTSliderValueChange = ft_impl.OnFPSFTSliderValueChange3
            ft_impl.OnFPSFTSliderValueChange2 = ft_impl.OnFPSFTSliderValueChange3
        end
    end)
    _G.LexusState.GraphicsUnlocked = true
    print("[ESPAKIF] Legacy graphics UI request applied")
end

-- Console graphics preferences. Only apply a command when a value changes.
local __AKIFVisualPrevious = {}
_G.AKIFApplyVisualPreferences = function()
    local cfg = _G.LexusConfig or {}
    local targets = {
        WhiteBody = {
            on = {"r.CharacterDiffuseOffset 2", "r.CharacterDiffusePower 5", "r.CharacterMinShadowFactor 100"},
            off = {"r.CharacterDiffuseOffset 0", "r.CharacterDiffusePower 1", "r.CharacterMinShadowFactor 1"}
        },
        BlackSky = {
            on = {"r.CylinderMaxDrawHeight 9999"},
            off = {"r.CylinderMaxDrawHeight 0000"}
        }
    }
    for key, spec in pairs(targets) do
        local enabled = cfg[key] == true
        -- OFF means no console change unless this script previously enabled it.
        if enabled or __AKIFVisualPrevious[key]==true then
          if __AKIFVisualPrevious[key] ~= enabled then
            local ok = pcall(function()
                local KL = import("KismetSystemLibrary")
                local world = slua.getWorld()
                if not (KL and KL.ExecuteConsoleCommand and world) then error("missing console API") end
                for _, command in ipairs(enabled and spec.on or spec.off) do
                    KL.ExecuteConsoleCommand(world, command)
                end
            end)
            if ok then __AKIFVisualPrevious[key] = enabled end
          end
        end
    end
end

local __AKIFLastFPSEnabled = false
_G.AKIFRequest165FPS = function()
    local enabled = _G.LexusConfig and _G.LexusConfig.UnlockFPS == true
    if not enabled then __AKIFLastFPSEnabled = false; return end
    if __AKIFLastFPSEnabled then return end
    if not (_G.LexusState and _G.LexusState.GraphicsUnlocked) then
        pcall(__AKIFLegacyGraphicsUnlock)
    end
    local ok = pcall(function()
        local KL = import("KismetSystemLibrary")
        local world = slua.getWorld()
        if not (KL and KL.ExecuteConsoleCommand and world) then error("missing console API") end
        KL.ExecuteConsoleCommand(world, "t.MaxFPS 165")
        KL.ExecuteConsoleCommand(world, "r.FrameRateLimit 165")
    end)
    if ok then __AKIFLastFPSEnabled = true end
end

-- Slow when disabled, fast only while TouchAim is enabled.
local __AKIFTouchLoopStarted = false
local __AKIFTouchToken = 0
local function __AKIFTouchTick(token)
    if token ~= __AKIFTouchToken then return end
    local enabled = (_G._LICENSE_OK == true and not _G._MOD_EXPIRED) and _G.LexusConfig and _G.LexusConfig.AimTouchEnable == true
    if enabled and _G.AimTouch then pcall(_G.AimTouch) end
    local okTicker, ticker = pcall(require, "common.time_ticker")
    if okTicker and ticker and ticker.AddTimerOnce then
        ticker.AddTimerOnce(enabled and 0.016 or 0.2, function() __AKIFTouchTick(token) end)
    else
        __AKIFTouchLoopStarted = false
    end
end
local function __AKIFStartTouchLoop()
    if __AKIFTouchLoopStarted then return end
    __AKIFTouchLoopStarted = true
    __AKIFTouchToken = __AKIFTouchToken + 1
    __AKIFTouchTick(__AKIFTouchToken)
end

_G.AKIFRuntimeBridgeStatus = {
    TouchAimHandler = (type(_G.AimTouch) == "function"),
    VisualHandler = (type(_G.AKIFApplyVisualPreferences) == "function"),
    FPSRequestHandler = (type(_G.AKIFRequest165FPS) == "function"),
    FPSGraphicsUIHandler = (type(__AKIFLegacyGraphicsUnlock) == "function"),
    Unported = "Legacy BRUTAL weapon mods; original legacy file lacks ApplyWeaponMod definition"
}


-- AKIF_VIP_KEY_OTA_INTEGRATION_V1 (embedded self-hosted module)
local __AKIFVIPModuleOK, __AKIFVIPModuleError = pcall(function()
local Vector2D = _G.FVector2D or import("Vector2D")
local LinearColor = _G.FLinearColor or import("LinearColor")
local SlateColor = _G.FSlateColor or (pcall(import, "SlateColor") and import("SlateColor")) or (pcall(import, "/Script/SlateCore.SlateColor") and import("/Script/SlateCore.SlateColor"))

local isExpired = not (_G._LICENSE_OK == true)
local _loopsStarted = false
local StartModLoops = nil
local LoadRemoteScript = nil

-- ============================================================================
-- CONFIG - AKIF BRANDING (Self-Hosted Web Key Management Panel)
-- ============================================================================
local CONFIG = {
    -- Replace 'your-domain.com/panel' with your actual Hostinger domain & path
    LOGIN_URL       = "https://teamespvip.com/panel/api.php?action=connect",
    HEARTBEAT_URL   = "https://teamespvip.com/panel/api.php?action=heartbeat",
    SCRIPT_CHECK_URL= "https://teamespvip.com/panel/api.php?action=check_script",
    SCRIPT_GET_URL  = "https://teamespvip.com/panel/api.php?action=get_script",
    GAME_NAME       = "pubg",
    BRAND_NAME      = "TeamESP VIP OFFICIAL",
    BRAND_SUB       = "PREMIUM ACCESS",
    SUPPORT_TEXT    = "Get Key / Support : WhatsApp",
    WHATSAPP_URL    = "https://chat.whatsapp.com/BLP3aooHY4HFGru7wCNyJU",
    WHATSAPP_HANDLE = "WhatsApp Community",
    DEVELOPER       = "@espakif",
    FOOTER_LEFT     = "[+] 100% ID SAFE",
    FOOTER_MID      = ">> OWNER @espakif",
    FOOTER_RIGHT    = "[*] PREMIUM VIP",
}

-- ============================================================================
-- DEVICE BASE PATH DETECTION
-- ============================================================================
local function DetectBasePath()
    -- 1. iOS Sandbox Documents Check (Crucial for iPhone/iPad)
    local home = (os and os.getenv and os.getenv("HOME"))
    if home and home ~= "" then
        local iosDoc = home .. "/Documents/"
        local f = io.open(iosDoc .. ".rw_test", "w")
        if f then
            f:write("1")
            f:close()
            os.remove(iosDoc .. ".rw_test")
            return iosDoc
        end
        return iosDoc
    end

    -- 2. Android Scoped Storage Paths
    local pkgs = {
        "com.tencent.ig", "com.pubg.imobile", "com.pubg.krmobile",
        "com.vng.pubgmobile", "com.rekoo.pubg", "com.rekoo.pubgm"
    }
    for _, pkg in ipairs(pkgs) do
        local p = "/storage/emulated/0/Android/data/" .. pkg .. "/files/config.ini"
        local f = io.open(p, "r")
        if f then f:close() return "/storage/emulated/0/Android/data/" .. pkg .. "/files/" end
    end
    for _, pkg in ipairs(pkgs) do
        local p = "/storage/emulated/0/Android/data/" .. pkg .. "/files/UE4Game/"
        local f = io.open(p, "r")
        if f then f:close() return "/storage/emulated/0/Android/data/" .. pkg .. "/files/" end
    end
    return "/storage/emulated/0/Android/data/com.pubg.imobile/files/"
end

local BASE_PATH = DetectBasePath()

local AKIF_KEY_PATHS = {
    BASE_PATH .. "keys.txt",
    BASE_PATH .. "AKIF_Key.txt",
    BASE_PATH .. "AKIF/keys.txt",
    BASE_PATH .. "AKIF/AKIF_Key.txt",
    BASE_PATH .. "AKIFCONFIG/keys.txt",
    BASE_PATH .. "AKIFCONFIG/key.txt",
    BASE_PATH .. "UE4Game/ShadowTrackerExtra/ShadowTrackerExtra/Saved/SaveGames/keys.txt",
    BASE_PATH .. "UE4Game/ShadowTrackerExtra/ShadowTrackerExtra/Saved/Paks/keys.txt",
    "Documents/keys.txt",
    "Documents/AKIF_Key.txt",
    "/Documents/AKIF_Key.txt",
    "Documents/AKIF/keys.txt",
    "../Documents/keys.txt",
    "UE4Game/ShadowTrackerExtra/ShadowTrackerExtra/Saved/keys.txt",
    "UE4Game/ShadowTrackerExtra/ShadowTrackerExtra/Saved/SaveGames/keys.txt"
}

local UID_FILE_PATHS = {
    BASE_PATH .. "uid.txt",
    BASE_PATH .. "AKIF/uid.txt",
    BASE_PATH .. "AKIFCONFIG/uid.txt",
    BASE_PATH .. "UE4Game/ShadowTrackerExtra/ShadowTrackerExtra/Saved/SaveGames/uid.txt"
}

pcall(function()
    local home = (os and os.getenv and os.getenv("HOME"))
    if home and home ~= "" then
        table.insert(AKIF_KEY_PATHS, home .. "/Documents/AKIF/keys.txt")
        table.insert(AKIF_KEY_PATHS, home .. "/Documents/keys.txt")
        table.insert(AKIF_KEY_PATHS, 1, home .. "/Documents/AKIF_Key.txt")
    end
end)

-- ============================================================================
-- REAL DEVICE HWID (7 SOURCES)
-- ============================================================================
local function getDeviceId()
    if _G._CURRENT_USER_HWID and _G._CURRENT_USER_HWID ~= "" and _G._CURRENT_USER_HWID ~= "UNKNOWN" then
        return _G._CURRENT_USER_HWID
    end
    local hwid = nil

    pcall(function()
        local Lib = import("STExtraBlueprintFunctionLibrary")
        if Lib and Lib.GetDeviceID then
            local did = Lib.GetDeviceID()
            if did and did ~= "" then hwid = did end
        end
    end)

    if not hwid or hwid == "" then
        pcall(function()
            local KSL = import("KismetSystemLibrary")
            if KSL and KSL.GetDeviceId then
                local did = KSL:GetDeviceId()
                if did and did ~= "" then hwid = did end
            end
            if (not hwid or hwid == "") and KSL and KSL.GetDeviceIdOS then
                local did = KSL:GetDeviceIdOS()
                if did and did ~= "" then hwid = did end
            end
        end)
    end

    if not hwid or hwid == "" then
        pcall(function()
            local GS = import("GameplayStatics")
            if GS and GS.GetDeviceId then
                local did = GS:GetDeviceId()
                if did and did ~= "" then hwid = did end
            end
        end)
    end

    if not hwid or hwid == "" then
        pcall(function()
            local aid = os.getenv("ANDROID_ID")
            if aid and aid ~= "" then hwid = aid end
        end)
    end

    if not hwid or hwid == "" then
        pcall(function()
            for _, p in ipairs(UID_FILE_PATHS) do
                local f = io.open(p, "r")
                if f then
                    local saved = f:read("*all")
                    f:close()
                    if saved then
                        saved = saved:gsub("%s+", "")
                        if #saved >= 3 then hwid = saved break end
                    end
                end
            end
        end)
    end

    if not hwid or hwid == "" then
        hwid = "DEV-" .. tostring(math.random(100000, 999999)) .. tostring(os.time())
        pcall(function()
            for _, p in ipairs(UID_FILE_PATHS) do
                local w = io.open(p, "w")
                if w then w:write(hwid) w:close() break end
            end
        end)
    end

    hwid = tostring(hwid):gsub("[^A-Za-z0-9%-_]", "")
    _G._CURRENT_USER_HWID = hwid
    return hwid
end

local function getUIDFromPC()
    local uid = nil
    pcall(function()
        local pc = slua_GameFrontendHUD and slua_GameFrontendHUD.GetPlayerController and slua_GameFrontendHUD:GetPlayerController()
        if pc then
            if pc.UID then uid = tostring(pc.UID) end
            if (not uid or uid == "" or uid == "0") and pc.PlayerState and pc.PlayerState.UID then
                uid = tostring(pc.PlayerState.UID)
            end
        end
    end)
    if uid == "" or uid == "0" then uid = nil end
    return uid
end

local function getSerial()
    local hwid = getDeviceId()
    if hwid and hwid ~= "" and not hwid:match("^DEV%-") then return hwid end
    local uid = getUIDFromPC()
    if uid and uid ~= "" then return uid end
    return hwid or "UNKNOWN"
end

-- ============================================================================
-- MULTI-PATH KEY SAVE / READ / DELETE
-- ============================================================================
local function SaveKeyToAllPaths(key)
    if not key or key == "" then return false end
    key = tostring(key):gsub("%s+", ""):gsub("^@", "")
    local persisted = false
    pcall(function()
        if Client and Client.SaveStringToFile then
            Client.SaveStringToFile(key, "SaveGames/keys.txt")
            Client.SaveStringToFile(key, "keys.txt")
            -- A call returning without an error isn't proof it reached disk.
            if Client.LoadFileToString then
                local check = Client.LoadFileToString("SaveGames/keys.txt")
                if check == key then persisted = true end
                if not persisted then
                    check = Client.LoadFileToString("keys.txt")
                    if check == key then persisted = true end
                end
            end
        end
    end)

    for _, fullPath in ipairs(AKIF_KEY_PATHS) do
        pcall(function()
            local dir = fullPath:match("(.+)/[^/]+$")
            if dir and os and os.execute then
                os.execute("mkdir -p \"" .. dir .. "\" 2>/dev/null")
            end
            local f = io.open(fullPath, "w")
            if f then
                local wrote = f:write(key)
                local closed = f:close()
                if wrote and closed then
                    local r = io.open(fullPath, "r")
                    if r then
                        local verify = r:read("*a")
                        r:close()
                        if verify == key then persisted = true end
                    end
                end
            end
        end)
    end
    _G.AKIFVIPKeyStoredOnDisk = persisted
    return persisted
end
local function ReadKeyFromAllPaths()
    local okEngine, engineKey = pcall(function()
        if Client and Client.LoadFileToString then
            local str = Client.LoadFileToString("SaveGames/keys.txt")
            if (not str or str == "") and Client.LoadFileToString then
                str = Client.LoadFileToString("keys.txt")
            end
            return str
        end
    end)
    if okEngine and engineKey and type(engineKey) == "string" then
        local trimmed = engineKey:gsub("%s+", ""):gsub("^@", "")
        if #trimmed >= 3 then return trimmed end
    end

    for _, fullPath in ipairs(AKIF_KEY_PATHS) do
        local ok, content = pcall(function()
            local f = io.open(fullPath, "r")
            if f then local c = f:read("*a") f:close() return c end
        end)
        if ok and content and type(content) == "string" then
            local trimmed = content:gsub("%s+", ""):gsub("^@", "")
            if #trimmed >= 3 then return trimmed end
        end
    end
    return nil
end

local function DeleteKeyFromAllPaths()
    pcall(function()
        if Client and Client.SaveStringToFile then
            Client.SaveStringToFile("", "SaveGames/keys.txt")
            Client.SaveStringToFile("", "keys.txt")
        end
    end)
    for _, fullPath in ipairs(AKIF_KEY_PATHS) do
        pcall(function() os.remove(fullPath) end)
    end
end

local function saveKeyToFile(key)
    _G._LICENSE_KEY = key
    local written = SaveKeyToAllPaths(key)
    if not written and _G.AKIFRecordDiagnostic then
        _G.AKIFRecordDiagnostic("VIP persistence", "No writable key storage: next launch may require login")
    end
    return written
end
local function readKeyFromFile() return ReadKeyFromAllPaths() end
local function deleteKeyFile() _G._LICENSE_KEY = nil DeleteKeyFromAllPaths() end
local function getCurrentKey()
    if _G._LICENSE_KEY and _G._LICENSE_KEY ~= "" then return _G._LICENSE_KEY end
    return ReadKeyFromAllPaths()
end

-- ============================================================================
-- SIGN/HASH SYSTEM (ANTI-TAMPER)
-- ============================================================================
local function GenerateSign(user_key, hwid, timestamp, nonce)
    local str = tostring(user_key) .. "AKIF" .. tostring(hwid) .. "mod" .. tostring(timestamp) .. tostring(nonce)
    local hash = 5381
    for i = 1, #str do
        hash = (hash * 33 + string.byte(str, i)) % 4294967296
    end
    return tostring(math.floor(hash % 2147483647))
end

-- ============================================================================
-- MAP REASON
-- ============================================================================
local function mapReason(reason)
    if not reason then return "nonet" end
    if reason == "USER BLOCKED" or reason == "USER_BLOCKED" then return "blocked" end
    if reason == "EXPIRED KEY" or reason == "KEY_EXPIRED" then return "expired" end
    if reason == "MAX DEVICE REACHED" or reason == "DEVICE_MISMATCH" then return "device_limit" end
    if reason == "USER OR GAME NOT REGISTERED" or reason == "INVALID_KEY" then return "invalid" end
    if reason == "INVALID SIGNATURE" or reason == "INVALID_SIGNATURE" then return "invalid_sign" end
    if reason == "EXPIRED REQUEST" then return "expired_request" end
    return "nonet"
end

-- ============================================================================
-- HTTP MANAGER RESOLVER (Handles both early boot and runtime module loading)
-- ============================================================================
local function GetHttpManager()
    local httpMgr = nil
    pcall(function()
        local MM = _G.ModuleManager
        if not MM or not MM.GetModule then
            local ok, mod = pcall(require, "client.module_framework.ModuleManager")
            if ok and mod then MM = mod end
        end
        if MM and MM.GetModule and MM.CommonModuleConfig and MM.CommonModuleConfig.http_manager then
            httpMgr = MM.GetModule(MM.CommonModuleConfig.http_manager)
        end
    end)
    return httpMgr
end

-- ============================================================================
-- LICENSE CHECK API (WITH SIGN/HASH) - Connected to Self-Hosted AKIF Panel
-- ============================================================================
local function checkLicense(key, serial, callback, attempt)
    local httpMgr = GetHttpManager()
    if not httpMgr or not httpMgr.Post then
        attempt = (attempt or 0) + 1
        if attempt > 12 then
            if callback then callback(false, "nonet", nil) end
            return
        end
        local ticker = pcall(require, "common.time_ticker") and require("common.time_ticker")
        if ticker and ticker.AddTimerOnce then
            ticker.AddTimerOnce(1.0, function()
                checkLicense(key, serial, callback, attempt)
            end)
            return
        end
        callback(false, "nonet", nil)
        return
    end

    local timestamp = os.time()
    math.randomseed(timestamp)
    local nonce = math.random(100000, 999999)
    local sign = GenerateSign(key, serial, timestamp, nonce)

    local headers = { ["Content-Type"] = "application/x-www-form-urlencoded" }
    local body = string.format(
        "game=%s&user_key=%s&serial=%s&timestamp=%d&nonce=%d&sign=%s&auth_mode=key_auth",
        CONFIG.GAME_NAME, key, serial, timestamp, nonce, sign
    )

    httpMgr:Post(CONFIG.LOGIN_URL, headers, body, nil, function(ok, response)
        if ok and response then
            if response:find("\"status\"%s*:%s*true") then
                if response:find("\"data\"%s*:") then
                    local expiry = nil
                    pcall(function()
                        expiry = response:match("\"expiry\"%s*:%s*(%d+)")
                        if not expiry then expiry = response:match("\"days\"%s*:%s*(%d+)") end
                    end)
                    callback(true, nil, expiry)
                    return
                end
            end
            local reason = nil
            pcall(function()
                if response then reason = response:match("\"reason\"%s*:%s*\"([^\"]+)\"") end
            end)
            callback(false, mapReason(reason), nil)
        else
            callback(false, "nonet", nil)
        end
    end, 15)
end

-- ============================================================================
-- HEARTBEAT API (WITH SIGN) - Keepalive to Self-Hosted AKIF Panel
-- ============================================================================
local function sendHeartbeat(key, serial)
    pcall(function()
        if not key or not serial then return end
        local httpMgr = GetHttpManager()
        if not httpMgr or not httpMgr.Post then return end

        local timestamp = os.time()
        math.randomseed(timestamp)
        local nonce = math.random(100000, 999999)
        local sign = GenerateSign(key, serial, timestamp, nonce)

        local headers = { ["Content-Type"] = "application/x-www-form-urlencoded" }
        local body = string.format(
            "user_key=%s&serial=%s&timestamp=%d&nonce=%d&sign=%s",
            key, serial, timestamp, nonce, sign
        )
        httpMgr:Post(CONFIG.HEARTBEAT_URL, headers, body, nil, function(ok, response) end, 10)
    end)
end

-- ============================================================================
-- OPEN WHATSAPP
-- ============================================================================
local function openWhatsApp()
    pcall(function()
        local KSL = import("KismetSystemLibrary")
        if KSL and KSL.LaunchURL then KSL.LaunchURL(CONFIG.WHATSAPP_URL) end
    end)
    pcall(function()
        local Web = require("client.slua.logic.url.logic_webview_sdk")
        if Web and Web.OpenURL then Web:OpenURL(CONFIG.WHATSAPP_URL) end
    end)
end

-- ============================================================================
-- GET MSG BOX
-- ============================================================================
local MsgBox = nil
local function GetMsgBox()
    if MsgBox and MsgBox.Show then return MsgBox end
    local candidates = {
        "client.slua.logic.common.logic_common_msg_box",
        "client.slua.logic.message_box",
        "logic_common_msg_box",
        "message_box"
    }
    for _, p in ipairs(candidates) do
        local ok, mod = pcall(require, p)
        if ok and mod and mod.Show then MsgBox = mod return MsgBox end
        if package.loaded[p] and package.loaded[p].Show then MsgBox = package.loaded[p] return MsgBox end
    end
    return nil
end

local function showMsgBox(title, body)
    pcall(function()
        local msgBox = GetMsgBox()
        if msgBox and msgBox.Show then msgBox.Show(4, title, body) end
    end)
end

-- ============================================================================
-- POPUP 2: WELCOME DIALOG
-- ============================================================================
_G._WELCOME_SHOWN = _G._WELCOME_SHOWN or false

local function ShowWelcomeDialog(serial, expiryDays, forceShow)
    if _G._WELCOME_SHOWN and not forceShow then return end
    _G._WELCOME_SHOWN = true

    pcall(function()
        local Msg = GetMsgBox()
        if not Msg or not Msg.Show then return end

        local daysStr = "Permanent VIP"
        if expiryDays and tonumber(expiryDays) and tonumber(expiryDays) > 0 then
            daysStr = tostring(expiryDays) .. " Days Remaining"
        end

        local hwidStr = tostring(serial or "")
        if #hwidStr > 16 then hwidStr = hwidStr:sub(1, 16) .. "..." end

        local welcomeBody = table.concat({
            "Welcome to " .. CONFIG.BRAND_NAME .. " Framework",
            "----------------------------------------",
            "License Status  : Active VIP (Verified)",
            "Validity Period : " .. daysStr,
            "Build Version   : " .. CONFIG.BRAND_NAME .. " v1.0",
            "Panel Access    : Verified",
            "Device HWID     : " .. hwidStr,
            "----------------------------------------",
            "Access menu via Settings -> " .. CONFIG.BRAND_NAME .. " tab",
            "",
            "WhatsApp Support : " .. CONFIG.WHATSAPP_HANDLE,
            "Developer        : " .. CONFIG.DEVELOPER
        }, string.char(10))

        Msg.Show(2, CONFIG.BRAND_NAME, welcomeBody,
            function() openWhatsApp() end,
            function() end,
            "WhatsApp", "Continue")
    end)
end

-- ============================================================================
-- POPUP 1: KEY INPUT POPUP (CHAT ROOM HACK)
-- ============================================================================
local UIManager = nil
pcall(function()
    local ok, ui_mgr = pcall(require, "client.slua_ui_framework.manager")
    if ok then UIManager = ui_mgr end
end)

_G._KEY_POPUP_ACTIVE = false
_G._LICENSE_OK = _G._LICENSE_OK or false
_G._AUTH_IN_PROGRESS = _G._AUTH_IN_PROGRESS or false
_G._REJECT_DIALOG_ACTIVE = false

local ShowKeyInputPopup = nil

local function ScheduleReopenKeyPopup(onSuccessCallback)
    if _G._LICENSE_OK or _G._AUTH_IN_PROGRESS or _G._KEY_POPUP_ACTIVE or _G._REJECT_DIALOG_ACTIVE then return end
    local ticker = pcall(require, "common.time_ticker") and require("common.time_ticker")
    if ticker and ticker.AddTimerOnce then
        ticker.AddTimerOnce(0.25, function()
            if not _G._LICENSE_OK and not _G._AUTH_IN_PROGRESS and not _G._KEY_POPUP_ACTIVE and not _G._REJECT_DIALOG_ACTIVE then
                if ShowKeyInputPopup then ShowKeyInputPopup(onSuccessCallback) end
            end
        end)
    end
end

ShowKeyInputPopup = function(onSuccessCallback)
    if _G._LICENSE_OK or _G._KEY_POPUP_ACTIVE or _G._AUTH_IN_PROGRESS or _G._REJECT_DIALOG_ACTIVE then return end
    _G._KEY_POPUP_ACTIVE = true

    local okChat, ChatRoom = pcall(require, "client.slua.logic.lobby_chat.chatroom.logic_chat_channel_chat_room")
    if not UIManager then
        local okUI, ui_mgr = pcall(require, "client.slua_ui_framework.manager")
        if okUI then UIManager = ui_mgr end
    end

    if not okChat or not ChatRoom or not UIManager or not UIManager.ShowUI or not UIManager.UI_Config or not UIManager.UI_Config.ui_chat_room_password then
        _G._KEY_POPUP_ACTIVE = false
        pcall(function()
            local msgBox = GetMsgBox()
            if msgBox and msgBox.Show then
                msgBox.Show(2, "Activation Required",
                    "A valid VIP license key is required to activate.\n" ..
                    "----------------------------------------\n" ..
                    "Build Version    : " .. CONFIG.BRAND_NAME .. "\n" ..
                    "----------------------------------------\n" ..
                    "To purchase an active key, contact:\n" ..
                    "WhatsApp Support : " .. CONFIG.WHATSAPP_HANDLE .. "\n" ..
                    "Developer        : " .. CONFIG.DEVELOPER,
                    function() openWhatsApp() end,
                    function() ShowKeyInputPopup(onSuccessCallback) end,
                    "WhatsApp", "Retry Key")
            end
        end)
        return
    end

    pcall(function()
        local okStrUtil, StringUtil = pcall(require, "common.string_util")
        if okStrUtil and StringUtil then
            if not _G._Orig_GetValidString_EnglishOrNumber then
                _G._Orig_GetValidString_EnglishOrNumber = StringUtil.GetValidString_EnglishOrNumber
            end
            StringUtil.GetValidString_EnglishOrNumber = function(orgStr, maxLen)
                if _G._KEY_POPUP_ACTIVE then
                    return tostring(orgStr or ""):gsub("[\r\n\t ]", "")
                end
                if _G._Orig_GetValidString_EnglishOrNumber then
                    return _G._Orig_GetValidString_EnglishOrNumber(orgStr, maxLen)
                end
                return orgStr
            end
        end
    end)

    pcall(function()
        local okPsw, CUIPsw = pcall(require, "client.slua.umg.lobby_chat.chatroom.ui_chat_room_password")
        if okPsw and CUIPsw then
            local impl = CUIPsw.__inner_impl or CUIPsw
            if impl then
                if not _G._Orig_OnPasswordTextChanged then
                    _G._Orig_OnPasswordTextChanged = impl.OnPasswordTextChanged
                end
                impl.OnPasswordTextChanged = function(self, txt)
                    if _G._KEY_POPUP_ACTIVE then
                        if self and self.UIRoot and self.UIRoot.InputBox_Psw and self.UIRoot.InputBox_Psw.message_input then
                            local cleanTxt = tostring(txt or ""):gsub("[\r\n\t ]", "")
                            self.UIRoot.InputBox_Psw.message_input:SetText(cleanTxt)
                        end
                    elseif _G._Orig_OnPasswordTextChanged then
                        _G._Orig_OnPasswordTextChanged(self, txt)
                    end
                end

                if not _G._Orig_OnShow_Psw then
                    _G._Orig_OnShow_Psw = impl.OnShow
                end
                impl.OnShow = function(self)
                    if _G._Orig_OnShow_Psw then _G._Orig_OnShow_Psw(self) end
                    if _G._KEY_POPUP_ACTIVE then
                        pcall(function()
                            if self.Common_Popup and self.Common_Popup.SetData then
                                self.Common_Popup:SetData(self, "ENTER VIP LICENSE KEY")
                            end
                        end)
                    end
                end
            end
        end
    end)

    if UIManager and UIManager.CloseUI and not _G._Orig_UIManager_CloseUI then
        _G._Orig_UIManager_CloseUI = UIManager.CloseUI
        UIManager.CloseUI = function(config, queueParamTable)
            if _G._Orig_UIManager_CloseUI then _G._Orig_UIManager_CloseUI(config, queueParamTable) end
            if config and UIManager.UI_Config and config == UIManager.UI_Config.ui_chat_room_password then
                _G._KEY_POPUP_ACTIVE = false
                ScheduleReopenKeyPopup(onSuccessCallback)
            end
        end
    end

    if not _G._Orig_send_join_channel_req then
        _G._Orig_send_join_channel_req = ChatRoom.send_join_channel_req
    end

    ChatRoom.send_join_channel_req = function(arg1, arg2, arg3)
        local enteredKey = (type(arg2) == "string" and arg2 ~= "") and arg2 or (type(arg1) == "string" and arg1 or "")

        pcall(function()
            local ui = UIManager.GetUI and UIManager.GetUI(UIManager.UI_Config.ui_chat_room_password)
            if ui and ui.UIRoot and ui.UIRoot.InputBox_Psw and ui.UIRoot.InputBox_Psw.message_input then
                local boxText = ui.UIRoot.InputBox_Psw.message_input:GetText()
                if boxText and #boxText > #enteredKey then enteredKey = boxText end
            end
        end)

        pcall(function()
            UIManager.CloseUI(UIManager.UI_Config.ui_chat_room_password)
        end)

        ChatRoom.send_join_channel_req = _G._Orig_send_join_channel_req
        _G._KEY_POPUP_ACTIVE = false

        if not enteredKey or enteredKey == "" then
            pcall(function()
                local msgBox = GetMsgBox()
                if msgBox and msgBox.Show then
                    msgBox.Show(1, "License Key Required",
                        "Please enter your VIP license key to activate.\n" ..
                        "----------------------------------------\n" ..
                        "Key input cannot be empty.\n\n" ..
                        "WhatsApp Support : " .. CONFIG.WHATSAPP_HANDLE,
                        function() ShowKeyInputPopup(onSuccessCallback) end,
                        nil, "Retry", "")
                end
            end)
            return
        end

        enteredKey = enteredKey:gsub("%s+", ""):gsub("^@", ""):upper()
        saveKeyToFile(enteredKey)
        _G._AUTH_IN_PROGRESS = true

        local serial = getSerial()
        checkLicense(enteredKey, serial, function(success, reason, expiry)
            _G._AUTH_IN_PROGRESS = false
            if success then
                saveKeyToFile(enteredKey)
                _G._LICENSE_OK = true
                _G._LICENSE_UID = serial
                _G._MOD_EXPIRED = false
                _G.AKIFVIPExpiryDays = tonumber(expiry)
                if _G.AKIFRecordDiagnostic then _G.AKIFRecordDiagnostic("VIP verified", "server verification passed") end
                _G._REJECT_DIALOG_ACTIVE = false

                ShowWelcomeDialog(serial, expiry)

                -- Preserve existing V2 feature settings; do not turn every toggle ON.
                -- No additional game-integrity or bypass hooks are installed.

                if onSuccessCallback then pcall(onSuccessCallback) end
                if _G.StartModLoops then pcall(_G.StartModLoops) end
                pcall(function()
                    if LoadRemoteScript and not _G._AKIF_OTA_BOOTED then
                        _G._AKIF_OTA_BOOTED = true
                        LoadRemoteScript()
                    end
                end)
            else
                _G._REJECT_DIALOG_ACTIVE = true
                deleteKeyFile()

                if reason == "nonet" then
                    pcall(function()
                        local Msg = GetMsgBox()
                        if Msg and Msg.Show then
                            Msg.Show(2, "Connection Error",
                                "Unable to connect to authentication server.\n" ..
                                "Check your internet or VPN connection and retry.\n" ..
                                "----------------------------------------\n" ..
                                "WhatsApp Support : " .. CONFIG.WHATSAPP_HANDLE .. "\n" ..
                                "Developer        : " .. CONFIG.DEVELOPER,
                                function() _G._REJECT_DIALOG_ACTIVE = false ShowKeyInputPopup(onSuccessCallback) end,
                                function() _G._REJECT_DIALOG_ACTIVE = false ShowKeyInputPopup(onSuccessCallback) end,
                                "Retry", "Reapply Key")
                        else
                            _G._REJECT_DIALOG_ACTIVE = false
                            ScheduleReopenKeyPopup(onSuccessCallback)
                        end
                    end)
                else
                    local reasonText = "Invalid Key or Device Limit Reached"
                    if reason == "invalid" then reasonText = "USER OR GAME NOT REGISTERED"
                    elseif reason == "blocked" then reasonText = "USER BLOCKED"
                    elseif reason == "expired" then reasonText = "EXPIRED KEY"
                    elseif reason == "device_limit" then reasonText = "MAX DEVICE REACHED"
                    elseif reason == "invalid_sign" then reasonText = "INVALID SIGNATURE - TAMPERED"
                    elseif reason == "expired_request" then reasonText = "REQUEST EXPIRED - RETRY"
                    end

                    local rejectBody = table.concat({
                        "Your license could not be verified.",
                        "----------------------------------------",
                        "Failure Reason : " .. reasonText,
                        "License Key    : " .. tostring(enteredKey),
                        "Device HWID    : " .. tostring(serial),
                        "----------------------------------------",
                        "For assistance, device reset, or license renewal:",
                        "WhatsApp Support : " .. CONFIG.WHATSAPP_HANDLE,
                        "Developer        : " .. CONFIG.DEVELOPER
                    }, string.char(10))

                    pcall(function()
                        local Msg = GetMsgBox()
                        if Msg and Msg.Show then
                            Msg.Show(2, "License Verification Failed", rejectBody,
                                function()
                                    _G._REJECT_DIALOG_ACTIVE = false
                                    openWhatsApp()
                                    ScheduleReopenKeyPopup(onSuccessCallback)
                                end,
                                function()
                                    _G._REJECT_DIALOG_ACTIVE = false
                                    ShowKeyInputPopup(onSuccessCallback)
                                end,
                                "WhatsApp", "Reapply Key")
                        else
                            _G._REJECT_DIALOG_ACTIVE = false
                            ScheduleReopenKeyPopup(onSuccessCallback)
                        end
                    end)
                end
            end
        end)
    end

    UIManager.ShowUI(UIManager.UI_Config.ui_chat_room_password, "999")

    pcall(function()
        local ui = UIManager.GetUI and UIManager.GetUI(UIManager.UI_Config.ui_chat_room_password)
        if ui then
            rawset(ui, "OnPasswordTextChanged", function(self, txt)
                if self and self.UIRoot and self.UIRoot.InputBox_Psw and self.UIRoot.InputBox_Psw.message_input then
                    local cleanTxt = tostring(txt or ""):gsub("[\r\n\t ]", "")
                    self.UIRoot.InputBox_Psw.message_input:SetText(cleanTxt)
                end
            end)
            if ui.Common_Popup and ui.Common_Popup.SetData then
                pcall(function() ui.Common_Popup:SetData(ui, "ENTER VIP LICENSE KEY") end)
            end
            if ui.UIRoot and ui.UIRoot.InputBox_Psw and ui.UIRoot.InputBox_Psw.message_input then
                pcall(function() ui.UIRoot.InputBox_Psw.message_input:SetMaxLength(999) end)
            end
        end
    end)
end

-- ============================================================================
-- PHONE STATS BRANDING
-- ============================================================================
local function BrandPhoneStatsWidget(ui)
    if not ui or not ui.UIRoot or not ui.UIRoot.TextBlock_quality then return false end
    pcall(function()
        local brand = CONFIG.BRAND_NAME or "AKIF VIP OFFICIAL"
        ui.UIRoot.TextBlock_quality:SetText(brand)
        local LC = import("LinearColor") or _G.FLinearColor
        local SC = import("SlateColor") or _G.FSlateColor
        if SC and LC then
            pcall(function() ui.UIRoot.TextBlock_quality:SetColorAndOpacity(SC(LC(1, 1, 1, 1))) end)
        end
        ui._AKIF_phone_branded = true
    end)
    return true
end

local function ApplyPhoneStatsBranding()
    local targetModules = {
        "GameLua.Mod.Library.Client.UI.IngamePhoneStateUI",
        "client.slua.umg.MainCity.Immersion.MainCity_IngameImmersion_UIBP",
        "MainCity_IngameImmersion_UIBP"
    }

    local function HookPhoneModule(modName)
        pcall(function()
            local mod = package.loaded[modName]
            if not mod then
                local ok, m = pcall(require, modName)
                if ok and m then mod = m end
            end
            local impl = mod and (mod.__inner_impl or mod)
            if impl and type(impl) == "table" and not impl._AKIF_phone_hooked then
                local origUpdate = impl.UpdateArtQualityUI
                impl.UpdateArtQualityUI = function(self, a, b)
                    if origUpdate then pcall(origUpdate, self, a, b) end
                    BrandPhoneStatsWidget(self)
                end

                local origInit = impl.InitUI
                impl.InitUI = function(self)
                    if origInit then pcall(origInit, self) end
                    BrandPhoneStatsWidget(self)
                end

                local origBattery = impl.TickRefreshBatteryInfo
                impl.TickRefreshBatteryInfo = function(self)
                    if origBattery then pcall(origBattery, self) end
                    if self._AKIF_phone_branded ~= true then
                        BrandPhoneStatsWidget(self)
                    end
                end

                impl._AKIF_phone_hooked = true
            end
        end)
    end

    for _, m in ipairs(targetModules) do HookPhoneModule(m) end

    pcall(function()
        local mgr = package.loaded["client.slua_ui_framework.manager"] or _G.UIManager
        if not mgr then
            local ok, m = pcall(require, "client.slua_ui_framework.manager")
            if ok and m then mgr = m end
        end
        if not mgr or not mgr.GetUI then return end

        local candidates = {}
        if mgr.UI_Config_InGame and mgr.UI_Config_InGame.PhoneStateUI then
            table.insert(candidates, mgr.GetUI(mgr.UI_Config_InGame.PhoneStateUI))
        end
        if mgr.UI_Config and mgr.UI_Config.MainCity_IngameImmersion_UIBP then
            table.insert(candidates, mgr.GetUI(mgr.UI_Config.MainCity_IngameImmersion_UIBP))
        end
        if mgr.GetConfigByKey then
            local c1 = mgr.GetConfigByKey("PhoneStateUI")
            if c1 then table.insert(candidates, mgr.GetUI(c1)) end
            local c2 = mgr.GetConfigByKey("MainCity_IngameImmersion_UIBP")
            if c2 then table.insert(candidates, mgr.GetUI(c2)) end
        end

        for _, ui in ipairs(candidates) do
            if ui then BrandPhoneStatsWidget(ui) end
        end
    end)
end
_G.ApplyPhoneStatsBranding = ApplyPhoneStatsBranding
pcall(ApplyPhoneStatsBranding)

-- ============================================================================
-- REMOTE SCRIPT CACHE & LOADER (OTA LIVE SCRIPT UPDATES)
-- ============================================================================
local function ReadCachedScript()
    local okEngine, content = pcall(function()
        if Client and Client.LoadFileToString then
            local str = Client.LoadFileToString("SaveGames/remote_script.lua")
            if str and #str > 10 then return str end
            str = Client.LoadFileToString("remote_script.lua")
            if str and #str > 10 then return str end
        end
    end)
    if okEngine and content and type(content) == "string" and #content > 10 then
        return content
    end

    local okIo, ioContent = pcall(function()
        local p = BASE_PATH .. "remote_script.lua"
        local f = io.open(p, "r")
        if f then local c = f:read("*a") f:close() return c end
        local p2 = BASE_PATH .. "AKIFCONFIG/remote_script.lua"
        local f2 = io.open(p2, "r")
        if f2 then local c2 = f2:read("*a") f2:close() return c2 end
        -- iOS sandbox paths
        local f3 = io.open("Documents/remote_script.lua", "r")
        if f3 then local c3 = f3:read("*a") f3:close() if c3 and #c3 > 10 then return c3 end end
        local home = (os and os.getenv and os.getenv("HOME"))
        if home and home ~= "" then
            local f4 = io.open(home .. "/Documents/remote_script.lua", "r")
            if f4 then local c4 = f4:read("*a") f4:close() if c4 and #c4 > 10 then return c4 end end
        end
    end)
    if okIo and ioContent and type(ioContent) == "string" and #ioContent > 10 then
        return ioContent
    end
    return nil
end

local function SaveCachedScript(scriptCode, versionTag)
    if not scriptCode or #scriptCode < 5 then return end
    pcall(function()
        if Client and Client.SaveStringToFile then
            Client.SaveStringToFile(scriptCode, "SaveGames/remote_script.lua")
            Client.SaveStringToFile(scriptCode, "remote_script.lua")
            if versionTag then
                Client.SaveStringToFile(tostring(versionTag), "SaveGames/script_version.txt")
                Client.SaveStringToFile(tostring(versionTag), "script_version.txt")
            end
        end
    end)
    pcall(function()
        local p = BASE_PATH .. "remote_script.lua"
        local f = io.open(p, "w")
        if f then f:write(scriptCode) f:close() end
    end)
    pcall(function()
        if versionTag then
            local p = BASE_PATH .. "script_version.txt"
            local f = io.open(p, "w")
            if f then f:write(tostring(versionTag)) f:close() end
        end
    end)
    -- iOS sandbox fallback
    pcall(function()
        local f3 = io.open("Documents/remote_script.lua", "w")
        if f3 then f3:write(scriptCode) f3:close() end
        if versionTag then
            local vf = io.open("Documents/script_version.txt", "w")
            if vf then vf:write(tostring(versionTag)) vf:close() end
        end
        local home = (os and os.getenv and os.getenv("HOME"))
        if home and home ~= "" then
            local f4 = io.open(home .. "/Documents/remote_script.lua", "w")
            if f4 then f4:write(scriptCode) f4:close() end
            if versionTag then
                local vf2 = io.open(home .. "/Documents/script_version.txt", "w")
                if vf2 then vf2:write(tostring(versionTag)) vf2:close() end
            end
        end
    end)
end

local function ReadCachedVersion()
    local okEngine, ver = pcall(function()
        if Client and Client.LoadFileToString then
            local str = Client.LoadFileToString("SaveGames/script_version.txt")
            if str and str ~= "" then return str end
            str = Client.LoadFileToString("script_version.txt")
            if str and str ~= "" then return str end
        end
    end)
    if okEngine and ver and type(ver) == "string" then
        local t = ver:gsub("%s+", "")
        if #t > 0 then return t end
    end

    local okIo, ioVer = pcall(function()
        local f = io.open(BASE_PATH .. "script_version.txt", "r")
        if f then local c = f:read("*a") f:close() return c end
        -- iOS sandbox paths
        local f3 = io.open("Documents/script_version.txt", "r")
        if f3 then local c3 = f3:read("*a") f3:close() return c3 end
        local home = (os and os.getenv and os.getenv("HOME"))
        if home and home ~= "" then
            local f4 = io.open(home .. "/Documents/script_version.txt", "r")
            if f4 then local c4 = f4:read("*a") f4:close() return c4 end
        end
    end)
    if okIo and ioVer and type(ioVer) == "string" then
        local t = ioVer:gsub("%s+", "")
        if #t > 0 then return t end
    end
    return "0"
end

local function ExecuteScriptCode(code, sourceTag)
    if not code or #code < 5 then return false end

    -- Strip UTF-8 BOM (\239\187\191 or 0xEF 0xBB 0xBF)
    if code:byte(1) == 239 and code:byte(2) == 187 and code:byte(3) == 191 then
        code = code:sub(4)
    end
    code = code:gsub("^%s+", "")

    local chunk, loadErr = nil, nil
    local loader = loadstring or load
    if type(loader) == "function" then
        local okComp, resComp = pcall(loader, code, sourceTag or "AKIF_Remote_Script")
        if okComp and resComp then
            chunk = resComp
        else
            loadErr = tostring(resComp)
            if type(load) == "function" then
                local ok2, res2 = pcall(load, code)
                if ok2 and res2 then chunk = res2 end
            end
        end
    end

    if chunk then
        local ok, runErr = pcall(chunk)
        if ok then
            print("[AKIF Remote Loader] Successfully loaded " .. tostring(sourceTag))
            pcall(function()
                local Msg = nil
                local okMsg, m = pcall(require, "client.slua.logic.common.logic_common_msg_box")
                if okMsg and m and m.Show then Msg = m end
                if not Msg then
                    local ok2, m2 = pcall(require, "client.slua.logic.message_box")
                    if ok2 and m2 and m2.Show then Msg = m2 end
                end
                if Msg and Msg.Show then
                    Msg.Show(1, "LIVE OTA LOADED", "Script update (" .. tostring(sourceTag) .. ") has been loaded successfully!\n\nOpen Mod Menu -> Check 'BRUTAL MOD' at the top.", function() end, nil, "OK")
                end
            end)
            return true
        else
            print("[AKIF Remote Loader] Runtime error in " .. tostring(sourceTag) .. ": " .. tostring(runErr))
            pcall(function()
                local okMsg, m = pcall(require, "client.slua.logic.common.logic_common_msg_box")
                if okMsg and m and m.Show then
                    m.Show(1, "OTA RUNTIME ERROR", tostring(runErr), function() end, nil, "OK")
                end
            end)
            return false
        end
    else
        print("[AKIF Remote Loader] Syntax error in " .. tostring(sourceTag) .. ": " .. tostring(loadErr))
        pcall(function()
            local okMsg, m = pcall(require, "client.slua.logic.common.logic_common_msg_box")
            if okMsg and m and m.Show then
                m.Show(1, "OTA SYNTAX ERROR", tostring(loadErr), function() end, nil, "OK")
            end
        end)
        return false
    end
end

LoadRemoteScript = function(onDone)
    local key = getCurrentKey() or _G._LICENSE_KEY or "VIP"
    local serial = _G._LICENSE_UID or getSerial() or "DEVICE"
    local localVer = ReadCachedVersion()

    local function finish()
        if onDone then pcall(onDone) end
    end

    local httpMgr = GetHttpManager()

    if not httpMgr or not httpMgr.Post then
        local ticker = pcall(require, "common.time_ticker") and require("common.time_ticker")
        if ticker and ticker.AddTimerOnce then
            ticker.AddTimerOnce(1.5, function()
                if LoadRemoteScript then LoadRemoteScript(onDone) end
            end)
        end
        local cached = ReadCachedScript()
        if cached then ExecuteScriptCode(cached, "Local_Cache_Offline") end
        finish()
        return
    end

    pcall(function()
        local sh = import("ScriptHelperClient")
        if sh and sh.AddOnScreenDebugMessage then
            sh.AddOnScreenDebugMessage("[OTA] Checking for script updates...", -1, 3.0, {R=0, G=0.8, B=1, A=1}, {X=1.2, Y=1.2})
        end
    end)

    local timestamp = os.time()
    math.randomseed(timestamp)
    local nonce = math.random(100000, 999999)
    local sign = GenerateSign(key, serial, timestamp, nonce)

    local headers = { ["Content-Type"] = "application/x-www-form-urlencoded" }
    local checkBody = string.format(
        "action=check_script&game=%s&user_key=%s&serial=%s&timestamp=%d&nonce=%d&sign=%s&current_version=%s",
        CONFIG.GAME_NAME, key, serial, timestamp, nonce, sign, localVer
    )

    httpMgr:Post(CONFIG.SCRIPT_CHECK_URL, headers, checkBody, nil, function(okCheck, resCheck)
        local needsDownload = false
        local targetVersion = nil

        if okCheck and resCheck then
            if resCheck:byte(1) == 239 and resCheck:byte(2) == 187 and resCheck:byte(3) == 191 then
                resCheck = resCheck:sub(4)
            end
            resCheck = resCheck:gsub("^%s+", "")
            pcall(function()
                local sh = import("ScriptHelperClient")
                if sh and sh.AddOnScreenDebugMessage then
                    local shortRes = tostring(resCheck):sub(1, 45)
                    sh.AddOnScreenDebugMessage("[OTA Server] " .. shortRes, -1, 3.0, {R=1, G=1, B=0, A=1}, {X=1.2, Y=1.2})
                end
            end)

            if resCheck:find("\"status\"%s*:%s*true") then
                if resCheck:find("\"enabled\"%s*:%s*false") then
                    pcall(function()
                        local sh = import("ScriptHelperClient")
                        if sh and sh.AddOnScreenDebugMessage then
                            sh.AddOnScreenDebugMessage("[OTA] Online script paused by server killswitch.", -1, 4.0, {R=1, G=0.3, B=0, A=1}, {X=1.2, Y=1.2})
                        end
                    end)
                    finish()
                    return
                end

                if resCheck:find("\"has_update\"%s*:%s*true") then
                    needsDownload = true
                    pcall(function()
                        targetVersion = resCheck:match("\"version\"%s*:%s*\"([^\"]+)\"")
                    end)
                end
            end
        else
            pcall(function()
                local sh = import("ScriptHelperClient")
                if sh and sh.AddOnScreenDebugMessage then
                    sh.AddOnScreenDebugMessage("[OTA Warning] Check request failed or timed out.", -1, 4.0, {R=1, G=0, B=0, A=1}, {X=1.2, Y=1.2})
                end
            end)
        end

        if not needsDownload then
            local cached = ReadCachedScript()
            if cached then
                ExecuteScriptCode(cached, "Local_Cache_v" .. tostring(localVer))
            else
                pcall(function()
                    local sh = import("ScriptHelperClient")
                    if sh and sh.AddOnScreenDebugMessage then
                        sh.AddOnScreenDebugMessage("[OTA] Script is already up-to-date (v" .. tostring(localVer) .. ")", -1, 3.0, {R=0, G=1, B=0, A=1}, {X=1.2, Y=1.2})
                    end
                end)
            end
            finish()
            return
        end

        pcall(function()
            local sh = import("ScriptHelperClient")
            if sh and sh.AddOnScreenDebugMessage then
                sh.AddOnScreenDebugMessage("[OTA] Downloading new update v" .. tostring(targetVersion or "latest") .. "...", -1, 4.0, {R=0, G=0.9, B=1, A=1}, {X=1.2, Y=1.2})
            end
        end)

        local ts2 = os.time()
        local n2 = math.random(100000, 999999)
        local sign2 = GenerateSign(key, serial, ts2, n2)
        local getBody = string.format(
            "action=get_script&game=%s&user_key=%s&serial=%s&timestamp=%d&nonce=%d&sign=%s&format=raw",
            CONFIG.GAME_NAME, key, serial, ts2, n2, sign2
        )

        httpMgr:Post(CONFIG.SCRIPT_GET_URL, headers, getBody, nil, function(okGet, scriptContent)
            if okGet and scriptContent then
                if scriptContent:byte(1) == 239 and scriptContent:byte(2) == 187 and scriptContent:byte(3) == 191 then
                    scriptContent = scriptContent:sub(4)
                end
                scriptContent = scriptContent:gsub("^%s+", "")
            end
            if okGet and scriptContent and #scriptContent > 10 and not scriptContent:find("\"status\"%s*:%s*false") then
                SaveCachedScript(scriptContent, targetVersion or "latest")
                ExecuteScriptCode(scriptContent, "Online_OTA_v" .. tostring(targetVersion or "latest"))
            else
                pcall(function()
                    local sh = import("ScriptHelperClient")
                    if sh and sh.AddOnScreenDebugMessage then
                        sh.AddOnScreenDebugMessage("[OTA Error] Download failed, trying local cache...", -1, 4.0, {R=1, G=0, B=0, A=1}, {X=1.2, Y=1.2})
                    end
                end)
                local cached = ReadCachedScript()
                if cached then
                    ExecuteScriptCode(cached, "Local_Cache_Fallback")
                end
            end
            finish()
        end, 15)
    end, 10)
end

-- ============================================================================
-- BOOTSTRAP AUTH
-- ============================================================================
local function BootstrapKeyAuth(character, onSuccessCallback)
    if _G._LICENSE_OK and not _G._MOD_EXPIRED then
        if not _G._WELCOME_SHOWN then
            ShowWelcomeDialog(_G._LICENSE_UID or getSerial(), nil, true)
        end
        pcall(function()
            if LoadRemoteScript and not _G._AKIF_OTA_BOOTED then
                        _G._AKIF_OTA_BOOTED = true
                        LoadRemoteScript()
                    end
        end)
        if onSuccessCallback then pcall(onSuccessCallback) end
        if _G.StartModLoops then pcall(_G.StartModLoops) end
        return
    end

    if _G._KEY_POPUP_ACTIVE or _G._AUTH_IN_PROGRESS or _G._REJECT_DIALOG_ACTIVE then return end

    local savedKey = getCurrentKey()
    if savedKey and savedKey ~= "" then
        _G._AUTH_IN_PROGRESS = true
        local serial = getSerial()
        checkLicense(savedKey, serial, function(success, reason, expiry)
            _G._AUTH_IN_PROGRESS = false
            if success then
                _G._LICENSE_OK = true
                _G._LICENSE_UID = serial
                _G._MOD_EXPIRED = false
                _G.AKIFVIPExpiryDays = tonumber(expiry)
                if _G.AKIFRecordDiagnostic then _G.AKIFRecordDiagnostic("VIP verified", "server verification passed") end
                ShowWelcomeDialog(serial, expiry)
                pcall(function()
                    if LoadRemoteScript and not _G._AKIF_OTA_BOOTED then
                        _G._AKIF_OTA_BOOTED = true
                        LoadRemoteScript()
                    end
                end)
                if onSuccessCallback then pcall(onSuccessCallback) end
                if _G.StartModLoops then pcall(_G.StartModLoops) end
            else
                if reason == "nonet" then
                    -- Saved key remains intact. NEVER accept it offline: online
                    -- verification is still mandatory; only avoid retyping.
                    pcall(function()
                        local msgBox = GetMsgBox()
                        if msgBox and msgBox.Show then
                            msgBox.Show(2, "VIP CONNECTION ERROR",
                                "Saved VIP key found, but the license server could not be reached.\n" ..
                                "Check connection and retry. Your saved key was not erased.",
                                function() BootstrapKeyAuth(character, onSuccessCallback) end,
                                function() end, "RETRY", "CANCEL")
                        end
                    end)
                else
                    -- Expired/revoked/wrong-device keys must still be replaced.
                    ShowKeyInputPopup(onSuccessCallback)
                end
            end
        end)
    else
        ShowKeyInputPopup(onSuccessCallback)
    end
end

-- ============================================================================
-- PERIODIC CHECK & HEARTBEAT
-- ============================================================================
-- AKIF_STABILITY_V2: one heartbeat/check scheduler per VM, never per respawn.
-- Use the shared time ticker where possible. Character timers are fallback only.
local __AKIFLicenseScheduler = {
    heartbeatStarted = false, verifyStarted = false, fallbackActor = nil,
    fallbackEpoch = 0, fallbackHeartbeat = false, fallbackVerify = false,
    lastHeartbeat = 0, lastVerification = 0, heartbeatsSent = 0,
    verificationsSent = 0, lastError = ""
}
_G.AKIFLicenseSchedulerStatus = __AKIFLicenseScheduler

local function __AKIFLicenseActive()
    return _G._LICENSE_OK == true and not _G._MOD_EXPIRED
end

local function __AKIFHeartbeatTick()
    if not __AKIFLicenseActive() then return end
    local now = os.time()
    if now - __AKIFLicenseScheduler.lastHeartbeat < 5 then return end
    local key, serial = getCurrentKey(), _G._LICENSE_UID or getSerial()
    if not key or not serial then return end
    __AKIFLicenseScheduler.lastHeartbeat = now
    __AKIFLicenseScheduler.heartbeatsSent = __AKIFLicenseScheduler.heartbeatsSent + 1
    local ok, err = pcall(sendHeartbeat, key, serial)
        if not ok then
        __AKIFLicenseScheduler.lastError = tostring(err)
        if _G.AKIFRecordDiagnostic then _G.AKIFRecordDiagnostic("VIP scheduler", err) end
    end
end

local function __AKIFVerificationTick()
    if not __AKIFLicenseActive() then return end
    local now = os.time()
    if now - __AKIFLicenseScheduler.lastVerification < 180 then return end
    local key, serial = getCurrentKey(), _G._LICENSE_UID or getSerial()
    if not key or not serial then return end
    __AKIFLicenseScheduler.lastVerification = now
    __AKIFLicenseScheduler.verificationsSent = __AKIFLicenseScheduler.verificationsSent + 1
    local ok, err = pcall(checkLicense, key, serial, function(success, reason)
        if success or reason == "nonet" then return end
        -- Preserve the original VIP verification policy: only explicit
        -- network/transport failure ("nonet") is skipped above.
        _G._LICENSE_OK = false
        _G._MOD_EXPIRED = true
        local reasonText = "License is no longer valid"
        if reason == "expired" then reasonText = "Your key has EXPIRED"
        elseif reason == "blocked" then reasonText = "Your key has been BLOCKED"
        elseif reason == "device_limit" then reasonText = "Key locked to another device" end
        showMsgBox("LICENSE REVOKED", reasonText .. "\n\nPlease restart game and re-apply key.")
    end)
        if not ok then
        __AKIFLicenseScheduler.lastError = tostring(err)
        if _G.AKIFRecordDiagnostic then _G.AKIFRecordDiagnostic("VIP scheduler", err) end
    end
end

local function StartPeriodicCheck(character)
    local okTicker, ticker = pcall(require, "common.time_ticker")
    if okTicker and ticker and type(ticker.AddTimerLoop) == "function" then
        if not __AKIFLicenseScheduler.heartbeatStarted then
            local ok, err = pcall(ticker.AddTimerLoop, 5, __AKIFHeartbeatTick, -1, 5)
            if ok then __AKIFLicenseScheduler.heartbeatStarted = true
            else __AKIFLicenseScheduler.lastError = "Heartbeat ticker: " .. tostring(err) end
        end
        if not __AKIFLicenseScheduler.verifyStarted then
            local ok, err = pcall(ticker.AddTimerLoop, 180, __AKIFVerificationTick, -1, 180)
            if ok then __AKIFLicenseScheduler.verifyStarted = true
            else __AKIFLicenseScheduler.lastError = "Verification ticker: " .. tostring(err) end
        end
    end
    -- Invalidate old character callbacks as soon as a shared timer exists.
    if __AKIFLicenseScheduler.heartbeatStarted and __AKIFLicenseScheduler.verifyStarted then
        __AKIFLicenseScheduler.fallbackEpoch = __AKIFLicenseScheduler.fallbackEpoch + 1
        __AKIFLicenseScheduler.fallbackActor = nil
        __AKIFLicenseScheduler.fallbackHeartbeat = false
        __AKIFLicenseScheduler.fallbackVerify = false
        return true
    end
    -- Only use character-bound timers when the global ticker isn't available.
    local actor = character and character.Object
    local validActor = false
    if actor then pcall(function() validActor = slua.isValid(actor) end) end
    if not validActor or type(character.AddGameTimer) ~= "function" then return false end
    if __AKIFLicenseScheduler.fallbackActor ~= actor then
        __AKIFLicenseScheduler.fallbackActor = actor
        __AKIFLicenseScheduler.fallbackEpoch = __AKIFLicenseScheduler.fallbackEpoch + 1
        __AKIFLicenseScheduler.fallbackHeartbeat = false
        __AKIFLicenseScheduler.fallbackVerify = false
    end
    local epoch = __AKIFLicenseScheduler.fallbackEpoch
    if not __AKIFLicenseScheduler.heartbeatStarted and not __AKIFLicenseScheduler.fallbackHeartbeat then
        local ok, err = pcall(character.AddGameTimer, character, 5, true, function()
            if epoch ~= __AKIFLicenseScheduler.fallbackEpoch or __AKIFLicenseScheduler.heartbeatStarted then return end
            __AKIFHeartbeatTick()
        end)
        if ok then __AKIFLicenseScheduler.fallbackHeartbeat = true
        else __AKIFLicenseScheduler.lastError = "Character heartbeat: " .. tostring(err) end
    end
    if not __AKIFLicenseScheduler.verifyStarted and not __AKIFLicenseScheduler.fallbackVerify then
        local ok, err = pcall(character.AddGameTimer, character, 180, true, function()
            if epoch ~= __AKIFLicenseScheduler.fallbackEpoch or __AKIFLicenseScheduler.verifyStarted then return end
            __AKIFVerificationTick()
        end)
        if ok then __AKIFLicenseScheduler.fallbackVerify = true
        else __AKIFLicenseScheduler.lastError = "Character verification: " .. tostring(err) end
    end
    return __AKIFLicenseScheduler.heartbeatStarted or __AKIFLicenseScheduler.fallbackHeartbeat
end

-- ============================================================================
-- EXPORTS
-- ============================================================================
_G.LicenseSystem = {
    Start = function(character, onSuccess)
        BootstrapKeyAuth(character, onSuccess)
        StartPeriodicCheck(character)
    end,
    ShowKeyInputPopup = ShowKeyInputPopup,
    ShowWelcomeDialog = ShowWelcomeDialog,
    StartPeriodicCheck = StartPeriodicCheck,
    CheckLicense = checkLicense,
    GetSerial = getSerial,
    GetDeviceId = getDeviceId,
    GetCurrentKey = getCurrentKey,
    SaveKey = saveKeyToFile,
    DeleteKey = deleteKeyFile,
    GenerateSign = GenerateSign,
    ApplyPhoneStatsBranding = ApplyPhoneStatsBranding,
    Config = CONFIG,
    BasePath = BASE_PATH,
    KeyPaths = AKIF_KEY_PATHS,
    OpenWhatsApp = openWhatsApp,
    LoadRemoteScript = LoadRemoteScript,
}

function _G.CheckExpiration()
    return (_G._LICENSE_OK == true) and not _G._MOD_EXPIRED
end

function _G.ShowExpiryPopup(isExpired)
    if isExpired then showMsgBox("EXPIRED", "License expire ho gayi.") end
end

_G.TryShowWelcome = _G.TryShowWelcome or function() end

print("AKIF VIP OFFICIAL - LicenseSystem Ready (Self-Hosted Web Panel + Real HWID + Multi-Path Key + Sign/Hash)")
end)
_G.AKIFVIPModuleStatus = __AKIFVIPModuleOK and "ready" or tostring(__AKIFVIPModuleError)
if not __AKIFVIPModuleOK then
    print("[AKIF VIP] Module initialization error: " .. tostring(__AKIFVIPModuleError))
end

local function ShowLexusVIPMenu()
    if _G.LexusMenuAlreadyShown then return end
    if _G.LexusState.MenuStep ~= 0 then return end

    pcall(function()
        local Msg = require("client.slua.logic.common.logic_common_msg_box")
        if not Msg or not Msg.Show then return end

        local function Step_ScamAlert()
            local title = "AKIF - WHATSAPP COMMUNITY"
            local content = "AKIF MOD MENU\n=======================\nJOIN OUR WHATSAPP COMMUNITY\nhttps://chat.whatsapp.com/BLP3aooHY4HFGru7wCNyJU\nOWNER - AKIF\n======================="
            local btn1 = "JOIN"
            local btn2 = "CANCEL"
            Msg.Show(2, title, content,
                function()
                    local okWeb, Web = pcall(require, "client.slua.logic.url.logic_webview_sdk")
                    if okWeb and Web and Web.OpenURL then Web:OpenURL("https://chat.whatsapp.com/BLP3aooHY4HFGru7wCNyJU") end
                end,
                function() end, btn1, btn2)
            _G.LexusState.MenuStep = 99
            _G.LexusMenuAlreadyShown = true
        end

        local function Step_Welcome()
            local title = "AKIF"
            local content = "OK"
            local btn1 = "OK"
            local btn2 = "CLOSE"
            Msg.Show(1, title, content,
            function()
                _G.InitModMenuTab()
                Notify("VIP MOD MENU ADDED!\nOpen Settings (Gear icon) -> VIP MOD MENU to toggle features.")
                Step_ScamAlert()
            end,
            function() end, btn1, btn2)
        end

        local function Step_SelectLanguage()
            Msg.Show(2, "AKIF - WHATSAPP COMMUNITY", "AKIF COMMUNITY\nJOIN OUR WHATSAPP GROUP\nhttps://chat.whatsapp.com/BLP3aooHY4HFGru7wCNyJU\nOWNER ---> AKIF",
            function()
                _G.LexusLang = "EN"
                Step_Welcome()
            end, "NO", "OK")
        end

        _G.LexusState.MenuStep = 1
        Step_SelectLanguage()
    end)
end

-- AKIF VIP AUTH-GATED STARTUP V1.
-- Startup is scheduled after successful license verification. A single shared
-- entry point avoids duplicate timers from the lobby and in-match callbacks.
_G.LexusState.LoopToken = (_G.LexusState.LoopToken or 0) + 1
myToken = _G.LexusState.LoopToken

local function __AKIFScheduleAuthorized(delay, callback)
    local okTicker, ticker = pcall(require, "common.time_ticker")
    if okTicker and ticker and ticker.AddTimerOnce then
        ticker.AddTimerOnce(delay, function()
            if _G._LICENSE_OK == true and not _G._MOD_EXPIRED then
                local ok, err = pcall(callback)
                if not ok then
                    print("[AKIF VIP] Authorized startup: " .. tostring(err))
                    if _G.AKIFRecordDiagnostic then _G.AKIFRecordDiagnostic("Authorized startup", err) end
                end
            end
        end)
        return true
    end
    print("[AKIF VIP] time_ticker unavailable; delayed startup skipped")
    return false
end

_G.StartModLoops = function()
    if _G._LICENSE_OK ~= true or _G._MOD_EXPIRED then return false end
    if _G._AKIF_V2_MainLoopsStarted then return true end
    _G._AKIF_V2_MainLoopsStarted = true
    __AKIFScheduleAuthorized(0.1, function()
        if _G.LoadModSettings then _G.LoadModSettings() end
        if not _G._AKIFAutoSaveStarted then
            _G._AKIFAutoSaveStarted = true
            AutoSaveLoop()
        end
        if not _G.ModConfigLoaded then _G.ModConfigLoaded = true end
    end)
    local startupLoopGeneration = myToken
    local startupRunnerEpoch = __AKIFOverlayRunnerEpoch
    __AKIFScheduleAuthorized(0.35, function()
        -- Begin the guarded presentation heartbeat promptly after VIP verifies.
        -- This does NOT bypass the stricter 20-tick full MainLoop safety gate.
        if startupRunnerEpoch == __AKIFOverlayRunnerEpoch and not __AKIFOverlayDriverHasStarted then
            __AKIFOverlayDriverHasStarted = true
            FastTick(startupLoopGeneration, startupRunnerEpoch)
        end
    end)
    __AKIFScheduleAuthorized(8.0, function()
        Notify("AKIF V2 - VIP License Verified")
    end)
    __AKIFScheduleAuthorized(10.0, function()
        -- Preserve the existing V2 initializers; no bypass features imported
        -- from the additional VIP/OTA source.
        InitFakeHWID()
        InitializeNativeESP()
    end)
    __AKIFScheduleAuthorized(8.0, function()
        __AKIFStartTouchLoop()
    end)
    -- Avoid displaying the old promotional dialog over the VIP welcome dialog.
    __AKIFScheduleAuthorized(12.0, function()
        ShowLexusVIPMenu()
    end)
    __AKIFScheduleAuthorized(14.0, function()
        if _G.AKIFV2StartSessionWatchdog then _G.AKIFV2StartSessionWatchdog() end
        -- If authentication started during a character-bound phase, prefer
        -- the single shared ticker when the lobby ticker becomes available.
        if _G.LicenseSystem and _G.LicenseSystem.StartPeriodicCheck then
            pcall(_G.LicenseSystem.StartPeriodicCheck, nil)
        end
    end)
    return true
end

-- AKIF_STABILITY_V2: session lifecycle watchdog (not character respawn hook).
-- Detect confirmed game-state changes, not every TDM death / character recycle.
-- License/OTA remain independent, and the watchdog never starts a new heartbeat.
local __AKIFMatchLifecycle = {
    initialized = false, started = false, currentWorld = nil,
    candidateWorld = nil, candidateCount = 0,
    polls = 0, recoveries = 0, lastRecoveryTime = 0,
    lastReason = "", lastError = ""
}
_G.AKIFV2MatchLifecycleStatus = __AKIFMatchLifecycle

local function __AKIFV2ClearOldMatchResources()
    if _G.AKIFSpeedBoostReset then pcall(_G.AKIFSpeedBoostReset) end
    Cached_MyHUD = nil
    _G.LexusState.NativeESPReady = false
    _G.LexusState.EnemyMarks = {}
    _G.LexusState.OrigAutoAimCompCached = nil
    if _G.PlayerMapMarker then
        _G.PlayerMapMarker._TimerGeneration = (_G.PlayerMapMarker._TimerGeneration or 0) + 1
        pcall(function() _G.PlayerMapMarker.Stop() end)
        _G.PlayerMapMarker._ActiveTimerPC = nil
        _G.PlayerMapMarker._ActiveTimerTick = nil
        _G.PlayerMapMarker._AttachPending = nil
        _G.PlayerMapMarker._AttachPendingTime = nil
        _G.PlayerMapMarker._CachedAllChars = nil
        _G.PlayerMapMarker._CachedMyLoc = nil
        _G.PlayerMapMarker._CachedMyKey = nil
        _G.PlayerMapMarker._bScreenMarkConfigSetup = false
        _G.PlayerMapMarker._bAllPathsFailed = false
    end
    if RedBoxOverlay then pcall(function() RedBoxOverlay.Stop() end) end
end

local function __AKIFV2RestartSessionRoutines(reason)
    if _G._LICENSE_OK ~= true or _G._MOD_EXPIRED then return false end
    local now = os.time()
    if now - __AKIFMatchLifecycle.lastRecoveryTime < 12 then return false end
    __AKIFMatchLifecycle.lastRecoveryTime = now
    _G.LexusState.LoopToken = (_G.LexusState.LoopToken or 0) + 1
    myToken = _G.LexusState.LoopToken
    __AKIFTouchToken = __AKIFTouchToken + 1
    __AKIFTouchLoopStarted = false
    __AKIFV2ClearOldMatchResources()
    -- No license/bootstrap call; the existing VIP session remains active.
    local ok, err = pcall(function()
        FastTick(myToken)
        __AKIFStartTouchLoop()
    end)
    if not ok then
        __AKIFMatchLifecycle.lastError = tostring(err)
        if _G.AKIFRecordDiagnostic then _G.AKIFRecordDiagnostic("Match recovery", err) end
        print("[AKIF Stability] Recovery error: " .. tostring(err))
        return false
    end
    __AKIFMatchLifecycle.recoveries = __AKIFMatchLifecycle.recoveries + 1
    __AKIFMatchLifecycle.lastReason = tostring(reason)
    print("[AKIF Stability] Session routines recovered: " .. tostring(reason))
    return true
end

local function __AKIFV2GetWorldState()
    local world = nil
    local ok = pcall(function()
        if GameplayData and GameplayData.GetGameState then
            local state = GameplayData:GetGameState()
            if state and Valid(state) then world = state.Object or state end
        end
    end)
    if not ok then return nil end
    return world
end

local function __AKIFV2SessionWatchdogTick()
    if _G._LICENSE_OK ~= true or _G._MOD_EXPIRED then return end
    if not _G._AKIF_V2_MainLoopsStarted then return end
    __AKIFMatchLifecycle.polls = __AKIFMatchLifecycle.polls + 1
    local world = __AKIFV2GetWorldState()
    if world == nil then
        __AKIFMatchLifecycle.candidateWorld = nil
        __AKIFMatchLifecycle.candidateCount = 0
        __AKIFMatchLifecycle.readyActor = nil
        __AKIFMatchLifecycle.readyCount = 0
        return
    end
    if not __AKIFMatchLifecycle.initialized then
        __AKIFMatchLifecycle.currentWorld = world
        __AKIFMatchLifecycle.initialized = true
        return
    end
    if world == __AKIFMatchLifecycle.currentWorld then
        __AKIFMatchLifecycle.candidateWorld = nil
        __AKIFMatchLifecycle.candidateCount = 0
        __AKIFMatchLifecycle.readyActor = nil
        __AKIFMatchLifecycle.readyCount = 0
        -- Recovery only after a long quiet period with a living local pawn.
        -- Loading, death, and recall are NOT suitable times to rebuild widgets.
        local lastGood = _G.AKIFV2FastTickLastGood or os.time()
        if os.time() - lastGood > 30 then
            local activePawn = false
            pcall(function()
                local gd = getCachedGameplayData()
                local pc = gd and gd.GetPlayerController and gd.GetPlayerController()
                local pawn = Valid(pc) and pc.GetPlayerCharacterSafety and pc:GetPlayerCharacterSafety()
                activePawn = Valid(pawn) and (pawn.Health == nil or tonumber(pawn.Health) == nil or tonumber(pawn.Health) > 0)
            end)
            if activePawn then
                __AKIFMatchLifecycle.lastReason="main ticker stale; no forced mid-match restart"
            end
        end
        return
    end
    -- Multiple consecutive observations confirm a new match World/GameState,
    -- rather than an individual respawn or brief loading-state interruption.
    if __AKIFMatchLifecycle.candidateWorld ~= world then
        __AKIFMatchLifecycle.candidateWorld = world
        __AKIFMatchLifecycle.candidateCount = 1
        __AKIFMatchLifecycle.readyActor = nil
        __AKIFMatchLifecycle.readyCount = 0
        return
    end
    __AKIFMatchLifecycle.candidateCount = __AKIFMatchLifecycle.candidateCount + 1
    -- A short-lived GameState replacement (including recall) must not
    -- trigger a full client UI restart. Require 5 consecutive observations.
    if __AKIFMatchLifecycle.candidateCount < 5 then return end
    local pawnKey = nil
    pcall(function()
        local gd = getCachedGameplayData()
        local pc = gd and gd.GetPlayerController and gd.GetPlayerController()
        if Valid(pc) and pc.GetPlayerCharacterSafety then
            local pawn = pc:GetPlayerCharacterSafety()
            if Valid(pawn) and (pawn.Health == nil or tonumber(pawn.Health) == nil or tonumber(pawn.Health) > 0) then
                pawnKey = tostring(pawn.Object or pawn)
            end
        end
    end)
    if not pawnKey then
        __AKIFMatchLifecycle.readyActor = nil
        __AKIFMatchLifecycle.readyCount = 0
        return
    end
    if __AKIFMatchLifecycle.readyActor ~= pawnKey then
        __AKIFMatchLifecycle.readyActor = pawnKey
        __AKIFMatchLifecycle.readyCount = 1
        return
    end
    __AKIFMatchLifecycle.readyCount = (__AKIFMatchLifecycle.readyCount or 1) + 1
    if __AKIFMatchLifecycle.readyCount < 3 then return end
    local old = __AKIFMatchLifecycle.currentWorld
    __AKIFMatchLifecycle.currentWorld = world
    __AKIFMatchLifecycle.candidateWorld = nil
    __AKIFMatchLifecycle.candidateCount = 0
    __AKIFMatchLifecycle.readyActor = nil
    __AKIFMatchLifecycle.readyCount = 0
    if old ~= world then
        -- Track state changes without duplicating client loops or timers.
        __AKIFMatchLifecycle.lastReason="verified-game-state-transition"
        __AKIFMatchLifecycle.recoveries=__AKIFMatchLifecycle.recoveries+1
        if _G.LexusState then _G.LexusState.NativeESPReady=false end
        -- Wake only a missing ticker; the normal live ticker resumes ESP itself
        -- once __AKIFV2LifecycleTick has observed a stable local pawn.
        if _G.AKIFV2ScheduleOverlayResume then
            _G.AKIFV2ScheduleOverlayResume("verified new match")
        end
    end
end

_G.AKIFV2StartSessionWatchdog = function()
    if __AKIFMatchLifecycle.started then return true end
    local okTicker, ticker = pcall(require, "common.time_ticker")
    if not okTicker or not ticker or type(ticker.AddTimerLoop) ~= "function" then
        __AKIFMatchLifecycle.lastError = "time_ticker unavailable"
        return false
    end
    local ok, err = pcall(ticker.AddTimerLoop, 2.0, function()
        local good, why = pcall(__AKIFV2SessionWatchdogTick)
        if not good then __AKIFMatchLifecycle.lastError = tostring(why) end
    end, -1, 2.0)
    if not ok then
        __AKIFMatchLifecycle.lastError = tostring(err)
        return false
    end
    __AKIFMatchLifecycle.started = true
    return true
end

_G.AKIFVIPStartAuthentication = function(character)
    if _G._AKIF_V2_AuthStarted then return end
    _G._AKIF_V2_AuthStarted = true
    if not (_G.LicenseSystem and type(_G.LicenseSystem.Start) == "function") then
        print("[AKIF VIP] License module unavailable: " .. tostring(_G.AKIFVIPModuleStatus))
        return
    end
    local ok, err = pcall(_G.LicenseSystem.Start, character, _G.StartModLoops)
    if not ok then
        print("[AKIF VIP] License bootstrap error: " .. tostring(err))
        _G._AKIF_V2_AuthStarted = false
    end
end

pcall(function()
    local okTicker, ticker = pcall(require, "common.time_ticker")
    if okTicker and ticker and ticker.AddTimerOnce then
        ticker.AddTimerOnce(1.5, function() _G.AKIFVIPStartAuthentication(nil) end)
    else
        print("[AKIF VIP] Waiting for character bootstrap (no lobby ticker)")
    end
end)

-- ESPAKIF_MAGIC_RUNTIME_V1
-- Uses the old WhatsApp Lua's observable weapon/base-damage and physics-body
-- controls. Does not import old anti-cheat, telemetry, or network modifications.
-- Restores cached values when disabled and avoids cumulative multipliers.
local __AKIFMagicBodies = setmetatable({}, {__mode = "k"})
local __AKIFMagicWeapon = setmetatable({}, {__mode = "k"})
local __AKIFMagicState = {lastTime = -10, active = false, lastValue = "", count = 0}
_G.AKIFMagicStatus = {active = false, hitboxes = 0, weapons = 0, error = ""}

local function __MagicValid(obj)
    if obj == nil then return false end
    if slua and type(slua.isValid) == "function" then
        local ok, yes = pcall(slua.isValid, obj)
        if not ok or not yes then return false end
    end
    return true
end

local function __MagicNum(value, default)
    local n = tonumber(value)
    if not n or n ~= n then return default end
    return math.max(0.05, math.min(5.0, n))
end

local function __MagicFirst(array)
    if not array then return nil end
    local ok, result = pcall(function()
        if type(array.Get) == "function" then return array:Get(0) end
        return array[1]
    end)
    if ok then return result end
    return nil
end

local function __MagicStoreAndScale(body, factor)
    if not __MagicValid(body) then return false end
    local cache = __AKIFMagicBodies[body]
    if not cache then cache = {}; __AKIFMagicBodies[body] = cache end
    if cache.factor == factor then return true end
    local ok = pcall(function()
        local aggregate = body.AggGeom
        local kinds = {
            {name="BoxElems", attrs={"X", "Y", "Z"}},
            {name="SphereElems", attrs={"Radius"}},
            {name="SphylElems", attrs={"Radius", "Length"}}
        }
        for _, kind in ipairs(kinds) do
            local arr = (aggregate and aggregate[kind.name]) or body[kind.name]
            local element = __MagicFirst(arr)
            if element then
                local baseline = cache[kind.name]
                if not baseline then
                    baseline = {}
                    for _, attr in ipairs(kind.attrs) do
                        local value = tonumber(element[attr])
                        if value then baseline[attr] = value end
                    end
                    cache[kind.name] = baseline
                end
                for attr, orig in pairs(baseline) do element[attr] = orig * factor end
                if arr and type(arr.Set) == "function" then
                    arr:Set(0, element)
                elseif type(arr) == "table" then
                    arr[1] = element
                end
                if aggregate then aggregate[kind.name] = arr else body[kind.name] = arr end
            end
        end
        if aggregate then body.AggGeom = aggregate end
    end)
    if ok then cache.factor = factor end
    return ok
end

-- BRUTAL MAGIC PROFILE MAPS
-- Each profile is a distinct source-file implementation. We use the existing
-- single restore-aware physics scaling engine rather than stacking tick hooks.
local __AKIFMagicProfileBones = {
    bullet130 = {
        head=130, neck_01=105, pelvis=100, spine_01=100, spine_02=100,
        spine_03=100, upperarm_l=100, upperarm_r=100, lowerarm_l=75,
        lowerarm_r=75, hand_l=50, hand_r=50, thigh_l=100, thigh_r=100,
        calf_l=75, calf_r=75, foot_l=50, foot_r=50
    },
    bullet200 = {
        head=200, neck_01=150, pelvis=150, spine_01=150, spine_02=150,
        spine_03=150, upperarm_l=150, upperarm_r=150, lowerarm_l=130,
        lowerarm_r=130, hand_l=100, hand_r=100, thigh_l=150, thigh_r=150,
        calf_l=130, calf_r=130, foot_l=100, foot_r=100
    }
}
-- MagicSilent.lua originally uses absolute sizes for pelvis and spine_03.
-- The restore-aware bridge instead applies its requested 3x factor to the
-- actual initial body size to preserve compatibility with the working base.
local function __AKIFMagicProfileFactor(bone, mode)
    if mode == "silent3x" then
        if bone:find("pelvis",1,true) or bone:find("spine_03",1,true) then return 3.0 end
        return nil
    end
    local map = __AKIFMagicProfileBones[mode]
    if not map then return nil end
    for name, percent in pairs(map) do
        if bone:find(name,1,true) then return 1.0 + (percent/100.0) end
    end
    return nil
end

local function __MagicGetScale(boneName, head, body, legs, mode)
    local bone = string.lower(tostring(boneName or ""))
    if mode and mode ~= "legacy" then
        return __AKIFMagicProfileFactor(bone, mode)
    end
    if bone:find("head", 1, true) or bone:find("neck", 1, true) then return head end
    if bone:find("pelvis", 1, true) or bone:find("spine", 1, true) then return body end
    if bone:find("thigh", 1, true) or bone:find("calf", 1, true) or bone:find("foot", 1, true) then return legs end
    return nil
end

local function __MagicWeaponEntities(player)
    local results = {}
    if not __MagicValid(player) then return results end
    local manager = player.WeaponManagerComponent
    local weapon
    if __MagicValid(manager) then
        if type(manager.GetCurrentWeapon) == "function" then
            local ok, w = pcall(function() return manager:GetCurrentWeapon() end)
            if ok then weapon = w end
        end
        if not __MagicValid(weapon) then weapon = manager.CurrentWeaponReplicated end
    end
    if not __MagicValid(weapon) and type(player.GetCurrentShootWeapon) == "function" then
        local ok, w = pcall(function() return player:GetCurrentShootWeapon() end)
        if ok then weapon = w end
    end
    if not __MagicValid(weapon) then return results end
    local candidates = {weapon.ShootWeaponEntity_GEN_VARIABLE, weapon.ShootWeaponEntity}
    if weapon.ShootWeaponComponent then
        candidates[3] = weapon.ShootWeaponComponent.ShootWeaponEntityComponent
    end
    for i = 1, 3 do
        local candidate = candidates[i]
        if __MagicValid(candidate) then results[#results+1] = candidate end
    end
    return results
end

local function __MagicSetWeaponDamage(entity, multiplier)
    if not __MagicValid(entity) then return false end
    local current = tonumber(entity.BaseDamage)
    if not current then return false end
    local cache = __AKIFMagicWeapon[entity]
    if not cache then
        cache = {original = current}
        __AKIFMagicWeapon[entity] = cache
    end
    local nextValue = cache.original * multiplier
    local ok = pcall(function() entity.BaseDamage = nextValue end)
    if ok then cache.applied = nextValue end
    return ok
end

_G.AKIFMagicTick = function()
    local ok, err = pcall(function()
        local config = _G.LexusConfig or {}
        local state = _G.LexusState or {}
        local sliders = state.CustomTextData or {}
        -- Resolve to a single active mode. The three new buttons are exclusive
        -- and turning on legacy Magic+Headshot disables them (and vice versa).
        local mode = "legacy"
        if config.AKIFImportedMagicBullet130 == true then mode = "bullet130"
        elseif config.AKIFImportedMagicBullet200 == true then mode = "bullet200"
        elseif config.AKIFImportedMagicSilent3x == true then mode = "silent3x" end
        local legacyActive = (config.CustomMagicBullet == true and mode == "legacy")
        local active = legacyActive or mode ~= "legacy"
        local h = __MagicNum(sliders.MagicHead, 1.0)
        local b = __MagicNum(sliders.MagicBody, 1.0)
        local l = __MagicNum(sliders.MagicLegs, 1.0)
        local key = tostring(active) .. ':' .. mode .. ':' .. tostring(h) .. ':' .. tostring(b) .. ':' .. tostring(l)
        local now = (os and os.clock and os.clock()) or 0
        if key == __AKIFMagicState.lastValue and now - __AKIFMagicState.lastTime < 0.6 then return end
        -- Switching modes also restores the prior profile, including body parts
        -- not targeted by the next profile and any legacy weapon damage changes.
        if key ~= __AKIFMagicState.lastValue and __AKIFMagicState.active then
            for target, _ in pairs(__AKIFMagicBodies) do
                pcall(__MagicStoreAndScale, target, 1.0)
            end
            for entity, cache in pairs(__AKIFMagicWeapon) do
                pcall(function()
                    local current = tonumber(entity.BaseDamage)
                    if cache.applied and current and math.abs(current - cache.applied) < 0.001 then
                        entity.BaseDamage = cache.original
                    end
                end)
            end
        end
        __AKIFMagicState.lastTime = now
        __AKIFMagicState.lastValue = key
        _G.AKIFImportedMagicStatus = _G.AKIFImportedMagicStatus or {}
        _G.AKIFImportedMagicStatus.mode = active and mode or "off"

        if not active then
            if __AKIFMagicState.active then
                for target, _ in pairs(__AKIFMagicBodies) do
                    pcall(__MagicStoreAndScale, target, 1.0)
                end
                for entity, cache in pairs(__AKIFMagicWeapon) do
                    pcall(function()
                        local current = tonumber(entity.BaseDamage)
                        if cache.applied and current and math.abs(current - cache.applied) < 0.001 then
                            entity.BaseDamage = cache.original
                        end
                    end)
                end
            end
            __AKIFMagicState.active = false
            _G.AKIFMagicStatus.active = false
            _G.AKIFMagicStatus.hitboxes = 0
            _G.AKIFMagicStatus.weapons = 0
            return
        end
        __AKIFMagicState.active = true
        _G.AKIFMagicStatus.active = true
        local gd = GameplayData
        if not gd or type(gd.GetPlayerCharacter) ~= "function" then return end
        local player = gd.GetPlayerCharacter()
        if not __MagicValid(player) then return end
        local playerTeam = type(player.GetTeamID) == "function" and player:GetTeamID() or player.TeamID
        local all = {}
        if type(gd.GetAllPlayerCharacters) == "function" then
            all = gd.GetAllPlayerCharacters() or {}
        elseif gd.GameCharacters then
            all = gd.GameCharacters
        end
        local bodyCount = 0
        for _, enemy in pairs(all) do
            if enemy ~= player and __MagicValid(enemy) then
                pcall(function()
                    local team = type(enemy.GetTeamID) == "function" and enemy:GetTeamID() or enemy.TeamID
                    if team ~= playerTeam then
                        local mesh = enemy.Mesh
                        if not __MagicValid(mesh) and type(enemy.getAvatarComponent2) == "function" then
                            mesh = enemy:getAvatarComponent2()
                        end
                        if __MagicValid(mesh) then
                            local asset = mesh.PhysicsAssetOverride
                            if not __MagicValid(asset) and mesh.SkeletalMesh then
                                asset = mesh.SkeletalMesh.PhysicsAsset
                            end
                            if __MagicValid(asset) and asset.SkeletalBodySetups then
                                local array = asset.SkeletalBodySetups
                                local size = type(array.Num) == "function" and array:Num() or #array
                                for i = 1, math.min(size, 50) do
                                    local setup = type(array.Get) == "function" and array:Get(i-1) or array[i]
                                    if __MagicValid(setup) then
                                        local factor = __MagicGetScale(setup.BoneName, h, b, l, mode)
                                        if factor and __MagicStoreAndScale(setup, factor) then bodyCount = bodyCount + 1 end
                                    end
                                end
                                if type(mesh.SetPhysicsAsset) == "function" then
                                    pcall(function() mesh:SetPhysicsAsset(asset) end)
                                end
                            end
                        end
                    end
                end)
            end
        end
        local weaponCount = 0
        if legacyActive then
            for _, entity in ipairs(__MagicWeaponEntities(player)) do
                if __MagicSetWeaponDamage(entity, h) then weaponCount = weaponCount + 1 end
            end
        end
        _G.AKIFMagicStatus.hitboxes = bodyCount
        _G.AKIFMagicStatus.weapons = weaponCount
    end)
    if not ok then _G.AKIFMagicStatus.error = tostring(err) end
end

Notify("LexusMod Clean Loaded - Waiting for game...")


local class = require("class")
local CCharacterBase = require("GameLua.GameCore.Framework.CharacterBase")
local CBRPlayerCharacterBase = class(CCharacterBase, nil, BRPlayerCharacterBase)
return require("combine_class").DeclareFeature(CBRPlayerCharacterBase, {
  {
    SkyTransition = "GameLua.Mod.BaseMod.Gameplay.Feature.SkyControl.PlayerCharacterSkyTransitionFeature"
  },
  {
    CarryDeadBoxFeature = "GameLua.Mod.Library.GamePlay.Feature.CarryDeadBoxFeature"
  },
  {
    SpecialSuitFeature = "GameLua.Mod.Library.GamePlay.Feature.SpecialSuitFeature"
  },
  {
    TeleportPawnFeature = "GameLua.Mod.Library.GamePlay.Feature.TeleportPawnFeature"
  },
  {
    LifterControl = "GameLua.Mod.BaseMod.Gameplay.Feature.Player.CharacterLifterControlFeature"
  },
  {
    FinalKillEffect = "GameLua.Mod.BaseMod.Gameplay.Feature.Player.PlayerCharacterFinalKillEffectFeature"
  },
  {
    CampFeature = "GameLua.Mod.BaseMod.GamePlay.Feature.Camp.PlayerCharacterCampFeature"
  },
  {
    BuildAircraftVehicleFeature = "GameLua.Mod.BaseMod.GamePlay.Feature.PlayerCharacterBuildVehicleFeature"
  },
  {
    UnifiedBuildVehicleFeature = "GameLua.Mod.BaseMod.GamePlay.Feature.UnifiedBuildVehicleFeature"
  },
  {
    CommonBornlandTransformFeature = "GameLua.Mod.BaseMod.GamePlay.Feature.HeroPropFeature.CommonBornlandTransformFeature"
  },
  {
    ParachuteFormation = "GameLua.Mod.BaseMod.GamePlay.Feature.ParachuteFormationFeature"
  },
  {
    ParachuteSprint = "GameLua.Mod.BaseMod.GamePlay.Feature.Parachute.ParachuteSprintFeature"
  },
  {
    GeneralShowSpotFeature = "GameLua.Mod.BRMod.Gameplay.Feature.PlayerCharacterGeneralShowSpotFeature"
  },
  {
    FPPAnimMonitor = "GameLua.Mod.BaseMod.GamePlay.Feature.Player.FPPAnimMonitorFeature"
  }
}, "BRPlayerCharacterBase")
