#!/bin/bash
set -euo pipefail
# Trusted, fixed candidate; never evaluate a user-provided ref.
[[ "$GITHUB_REF" == refs/heads/main && "$GITHUB_EVENT_NAME" == workflow_dispatch ]]
[[ "$MODE" == verify || "$MODE" == upload ]]
[[ "$APPLE_TEAM_ID" == D2VU5V6WFF ]]
umask 077
work="$(mktemp -d "$RUNNER_TEMP/nothing-signing.XXXXXX")"
keychain="$work/nothing.keychain-db"
profile="$work/ChaiNothing.mobileprovision"
uuid=67a7e76f-7c02-42c8-acf2-af5c2e2e2d08
identity=08F7DECA7E5E3E74308F91E62B98571B1F0F5E51
profiles="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
installed="$profiles/$uuid.mobileprovision"
installed_new=0
original=()
search_list_changed=0
alkey=""
# Only this ephemeral keychain/profile are removed. Never revoke a certificate.
cleanup() {
  if [[ -n "$alkey" ]]; then rm -f "$alkey"; fi
  if [[ "$search_list_changed" == 1 ]]; then security list-keychains -d user -s "${original[@]}" >/dev/null 2>&1 || true; fi
  security delete-keychain "$keychain" >/dev/null 2>&1 || true
  if [[ "$installed_new" == 1 ]]; then rm -f "$installed"; fi
  rm -rf "$work"
}
trap cleanup EXIT
[[ -n "${SIGNING_REPO_PAT:-}" && -n "${MATCH_PASSWORD:-}" ]] || { echo 'Existing signing secrets unavailable in testflight environment'; exit 1; }
node scripts/chainothing-profile.mjs "$profile"
# Verify repo is private and exact using the same existing preflight code.
python3 scripts/check_release_secrets.py --assets --trusted-dispatch --check-repo
password="$(openssl rand -hex 32)"
echo "::add-mask::$password"
while IFS= read -r line; do
  line="${line#*\"}"; line="${line%\"*}"; [[ -n "$line" ]] && original+=("$line")
done < <(security list-keychains -d user)
# Restore in a fresh temporary keychain on each attempt. No Apple writes.
# Fixed error classes only; Match may include credentials in arbitrary log text.
export MATCH_GIT_BASIC_AUTHORIZATION="$(printf 'x-access-token:%s' "$SIGNING_REPO_PAT" | base64 | tr -d '\n')"
echo "::add-mask::$MATCH_GIT_BASIC_AUTHORIZATION"
export MATCH_KEYCHAIN_NAME="$keychain" MATCH_KEYCHAIN_PASSWORD="$password"
restore_ok=0
for attempt in 1 2 3; do
  echo "Readonly Match restore attempt $attempt/3"
  security list-keychains -d user -s "${original[@]}" >/dev/null
  security delete-keychain "$keychain" >/dev/null 2>&1 || true
  security create-keychain -p "$password" "$keychain"
  security set-keychain-settings -lut 7200 "$keychain"
  security unlock-keychain -p "$password" "$keychain"
  security list-keychains -d user -s "$keychain" "${original[@]}"
  search_list_changed=1
  if GIT_TERMINAL_PROMPT=0 bundle exec fastlane match appstore --readonly true --app_identifier cc.chaihome.chaiclassics --team_id "$APPLE_TEAM_ID" --skip_certificate_matching true >"$work/match.log" 2>&1; then
    restore_ok=1
    echo 'Readonly Match restore succeeded'
    break
  fi
  if grep -Eqi 'bad decrypt|invalid password|wrong password|unable to decrypt|could not decrypt|incorrect password' "$work/match.log"; then
    echo 'MATCH_RESTORE: decryption failure; refusing repeated attempts'; exit 1
  elif grep -Eqi 'authentication failed|permission denied|repository not found|HTTP (401|403)|returned error: (401|403)' "$work/match.log"; then
    echo 'MATCH_RESTORE: authentication or repository access failure'; exit 1
  elif grep -Eqi 'could not resolve host|connection reset|connection timed out|failed to connect|early EOF|RPC failed|remote end hung up|returned error: (429|5[0-9][0-9])|HTTP (429|5[0-9][0-9])' "$work/match.log"; then
    echo 'MATCH_RESTORE: transient network or remote service failure'
  elif grep -Eqi 'no matching|no .*certificate.*found|no .*profile.*found|readonly mode' "$work/match.log"; then
    echo 'MATCH_RESTORE: signing assets unavailable or readonly restore incomplete'
  elif grep -Eqi 'errSecInternalComponent|keychain|security:|user interaction is not allowed' "$work/match.log"; then
    echo 'MATCH_RESTORE: local keychain or certificate import failure'
  else
    echo 'MATCH_RESTORE: unclassified Fastlane failure (raw output suppressed)'
  fi
  if [[ "$attempt" == 1 ]]; then sleep 5; elif [[ "$attempt" == 2 ]]; then sleep 15; fi
done
[[ "$restore_ok" == 1 ]] || { echo 'Readonly Match restore failed after three attempts'; exit 1; }
# Ensure imported private key is usable without an interactive prompt.
security unlock-keychain -p "$password" "$keychain"
if ! security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$password" "$keychain" >"$work/partition.log" 2>&1; then
  echo 'KEYCHAIN_PARTITION_SETUP_FAILED'; exit 1
