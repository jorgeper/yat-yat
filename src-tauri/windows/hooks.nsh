; SPEC11 §2.5: tauri's NSIS installerHooks — the deleteAppDataOnUninstall
; equivalent. When the user uninstalls via Add/Remove Programs (or the
; in-app Uninstall button, which launches this uninstaller), the app data
; goes too. The in-app keep-data option preserves settings and history.
!include FileFunc.nsh
!include LogicLib.nsh

!macro NSIS_HOOK_PREUNINSTALL
  Push $R0
  ${GetOptions} $CMDLINE "/KEEPAPPDATA" $R0
  ${IfNot} ${Errors}
    StrCpy $DeleteAppDataCheckboxState 0
  ${EndIf}
  Pop $R0
!macroend

!macro NSIS_HOOK_POSTUNINSTALL
  ${If} $UpdateMode <> 1
    SetShellVarContext current
    Push $R0
    ${GetOptions} $CMDLINE "/KEEPAPPDATA" $R0
    ${If} ${Errors}
      RMDir /r "$APPDATA\${BUNDLEID}"
    ${Else}
      RMDir /r "$APPDATA\${BUNDLEID}\models"
    ${EndIf}
    RMDir /r "$LOCALAPPDATA\${BUNDLEID}"
    Pop $R0
  ${EndIf}
!macroend
