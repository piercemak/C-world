# Perch regional study data

The catalog, atlas, globe, checksum manifest and UI artwork ship with the apps. Preserve catalog IDs for saved progress.

## Media storage

The originals for this release are in `~/CworldMedia/Perch/v1/{photos,clips}`. The hosted collection lives at `s3://all-shows/perch/v1/` in us-east-2. Keep the binary folders outside the repository because Xcode and Vite both copy the public Perch directory.

The browser and Mac builds request URLs from the hosted CWorld signed-url endpoint, including during local development. This endpoint issues links without requiring an account. Keep private material out of the collection. No AWS credentials belong in the clients. The browser reuses photo links for 15 minutes and relies on HTTP caching. Mac builds check SHA-256 against `frontend/public/perch/media-v1.json`, then store verified bytes in the app cache. At 250 MB the cache trims to 225 MB. Cached files can be reclaimed by the OS.

For new media, use unique filenames, preserve existing keys for older releases and use conditional uploads with If-None-Match * to prevent replacement. Set image/webp or audio/mp4 and private, max-age=604800, immutable. Check the uploaded bytes through CloudFront before adding each relative path and lowercase SHA-256 digest to the manifest. Update the catalog or atlas and rebuild clients for catalog changes. Keep the source credits and license metadata.

## Regions

The picker and globe share ISO country and subdivision IDs. The current atlas has four seasonal lists for Canada, the United States, Mexico, Guatemala, Belize, Panama, all 50 US states and Washington, DC. Each place number identifies an iNaturalist source. The camera uses representative coordinates. Picking uses boundaries in globe.json, ordered with states after countries so the smaller area wins. Very small areas may be easier to select with the picker.

