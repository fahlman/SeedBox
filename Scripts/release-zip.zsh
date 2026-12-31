#!/bin/zsh
set -euo pipefail
umask 077

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
PROJECT_PATH="$ROOT_DIR/SeedBox.xcodeproj"
SCHEME="${SEEDBOX_RELEASE_SCHEME:-Seed Box}"
CONFIGURATION="${SEEDBOX_RELEASE_CONFIGURATION:-Release}"
APP_BUNDLE_NAME="Seed Box Mod Manager"
RELEASE_NAME="${SEEDBOX_RELEASE_NAME:-SeedBox}"
RELEASE_CHANNEL="${SEEDBOX_RELEASE_CHANNEL:-app-store-candidate}"
TEAM_ID="${SEEDBOX_TEAM_ID:-PUT2KYMV2W}"
NOTARY_PROFILE="${SEEDBOX_NOTARY_PROFILE:-}"
OUTPUT_DIR="$ROOT_DIR/dist"
WORK_DIR=""
ARCHIVE_PATH="${SEEDBOX_ARCHIVE_PATH:-}"
REUSE_ARCHIVE=false
SKIP_NOTARIZATION=false
# Every release is universal: Apple silicon and Intel.
RELEASE_ARCHITECTURES=(arm64 x86_64)

usage() {
    cat <<'USAGE'
Usage: Scripts/release-zip.zsh [options]

Archive, export, notarize, staple, package, and verify a Seed Box release ZIP.
The archive/export steps use Xcode's Developer ID export path so Xcode handles
the app bundle, Swift runtime, SwiftPM frameworks, signing, and entitlements.

Options:
  --direct                  Build the GitHub direct-download ZIP, which
                            updates itself with Sparkle.
  --steam                   Build the Steam-compatible Developer ID ZIP.
  --archive-path PATH       Reuse an existing .xcarchive instead of archiving.
  --skip-notarization       Export and package without submitting to Apple.
  --notary-profile NAME     notarytool keychain profile name.
  --team-id TEAMID          Apple Developer Team ID.
  --output-dir PATH         Directory for the final ZIP. Defaults to ./dist.
  -h, --help                Show this help.

Environment variables:
  SEEDBOX_RELEASE_CHANNEL
  SEEDBOX_RELEASE_CONFIGURATION
  SEEDBOX_RELEASE_NAME
  SEEDBOX_RELEASE_SCHEME
  SEEDBOX_TEAM_ID
  SEEDBOX_ARCHIVE_PATH
  SEEDBOX_NOTARY_PROFILE

Notarization requires a notarytool Keychain profile. The script never accepts
notary passwords or private keys through arguments or environment variables.
USAGE
}

require_command() {
    local command_path="$1"

    if [[ -x "$command_path" ]]; then
        return 0
    fi

    echo "ERROR: Missing required command: $command_path"
    exit 1
}

require_value() {
    local name="$1"
    local value="$2"

    if [[ -z "$value" ]]; then
        echo "ERROR: Missing required value: $name"
        exit 1
    fi
}

apply_release_channel_defaults() {
    case "$RELEASE_CHANNEL" in
        app-store-candidate)
            # The public SeedBox-<version>.zip name belongs to the GitHub
            # download; this Developer ID ZIP is only a pre-submission check.
            if [[ -z "${SEEDBOX_RELEASE_NAME:-}" ]]; then
                RELEASE_NAME="SeedBox-AppStoreCandidate"
            fi
            ;;
        direct)
            if [[ -z "${SEEDBOX_RELEASE_SCHEME:-}" ]]; then
                SCHEME="Seed Box Direct"
            fi
            if [[ -z "${SEEDBOX_RELEASE_CONFIGURATION:-}" ]]; then
                CONFIGURATION="Release Direct"
            fi
            ;;
        steam)
            if [[ -z "${SEEDBOX_RELEASE_SCHEME:-}" ]]; then
                SCHEME="Seed Box Steam"
            fi
            if [[ -z "${SEEDBOX_RELEASE_CONFIGURATION:-}" ]]; then
                CONFIGURATION="Release Steam"
            fi
            if [[ -z "${SEEDBOX_RELEASE_NAME:-}" ]]; then
                RELEASE_NAME="SeedBox-Steam"
            fi
            ;;
        *)
            echo "ERROR: Unknown release channel: $RELEASE_CHANNEL"
            exit 64
            ;;
    esac
}

