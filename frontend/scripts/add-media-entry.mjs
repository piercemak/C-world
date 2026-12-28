#!/usr/bin/env node
import fs from "fs";
import { renderRegistry } from "./generate-media-registry.mjs";
import { addRegistryEntry, creatorCredit } from "./media-registry-authoring.mjs";
import path from "path";
import { fileURLToPath } from "url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const ROOT = process.env.CWORLD_AUTHORING_ROOT || path.resolve(__dirname, "..");
const SRC = path.join(ROOT, "src");
const PUBLIC = path.join(ROOT, "public");

const FILES = {
  registry: path.join(SRC, "data/mediaRegistry.json"),
  styles: path.join(SRC, "components/modules/videoLibrary.module.scss"),
  packageJson: path.join(ROOT, "package.json"),
};

const args = parseArgs(process.argv.slice(2));

main().catch((error) => {
  console.error(`\nCould not add media entry: ${error.message}`);
  process.exit(1);
});

async function main() {
  if (args.help || args.h) {
    printHelp();
    return;
  }

  const id = normalizeId(requiredArg("id"));
  const title = requiredArg("title");
  const mediaType = normalizeMediaType(args.type || "movie");
  const assetId = normalizeAssetId(args["asset-id"] || id);
  const currentDate = new Date();
  const metadata = await resolveMetadata({ title, mediaType, year: args.year });
  const suppliedCatalog = process.env.CWORLD_IMPORT_EPISODES;
  const episodeCatalog = suppliedCatalog ? JSON.parse(suppliedCatalog) : mediaType === "show"
    ? await fetchTmdbEpisodeCatalog({
        title,
        year: args.year || metadata.releaseYear,
        tmdbId: args["tmdb-id"],
        requestedSeasons: args.seasons,
        sourceSeason: args["tmdb-season"],
        destinationSeason: args["cworld-season"],
      })
    : null;
  if (episodeCatalog) {
    metadata.seasons = episodeCatalog.seasonCount;
  }
  const entry = buildEntry({ id, title, mediaType, assetId, metadata });
  if (!entry.creator) console.warn(`Missing creator for ${title}. Supply --creator to include a credit.`);
  entry.episodeCatalog = episodeCatalog;
  const edits = [];
  const copies = [];
  const subtitleCopies = [];
  const directories = [
    path.join(PUBLIC, "images", assetId),
    path.join(PUBLIC, "images", assetId, "covers"),
    path.join(PUBLIC, "images", assetId, "placeholders"),
  ];
  if (episodeCatalog && entry.subtitles === "yes") {
    for (const season of Object.keys(episodeCatalog.titlesBySeason)) {
      directories.push(path.join(PUBLIC, "subtitles", assetId, `season${season}`));
    }
  }

  const paths = resolveAssetPaths({ id, title, assetId, entry });
  Object.assign(entry, paths);

  const files = readFiles(FILES);
  const registry = JSON.parse(files.registry);
  const dateAdded = args.dateadded || `${currentDate.getMonth() + 1}-${currentDate.getDate()}-${String(currentDate.getFullYear()).slice(-2)}`;
  const nextRegistry = addRegistryEntry(registry, entry, { dateAdded, newMedia: Boolean(args["new-media"]) });

  queueAssetCopy(copies, args.cover, path.join(PUBLIC, trimPublicPath(entry.cover)));
  queueAssetCopy(copies, args.backdrop, path.join(PUBLIC, trimPublicPath(entry.backdrop)));
  queueAssetCopy(copies, args.keyart, path.join(PUBLIC, trimPublicPath(entry.keyart)));
  queueAssetCopy(copies, args.placeholder, path.join(PUBLIC, trimPublicPath(entry.placeholder)));
  queueAssetCopy(copies, args.card, path.join(PUBLIC, trimPublicPath(entry.card)));
  queueSubtitleCopies(subtitleCopies, directories, entry);

  edits.push({ file: FILES.registry, content: JSON.stringify(nextRegistry, null, 2) + "\n" });
  for (const [relative, content] of renderRegistry(nextRegistry)) edits.push({ file: path.join(ROOT, relative), content });
  edits.push(updateVideoLibraryStyles(files.styles, entry));

  if (args["add-script"] !== false) {
    edits.push(updatePackageJson(files.packageJson));
  }

  const plan = [
    `Add ${entry.title} (${entry.id}) as ${entry.mediaType}`,
    `Use card ${entry.cardId}`,
    `Create ${directories.length} asset folder(s)`,
    `${copies.length} asset file(s) to copy`,
    `${subtitleCopies.length} subtitle file(s) to copy`,
    `${edits.length} source file(s) to update`,
  ];
  if (episodeCatalog) {
    plan.push(
      `TMDB series ${episodeCatalog.tmdbId}: ${episodeCatalog.episodeCount} episode(s) across ${episodeCatalog.seasonCount} season(s)`,
    );
    if (episodeCatalog.sourceSeason) {
      plan.push(`Import only TMDB season ${episodeCatalog.sourceSeason} as CWorld season ${episodeCatalog.destinationSeason} (use this number for HLS, artwork, and subtitles)`);
    }
  }

  if (args["dry-run"]) {
    console.log(plan.join("\n"));
    console.log("\nGenerated library entry:\n");
    console.log(formatLibraryEntry(entry));
    if (episodeCatalog) {
      console.log("\nGenerated episode catalog:\n");
      console.log(JSON.stringify({ [entry.id]: episodeCatalog.titlesBySeason }, null, 2));
      console.log("\nGenerated episode metadata:\n");
      console.log(JSON.stringify({ [entry.id]: episodeCatalog.metadataBySeason }, null, 2));
    }
    if (args["new-media"]) {
      console.log("\nGenerated newMedia entry:\n");
      console.log(formatNewMediaEntry(entry));
    }
    return;
  }

  for (const directory of directories) {
    fs.mkdirSync(directory, { recursive: true });
  }

  for (const copy of copies) {
    fs.mkdirSync(path.dirname(copy.to), { recursive: true });
    fs.copyFileSync(copy.from, copy.to);
  }

  for (const copy of subtitleCopies) {
    fs.mkdirSync(path.dirname(copy.to), { recursive: true });
    fs.copyFileSync(copy.from, copy.to);
  }

  for (const edit of edits) {
    fs.writeFileSync(edit.file, edit.content, "utf8");
  }

  console.log(plan.join("\n"));
  console.log("\nDone. Review the generated entries and add any missing artwork when you are ready.");
}