fi
unset SIGNING_REPO_PAT MATCH_PASSWORD MATCH_GIT_BASIC_AUTHORIZATION MATCH_KEYCHAIN_PASSWORD MATCH_KEYCHAIN_NAME password
python3 scripts/chainothing-validate-profile.py "$profile" "$keychain"
# Compile a fresh unsigned Mach-O instead of copying an Apple-signed system binary.
# This mirrors the already successful ChaiClassics sign_probe! implementation.
echo 'Signing probe: compile fresh executable'
printf 'int main(void) { return 0; }\n' | xcrun --sdk macosx clang -x c - -o "$work/probe"
echo 'Signing probe: sign with exact distribution identity'
if ! codesign --force --sign "$identity" --keychain "$keychain" --timestamp=none "$work/probe" >"$work/probe-sign.log" 2>&1; then
  # Emit fixed classifications, never arbitrary command output.
  if grep -qi 'errSecInternalComponent' "$work/probe-sign.log"; then echo 'PROBE_SIGN: errSecInternalComponent (keychain access or trust)';
  elif grep -qi 'User interaction is not allowed' "$work/probe-sign.log"; then echo 'PROBE_SIGN: keychain interaction unavailable';
  elif grep -qi 'no identity found' "$work/probe-sign.log"; then echo 'PROBE_SIGN: identity unavailable';
  else echo 'PROBE_SIGN: codesign failed (unclassified)'; fi
  exit 1
fi
echo 'Signing probe: verify signature and embedded certificate'
codesign --verify --strict --verbose=0 "$work/probe"
codesign -d --extract-certificates="$work/probe-cert" "$work/probe" >/dev/null 2>&1
python3 - "$work/probe-cert0" <<'PY'
import hashlib,pathlib,sys
if hashlib.sha256(pathlib.Path(sys.argv[1]).read_bytes()).hexdigest() != 'da8d8afa8ddd17936cca66d1eb01ee16332948da9e558fbea68ebbe3f5550f1a':
    raise SystemExit('PROBE_CERTIFICATE_MISMATCH')
PY
echo 'Existing private key can sign; exact embedded certificate verified. No signing assets created or revoked.'
if [[ "$MODE" == verify ]]; then exit 0; fi
mkdir -p "$profiles"
if [[ -e "$installed" ]]; then
  cmp -s "$profile" "$installed" || { echo 'Existing profile path differs; refusing overwrite'; exit 1; }
else
  cp "$profile" "$installed"; installed_new=1
fi
# Apple API credentials are removed from the build subprocess environment.
# Only the fixed reviewed commit is checked out; no PR or mutable ref runs here.
uploadkey="$work/AuthKey_${ASC_KEY_ID}.p8"
python3 - "$uploadkey" <<'PY'
import os,pathlib,sys
s=os.environ['ASC_API_KEY_P8'].replace('\\n','\n').strip()
if not s.startswith('-----BEGIN PRIVATE KEY-----') or not s.endswith('-----END PRIVATE KEY-----'): raise SystemExit('Invalid API key format')
pathlib.Path(sys.argv[1]).write_text(s+'\n')
PY
keyid="$ASC_KEY_ID"; issuer="$ASC_ISSUER_ID"
unset ASC_API_KEY_P8 ASC_KEY_ID ASC_ISSUER_ID CHAINOTHING_PROFILE_B64
build="$((1000 + GITHUB_RUN_NUMBER)).$GITHUB_RUN_ATTEMPT"
# Keep the keychain available to Xcode via explicit keychain path and manual identity.
cd "$GITHUB_WORKSPACE/chainothing-source"
python3 Scripts/generate-app-icon.py
xcodegen generate --spec project.yml
xcodebuild -project ChaiNothing.xcodeproj -scheme ChaiNothing -configuration Release -destination 'generic/platform=iOS' \
  -archivePath "$work/ChaiNothing.xcarchive" DEVELOPMENT_TEAM="$APPLE_TEAM_ID" CODE_SIGN_STYLE=Manual \
  CODE_SIGN_IDENTITY="$identity" PROVISIONING_PROFILE_SPECIFIER="$uuid" CURRENT_PROJECT_VERSION="$build" \
  OTHER_CODE_SIGN_FLAGS="--keychain $keychain" archive
python3 - "$work/ExportOptions.plist" "$APPLE_TEAM_ID" "$identity" "$uuid" <<'PY'
import plistlib,pathlib,sys
p,team,identity,uuid=sys.argv[1:]
pathlib.Path(p).write_bytes(plistlib.dumps(dict(method='app-store-connect',destination='export',signingStyle='manual',teamID=team,signingCertificate=identity,provisioningProfiles={'cc.chaihome.nothing':uuid},manageAppVersionAndBuildNumber=False,uploadSymbols=True)))
PY
xcodebuild -exportArchive -archivePath "$work/ChaiNothing.xcarchive" -exportPath "$work/export" -exportOptionsPlist "$work/ExportOptions.plist"
python3 Scripts/validate-release-ipa.py "$work/export" "$APPLE_TEAM_ID" "$build"
# No public IPA artifact, no profile artifact, no secret values in logs.
mkdir -p "$HOME/.appstoreconnect/private_keys"
candidate_key="$HOME/.appstoreconnect/private_keys/AuthKey_${keyid}.p8"
[[ ! -e "$candidate_key" ]] || { echo 'Upload key path already exists; refusing overwrite'; exit 1; }
cp "$uploadkey" "$candidate_key"
alkey="$candidate_key"
python3 Scripts/upload-testflight.py --upload-app -f "$work/export/ChaiNothing.ipa" -t ios --apiKey "$keyid" --apiIssuer "$issuer"
echo 'ChaiNothing transfer accepted by Apple; build processing remains pending. No App Store review submitted.'