# The Direct scheme is the GitHub download, so only the direct channel's
# checks fit it. Its target has only its own two configurations. Given any
# other name, such as the App Store build's Release, Xcode mixes the target's
# settings with that configuration's build folder and the archive fails
# without naming the cause.
require_direct_configuration() {
    if [[ "$SCHEME" != "Seed Box Direct" ]]; then
        return
    fi
    if [[ "$RELEASE_CHANNEL" != "direct" ]]; then
        echo "ERROR: The Seed Box Direct scheme builds the GitHub download. Use --direct or SEEDBOX_RELEASE_CHANNEL=direct, which also selects its Release Direct configuration."
        exit 64
    fi
    # Here the direct channel's default was Release Direct, so any other
    # name came from SEEDBOX_RELEASE_CONFIGURATION.
    if [[ "$CONFIGURATION" != "Release Direct" && "$CONFIGURATION" != "Debug Direct" ]]; then
        echo "ERROR: The Seed Box Direct scheme builds only with the Release Direct or Debug Direct configuration, not $CONFIGURATION."
        echo "Unset SEEDBOX_RELEASE_CONFIGURATION to use Release Direct, or set it to one of those names."
        exit 64
    fi
}

require_safe_file_component() {
    local label="$1"
    local value="$2"
    if [[ ! "$value" =~ "^[A-Za-z0-9][A-Za-z0-9._+-]*$" ]]; then
        echo "ERROR: $label contains characters that are unsafe in a file name."
        exit 1
    fi
}

create_release_workspace() {
    local temporary_root

    temporary_root="$(/usr/bin/getconf DARWIN_USER_TEMP_DIR 2>/dev/null || true)"
    if [[ -z "$temporary_root" || ! -d "$temporary_root" ]]; then
        temporary_root="/private/tmp"
    fi

    WORK_DIR="$(/usr/bin/mktemp -d \
        "${temporary_root%/}/com.fahlsing.SeedBox.release.XXXXXX")"
    /bin/chmod 700 "$WORK_DIR"
}

cleanup_release_workspace() {
    local exit_status=$?

    if [[ -n "$WORK_DIR" && -d "$WORK_DIR" ]]; then
        /bin/rm -rf "$WORK_DIR"
    fi
    return "$exit_status"
}

write_release_manifest() {
    local manifest_path="$1"
    local version="$2"
    local build="$3"
    local bundle_identifier="$4"
    local zip_path="$5"
    local notarized="$6"
    local zip_name
    local zip_sha256
    local generated_at
    local staged_manifest_path
    local staged_manifest_plist_path

    zip_name="$(basename "$zip_path")"
    zip_sha256="$(/usr/bin/shasum -a 256 "$zip_path" | /usr/bin/awk '{print $1}')"
    generated_at="$(/bin/date -u '+%Y-%m-%dT%H:%M:%SZ')"
    staged_manifest_path="$WORK_DIR/release-manifest.json"
    staged_manifest_plist_path="$WORK_DIR/release-manifest.plist"

    /usr/bin/plutil -create xml1 "$staged_manifest_plist_path"
    /usr/bin/plutil -insert appName -string "$APP_BUNDLE_NAME" "$staged_manifest_plist_path"
    /usr/bin/plutil -insert releaseName -string "$RELEASE_NAME" "$staged_manifest_plist_path"
    /usr/bin/plutil -insert releaseChannel -string "$RELEASE_CHANNEL" "$staged_manifest_plist_path"
    /usr/bin/plutil -insert version -string "$version" "$staged_manifest_plist_path"
    /usr/bin/plutil -insert build -string "$build" "$staged_manifest_plist_path"
    /usr/bin/plutil -insert bundleIdentifier -string "$bundle_identifier" "$staged_manifest_plist_path"
    /usr/bin/plutil -insert teamID -string "$TEAM_ID" "$staged_manifest_plist_path"
    /usr/bin/plutil -insert zipName -string "$zip_name" "$staged_manifest_plist_path"
    /usr/bin/plutil -insert zipSHA256 -string "$zip_sha256" "$staged_manifest_plist_path"
    /usr/bin/plutil -insert notarized -bool "$notarized" "$staged_manifest_plist_path"
    /usr/bin/plutil -insert generatedAt -string "$generated_at" "$staged_manifest_plist_path"
    /usr/bin/plutil -convert json -r \
        -o "$staged_manifest_path" \
        "$staged_manifest_plist_path"
    /bin/cp "$staged_manifest_path" "$manifest_path"
}

