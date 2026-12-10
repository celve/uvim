#!/bin/bash
# Notarizes a built app and stages its Sparkle update in DIR; `publish` also releases it on GitHub.
# Notarizes with the keychain profile $NOTARY_PROFILE names, made by `notarytool store-credentials`, or where
# no keychain holds one, with the API key file $NOTARY_KEY or the Apple ID $NOTARY_APPLE_ID.
# Signs the update with the login keychain's Sparkle key, or the key file in $SPARKLE_KEY_FILE.
# With TAP, a GitHub repository, it stages the release's Homebrew cask too, and `publish` writes it there,
# with $TAP_TOKEN when that is set.
# CHANNEL=beta takes a beta build: published as a prerelease, offered in the latest release's feed to beta
# installs alone, and given no cask, once the cask reading that feed, if any, has a livecheck that skips it.
# Usage: sparkle-release.sh dist|publish APP SPARKLE_BIN DIR [TAP]
set -euo pipefail

mode=$1 app=$2 bin=$3 dir=$4 tap=${5:-} channel=${CHANNEL:-stable}
name=$(basename "$app" .app)
die() { echo "error: $*" >&2; exit 1; }
info() { /usr/libexec/PlistBuddy -c "Print :$1" "$app/Contents/Info.plist"; }

[ "$mode" = dist ] || [ "$mode" = publish ] || die "unknown mode: $mode"
case $channel in
    stable) sparkle_channel= ;;
    # The channel Prefs.updateChannels lets an install that opted in take.
    beta) sparkle_channel=beta tap= ;;
    *) die "unknown channel: $channel" ;;
esac
command -v gh >/dev/null || die "needs the GitHub CLI: brew install gh"
[ -x "$bin/generate_appcast" ] || die "no $bin/generate_appcast: make release resolves Sparkle"
if [ -n "${NOTARY_KEY:-}" ]; then
    [ -f "$NOTARY_KEY" ] && [ -n "${NOTARY_KEY_ID:-}" ] ||
        die "NOTARY_KEY needs NOTARY_KEY_ID and the .p8 file it names"
    notary=(--key "$NOTARY_KEY" --key-id "$NOTARY_KEY_ID")
    # An individual key has no issuer.
    [ -z "${NOTARY_ISSUER:-}" ] || notary+=(--issuer "$NOTARY_ISSUER")
elif [ -n "${NOTARY_APPLE_ID:-}" ]; then
    [ -n "${NOTARY_PASSWORD:-}" ] && [ -n "${NOTARY_TEAM_ID:-}" ] ||
        die "NOTARY_APPLE_ID needs NOTARY_PASSWORD, an app-specific password, and NOTARY_TEAM_ID"
    notary=(--apple-id "$NOTARY_APPLE_ID" --password "$NOTARY_PASSWORD" --team-id "$NOTARY_TEAM_ID")
elif [ -n "${NOTARY_PROFILE:-}" ]; then
    notary=(--keychain-profile "$NOTARY_PROFILE")
else
    die "no notary credentials: set NOTARY_PROFILE, NOTARY_KEY or NOTARY_APPLE_ID (README, Publishing an update)"
fi

