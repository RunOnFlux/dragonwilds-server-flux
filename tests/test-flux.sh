#!/bin/bash
# Unit tests for the decisions in scripts/flux-lib.sh. No Docker, no Steam, no game.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
source scripts/flux-lib.sh

pass=0; fail=0
check() { # description, expected, actual
  if [ "$2" = "$3" ]; then pass=$((pass + 1)); else fail=$((fail + 1)); printf 'FAIL %s\n  expected: [%s]\n  actual:   [%s]\n' "$1" "$2" "$3"; fi
}
status() { "$@" >/dev/null 2>&1; echo $?; }
tmp="$(mktemp -d)"; trap 'rm -rf "${tmp}"' EXIT

check "05:00 is minute 300" 300 "$(flux_restart_minute_of_day 05:00)"
check "5:07 is minute 307" 307 "$(flux_restart_minute_of_day 5:07)"
check "23:59 is the last minute" 1439 "$(flux_restart_minute_of_day 23:59)"
check "24:00 is refused" 1 "$(status flux_restart_minute_of_day 24:00)"
check "12:60 is refused" 1 "$(status flux_restart_minute_of_day 12:60)"
check "text is refused" 1 "$(status flux_restart_minute_of_day soon)"
check "empty is refused" 1 "$(status flux_restart_minute_of_day '')"

export TZ=UTC
now="$(date -u -d '2026-11-08 10:00:00' +%s)"
check "later today" "$(date -u -d '2026-11-08 12:30:00' +%s)" "$(flux_next_restart_epoch 12:30 "${now}")"
check "already past today means tomorrow" "$(date -u -d '2026-11-09 05:00:00' +%s)" "$(flux_next_restart_epoch 05:00 "${now}")"
check "exactly now means tomorrow" "$(date -u -d '2026-11-09 10:00:00' +%s)" "$(flux_next_restart_epoch 10:00 "${now}")"
export TZ=Europe/Lisbon
check "the zone decides the day (Lisbon winter = UTC)" "$(date -u -d '2026-11-09 05:00:00' +%s)" "$(flux_next_restart_epoch 05:00 "${now}")"
export TZ=America/New_York
check "New York 05:00 is 10:00 UTC, so tomorrow when it is already 10:00" "$(date -u -d '2026-11-09 10:00:00' +%s)" "$(flux_next_restart_epoch 05:00 "${now}")"
export TZ=UTC

out='Got manifest request code for depot 3501791 from app 4019830, manifest 1991230221118269239, result: 3720901489978965837'
check "manifest from DepotDownloader output" 1991230221118269239 "$(printf 'x\n%s\ny\n' "${out}" | flux_parse_manifest)"
check "no manifest line" "" "$(printf 'nothing\n' | flux_parse_manifest)"

mkdir -p "${tmp}/dd"
check "no install yet" "" "$(flux_installed_manifest "${tmp}/dd")"
touch "${tmp}/dd/3501791_1991230221118269239.manifest" "${tmp}/dd/3501791_1991230221118269239.manifest.sha"
check "installed manifest from the file name" 1991230221118269239 "$(flux_installed_manifest "${tmp}/dd")"

log="${tmp}/game.log"
printf 'a\nLogSpudSubsystem: Save to slot W: Success\nb\n' >"${log}"
check "an autosave before the offset does not count" 1 "$(status flux_autosave_after "${log}" 3)"
printf 'c\nLogSpudSubsystem: Save to slot My World: Success\n' >>"${log}"
check "an autosave after the offset counts" 0 "$(status flux_autosave_after "${log}" 3)"
check "a failed save does not count" 1 "$(printf 'LogSpudSubsystem: Save to slot W: Failed\n' >"${log}"; status flux_autosave_after "${log}" 0)"
check "missing log is not an autosave" 1 "$(status flux_autosave_after "${tmp}/none" 0)"