write_export_options() {
    local export_options_path="$1"

    cat > "$export_options_path" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>destination</key>
    <string>export</string>
    <key>manageAppVersionAndBuildNumber</key>
    <false/>
    <key>method</key>
    <string>developer-id</string>
    <key>signingStyle</key>
    <string>automatic</string>
    <key>stripSwiftSymbols</key>
    <true/>
    <key>teamID</key>
    <string>$TEAM_ID</string>
</dict>
</plist>
EOF
}

find_exported_app() {
    local export_path="$1"
    local app_path

    app_path="$(/usr/bin/find "$export_path" -maxdepth 3 -name "$APP_BUNDLE_NAME.app" -type d -print -quit)"
    if [[ -z "$app_path" ]]; then
        app_path="$(/usr/bin/find "$export_path" -maxdepth 3 -name "*.app" -type d -print -quit)"
    fi

    if [[ -z "$app_path" ]]; then
        echo "ERROR: Could not find an exported app in $export_path"
        exit 1
    fi

    echo "$app_path"
}

extract_app_from_zip() {
    local zip_path="$1"
    local destination_path="$2"
    local app_path

    /bin/rm -rf "$destination_path"
    /bin/mkdir -p "$destination_path"
    /usr/bin/ditto -x -k "$zip_path" "$destination_path"

    app_path="$(/usr/bin/find "$destination_path" -maxdepth 3 -name "$APP_BUNDLE_NAME.app" -type d -print -quit)"
    if [[ -z "$app_path" ]]; then
        app_path="$(/usr/bin/find "$destination_path" -maxdepth 3 -name "*.app" -type d -print -quit)"
    fi

    if [[ -z "$app_path" ]]; then
        echo "ERROR: Could not find an app after extracting $zip_path"
        exit 1
    fi

    echo "$app_path"
}

codesign_entitlements() {
    local target_path="$1"
    local architecture="$2"
    local output_path="$3"

    # Without --xml, codesign prints a bracketed text form PlistBuddy can't
    # read, and every "must not have" check below would pass unread.
    if ! /usr/bin/codesign -d --architecture "$architecture" --entitlements - --xml "$target_path" > "$output_path" 2>/dev/null; then
        echo "ERROR: Could not read the $architecture signature."
        echo "$target_path"
        exit 1
    fi
    # A signature without entitlements writes nothing, which reads as none.
    if [[ -s "$output_path" ]] && ! /usr/bin/plutil -lint -s "$output_path"; then
        echo "ERROR: Could not read the $architecture entitlements as a property list."
        echo "$output_path"
        exit 1
    fi
}

assert_entitlement_present() {
    local entitlements_path="$1"
    local entitlement="$2"
    local entitlement_value

    if ! entitlement_value="$(/usr/libexec/PlistBuddy \
        -c "Print :$entitlement" \
        "$entitlements_path" 2>/dev/null)" \
        || [[ "$entitlement_value" != "true" ]]; then
        echo "ERROR: Missing expected entitlement: $entitlement"
        echo "$entitlements_path"
        exit 1
    fi
}

assert_entitlement_absent() {
    local entitlements_path="$1"
    local entitlement="$2"

    if /usr/libexec/PlistBuddy \
        -c "Print :$entitlement" \
        "$entitlements_path" >/dev/null 2>&1; then
        echo "ERROR: Found unwanted entitlement: $entitlement"
        echo "$entitlements_path"
        exit 1
    fi
}