function parseArgs(argv) {
  const parsed = {};

  for (let i = 0; i < argv.length; i += 1) {
    const arg = argv[i];
    if (!arg.startsWith("--")) continue;

    const [rawKey, inlineValue] = arg.slice(2).split("=");
    const key = rawKey.trim();
    const next = argv[i + 1];

    if (inlineValue !== undefined) {
      parsed[key] = coerceValue(inlineValue);
    } else if (!next || next.startsWith("--")) {
      parsed[key] = true;
    } else {
      parsed[key] = coerceValue(next);
      i += 1;
    }
  }

  return parsed;
}

function coerceValue(value) {
  if (value === "true") return true;
  if (value === "false") return false;
  return value;
}

function requiredArg(name) {
  if (!args[name]) {
    throw new Error(`Missing --${name}. Run with --help for examples.`);
  }
  return String(args[name]).trim();
}

function normalizeId(value) {
  return String(value)
    .trim()
    .toLowerCase()
    .replace(/[^a-z0-9-]+/g, "-")
    .replace(/^-+|-+$/g, "");
}

function normalizeAssetId(value) {
  return String(value)
    .trim()
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, "");
}

function normalizeMediaType(value) {
  const normalized = String(value).toLowerCase();
  if (["movie", "show"].includes(normalized)) return normalized;
  throw new Error("--type must be movie or show.");
}