Boundaries use simplified outer rings from [Natural Earth](https://www.naturalearthdata.com/about/terms-of-use/) 10m admin 1 US states and DC, 10m admin 0 study countries and 110m admin 0 elsewhere. They are public domain. Geographic coverage reflects available teaching material. The seasonal layer counts species in the current filtered list that did not clear the listing criteria in the preceding period. A threshold crossing does not establish migration. Use localized season labels before adding the Southern Hemisphere.

Each period key is the first month of a three-month window. December includes January and February. The ranked lists use aggregate research-grade bird observations across available years from the iNaturalist API. No observer locations are stored. For each place and window, query /v1/observations/species_counts with place_id, taxon_id=3, quality_grade=research, locale=en, per_page=500 and comma-separated month numbers. Match common names to the local catalog, combining split labels such as the scrub-jays into their historical deck entry. Retain matches with at least ten observations and sort by count. These lists reflect reporting effort and catalog coverage. They do not measure probability of sighting. Habitat tags are broad hand-assigned study categories. Filter by habitat and available media before sampling the complete regional deck.

## Lessons and photos

The original 800 species include established, introduced and occasional North American records. Some species are rare locally. Originally five photos per original species support the browser quiz and both Mac editions. Original NABirds IDs remain unchanged. The 1,980 additional North American images come from research-grade observations on iNaturalist and were converted to WebP. Each new photo includes its original source, attribution and media license. Preserve those fields with exports. The applicable licenses are [CC0](https://creativecommons.org/publicdomain/zero/1.0/), [CC BY](https://creativecommons.org/licenses/by/4.0/) and [CC BY-SA](https://creativecommons.org/licenses/by-sa/4.0/). Converted media retain their individual licenses.

The European expansion adds 331 species with three reviewed photos each, bringing the shared catalog to 1,131 species and 4,993 photos. Both apps show up to the requested photo count without repeating a photo. The 993 new WebP photos carry individual iNaturalist credits and licenses.

Seasonal lists for 16 European countries use [iNaturalist observations](https://api.inaturalist.org/v1/docs/). They reflect reporting activity and can include introduced species and rare visitors. They are study suggestions, not range maps. Continental lists combine country ranks for each season. Practice uses every matching species after filtering by season, habitat and available recordings. The regional picker weights new birds, previous mistakes, due reviews, repeated confusions and mastered birds at 35/25/20/15/5. Empty categories drop out. New birds are sampled in observation order with a diminishing preference for common species.

The Mac daily lesson samples the selected groups when at least two distinct birds are available, otherwise it uses the full deck. Every third question uses a sound if two or more birds have recordings. Missed and unsure answers enter the existing skill-specific review schedule. Only photos with explicit plumage labels qualify for plumage challenges. The combined home goal counts both skills.

## Audio

Each recordings entry lists the original recording title or sound ID, contributor, source URL, license and terms URL. Clips were shortened to at most 20 seconds, level adjusted and converted to mono AAC. Wikimedia Commons clips by Jonathon Jongsma remain licensed under CC BY-SA 3.0 (https://creativecommons.org/licenses/by-sa/3.0/). The iNaturalist clips have individual licenses as described above. The recordings dictionary contains the primary tracks. The alternates dictionary adds other recordings, with the file field specifying the filename without its extension. Song and call tags are hints from observation descriptions. They have not been independently classified. Keep attribution with the files. Each key must map to a recording in the media manifest. Check the species and sound license independently of the observation license when adding more.

Run sh ios/tests/test-perch.sh after updates.

## Woodland visits

Local preview footage from [Red Squirrel Studios](https://www.youtube.com/watch?v=91AcVUR0O8I). Confirm permission before redistribution. The shared list in frontend/public/perch/visits.json names each visit. Use matching silent 25 fps clips in frontend/public/perch-scenes (1080p H.264) and ios/CWorldIOS/Resources/Perch4K (2160p HEVC, hvc1). iOS and Catalyst bundle only Perch4K. For downloaded habitats both use the mac tier, falling back to mobile when the manifest lacks a full 4K set. All sets include clearing.mp4, an empty scene played once or twice between visits. Match the first and last frames of every scene to the clearing. The original woodland photo remains available for reduced motion or playback failure.

## BirdBrain developer photo review

In the local Vite development server or Xcode Debug build, open a full-size
photo and use its flag menu. Review flags in BirdBrain Settings. They stay
local to that browser or Mac installation, across study profiles, independently
of learning records. Export JSON before clearing app storage. Each row records
the exact filename, species ID and reason. Flags do not remove a live photo.

To check a proposed replacement, run this command from frontend, substituting
the flagged filename and the direct source page for the new photo.

```sh
node scripts/check-birdbrain-photo.mjs ~/Downloads/birdbrain-flags.json OLD.webp NEW.webp https://www.inaturalist.org/photos/NEW_ID
```

The checker needs a complete local copy in ~/CworldMedia/Perch/v1/photos
(or BIRDBRAIN_PHOTOS). It checks the target, source identity, bytes and a
perceptual signature against the catalog. A changed crop can escape the
signature check. Use an original large enough for a 1000 × 600 WebP in either
orientation. Never upscale a small image to meet that threshold.

Review candidates at thumbnail and quiz sizes. Confirm the species, check that
the eye and useful field marks are sharp and visible, avoid obstructed or tiny
subjects, and prefer distinct angles, ages and plumages. Verify the license,
photographer and original link. Preserve useful variant labels and check
photo-specific annotations in PerchLearning.swift and its tests. Follow the
immutable upload and manifest steps above, then run the browser and Mac
tests. Remove a flag after confirming the replacement. The checker never
uploads a file or edits the catalog.

## BirdBrain atlas and collection

Keep the following entries when refreshing frontend/public/perch/atlas.json.

- continents maps each continent to its available country IDs. An empty list marks a future area. Each country has a region whose ID matches its country code. Subregions share the parent country code. Camera shortcuts support North America and Europe. Both use Northern Hemisphere seasons. Add local season labels before expanding south of the equator.
- taxonomy uses catalog bird IDs. Scientific names come from local iNaturalist species counts. Family names use taxon ancestry and supplemental genus mappings. Entries marked related refer to older, split or merged catalog concepts. Check those individually before updating IDs or attaching photos.
- Study coverage includes any area listing that ID in any season. A missing observation does not establish absence. Regional practice still uses the filtered top 40.
- Favorites belong to local profiles. Browser ranks use correct counts and accuracy, while Catalyst maps the existing spaced review levels to collection ranks. Progress is not synchronized between clients.

Run node --test scripts/perch.test.mjs from frontend and sh ios/tests/test-perch.sh from the repository root after editing the atlas.

## Media audit

From frontend, run `node scripts/audit-birdbrain.mjs > audit.json` with ffmpeg available.
Set BIRDBRAIN_MEDIA to override the local v1 directory. To compare the remote inventory, add
`--inventory /path/to/inventory.json` using the output of
`aws s3api list-objects-v2 --bucket all-shows --prefix perch/v1/ --region us-east-2 --query 'Contents[].[Key,Size,ETag]' --output json`.
Local checks use SHA-256. Remote ETags are an additional comparison for single-part MD5 objects only.
Review flags are heuristics. Inspect the subject, scale and diagnostic markings before excluding a photo.
After review, 17 photos were set aside in birdbrain-photo-review.json with original credits, hashes
and zero-based indices. Keep their local and hosted files for older clients. Each active entry retains
at least three photos. To preflight a replacement, use that JSON in place of the exported flag queue.

iNaturalist sounds 2259901 and 2259576 contain identical source bytes under different species.
Neither is used for identification. Brown Creeper now uses sound 2260612. Preserve old S3 keys.

## South America

The 12 sovereign countries use the same four three-month windows, shown by month to avoid assigning northern seasons across the equator. Each window uses the first 500 iNaturalist research-grade species counts with at least ten reports, matched by scientific name. The continent deck combines all matching IDs. Reporting varies widely by country. These are study lists, not range maps. MediaScraper keeps prospective species separate until three photos pass human review.


## Birdsong roadmap

Phase 2 (Song Fingerprints) uses a 512-sample Hann window and displays frequencies up to 8 kHz.
The plot includes all sounds in the clip, including background calls. Zoom follows playback and
the answer screen adds a reference photo. Keep photos hidden during listening questions.

Deferred for a later pass, retaining the original numbering

- Phase 1 — Listening Orb
- Phase 3 — Echo Comparison
- Phase 4 — Sound scrubbing and slow-motion refinements
- Phase 5 — Listening Flight Path
- Phase 6 — Sound Collection
- Phase 7 — Sound Memory
- Phase 8 — Dawn Chorus