# Sparkle's sandboxed installer needs exactly these two mach-lookup names
# (https://sparkle-project.org/documentation/sandboxing/); anything else in
# the exception would widen the sandbox.
assert_mach_lookup_exceptions() {
    local entitlements_path="$1"
    shift
    local key="com.apple.security.temporary-exception.mach-lookup.global-name"
    local value_xml
    local value_element
    local -a listed_names
    local listed_name
    local expected_name
    local index=0
    local matches

    if ! value_xml="$(/usr/libexec/PlistBuddy -x -c "Print :$key" "$entitlements_path" 2>/dev/null)"; then
        echo "ERROR: Missing expected entitlement: $key"
        echo "$entitlements_path"
        exit 1
    fi
    # macOS reads this entitlement only as an array. PlistBuddy's numbered
    # reads below would also accept a dictionary keyed "0" and "1", so check
    # the value's own element, the first one inside <plist>. Plist XML escapes
    # "<" inside strings, so a string can't pose as that element.
    value_element="$(/usr/bin/awk 'inside { print; exit } /^<plist version="1\.0">$/ { inside = 1 }' <<< "$value_xml")"
    if [[ "$value_element" != "<array>" && "$value_element" != "<array/>" ]]; then
        echo "ERROR: $key must be an array of Sparkle's $# installer services."
        echo "$entitlements_path"
        exit 1
    fi
    # Read the array one entry at a time so each name is compared whole; a
    # substring match would accept a name with a typo added at either end.
    while listed_name="$(/usr/libexec/PlistBuddy -c "Print :$key:$index" "$entitlements_path" 2>/dev/null)"; do
        listed_names+=("$listed_name")
        (( index += 1 ))
    done
    if (( ${#listed_names} != $# )); then
        echo "ERROR: $key must list exactly Sparkle's $# installer services; it lists ${#listed_names} names."
        echo "$entitlements_path"
        exit 1
    fi
    for expected_name in "$@"; do
        matches=0
        for listed_name in "${listed_names[@]}"; do
            if [[ "$listed_name" == "$expected_name" ]]; then
                (( matches += 1 ))
            fi
        done
        if (( matches != 1 )); then
            echo "ERROR: $key must list $expected_name exactly once; it lists it $matches times."
            echo "$entitlements_path"
            exit 1
        fi
    done
}

# Only the GitHub download may contain Sparkle. The App Store forbids
# self-updating apps, and Steam delivers its own updates.
verify_update_mechanism() {
    local app_path="$1"
    local info_plist="$app_path/Contents/Info.plist"
    local sparkle_path="$app_path/Contents/Frameworks/Sparkle.framework"
    local feed_url
    local public_key
    local installer_service

    echo ""
    echo "Verifying update mechanism..."
    if [[ "$RELEASE_CHANNEL" != "direct" ]]; then
        if [[ -e "$sparkle_path" ]]; then
            echo "ERROR: $RELEASE_CHANNEL build must not contain Sparkle.framework."
            exit 1
        fi
        echo "No Sparkle framework: OK"
        return 0
    fi

    if [[ ! -d "$sparkle_path" ]]; then
        echo "ERROR: Direct-download build is missing Sparkle.framework."
        exit 1
    fi
    feed_url="$(/usr/libexec/PlistBuddy -c 'Print :SUFeedURL' "$info_plist" 2>/dev/null || true)"
    public_key="$(/usr/libexec/PlistBuddy -c 'Print :SUPublicEDKey' "$info_plist" 2>/dev/null || true)"
    installer_service="$(/usr/libexec/PlistBuddy -c 'Print :SUEnableInstallerLauncherService' "$info_plist" 2>/dev/null || true)"
    if [[ "$feed_url" != "https://github.com/fahlman/SeedBox/releases/latest/download/appcast.xml" ]]; then
        echo "ERROR: Unexpected SUFeedURL: $feed_url"
        exit 1
    fi
    if [[ -z "$public_key" ]]; then
        echo "ERROR: SUPublicEDKey is empty. Set SEEDBOX_SPARKLE_PUBLIC_ED_KEY for the Seed Box Direct target."
        exit 1
    fi
    if [[ "$installer_service" != "YES" ]]; then
        echo "ERROR: SUEnableInstallerLauncherService must be YES for the sandboxed direct build."
        exit 1
    fi
    echo "Sparkle framework, feed, public key, and installer service: OK"
}

archive_app() {
    echo ""
    echo "Archiving with Xcode..."
    /usr/bin/xcodebuild archive \
        -project "$PROJECT_PATH" \
        -scheme "$SCHEME" \
        -configuration "$CONFIGURATION" \
        -destination "generic/platform=macOS" \
        -archivePath "$ARCHIVE_PATH" \
        -derivedDataPath "$WORK_DIR/DerivedData" \
        DEVELOPMENT_TEAM="$TEAM_ID" \
        CODE_SIGN_STYLE=Automatic \
        ARCHS="${RELEASE_ARCHITECTURES[*]}" \
        ONLY_ACTIVE_ARCH=NO
}

export_archive() {
    local export_options_path="$1"
    local export_path="$2"

    echo ""
    echo "Exporting Developer ID app..."
    /bin/rm -rf "$export_path"
    /usr/bin/xcodebuild -exportArchive \
        -archivePath "$ARCHIVE_PATH" \
        -exportPath "$export_path" \
        -exportOptionsPlist "$export_options_path"
}

assert_channel_entitlements() {
    local entitlements_path="$1"
    local bundle_identifier="$2"

    case "$RELEASE_CHANNEL" in
        app-store-candidate)
            assert_entitlement_present "$entitlements_path" "com.apple.security.app-sandbox"
            assert_entitlement_present "$entitlements_path" "com.apple.security.files.bookmarks.app-scope"
            assert_entitlement_present "$entitlements_path" "com.apple.security.files.user-selected.read-write"
            assert_entitlement_present "$entitlements_path" "com.apple.security.network.client"
            ;;
        direct)
            assert_entitlement_present "$entitlements_path" "com.apple.security.app-sandbox"
            assert_entitlement_present "$entitlements_path" "com.apple.security.files.bookmarks.app-scope"
            assert_entitlement_present "$entitlements_path" "com.apple.security.files.user-selected.read-write"
            assert_entitlement_present "$entitlements_path" "com.apple.security.network.client"
            assert_mach_lookup_exceptions "$entitlements_path" "$bundle_identifier-spks" "$bundle_identifier-spki"
            ;;
        steam)
            assert_entitlement_absent "$entitlements_path" "com.apple.security.app-sandbox"
            assert_entitlement_absent "$entitlements_path" "com.apple.security.cs.allow-dyld-environment-variables"
            assert_entitlement_absent "$entitlements_path" "com.apple.security.cs.disable-library-validation"
            ;;
    esac
    if [[ "$RELEASE_CHANNEL" != "direct" ]]; then
        assert_entitlement_absent "$entitlements_path" "com.apple.security.temporary-exception.mach-lookup.global-name"
    fi
    # Imports go through user-selected file access, so no build may also
    # reach the Downloads folder directly.
    assert_entitlement_absent "$entitlements_path" "com.apple.security.files.downloads.read-only"
    assert_entitlement_absent "$entitlements_path" "com.apple.security.files.downloads.read-write"
    assert_entitlement_absent "$entitlements_path" "com.apple.security.get-task-allow"
    assert_entitlement_absent "$entitlements_path" "PRODUCT_BUNDLE_IDENTIFIER"
}