version=$(info CFBundleShortVersionString)
build=$(info CFBundleVersion)
case $channel/$version in
    beta/*-beta.*) ;;
    beta/*) die "$app is $version, not a beta: build it with make release CHANNEL=beta" ;;
    stable/*-*) die "$app is $version, a beta: publish it with CHANNEL=beta" ;;
esac
feed=$(info SUFeedURL)
[ -n "$(info SUPublicEDKey)" ] ||
    die "no SUPublicEDKey: set SPARKLE_PUBLIC_KEY in project.yml (README, Publishing an update)"
repo=${feed#https://github.com/}
repo=${repo%/releases/latest/download/appcast.xml}
[ "https://github.com/$repo/releases/latest/download/appcast.xml" = "$feed" ] ||
    die "SUFeedURL is not a GitHub latest-release asset: '$feed'"
tag=v$version
sha=$(git rev-parse HEAD)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
swiftc -o "$work/appcast" "$(dirname "$0")"/appcast/*.swift || die "could not build scripts/appcast"

# The HTTP status GitHub answers a GET with; empty when it could not be asked.
http_status() { { gh api --include "$1" 2>/dev/null || true; } | sed -n '1s|^HTTP/[0-9.]* \([0-9]*\).*|\1|p'; }

# A workflow's own token reaches no repository but its own, so the tap's calls carry $TAP_TOKEN when set.
tap_api() { if [ -n "${TAP_TOKEN:-}" ]; then GH_TOKEN=$TAP_TOKEN gh api "$@"; else gh api "$@"; fi; }

# Every install reads the feed on the latest release, which a prerelease never is; empty before the first release.
latest= live=$work/feed/appcast.xml
read_feed() {
    case $(http_status "repos/$repo/releases/latest") in
        404) return ;;
        200) ;;
        *) die "could not read $repo's latest release" ;;
    esac
    latest=$(gh api "repos/$repo/releases/latest" --jq .tag_name) || die "could not read $repo's latest release"
    gh release download "$latest" --repo "$repo" --pattern appcast.xml --dir "$work/feed" ||
        die "could not download $latest's appcast.xml"
}

# Outnumber the build each install the update is for takes now, and keep the latest release's signing identity.
check_latest() {
    local previous key requirement released live_app=$work/latest
    mkdir "$live_app"
    previous=$("$work/appcast" floor "$live" ${sparkle_channel:+"$sparkle_channel"}) || die "could not read $latest's appcast.xml"
    [ -n "$previous" ] || die "$latest's appcast.xml offers no update"
    [ "$build" -gt "$previous" ] ||
        die "build $build does not exceed $previous, which $latest's feed offers $channel installs: they would ignore it"
    # Found by kind, not by name: the release before a rename carries the old one.
    gh release download "$latest" --repo "$repo" --pattern '*.zip' --dir "$live_app" ||
        die "could not download $latest's zip"
    set -- "$live_app"/*.zip
    [ $# = 1 ] && [ -f "$1" ] || die "$latest does not hold exactly one zip"
    ditto -x -k "$1" "$live_app/app"
    set -- "$live_app"/app/*.app
    [ $# = 1 ] && [ -d "$1" ] || die "$latest's zip does not hold exactly one app"
    released=$1
    # Installs check an update against the EdDSA key they shipped with, so the key is held fixed.
    key=$(/usr/libexec/PlistBuddy -c "Print :SUPublicEDKey" "$released/Contents/Info.plist") ||
        die "could not read the SUPublicEDKey of $latest's app"
    [ "$(info SUPublicEDKey)" = "$key" ] ||
        die "$app's SUPublicEDKey is not the one $latest shipped, which installs check updates against" \
            "(generate_keys -f imports the original private key)"
    requirement=$(codesign -d -r- "$released" 2>&1 | sed -n 's/^\(# \)\{0,1\}designated => //p')
    [ -n "$requirement" ] || die "could not read the designated requirement of $latest's app"
    # TCC holds each install's grants against that requirement, so an app failing it starts over.
    [ -n "${SPARKLE_NEW_IDENTITY:-}" ] || codesign --verify --test-requirement="=$requirement" "$app" ||
        die "$app does not satisfy $latest's designated requirement: every install would lose its grants" \
            "(SPARKLE_NEW_IDENTITY=1 publishes anyway)"
}

# Homebrew's livecheck reads the feed through the cask in the feed owner's tap, whatever TAP names, and takes the
# newest item unless the cask skips channels: a stable release with scripts/cask.rb's livecheck must write it first.
check_feed_cask() {
    local path=repos/${repo%%/*}/homebrew-tap/contents/Casks/$name.rb status
    if [ -n "${TAP_TOKEN:-}" ]; then status=$(GH_TOKEN=$TAP_TOKEN http_status "$path"); else status=$(http_status "$path"); fi
    case $status in
        404) return ;;
        200) ;;
        *) die "could not read ${repo%%/*}/homebrew-tap's cask, whose livecheck reads this feed" ;;
    esac
    tap_api -H "Accept: application/vnd.github.raw" "$path" | grep -qF 'item.channel.nil?' ||
        die "${repo%%/*}/homebrew-tap's cask would report the beta as the newest release: publish a stable release" \
            "first, which writes scripts/cask.rb's livecheck there"
}

# Trusts the service's own Accepted in notarytool's answer, never its exit status alone.
notarize() {
    local answer id status exited=0
    echo "Notarizing $(basename "$1"): waiting for the notary service's answer."
    answer=$(xcrun notarytool submit "$1" "${notary[@]}" --wait --output-format json) ||
        exited=$?
    id=$(plutil -extract id raw -o - - <<<"$answer" 2>/dev/null) || id=
    status=$(plutil -extract status raw -o - - <<<"$answer" 2>/dev/null) || status=
    [ "$exited" = 0 ] && [ "$status" = Accepted ] && return
    [ -z "$id" ] || xcrun notarytool log "$id" "${notary[@]}" >&2 || true
    die "the notary service did not accept $(basename "$1"): ${status:-no status}, notarytool exited $exited"
}

# Sparkle strips quarantine from an update it installs, so Gatekeeper never sees one: this stands in.
require_notarized() {
    local assessment
    xcrun stapler validate "$1" || die "the zipped app carries no notarization ticket"
    assessment=$(spctl --assess --type execute -vv "$1" 2>&1) &&
        [[ $assessment = *'source=Notarized Developer ID'* ]] ||
        die "Gatekeeper does not take the zipped app as a notarized Developer ID app: $assessment"
}

# Homebrew checks the download against the cask's checksum, so the cask is filled in from the staged zip.
stage_cask() {
    local cask sum
    sum=$(shasum -a 256 "$zip" | cut -d' ' -f1)
    cask=$(<"$(dirname "$0")/cask.rb")
    cask=${cask//@VERSION@/$version}
    cask=${cask//@SHA256@/$sum}
    printf '%s\n' "$cask" >"$dir/$name.rb"
    grep -qF "version \"$version\"" "$dir/$name.rb" && grep -qF "sha256 \"$sum\"" "$dir/$name.rb" ||
        die "scripts/cask.rb has no @VERSION@ or no @SHA256@ to fill in"
}

# GitHub replaces a file only when told which blob it replaces, and creates one when told none.
write_cask() {
    local path=repos/$tap/contents/Casks/$name.rb blob
    blob=$(tap_api "$path" --jq .sha 2>/dev/null) || blob=
    tap_api --method PUT "$path" -f message="$name $version" -f content="$(base64 <"$dir/$name.rb")" \
        ${blob:+-f sha="$blob"} >/dev/null
}

# Apple's marks on a Developer ID Application certificate and on the authority that issues it.
developer_id='anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] exists'
developer_id+=' and certificate leaf[field.1.2.840.113635.100.6.1.13] exists'
codesign --verify --deep --strict --test-requirement="=$developer_id" "$app" ||
    die "$app is not signed with a Developer ID Application certificate: the notary service takes no other"

read_feed
[ -n "$latest" ] || [ "$channel" = stable ] ||
    die "a beta is offered in the latest release's feed, and $repo has no release yet: publish a stable one first"

if [ "$mode" = publish ]; then
    [ -z "$(git status --porcelain)" ] || die "uncommitted changes: a release must build from its tag"
    main=$(gh repo view "$repo" --json defaultBranchRef --jq .defaultBranchRef.name)
    case $(gh api "repos/$repo/compare/$main...$sha" --jq .status) in
        behind | identical) ;;
        *) die "$sha is not on $repo's $main, the only branch whose build numbers keep growing" ;;
    esac
    case $(http_status "repos/$repo/git/ref/tags/$tag") in
        404) ;;
        200) die "$tag exists: bump MARKETING_VERSION in project.yml" ;;
        *) die "could not ask GitHub whether $tag exists" ;;
    esac
    if [ -n "$latest" ]; then check_latest; else echo "No release yet: $tag will be the first."; fi
    [ "$channel" = stable ] || check_feed_cask
    # Asked before the release exists: afterwards a cask that cannot be written leaves the tap a version behind.
    [ -z "$tap" ] || [ "$(tap_api "repos/$tap" --jq .permissions.push 2>/dev/null)" = true ] ||
        die "cannot push to $tap, the Homebrew tap this release's cask goes to (README, Publishing an update)"
fi

rm -rf "$dir"
mkdir -p "$dir"
zip=$dir/$name-$version.zip
notes=$dir/$name-$version.md
# What this version has to tell its users goes above GitHub's list of pull requests.
lead=$(dirname "$0")/../docs/release-notes/$version.md
[ ! -f "$lead" ] || { cat "$lead"; echo; } >"$notes"
# A stable release's notes run from the stable before it, past any betas between.
since=$latest
[ -z "$sparkle_channel" ] || since=
gh api "repos/$repo/releases/generate-notes" -f tag_name="$tag" -f target_commitish="$sha" \
    ${since:+-f previous_tag_name="$since"} --jq .body >>"$notes" || die "GitHub wrote no release notes for $sha: is it pushed?"

# The service takes an archive but only the app can carry its ticket, so the app is zipped twice.
ditto -c -k --sequesterRsrc --keepParent "$app" "$work/$name-$version.zip"
notarize "$work/$name-$version.zip"
xcrun stapler staple "$app" || die "could not staple the notarization ticket to $app"
ditto -c -k --sequesterRsrc --keepParent "$app" "$work/stapled.zip"
ditto -x -k "$work/stapled.zip" "$work/shipped"
require_notarized "$work/shipped/$name.app"
mv "$work/stapled.zip" "$zip"

appcast=(--download-url-prefix "https://github.com/$repo/releases/download/$tag/"
    --embed-release-notes --full-release-notes-url "https://github.com/$repo/releases"
    --link "https://github.com/$repo" ${sparkle_channel:+--channel "$sparkle_channel"} -o "$dir/appcast.xml" "$dir")
[ -z "${SPARKLE_KEY_FILE:-}" ] || appcast=(--ed-key-file "$SPARKLE_KEY_FILE" "${appcast[@]}")
"$bin/generate_appcast" "${appcast[@]}"
# generate_appcast only warns when the key is not SUPublicEDKey's, and leaves the item unsigned.
grep -q 'sparkle:edSignature=' "$dir/appcast.xml" ||
    die "the update is unsigned: this signing key is not the one SUPublicEDKey names"
if [ -n "$latest" ]; then
    "$work/appcast" merge "$dir/appcast.xml" "$live" >"$work/merged.xml" ||
        die "could not add the update to $latest's appcast.xml"
    mv "$work/merged.xml" "$dir/appcast.xml"
fi
[ -z "$tap" ] || stage_cask

if [ "$mode" = dist ]; then
    echo "Staged $name $version ($build) in $dir/ — make publish${sparkle_channel:+ CHANNEL=$channel} releases it as $tag."
    exit 0
fi

if [ "$channel" = beta ]; then
    gh release create "$tag" "$zip" --repo "$repo" --target "$sha" \
        --title "$name $version" --notes-file "$notes" --prerelease --latest=false
    echo "Released $tag: https://github.com/$repo/releases/tag/$tag"
    # --clobber deletes the old asset before uploading, so the feed is missing for that moment.
    gh release upload "$latest" "$dir/appcast.xml" --repo "$repo" --clobber ||
        die "$tag is released, but $latest's feed does not offer it: gh release upload $latest $dir/appcast.xml --clobber"
    echo "Offered it to beta installs in $latest's appcast.xml"
    exit 0
fi

# gh uploads both assets before it publishes, so the feed never names a missing archive.
gh release create "$tag" "$zip" "$dir/appcast.xml" --repo "$repo" --target "$sha" \
    --title "$name $version" --notes-file "$notes" --latest
echo "Released $tag: https://github.com/$repo/releases/tag/$tag"
[ -n "$tap" ] || exit 0
write_cask || die "$tag is released, but its cask did not reach $tap: commit $dir/$name.rb there as Casks/$name.rb"
echo "Wrote its cask to $tap: https://github.com/$tap/blob/HEAD/Casks/$name.rb"