async function resolveMetadata({ title, mediaType, year }) {
  const omdb = args.fetch === "omdb" || args.omdb;
  const fetched = omdb ? await fetchOmdbMetadata({ title, mediaType, year }) : {};
  const tmdbAgeRating = args["age-rating"]
    ? ""
    : await fetchTmdbAgeRating({
        title,
        mediaType,
        year: args.year || fetched.releaseYear,
        tmdbId: args["tmdb-id"],
      });
  return {
    releaseYear: args.year || fetched.releaseYear || "",
    genre: args.genre || fetched.genre || "",
    duration: args.duration || fetched.duration || "",
    description: args.description || fetched.description || "",
    creator: creatorCredit(args.creator) || creatorCredit(fetched.creator),
    rating: args.rating || fetched.rating || "",
    ageRating: normalizeAgeRating(args["age-rating"] || tmdbAgeRating || fetched.ageRating),
    seasons: Number(args.seasons || fetched.seasons || 1),
  };
}

async function fetchOmdbMetadata({ title, mediaType, year }) {
  const apiKey = process.env.OMDB_API_KEY;
  if (!apiKey) {
    throw new Error("OMDB_API_KEY is required when using --fetch omdb.");
  }

  const params = new URLSearchParams({
    apikey: apiKey,
    t: title,
    type: mediaType === "show" ? "series" : "movie",
  });
  if (year) params.set("y", year);

  const response = await fetch(`https://www.omdbapi.com/?${params.toString()}`);
  const data = await response.json();
  if (data.Response === "False") {
    throw new Error(data.Error || "OMDb did not return metadata.");
  }

  return {
    releaseYear: parseReleaseYear(data.Year),
    genre: firstGenre(data.Genre),
    duration: formatRuntime(data.Runtime),
    description: data.Plot && data.Plot !== "N/A" ? data.Plot : "",
    creator: firstName(data.Director !== "N/A" ? data.Director : data.Writer),
    rating: data.imdbRating && data.imdbRating !== "N/A" ? data.imdbRating : "",
    ageRating: data.Rated && data.Rated !== "N/A" ? data.Rated : "",
    seasons: Number(data.totalSeasons || 1),
  };
}

async function fetchTmdbAgeRating({ title, mediaType, year, tmdbId }) {
  const apiKey = process.env.TMDB_API_KEY;
  const accessToken = process.env.TMDB_READ_ACCESS_TOKEN;
  if (!apiKey && !accessToken) return "";

  try {
    const request = async (pathname, params = {}) => {
      const search = new URLSearchParams(params);
      if (apiKey) search.set("api_key", apiKey);
      const suffix = search.size ? `?${search.toString()}` : "";
      const response = await fetch(`https://api.themoviedb.org/3${pathname}${suffix}`, {
        headers: accessToken ? { Authorization: `Bearer ${accessToken}` } : {},
      });
      if (!response.ok) return null;
      return response.json();
    };

    let mediaId = clampPositiveInt(tmdbId, 0);
    if (!mediaId) {
      const searchPath = mediaType === "show" ? "/search/tv" : "/search/movie";
      const yearKey = mediaType === "show" ? "first_air_date_year" : "primary_release_year";
      const searchData = await request(searchPath, {
        query: title,
        ...(parseReleaseYear(year) ? { [yearKey]: parseReleaseYear(year) } : {}),
      });
      mediaId = selectTmdbMediaId(searchData?.results || [], { title, year, mediaType });
    }
    if (!mediaId) return "";

    if (mediaType === "show") {
      const data = await request(`/tv/${mediaId}/content_ratings`);
      return data?.results?.find((item) => item.iso_3166_1 === "US")?.rating || "";
    }

    const data = await request(`/movie/${mediaId}/release_dates`);
    const usDates = data?.results?.find((item) => item.iso_3166_1 === "US")?.release_dates || [];
    const releaseTypePriority = new Map([3, 4, 5, 6, 2, 1].map((type, index) => [type, index]));
    return usDates
      .filter((item) => String(item.certification || "").trim())
      .sort((a, b) => {
        return (releaseTypePriority.get(a.type) ?? 99) - (releaseTypePriority.get(b.type) ?? 99);
      })[0]?.certification || "";
  } catch {
    return "";
  }
}