verify_signed_app() {
    local app_path="$1"
    local bundle_identifier="$2"
    local entitlements_path="$3"
    local signature_path="$4"
    local architecture
    local architecture_entitlements_path

    echo ""
    echo "Verifying app signature and entitlements..."
    /usr/bin/codesign --verify --deep --strict --verbose=2 "$app_path"
    /usr/bin/codesign -dv --verbose=4 "$app_path" > "$signature_path" 2>&1

    if ! /usr/bin/grep -q "Authority=Developer ID Application" "$signature_path"; then
        echo "ERROR: Exported app is not signed with a Developer ID Application certificate."
        echo "$signature_path"
        exit 1
    fi

    if ! /usr/bin/grep -q "TeamIdentifier=$TEAM_ID" "$signature_path"; then
        echo "ERROR: Exported app is not signed by the expected team: $TEAM_ID"
        echo "$signature_path"
        exit 1
    fi
    if ! /usr/bin/grep -Eq 'flags=.*\(.*runtime.*\)' "$signature_path"; then
        echo "ERROR: Exported app does not have the hardened runtime enabled."
        echo "$signature_path"
        exit 1
    fi

    # Each architecture of a universal app has its own signature, and codesign
    # shows only one unless told which, so check every architecture shipped.
    for architecture in "${RELEASE_ARCHITECTURES[@]}"; do
        echo "Checking the $architecture entitlements..."
        architecture_entitlements_path="${entitlements_path:r}-$architecture.${entitlements_path:e}"
        codesign_entitlements "$app_path" "$architecture" "$architecture_entitlements_path"
        assert_channel_entitlements "$architecture_entitlements_path" "$bundle_identifier"
    done

    if [[ "$bundle_identifier" != "com.fahlsing.SeedBox" ]]; then
        echo "ERROR: Unexpected bundle identifier: $bundle_identifier"
        exit 1
    fi
}