check "session not up" 1 "$(printf 'LogDomMatcherSession: START SESSION - \n' >"${log}"; status flux_session_up "${log}")"
check "session up" 0 "$(printf 'LogDomMatcherSession: START SESSION - Success\n' >"${log}"; status flux_session_up "${log}")"
check "age of a fresh file" 0 "$(touch "${log}"; flux_file_age "${log}")"
check "age of a missing file is large" 999999 "$(flux_file_age "${tmp}/none")"

check "budget: none yet" 0 "$(status flux_restart_budget_ok 5 3600 1000)"
check "budget: 4 recent, 1 left" 0 "$(status flux_restart_budget_ok 5 3600 5000 4000 4100 4200 4300)"
check "budget: 5 recent, none left" 1 "$(status flux_restart_budget_ok 5 3600 5000 4000 4100 4200 4300 4400)"
check "budget: old ones fall out of the window" 0 "$(status flux_restart_budget_ok 5 3600 9000 4000 4100 4200 4300 4400)"

check "flux_is_on true" 0 "$(status flux_is_on TRUE)"
check "flux_is_on false" 1 "$(status flux_is_on false)"
check "flux_is_on default" 0 "$(status flux_is_on '' true)"

banner="$(flux_banner "RuneScape: Dragonwilds")"
check "banner names FluxCloud" 0 "$(echo "${banner}" | grep -q 'runonflux.com' ; echo $?)"
check "banner does not advertise another host" 1 "$(echo "${banner}" | grep -qi 'indifferent' ; echo $?)"
check "banner is plain ASCII" 1 "$(echo "${banner}" | grep -qP '[^\x00-\x7F]' ; echo $?)"

# flux_ini_game_lines: what the game stored in the settings section survives a rewrite.
ini="${tmp}/a.ini"
cat >"${ini}" <<'INI'
;METADATA=(Diff=true, UseCommands=true)
[SectionsToSave]
bCanSaveAllSections=true
KnownPlayerList=(UserId=ignored,Section=wrong)

[/Script/Dominion.DedicatedServerSettings]
PlatformPolicy=Crossplay
OwnerId=0002be
WorldPassword=pw
ServerName=x
DefaultWorldName=w
ServerGuid=ABCDEF
AdminPassword=adm
bAllowSendingCrashDumps=True
KnownPlayerList=(UserId=0001,UserName="Stew-bey",Privileges=(PrivilegeMask=14),bIsBanned=False)
KnownPlayerList=(UserId=0002,UserName="Bad, Guy=1",Privileges=(PrivilegeMask=0),bIsBanned=True)
KnownPlayerList=(UserId=0002,UserName="Bad, Guy=1",Privileges=(PrivilegeMask=0),bIsBanned=True)
;KnownPlayerList=(commented)
AnythingByHand=1
ownerid =evil
+OwnerId=evil

[/Script/Other.Section]
KnownPlayerList=(UserId=other)
INI
got="$(flux_ini_game_lines "${ini}")"
check "keeps every player line, in order, once" 'bAllowSendingCrashDumps=True
KnownPlayerList=(UserId=0001,UserName="Stew-bey",Privileges=(PrivilegeMask=14),bIsBanned=False)
KnownPlayerList=(UserId=0002,UserName="Bad, Guy=1",Privileges=(PrivilegeMask=0),bIsBanned=True)
AnythingByHand=1' "${got}"
check "never returns a managed key" 1 "$(echo "${got}" | grep -qE '^(AdminPassword|OwnerId|WorldPassword|ServerName|DefaultWorldName|PlatformPolicy|ServerGuid)=' ; echo $?)"
check "ignores other sections and comments" 1 "$(echo "${got}" | grep -qE 'other|wrong|commented' ; echo $?)"
check "missing file is silent and empty" "" "$(flux_ini_game_lines "${tmp}/nope.ini")"
check "missing file exits 0" 0 "$(status flux_ini_game_lines "${tmp}/nope.ini")"
printf '[/Script/Dominion.DedicatedServerSettings]\r\nKnownPlayerList=(UserId=crlf)\r\n' >"${tmp}/crlf.ini"
check "CRLF files lose the CR" "KnownPlayerList=(UserId=crlf)" "$(flux_ini_game_lines "${tmp}/crlf.ini")"
check "file with only managed keys gives nothing" "" "$(printf '[/Script/Dominion.DedicatedServerSettings]\nOwnerId=1\n' >"${tmp}/m.ini"; flux_ini_game_lines "${tmp}/m.ini")"