async function fetchTmdbEpisodeCatalog({ title, year, tmdbId, requestedSeasons, sourceSeason, destinationSeason }) {
  const seasonOption = (value, label) => {
    if (value === undefined || value === null || value === "") return null;
    if (!/^\d+$/.test(String(value)) || !Number.isSafeInteger(Number(value)) || Number(value) < 1) {
      throw new Error(`${label} must be a positive whole season number.`);
    }
    return Number(value);
  };
  const selectedSeason = seasonOption(sourceSeason, "TMDB source season");
  const targetSeason = seasonOption(destinationSeason, "CWorld season number");
  if (targetSeason && !selectedSeason) throw new Error("Select a TMDB source season before setting a CWorld season number.");
  const apiKey = process.env.TMDB_API_KEY;
  const accessToken = process.env.TMDB_READ_ACCESS_TOKEN;
  if (!apiKey && !accessToken) {
    throw new Error("TMDB_API_KEY or TMDB_READ_ACCESS_TOKEN is required when adding a show.");
  }

  const request = async (pathname, params = {}) => {
    const search = new URLSearchParams({ language: "en-US", ...params });
    if (apiKey) search.set("api_key", apiKey);
    const response = await fetch(`https://api.themoviedb.org/3${pathname}?${search.toString()}`, {
      headers: accessToken ? { Authorization: `Bearer ${accessToken}` } : {},
    });
    const data = await response.json();
    if (!response.ok) {
      throw new Error(data.status_message || `TMDB request failed with ${response.status}.`);
    }
    return data;
  };

  let mediaId = clampPositiveInt(tmdbId, 0);
  if (!mediaId) {
    const searchData = await request("/search/tv", {
      query: title,
      ...(parseReleaseYear(year) ? { first_air_date_year: parseReleaseYear(year) } : {}),
    });
    mediaId = selectTmdbMediaId(searchData.results || [], {
      title,
      year,
      mediaType: "show",
    });
  }
  if (!mediaId) {
    throw new Error(`TMDB could not identify the show "${title}". Select it in MediaScraper or enter its TMDB ID.`);
  }

  const series = await request(`/tv/${mediaId}`);
  const seasonLimit = clampPositiveInt(requestedSeasons, 0);
  const seasons = (series.seasons || [])
    .filter((season) => Number(season.season_number) > 0 && Number(season.episode_count) > 0)
    .filter((season) => selectedSeason
      ? Number(season.season_number) === selectedSeason
      : !seasonLimit || Number(season.season_number) <= seasonLimit)
    .sort((a, b) => Number(a.season_number) - Number(b.season_number));
  if (selectedSeason && !seasons.length) {
    throw new Error(`TMDB series ${mediaId} has no regular episodes listed for season ${selectedSeason}. Check the source season on TMDB.`);
  }

  const titlesBySeason = {};
  const displayTitlesBySeason = {};
  const metadataBySeason = {};
  let episodeCount = 0;

  for (const season of seasons) {
    const seasonNumber = Number(season.season_number);
    const outputSeason = selectedSeason ? (targetSeason ?? 1) : seasonNumber;
    const seasonData = await request(`/tv/${mediaId}/season/${seasonNumber}`);
    const episodes = (seasonData.episodes || [])
      .filter((episode) => Number(episode.episode_number) > 0)
      .sort((a, b) => Number(a.episode_number) - Number(b.episode_number));
    if (!episodes.length) continue;

    const highestEpisode = Math.max(...episodes.map((episode) => Number(episode.episode_number)));
    const titles = Array.from({ length: highestEpisode }, (_, index) => `Episode_${index + 1}`);
    const displayTitles = Array.from({ length: highestEpisode }, (_, index) => `Episode ${index + 1}`);
    const metadata = Array.from({ length: highestEpisode }, (_, index) => ({
      title: `Episode ${index + 1}`,
      description: "",
      airDate: "",
      tmdbId: null,
    }));
    for (const episode of episodes) {
      const episodeNumber = Number(episode.episode_number);
      titles[episodeNumber - 1] = formatEpisodeTitleToken(
        episode.name || `Episode ${episodeNumber}`,
        episodeNumber,
      );
      displayTitles[episodeNumber - 1] = formatEpisodeDisplayTitle(
        episode.name || `Episode ${episodeNumber}`,
        episodeNumber,
      );
      metadata[episodeNumber - 1] = {
        title: formatEpisodeDisplayTitle(
          episode.name || `Episode ${episodeNumber}`,
          episodeNumber,
        ),
        description: String(episode.overview || "").trim(),
        airDate: episode.air_date || "",
        tmdbId: clampPositiveInt(episode.id, 0) || null,
      };
    }
    titlesBySeason[String(outputSeason)] = titles;
    displayTitlesBySeason[String(outputSeason)] = displayTitles;
    metadataBySeason[String(outputSeason)] = metadata;
    episodeCount += titles.length;
  }

  const seasonNumbers = Object.keys(titlesBySeason).map(Number);
  if (!seasonNumbers.length || !episodeCount) {
    throw new Error(`TMDB did not return regular episodes for "${title}".`);
  }

  return {
    tmdbId: mediaId,
    sourceSeason: selectedSeason,
    destinationSeason: selectedSeason ? (targetSeason ?? 1) : null,
    seasonCount: Math.max(...seasonNumbers),
    episodeCount,
    titlesBySeason,
    displayTitlesBySeason,
    metadataBySeason,
  };
}