verify_app_architecture() {
    local app_path="$1"
    local executable_path="$app_path/Contents/MacOS/SeedBox"
    local file_output

    echo ""
    echo "Verifying app architecture..."
    file_output="$(/usr/bin/file "$executable_path")"
    echo "$file_output"

    for expected_arch in "${RELEASE_ARCHITECTURES[@]}"; do
        if [[ "$file_output" != *"$expected_arch"* ]]; then
            echo "ERROR: App executable is missing $expected_arch."
            exit 1
        fi
    done
}

# Prints the architecture and build ID of every program in the given files.
print_build_ids() {
    /usr/bin/xcrun dwarfdump --uuid "$@" |
        /usr/bin/awk '$1 == "UUID:" { gsub(/[()]/, "", $3); print $3, $2 }'
}

# A crash report from a released app can be read only with the debug symbols of
# that exact build. They can't be made again, and the archive goes away with the
# workspace when this script ends.
stage_debug_symbols() {
    local app_path="$1"
    local staged_zip_path="$2"
    local -a symbol_bundles=("$ARCHIVE_PATH"/dSYMs/*.dSYM(N))
    local app_ids
    local symbol_ids
    local architecture
    local app_id

    echo ""
    echo "Checking debug symbols..."
    if (( ${#symbol_bundles} == 0 )); then
        echo "ERROR: The archive has no debug symbols."
        exit 1
    fi

    # Each architecture has its own ID, which its symbols share.
    app_ids="$(print_build_ids "$app_path/Contents/MacOS/SeedBox")"
    symbol_ids="$(print_build_ids "${symbol_bundles[@]}")"
    for architecture in "${RELEASE_ARCHITECTURES[@]}"; do
        app_id="$(print -r -- "$app_ids" | /usr/bin/awk -v name="$architecture" '$1 == name { print $2 }')"
        if [[ ! "$app_id" =~ "^[0-9A-Fa-f-]{36}$" ]]; then
            echo "ERROR: Could not read one build ID for the app's $architecture code."
            exit 1
        fi
        if [[ $'\n'"$symbol_ids"$'\n' != *$'\n'"$architecture $app_id"$'\n'* ]]; then
            echo "ERROR: The archive's debug symbols don't match the app's $architecture code: $app_id"
            exit 1
        fi
    done

    /usr/bin/ditto -c -k --keepParent "$ARCHIVE_PATH/dSYMs" "$staged_zip_path"
}

# The symbols of an earlier build may be the only ones there are.
require_unused_symbols_path() {
    local symbols_zip_path="$1"

    if [[ -e "$symbols_zip_path" ]]; then
        echo "ERROR: The debug symbols of this build are already there: $symbols_zip_path"
        echo "Move them where you keep debug symbols, or raise the build number."
        exit 1
    fi
}

save_debug_symbols() {
    local staged_zip_path="$1"
    local symbols_zip_path="$2"

    require_unused_symbols_path "$symbols_zip_path"
    /bin/cp "$staged_zip_path" "$symbols_zip_path"
}

run_gatekeeper_zip_check() {
    local zip_path="$1"
    local gatekeeper_dir="$2"
    local extracted_app_path

    echo ""
    echo "Assessing final ZIP with a local quarantine Gatekeeper check..."
    extracted_app_path="$(extract_app_from_zip "$zip_path" "$gatekeeper_dir")"
    /usr/bin/xattr -r -w com.apple.quarantine "0081;00000000;SeedBox;https://github.com/fahlman/SeedBox" "$extracted_app_path"
    /usr/sbin/spctl --assess --type execute --verbose=4 "$extracted_app_path"
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --direct)
            RELEASE_CHANNEL=direct
            shift
            ;;
        --steam)
            RELEASE_CHANNEL=steam
            shift
            ;;
        --archive-path)
            ARCHIVE_PATH="${2:-}"
            REUSE_ARCHIVE=true
            shift 2
            ;;
        --skip-notarization)
            SKIP_NOTARIZATION=true
            shift
            ;;
        --notary-profile)
            NOTARY_PROFILE="${2:-}"
            shift 2
            ;;
        --team-id)
            TEAM_ID="${2:-}"
            shift 2
            ;;
        --output-dir)
            OUTPUT_DIR="${2:-}"
            shift 2
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "ERROR: Unknown option: $1"
            echo ""
            usage
            exit 64
            ;;
    esac
done

apply_release_channel_defaults
require_direct_configuration
require_value "TEAM_ID" "$TEAM_ID"
require_safe_file_component "Release name" "$RELEASE_NAME"
if [[ ! "$TEAM_ID" =~ "^[A-Z0-9]{10}$" ]]; then
    echo "ERROR: TEAM_ID must be a 10-character Apple Developer Team ID."
    exit 1
fi
require_command /usr/bin/awk
require_command /usr/bin/codesign
require_command /usr/bin/ditto
require_command /usr/bin/file
require_command /usr/bin/find
require_command /usr/bin/plutil
require_command /usr/bin/shasum
require_command /usr/bin/mktemp
require_command /usr/bin/xattr
require_command /usr/bin/xcodebuild
require_command /usr/bin/xcrun
require_command /usr/libexec/PlistBuddy
require_command /usr/sbin/spctl

if [[ "$SKIP_NOTARIZATION" == false ]]; then
    if [[ -z "$NOTARY_PROFILE" ]]; then
        echo "ERROR: Notarization needs a notarytool Keychain profile."
        echo "Pass --notary-profile or set SEEDBOX_NOTARY_PROFILE."
        echo "Use --skip-notarization for a Developer ID export check without Apple notarization."
        exit 1
    fi
    if [[ "$NOTARY_PROFILE" == *$'\n'* || "$NOTARY_PROFILE" == *$'\r'* ]]; then
        echo "ERROR: Notary profile name must be a single line."
        exit 1
    fi
fi

create_release_workspace
trap cleanup_release_workspace EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

if [[ -n "$ARCHIVE_PATH" ]]; then
    REUSE_ARCHIVE=true
    if [[ -L "$ARCHIVE_PATH" ]]; then
        echo "ERROR: Refusing to reuse a symbolic-link archive path."
        exit 1
    fi
else
    ARCHIVE_PATH="$WORK_DIR/$APP_BUNDLE_NAME.xcarchive"
fi

EXPORT_OPTIONS_PATH="$WORK_DIR/ExportOptions.plist"
EXPORT_PATH="$WORK_DIR/export"
NOTARY_ZIP_PATH="$WORK_DIR/$RELEASE_NAME-notary.zip"
GATEKEEPER_CHECK_PATH="$WORK_DIR/gatekeeper-check"
APP_ENTITLEMENTS_PATH="$WORK_DIR/$RELEASE_NAME.entitlements"
SIGNATURE_PATH="$WORK_DIR/$RELEASE_NAME-signature.txt"

echo "Seed Box ZIP release"
echo "Root:        $ROOT_DIR"
echo "Channel:     $RELEASE_CHANNEL"
echo "Scheme:      $SCHEME"
echo "Config:      $CONFIGURATION"
echo "Team ID:     $TEAM_ID"
echo "Archive:     $ARCHIVE_PATH"
echo "Work dir:    $WORK_DIR"
echo "Output:      $OUTPUT_DIR"

/bin/mkdir -p "$WORK_DIR" "$OUTPUT_DIR"
write_export_options "$EXPORT_OPTIONS_PATH"

if [[ "$REUSE_ARCHIVE" == true ]]; then
    if [[ ! -d "$ARCHIVE_PATH" ]]; then
        echo "ERROR: Archive path does not exist: $ARCHIVE_PATH"
        exit 1
    fi
    
    echo ""
    echo "Using existing archive:"
    echo "$ARCHIVE_PATH"
else
    /bin/rm -rf "$ARCHIVE_PATH"
    archive_app
fi

export_archive "$EXPORT_OPTIONS_PATH" "$EXPORT_PATH"

APP_PATH="$(find_exported_app "$EXPORT_PATH")"
/usr/bin/xattr -cr "$APP_PATH"

VERSION="$(/usr/bin/plutil -extract CFBundleShortVersionString raw -o - "$APP_PATH/Contents/Info.plist")"
BUILD="$(/usr/bin/plutil -extract CFBundleVersion raw -o - "$APP_PATH/Contents/Info.plist")"
BUNDLE_IDENTIFIER="$(/usr/bin/plutil -extract CFBundleIdentifier raw -o - "$APP_PATH/Contents/Info.plist")"
require_safe_file_component "App version" "$VERSION"
require_safe_file_component "App build" "$BUILD"
ZIP_PATH="$OUTPUT_DIR/$RELEASE_NAME-$VERSION.zip"
MANIFEST_PATH="$OUTPUT_DIR/$RELEASE_NAME-$VERSION-manifest.json"
STAGED_SYMBOLS_ZIP_PATH="$WORK_DIR/debug-symbols.zip"
SYMBOLS_ZIP_PATH="$OUTPUT_DIR/$RELEASE_NAME-$VERSION-$BUILD-symbols.zip"
require_unused_symbols_path "$SYMBOLS_ZIP_PATH"

# Architecture first, so a missing one is named before its signature is read.
verify_app_architecture "$APP_PATH"
verify_signed_app "$APP_PATH" "$BUNDLE_IDENTIFIER" "$APP_ENTITLEMENTS_PATH" "$SIGNATURE_PATH"
verify_update_mechanism "$APP_PATH"
stage_debug_symbols "$APP_PATH" "$STAGED_SYMBOLS_ZIP_PATH"

/bin/rm -f "$ZIP_PATH" "$MANIFEST_PATH" "$NOTARY_ZIP_PATH"

echo ""
echo "Creating notarization ZIP..."
/usr/bin/ditto -c -k --keepParent "$APP_PATH" "$NOTARY_ZIP_PATH"

if [[ "$SKIP_NOTARIZATION" == true ]]; then
    /bin/cp "$NOTARY_ZIP_PATH" "$ZIP_PATH"
    save_debug_symbols "$STAGED_SYMBOLS_ZIP_PATH" "$SYMBOLS_ZIP_PATH"
    write_release_manifest "$MANIFEST_PATH" "$VERSION" "$BUILD" "$BUNDLE_IDENTIFIER" "$ZIP_PATH" false
    echo ""
    echo "Skipped notarization."
    echo "ZIP: $ZIP_PATH"
    echo "Manifest: $MANIFEST_PATH"
    echo "Debug symbols: $SYMBOLS_ZIP_PATH"
    exit 0
fi

echo ""
echo "Submitting ZIP for notarization..."
/usr/bin/xcrun notarytool submit "$NOTARY_ZIP_PATH" \
    --wait \
    --keychain-profile "$NOTARY_PROFILE"

echo ""
echo "Stapling notarization ticket to app..."
/usr/bin/xcrun stapler staple "$APP_PATH"
/usr/bin/xcrun stapler validate "$APP_PATH"

echo ""
echo "Assessing notarized app with Gatekeeper..."
/usr/sbin/spctl --assess --type execute --verbose=4 "$APP_PATH"

echo ""
echo "Creating final ZIP..."
/usr/bin/ditto -c -k --keepParent "$APP_PATH" "$ZIP_PATH"

run_gatekeeper_zip_check "$ZIP_PATH" "$GATEKEEPER_CHECK_PATH"
save_debug_symbols "$STAGED_SYMBOLS_ZIP_PATH" "$SYMBOLS_ZIP_PATH"
write_release_manifest "$MANIFEST_PATH" "$VERSION" "$BUILD" "$BUNDLE_IDENTIFIER" "$ZIP_PATH" true

echo ""
echo "Release ZIP is ready:"
echo "$ZIP_PATH"
echo "Release manifest:"
echo "$MANIFEST_PATH"
echo "Debug symbols, to keep and not publish:"
echo "$SYMBOLS_ZIP_PATH"