check "header with trailing space still matches" "KnownPlayerList=(UserId=sp)" "$(printf '[/Script/Dominion.DedicatedServerSettings] \nKnownPlayerList=(UserId=sp)\n' >"${tmp}/sp.ini"; flux_ini_game_lines "${tmp}/sp.ini")"
# Colour patch, on a synthetic file: the signature, 0x3c filler bytes, then the jump target.
sig_old=31f6660f1f440000837c3020ff740b4883c6284839f275f0eb2d
sig_new=31f631ff0f1f4000837c3020ff740b4883c6284839f275f0eb3c
filler="$(printf '90%.0s' $(seq 1 60))"
target=4863cf488d0c89488d04c8488903ebe8
hexfile() { printf '%s' "$2" | xxd -r -p >"$1"; }
hexof() { xxd -p "$1" | tr -d '\n'; }
hexfile "${tmp}/bin" "aabb${sig_old}${filler}${target}ccdd"
check "colour patch applies" 0 "$(perl scripts/flux-colour-patch.pl "${tmp}/bin" | grep -q 'applied at offset 0x2'; echo $?)"
check "colour patch writes only the new bytes" "aabb${sig_new}${filler}${target}ccdd" "$(hexof "${tmp}/bin")"
check "colour patch twice is a no-op" "colour patch: already applied" "$(perl scripts/flux-colour-patch.pl "${tmp}/bin")"
hexfile "${tmp}/moved" "aabb${sig_old}${filler}9090"
check "colour patch refuses a different jump target" "aabb${sig_old}${filler}9090" "$(perl scripts/flux-colour-patch.pl "${tmp}/moved" >/dev/null; hexof "${tmp}/moved")"
hexfile "${tmp}/two" "${sig_old}${filler}${target}${sig_old}${filler}${target}"
check "colour patch refuses two matches" "${sig_old}${filler}${target}${sig_old}${filler}${target}" "$(perl scripts/flux-colour-patch.pl "${tmp}/two" >/dev/null; hexof "${tmp}/two")"
hexfile "${tmp}/none" "aabbccdd"
check "colour patch leaves an unknown build alone" "colour patch: signature not found (game build changed?), left untouched" "$(perl scripts/flux-colour-patch.pl "${tmp}/none")"
check "colour patch never fails the start (missing file)" 0 "$(status perl scripts/flux-colour-patch.pl "${tmp}/missing")"
check "colour patch never fails the start (no argument)" 0 "$(status perl scripts/flux-colour-patch.pl)"

check "owner id: 32 characters is fine" 0 "$(status flux_owner_id_length_ok "$(printf 'a%.0s' $(seq 1 32))")"
check "owner id: 33 characters is refused" 1 "$(status flux_owner_id_length_ok "$(printf 'a%.0s' $(seq 1 33))")"
check "owner id: a short one is not refused" 0 "$(status flux_owner_id_length_ok "0002be")"
check "owner id: surrounding whitespace does not count" 0 "$(status flux_owner_id_length_ok "  $(printf 'a%.0s' $(seq 1 32))  ")"
check "owner id: empty is not this function's call" 0 "$(status flux_owner_id_length_ok "")"
check "owner id: 32 multibyte characters count as 32" 0 "$(status env -i bash -c 'source scripts/flux-lib.sh; flux_owner_id_length_ok "$(printf "\xc3\xa9%.0s" $(seq 1 32))"')"
check "owner id: 33 multibyte characters are refused" 1 "$(status env -i bash -c 'source scripts/flux-lib.sh; flux_owner_id_length_ok "$(printf "\xc3\xa9%.0s" $(seq 1 33))"')"

printf '%s passed, %s failed\n' "${pass}" "${fail}"
[ "${fail}" -eq 0 ]