function formatEpisodeTitleToken(value, episodeNumber) {
  const token = String(value || "")
    .normalize("NFKD")
    .replace(/[\u0300-\u036f]/g, "")
    .replace(/['"]/g, "")
    .replace(/[^a-zA-Z0-9]+/g, "_")
    .replace(/^_+|_+$/g, "")
    .replace(/_{2,}/g, "_");
  return token || `Episode_${episodeNumber}`;
}

function formatEpisodeDisplayTitle(value, episodeNumber) {
  const title = String(value || "").trim().replace(/\s+/g, " ");
  return title || `Episode ${episodeNumber}`;
}

function selectTmdbMediaId(results, { title, year, mediaType }) {
  const expectedTitle = normalizeMatchText(title);
  const expectedYear = parseReleaseYear(year);
  const titleField = mediaType === "show" ? "name" : "title";
  const originalTitleField = mediaType === "show" ? "original_name" : "original_title";
  const dateField = mediaType === "show" ? "first_air_date" : "release_date";
  const exactTitles = results.filter((item) => {
    return [item[titleField], item[originalTitleField]]
      .filter(Boolean)
      .some((value) => normalizeMatchText(value) === expectedTitle);
  });
  const exactYear = expectedYear
    ? exactTitles.filter((item) => parseReleaseYear(item[dateField]) === expectedYear)
    : exactTitles;
  const match = exactYear[0] || exactTitles[0];
  return clampPositiveInt(match?.id, 0);
}

function normalizeMatchText(value) {
  return String(value || "")
    .normalize("NFD")
    .replace(/[\u0300-\u036f]/g, "")
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, "");
}

function normalizeAgeRating(value) {
  const rating = String(value || "").trim();
  const normalized = rating.toUpperCase().replace(/\s+/g, "");

  if (/^\d+\+$/.test(normalized)) return normalized;
  if (/^\d+$/.test(normalized)) return `${normalized}+`;
  if (["G", "TV-Y", "TV-G"].includes(normalized)) return "0+";
  if (["PG", "TV-Y7", "TV-Y7-FV", "TV-PG"].includes(normalized)) return "7+";
  if (["PG-13", "TV-14"].includes(normalized)) return "13+";
  if (["R", "NC-17", "TV-MA"].includes(normalized)) return "18+";
  return "13+";
}

function buildEntry({ id, title, mediaType, assetId, metadata }) {
  const nextCard = getNextCardNumber(readFile(FILES.registry));
  const subtitles = normalizeYesNo(args.subtitles || "no");

  return {
    id,
    title,
    mediaType,
    assetId,
    cardId: args["card-id"] || `card-${nextCard}`,
    cardNumber: Number(String(args["card-id"] || `card-${nextCard}`).replace("card-", "")),
    releaseYear: metadata.releaseYear || "TBD",
    genre: metadata.genre || "TBD",
    duration: mediaType === "movie" ? metadata.duration || "TBD" : "",
    description: metadata.description || "Description TBD.",
    creator: metadata.creator,
    rating: metadata.rating || "TBD",
    ageRating: metadata.ageRating || "13+",
    seasonCount: Math.max(1, Number(metadata.seasons || 1)),
    subtitles,
    subtitlesDefaultEnabled: args["subtitles-default-enabled"] === true,
  };
}

function resolveAssetPaths({ assetId, entry }) {
  const cover = args["cover-path"] || assetPublicPath(args.cover, `/images/${assetId}/covers/${assetId}Cover`);
  const backdrop = args["backdrop-path"] || assetPublicPath(args.backdrop, `/images/${assetId}/covers/${assetId}_backdrop`);
  const keyart = args["keyart-path"] || assetPublicPath(args.keyart, `/images/${assetId}/covers/${assetId}_mobileLogo`);
  const placeholder = args["placeholder-path"] || assetPublicPath(args.placeholder, `/images/${assetId}/placeholders/${assetId}_placeholder`);
  const card = args["card-path"] || assetPublicPath(args.card, `/images/cardimages/${assetId}Logo`);
  const movieSubtitlePath = args["subtitle-path"] || assetPublicPath(args["movie-subtitle"], `/videos/${assetId}/${assetId}_subtitles`);

  return {
    cover: cover || "/images/misc/TBD.jpg",
    backdrop: backdrop || "/images/misc/TBD.jpg",
    keyart: keyart || "/images/misc/TBD.jpg",
    placeholder: placeholder || "/images/misc/TBD.jpg",
    card: card || "/images/misc/TBD.jpg",
    subtitlePath: movieSubtitlePath || `/videos/${entry.assetId}/${entry.assetId}_subtitles.vtt`,
  };
}

function assetPublicPath(source, basePath) {
  if (!source) return "";
  return `${basePath}${path.extname(String(source)) || ".jpg"}`;
}

function queueAssetCopy(copies, from, to) {
  if (!from) return;
  const source = path.resolve(String(from).replace(/^~(?=\/)/, process.env.HOME || ""));
  if (!fs.existsSync(source)) {
    throw new Error(`Asset does not exist: ${source}`);
  }
  copies.push({ from: source, to });
}

function queueSubtitleCopies(copies, directories, entry) {
  if (entry.subtitles !== "yes") return;

  if (entry.mediaType === "movie" && args["movie-subtitle"]) {
    const source = resolveExistingPath(args["movie-subtitle"], "Movie subtitle file");
    if (path.extname(source).toLowerCase() !== ".vtt") {
      throw new Error("Movie subtitle import expects a .vtt file.");
    }
    const target = path.join(PUBLIC, trimPublicPath(entry.subtitlePath));
    directories.push(path.dirname(target));
    copies.push({ from: source, to: target });
    return;
  }

  if (entry.mediaType === "show" && args["series-subtitles-folder"]) {
    const sourceFolder = resolveExistingPath(args["series-subtitles-folder"], "Series subtitles folder");
    const stat = fs.statSync(sourceFolder);
    if (!stat.isDirectory()) {
      throw new Error("Series subtitles path must point to a folder.");
    }

    const season = clampPositiveInt(args["subtitle-season"], 1);
    const startEpisode = clampPositiveInt(args["subtitle-start-episode"], 1);
    const outputFolder = path.join(PUBLIC, "subtitles", entry.assetId, `season${season}`);
    directories.push(outputFolder);

    const files = fs.readdirSync(sourceFolder, { withFileTypes: true })
      .filter((item) => item.isFile() && path.extname(item.name).toLowerCase() === ".vtt")
      .map((item) => path.join(sourceFolder, item.name))
      .sort((a, b) => path.basename(a).localeCompare(path.basename(b), undefined, { numeric: true, sensitivity: "base" }));

    files.forEach((file, index) => {
      const episode = startEpisode + index;
      const outputName = `S${season}E${String(episode).padStart(2, "0")}_subtitles.vtt`;
      copies.push({ from: file, to: path.join(outputFolder, outputName) });
    });
  }
}

function resolveExistingPath(value, label) {
  const source = path.resolve(String(value).replace(/^~(?=\/)/, process.env.HOME || ""));
  if (!fs.existsSync(source)) {
    throw new Error(`${label} does not exist: ${source}`);
  }
  return source;
}

function trimPublicPath(publicPath) {
  return String(publicPath).replace(/^\//, "");
}

function readFiles(fileMap) {
  return Object.fromEntries(
    Object.entries(fileMap).map(([key, file]) => [key, readFile(file)]),
  );
}

function readFile(file) {
  return fs.readFileSync(file, "utf8");
}

function updateVideoLibraryStyles(content, entry) {
  const block = [
    `    &.${entry.cardId} {`,
    "        background-color: #f8d7cd;",
    `        view-transition-name: c${entry.cardNumber};`,
    `        background-image: url(${quote(entry.card)});`,
    "       } ",
  ].join("\n");

  return replaceInFile(FILES.styles, content, /(\n\n\s*}\n\n\n\n\s*@media \(max-width: 1280px\) \{)/, `\n${block}$1`);
}

function formatNewMediaEntry(entry) {
  if (entry.mediaType === "show") {
    return formatNewEpisodeMediaBlock(entry);
  }

  return [
    "      {",
    `        kind: ${quote(entry.mediaType)},`,
    `        showSlug: ${quote(entry.id)},`,
    `        showTitle: ${quote(entry.title)},`,
    `        placeholder: ${quote(entry.placeholder)},`,
    `        to: \`/video-library/${entry.id}${entry.mediaType === "movie" ? "?movie=1" : ""}\`,`,
    "      }, ",
  ].join("\n");
}

function formatNewEpisodeMediaBlock(entry) {
  const firstSeason = Math.min(...Object.keys(entry.episodeCatalog?.titlesBySeason || { 1: [] }).map(Number));
  const episodeTitle = entry.episodeCatalog?.displayTitlesBySeason?.[String(firstSeason)]?.[0]
    || displayEpisodeTitleToken(entry.episodeCatalog?.titlesBySeason?.[String(firstSeason)]?.[0])
    || "Episode 1";

  return [
    "      {",
    `        kind: "episode",`,
    `        showSlug: ${quote(entry.id)},`,
    `        showTitle: ${quote(entry.title)},`,
    `        season: ${firstSeason},`,
    "        episode: 1,",
    `        episodeTitle: ${quote(episodeTitle)},`,
    `        placeholder: \`\${cloudFrontDomain}/\${clean(${quote(entry.id)})}/placeholders/season${firstSeason}/S${firstSeason}E1_\${clean(${quote(entry.id)})}_placeholder.png\`,`,
    `        to: \`/video-library/${entry.id}?season=${firstSeason}&episode=1\`,`,
    "      }, ",
  ].join("\n");
}

function displayEpisodeTitleToken(value) {
  const text = String(value || "").replace(/_/g, " ").trim();
  return text ? text.replace(/\b\w/g, (character) => character.toUpperCase()) : "";
}

function updatePackageJson(content) {
  const packageJson = JSON.parse(content);
  packageJson.scripts = packageJson.scripts || {};
  packageJson.scripts["media:add"] = packageJson.scripts["media:add"] || "node scripts/add-media-entry.mjs";
  return { file: FILES.packageJson, content: `${JSON.stringify(packageJson, null, 2)}\n` };
}

function replaceInFile(file, content, pattern, replacement) {
  if (!pattern.test(content)) {
    throw new Error(`Could not find insertion point in ${path.basename(file)}.`);
  }
  return { file, content: content.replace(pattern, replacement) };
}

function formatLibraryEntry(entry) {
  const lines = [
    `        ${quote(entry.id)}: {`,
    `          type: ${quote(entry.mediaType)},  `,
    `          title: ${quote(entry.title)},`,
    `          agerating: ${quote(entry.ageRating)},`,
    `          release_year: ${quote(entry.releaseYear)},`,
    `          genre: ${quote(entry.genre)},`,
  ];

  if (entry.mediaType === "movie") {
    lines.push(`          duration: ${quote(entry.duration)},          `);
  } else {
    const seasonLabel = `${entry.seasonCount} season${entry.seasonCount === 1 ? "" : "s"}`;
    lines.push(`          season_total_number: ${quote(seasonLabel)},`);
    lines.push(`          season_digit: ${entry.seasonCount},`);
  }

  lines.push(`          description: ${quote(entry.description)},`);
  lines.push(`          background: ${quote(entry.cover)},`);
  lines.push(`          subtitles: ${quote(entry.subtitles)},`);
  lines.push(entry.mediaType === "movie"
    ? `          videos: generateSeasonVideos({}, ${quote(entry.id)}, "movie"),`
    : `          videos: videoDataByShow[${quote(entry.id)}],`);
  lines.push("        }, ");
  return lines.join("\n");
}

function getNextCardNumber(content) {
  const matches = [...content.matchAll(/card-(\d+)/g)].map((match) => Number(match[1]));
  return Math.max(0, ...matches) + 1;
}

function normalizeYesNo(value) {
  const normalized = String(value).toLowerCase();
  return ["yes", "true", "1"].includes(normalized) ? "yes" : "no";
}

function clampPositiveInt(value, fallback) {
  const number = Number.parseInt(value, 10);
  return Number.isFinite(number) && number > 0 ? number : fallback;
}

function parseReleaseYear(value) {
  const match = String(value || "").match(/\d{4}/);
  return match ? match[0] : "";
}

function firstGenre(value) {
  return String(value || "")
    .split(",")
    .map((item) => item.trim())
    .filter(Boolean)[0] || "";
}

function firstName(value) {
  return String(value || "")
    .split(",")
    .map((item) => item.trim())
    .filter(Boolean)[0] || "";
}

function formatRuntime(value) {
  const minutes = Number.parseInt(String(value || "").replace(/\D+/g, ""), 10);
  if (!Number.isFinite(minutes)) return "";
  const hours = Math.floor(minutes / 60);
  const remainder = minutes % 60;
  if (!hours) return `${remainder}m`;
  return remainder ? `${hours}h ${remainder}m` : `${hours}h`;
}

function quote(value) {
  return JSON.stringify(String(value));
}

function printHelp() {
  console.log(`
Add a CWorld movie/show entry everywhere the app currently needs it.

Required:
  --id projecthailmary --title "Project Hail Mary"

Useful:
  --type movie|show
  --fetch omdb                 Fetch metadata using OMDB_API_KEY
  --year 2026 --genre Adventure --duration "2h 36m"
  --description "..." --creator "Phil Lord" --rating 8.2
  --age-rating PG-13          Override fetched US certification
  --tmdb-id 687163            Optional exact TMDB movie/show ID
  --seasons 3                 Optional show season limit; blank imports all regular seasons
  --tmdb-season 6             Import only this regular TMDB season (overrides --seasons)
  --cworld-season 1           Map that season to this CWorld number (defaults to 1)
  --subtitles-default-enabled  Start this title with captions on (default: off)
  --subtitles yes|no
  --new-media                 Add to newMedia.js
  --cover /path/file.jpg      Copy to public/images/<asset>/covers
  --backdrop /path/file.svg
  --keyart /path/file.jpg
  --placeholder /path/file.png
  --card /path/logo.svg       Copy to public/images/cardimages
  --movie-subtitle /path/file.vtt
                              Movie subtitles copy to public/videos/<asset>
  --series-subtitles-folder /path/folder
                              Sorted .vtt files copy to public/subtitles/<asset>/seasonN
  --subtitle-season 1 --subtitle-start-episode 1
                              Show additions also create every season subtitle folder,
                              update the media registry and generate episode/navigation/skip data
  --dry-run                   Print the plan without changing files

Example:
  OMDB_API_KEY=... npm run media:add -- --id projecthailmary --title "Project Hail Mary" --type movie --fetch omdb --subtitles yes --new-media
`);
}
