# Perch regional study data

The catalog, atlas, globe, checksum manifest and UI artwork ship with the apps. Preserve catalog IDs for saved progress.

## Media storage

The originals for this release are in `~/CworldMedia/Perch/v1/{photos,clips}`. The hosted collection lives at `s3://all-shows/perch/v1/` in us-east-2. Keep the binary folders outside the repository because Xcode and Vite both copy the public Perch directory.

The browser and Mac builds request URLs from the hosted CWorld signed-url endpoint, including during local development. This endpoint issues links without requiring an account. Keep private material out of the collection. No AWS credentials belong in the clients. The browser reuses photo links for 15 minutes and relies on HTTP caching. Mac builds check SHA-256 against `frontend/public/perch/media-v1.json`, then store verified bytes in the app cache. At 250 MB the cache trims to 225 MB. Cached files can be reclaimed by the OS.

For new media, use unique filenames, preserve existing keys for older releases and use conditional uploads with If-None-Match * to prevent replacement. Set image/webp or audio/mp4 and private, max-age=604800, immutable. Check the uploaded bytes through CloudFront before adding each relative path and lowercase SHA-256 digest to the manifest. Update the catalog or atlas and rebuild clients for catalog changes. Keep the source credits and license metadata.

## Regions

The picker and globe share ISO country and subdivision IDs. The current atlas has four seasonal lists for Canada, the United States, Mexico, Guatemala, Belize, Panama, all 50 US states and Washington, DC. Each place number identifies an iNaturalist source. The camera uses representative coordinates. Picking uses boundaries in globe.json, ordered with states after countries so the smaller area wins. Very small areas may be easier to select with the picker.

Boundaries use simplified outer rings from [Natural Earth](https://www.naturalearthdata.com/about/terms-of-use/) 10m admin 1 US states and DC, 10m admin 0 study countries and 110m admin 0 elsewhere. They are public domain. Geographic coverage reflects available teaching material. The seasonal layer counts species in the current filtered list that did not clear the listing criteria in the preceding period. A threshold crossing does not establish migration. Use localized season labels before adding the Southern Hemisphere.

Each period key is the first month of a three-month window. December includes January and February. The ranked lists use aggregate research-grade bird observations across available years from the iNaturalist API. No observer locations are stored. For each place and window, query /v1/observations/species_counts with place_id, taxon_id=3, quality_grade=research, locale=en, per_page=500 and comma-separated month numbers. Match common names to the local catalog, combining split labels such as the scrub-jays into their historical deck entry. Retain matches with at least ten observations and sort by count. These lists reflect reporting effort and catalog coverage. They do not measure probability of sighting. Habitat tags are broad hand-assigned study categories. Filter by habitat and available media before limiting a regional deck to 40 entries.

## Lessons and photos

The 800 species include established, introduced and occasional North American records. Some species are rare locally. Five photos per species support the browser quiz and both Mac editions. Original NABirds IDs remain unchanged. The additional 1,980 images come from research-grade observations on iNaturalist and were converted to WebP. Each new photo includes its original source, attribution and media license. Preserve those fields with exports. The applicable licenses are [CC0](https://creativecommons.org/publicdomain/zero/1.0/), [CC BY](https://creativecommons.org/licenses/by/4.0/) and [CC BY-SA](https://creativecommons.org/licenses/by-sa/4.0/). Converted media retain their individual licenses.

The Mac daily lesson samples the selected groups when at least two distinct birds are available, otherwise it uses the full deck. Every third question uses a sound if two or more birds have recordings. Missed and unsure answers enter the existing skill-specific review schedule. Only photos with explicit plumage labels qualify for plumage challenges. The combined home goal counts both skills.

## Audio

Each recordings entry lists the original recording title or sound ID, contributor, source URL, license and terms URL. Clips were shortened to at most 20 seconds, level adjusted and converted to mono AAC. Wikimedia Commons clips by Jonathon Jongsma remain licensed under CC BY-SA 3.0 (https://creativecommons.org/licenses/by-sa/3.0/). The iNaturalist clips have individual licenses as described above. The recordings dictionary contains 219 primary tracks. The alternates dictionary adds 121 more, with the file field specifying the filename without its extension. Song and call tags are hints from observation descriptions. They have not been independently classified. Keep attribution with the files. Each key must map to an actual bundled recording. Check the species and sound license independently of the observation license when adding more.

Run sh ios/tests/test-perch.sh after updates.

## Woodland visits

Local preview footage from [Red Squirrel Studios](https://www.youtube.com/watch?v=91AcVUR0O8I). Confirm permission before redistribution. The shared list in frontend/public/perch/visits.json names each visit. Use matching silent 25 fps clips in frontend/public/perch-scenes (1080p H.264) and ios/CWorldIOS/Resources/Perch4K (2160p HEVC, hvc1). Both sets include clearing.mp4, an empty scene played once or twice between visits. Match the first and last frames of every scene to the clearing. The original woodland photo remains available for reduced motion or playback failure.
