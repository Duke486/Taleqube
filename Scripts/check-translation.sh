#!/bin/zsh
set -euo pipefail
cd "${0:A:h}/.."
TRANSLATION_TMP="$(mktemp -d)"
trap 'rm -rf "$TRANSLATION_TMP"' EXIT
swiftc -swift-version 5 -module-cache-path "$TRANSLATION_TMP/modules" \
  Taleqube/Core/Models.swift Taleqube/Core/AniListAPI.swift Taleqube/Core/Tracking.swift Taleqube/Core/CloudJournal.swift Taleqube/Core/CloudProjection.swift Taleqube/Core/LibraryDatabase.swift Taleqube/Core/LibraryArchive.swift \
  Taleqube/Core/Intelligence.swift Taleqube/Core/MediaLanguage.swift Taleqube/Core/TranslationEngine.swift Taleqube/Core/Artwork.swift Taleqube/Core/Diagnostics.swift Taleqube/Core/LibraryIdentity.swift Taleqube/Core/ContentMapping.swift Taleqube/Core/SeasonMatching.swift Taleqube/Core/MatchingMetadata.swift \
  Tests/TranslationEngineChecks.swift -o "$TRANSLATION_TMP/checks"
"$TRANSLATION_TMP/checks" "$@"
