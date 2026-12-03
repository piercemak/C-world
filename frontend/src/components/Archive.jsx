import { moviePlaceholder } from "../lib/moviePlaceholder.js";
import React, { useState, useRef, useEffect, useMemo } from "react";
import { useNavigate } from "react-router-dom";
import { motion, AnimatePresence } from "framer-motion";
import { SHOWS } from './mobileshowsData';
import { allEpisodeTitles } from "./episodeTitles";
import { useAuth } from "./AuthContext.jsx";
import { continueWatchingEntries } from "../lib/watchSync.js";

const chunkArray = (arr, size) => {
  const chunks = [];
  for (let i = 0; i < arr.length; i += size) {
    chunks.push(arr.slice(i, i + size));
  }
  return chunks;
};

const Archive = () => {
const { activeProfile, updateActiveProfile } = useAuth();

const searchIcon = <svg xmlns="http://www.w3.org/2000/svg" fill="none" viewBox="0 0 24 24" strokeWidth={1.5} stroke="currentColor" className="size-8"><path strokeLinecap="round" strokeLinejoin="round" d="m21 21-5.197-5.197m0 0A7.5 7.5 0 1 0 5.196 5.196a7.5 7.5 0 0 0 10.607 10.607Z" /></svg>
const homeIcon = <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="currentColor" class="size-6"><path d="M11.47 3.841a.75.75 0 0 1 1.06 0l8.69 8.69a.75.75 0 1 0 1.06-1.061l-8.689-8.69a2.25 2.25 0 0 0-3.182 0l-8.69 8.69a.75.75 0 1 0 1.061 1.06l8.69-8.689Z" /><path d="m12 5.432 8.159 8.159c.03.03.06.058.091.086v6.198c0 1.035-.84 1.875-1.875 1.875H15a.75.75 0 0 1-.75-.75v-4.5a.75.75 0 0 0-.75-.75h-3a.75.75 0 0 0-.75.75V21a.75.75 0 0 1-.75.75H5.625a1.875 1.875 0 0 1-1.875-1.875v-6.198a2.29 2.29 0 0 0 .091-.086L12 5.432Z" /></svg>
const filterIcon = <svg xmlns="http://www.w3.org/2000/svg" fill="currentColor" className="size-8" viewBox="0 0 16 16"><path d="M6 10.5a.5.5 0 0 1 .5-.5h3a.5.5 0 0 1 0 1h-3a.5.5 0 0 1-.5-.5m-2-3a.5.5 0 0 1 .5-.5h7a.5.5 0 0 1 0 1h-7a.5.5 0 0 1-.5-.5m-2-3a.5.5 0 0 1 .5-.5h11a.5.5 0 0 1 0 1h-11a.5.5 0 0 1-.5-.5"/></svg>
const starIcon = <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="currentColor" class="size-4"><path fill-rule="evenodd" d="M10.788 3.21c.448-1.077 1.976-1.077 2.424 0l2.082 5.006 5.404.434c1.164.093 1.636 1.545.749 2.305l-4.117 3.527 1.257 5.273c.271 1.136-.964 2.033-1.96 1.425L12 18.354 7.373 21.18c-.996.608-2.231-.29-1.96-1.425l1.257-5.273-4.117-3.527c-.887-.76-.415-2.212.749-2.305l5.404-.434 2.082-5.005Z" clip-rule="evenodd" /></svg>
const resetIcon = <svg xmlns="http://www.w3.org/2000/svg" width="16" height="16" fill="currentColor" class="bi bi-arrow-counterclockwise" viewBox="0 0 16 16"><path fill-rule="evenodd" d="M8 3a5 5 0 1 1-4.546 2.914.5.5 0 0 0-.908-.417A6 6 0 1 0 8 2z"/><path d="M8 4.466V.534a.25.25 0 0 0-.41-.192L5.23 2.308a.25.25 0 0 0 0 .384l2.36 1.966A.25.25 0 0 0 8 4.466"/></svg>
const folderIcon = <svg xmlns="http://www.w3.org/2000/svg" fill="currentColor" className="size-4" viewBox="0 0 16 16"><path d="m.5 3 .04.87a2 2 0 0 0-.342 1.311l.637 7A2 2 0 0 0 2.826 14H9v-1H2.826a1 1 0 0 1-.995-.91l-.637-7A1 1 0 0 1 2.19 4h11.62a1 1 0 0 1 .996 1.09L14.54 8h1.005l.256-2.819A2 2 0 0 0 13.81 3H9.828a2 2 0 0 1-1.414-.586l-.828-.828A2 2 0 0 0 6.172 1H2.5a2 2 0 0 0-2 2m5.672-1a1 1 0 0 1 .707.293L7.586 3H2.19q-.362.002-.683.12L1.5 2.98a1 1 0 0 1 1-.98z"/><path d="M13.5 9a.5.5 0 0 1 .5.5V11h1.5a.5.5 0 1 1 0 1H14v1.5a.5.5 0 1 1-1 0V12h-1.5a.5.5 0 0 1 0-1H13V9.5a.5.5 0 0 1 .5-.5"/></svg>
const profileIcon = <svg xmlns="http://www.w3.org/2000/svg" fill="currentColor" className="size-6" viewBox="0 0 16 16"><path d="M7 14s-1 0-1-1 1-4 5-4 5 3 5 4-1 1-1 1zm4-6a3 3 0 1 0 0-6 3 3 0 0 0 0 6m-5.784 6A2.24 2.24 0 0 1 5 13c0-1.355.68-2.75 1.936-3.72A6.3 6.3 0 0 0 5 9c-4 0-5 3-5 4s1 1 1 1zM4.5 8a2.5 2.5 0 1 0 0-5 2.5 2.5 0 0 0 0 5"/></svg>
const closeIcon = <svg xmlns="http://www.w3.org/2000/svg" fill="currentColor" viewBox="0 0 24 24" strokeWidth={1.5} stroke="currentColor" className="size-6"><path strokeLinecap="round" strokeLinejoin="round" d="M6 18 18 6M6 6l12 12" /></svg>
const uploadIcon = <svg xmlns="http://www.w3.org/2000/svg" fill="currentColor" viewBox="0 0 16 16" className="size-5"><path d="M.5 9.9a.5.5 0 0 1 .5.5V13a1 1 0 0 0 1 1h12a1 1 0 0 0 1-1v-2.6a.5.5 0 0 1 1 0V13a2 2 0 0 1-2 2H2a2 2 0 0 1-2-2v-2.6a.5.5 0 0 1 .5-.5"/><path d="M7.646 1.146a.5.5 0 0 1 .708 0l3 3a.5.5 0 0 1-.708.708L8.5 2.707V11.5a.5.5 0 0 1-1 0V2.707L5.354 4.854a.5.5 0 1 1-.708-.708z"/></svg>
const backgroundIcon = <svg xmlns="http://www.w3.org/2000/svg" fill="currentColor" className="size-6"><path fillRule="evenodd" d="M1.5 6a2.25 2.25 0 0 1 2.25-2.25h16.5A2.25 2.25 0 0 1 22.5 6v12a2.25 2.25 0 0 1-2.25 2.25H3.75A2.25 2.25 0 0 1 1.5 18V6ZM3 16.06V18c0 .414.336.75.75.75h16.5A.75.75 0 0 0 21 18v-1.94l-2.69-2.689a1.5 1.5 0 0 0-2.12 0l-.88.879.97.97a.75.75 0 1 1-1.06 1.06l-5.16-5.159a1.5 1.5 0 0 0-2.12 0L3 16.061Zm10.125-7.81a1.125 1.125 0 1 1 2.25 0 1.125 1.125 0 0 1-2.25 0Z" clipRule="evenodd" /></svg>


{/* Variants */}
const listVariants = {
  hidden: { opacity: 0, y: 10 },
  visible: {
    opacity: 1,
    y: 0,
    transition: {
      when: "beforeChildren",
      staggerChildren: 0.05,
    },
  },
};
const itemVariants = {
  hidden: { opacity: 0, y: 20 },
  visible: {
    opacity: 1,
    y: 0,
    transition: { type: "spring", stiffness: 400, damping: 28 },
  },
};
const allMediaPageVariants = {
  hidden: { opacity: 0, y: 0 },
  visible: {
    opacity: 1,
    y: 0,
    transition: {
      when: "beforeChildren",
      staggerChildren: 0.05,
    },
  },
};
const allMediaItemVariants = {
  hidden: { opacity: 0, y: 12, scale: 0.985 },
  visible: {
    opacity: 1,
    y: 0,
    scale: 1,
    transition: { type: "spring", stiffness: 420, damping: 30 },
  },
};
const backdropPageVariants = {
  hidden: { opacity: 0, y: 0 },
  visible: {
    opacity: 1,
    y: 0,
    transition: {
      when: "beforeChildren",
      staggerChildren: 0.05,
    },
  },
};
const backdropItemVariants = {
  hidden: { opacity: 0, y: 12, scale: 0.985 },
  visible: {
    opacity: 1,
    y: 0,
    scale: 1,
    transition: { type: "spring", stiffness: 420, damping: 30 },
  },
};
const newest1Variants = {
  hidden: { opacity: 0, x: -60 },
  visible: {
    opacity: 1,
    x: 0,
    transition: {
      type: "spring",
      stiffness: 80,
      damping: 22,
      mass: 0.9,
    },
  },
};
const newest2Variants = {
  hidden: { opacity: 0, y: -60 },
  visible: {
    opacity: 1,
    y: 0,
    transition: {
      type: "spring",
      stiffness: 80,
      damping: 22,
      mass: 0.6,
      delay: 0.16,
    },
  },
};
const newest3Variants = {
  hidden: { opacity: 0, y: 60 },
  visible: {
    opacity: 1,
    y: 0,
    transition: {
      type: "spring",
      stiffness: 80,
      damping: 22,
      mass: 0.6,
      delay: 0.08,
    },
  },
};



{/* Current show */}
const videos = SHOWS;
const carouselShows = videos; 
const BACKDROPS_PER_PAGE = 4;
const getBackdropName = (src = "") => {
  const fileName = src.split("/").pop() || src;
  return fileName.replace(/\.[^.]+$/, "");
};
const backdropOptions = Array.from(
  new Map(
    videos
      .filter((media) => media.background)
      .map((media) => [
        media.background,
        {
          src: media.background,
          label: getBackdropName(media.background),
        },
      ])
  ).values()
).sort((a, b) => a.label.localeCompare(b.label));

{/* New Media */}
const parseAddedDate = (str) => {
  if (!str) return new Date(0); 
  const [m, d, y] = str.split("-").map(Number);
  const fullYear = y < 100 ? 2000 + y : y; 
  return new Date(fullYear, m - 1, d);
};
const latestThree = useMemo(() => {
  const withDates = videos.filter((m) => m.dateadded);
  return [...withDates]
    .sort(
      (a, b) => parseAddedDate(b.dateadded) - parseAddedDate(a.dateadded)
    )
    .slice(0, 3);
}, [videos]);

{/* Navigate */}
const navigate = useNavigate();
const handleNavigate = () => {
    navigate("/video-library");
};

const [currentIndex, setCurrentIndex] = useState(0);
const [selectedBackdrop, setSelectedBackdrop] = useState("");
const [isBackdropPickerOpen, setIsBackdropPickerOpen] = useState(false);
const [backdropPage, setBackdropPage] = useState(0);
const backdropSliderRef = useRef(null);
const backdropScrollRafRef = useRef(null);
const backdropInputRef = useRef(null);
const backdropPickerItems = useMemo(
  () => [{ type: "custom", label: "Select Your Own Image" }, ...backdropOptions],
  [backdropOptions]
);
const backdropPages = useMemo(
  () => chunkArray(backdropPickerItems, BACKDROPS_PER_PAGE),
  [backdropPickerItems]
);
const totalBackdropPages = Math.max(1, backdropPages.length);
const selectedBackdropLabel = useMemo(() => {
  if (!selectedBackdrop) return "";
  if (selectedBackdrop.startsWith("data:")) return "Custom Backdrop";
  return getBackdropName(selectedBackdrop);
}, [selectedBackdrop]);
useEffect(() => {
  setSelectedBackdrop(activeProfile?.archive_backdrop || "");
}, [activeProfile?.archive_backdrop]);

useEffect(() => {
  if (!carouselShows.length) return;
  if (selectedBackdrop) return;

  const interval = setInterval(() => {
      setCurrentIndex((prev) => (prev + 1) % carouselShows.length);
  }, 4000);

  return () => clearInterval(interval);
}, [carouselShows.length, selectedBackdrop]);

const currentShow =
  carouselShows.length > 0
    ? carouselShows[currentIndex % carouselShows.length]
    : null;


{/* Search Functionality */}
const searchRef = useRef(null);
const [searchTerm, setSearchTerm] = useState('');
const [isSearchOpen, setIsSearchOpen] = useState(false);



{/* Filtering */}
const [filterOpen, setFilterOpen] = useState(false);
const filterRef = useRef(null);
const [sortMode, setSortMode] = useState("newest"); 
const [typeFilter, setTypeFilter] = useState("all"); 
const filteredVideos = useMemo(() => {
  let result = [...videos];
  const search = searchTerm.trim().toLowerCase();
  if (search) {
    result = result.filter((v) =>
      (v.title || "").toLowerCase().includes(search) ||
      (v.creator || "").toLowerCase().includes(search)
    );
  }
  if (typeFilter === "TV") {
    result = result.filter((v) => v.type === "TV");
  } else if (typeFilter === "Movies") {
    result = result.filter((v) => v.type === "Movies");
  }
  result.sort((a, b) => {
    switch (sortMode) {
      case "newest":
        return parseAddedDate(b.dateadded) - parseAddedDate(a.dateadded);
      case "oldest":
        return parseAddedDate(a.dateadded) - parseAddedDate(b.dateadded);
      case "ratingHigh":
        return parseFloat(b.ratings || 0) - parseFloat(a.ratings || 0);
      case "ratingLow":
        return parseFloat(a.ratings || 0) - parseFloat(b.ratings || 0);
      case "alpha":
        return (a.title || "").localeCompare(b.title || "");
      default:
        return 0;
    }
  });
  return result;
}, [videos, sortMode, typeFilter, searchTerm]); 
const ALL_MEDIA_PER_PAGE = 5;
const allMediaSliderRef = useRef(null);
const allMediaScrollRafRef = useRef(null);
const [allMediaPage, setAllMediaPage] = useState(0);
const allMediaPages = useMemo(
  () => chunkArray(filteredVideos, ALL_MEDIA_PER_PAGE),
  [filteredVideos]
);
const totalAllMediaPages = Math.max(1, allMediaPages.length);
const scrollAllMediaToPage = (pageIndex, behavior = "smooth") => {
  const slider = allMediaSliderRef.current;
  if (!slider) return;
  slider.scrollTo({
    left: slider.clientWidth * pageIndex,
    behavior,
  });
};
const scrollBackdropToPage = (pageIndex, behavior = "smooth") => {
  const slider = backdropSliderRef.current;
  if (!slider) return;
  slider.scrollTo({
    left: slider.clientWidth * pageIndex,
    behavior,
  });
};
useEffect(() => {
  setSortMode("newest");
  setTypeFilter("all");
  setFilterOpen(false);
}, [videos]);
useEffect(() => {
  setAllMediaPage(0);
  requestAnimationFrame(() => scrollAllMediaToPage(0, "auto"));
}, [searchTerm, sortMode, typeFilter]);
useEffect(() => {
  const maxPageIndex = Math.max(0, totalAllMediaPages - 1);
  if (allMediaPage > maxPageIndex) {
    setAllMediaPage(maxPageIndex);
    requestAnimationFrame(() => scrollAllMediaToPage(maxPageIndex, "auto"));
  }
}, [allMediaPage, totalAllMediaPages]);
useEffect(() => {
  return () => {
    if (allMediaScrollRafRef.current) {
      cancelAnimationFrame(allMediaScrollRafRef.current);
      allMediaScrollRafRef.current = null;
    }
  };
}, [videos]);
useEffect(() => {
  if (!filterOpen) return;
  const handleClick = (e) => {
    if (filterRef.current && !filterRef.current.contains(e.target)) {
      setFilterOpen(false);
    }
  };
  document.addEventListener("mousedown", handleClick);
  return () => document.removeEventListener("mousedown", handleClick);
}, [filterOpen]);



{/* Profile Picture */}
const fileInputRef = useRef(null);
const [profileImage, setProfileImage] = useState("/images/misc/profilepictureBlank.webp");
const handleImageChange = (e) => {
    const file = e.target.files[0];
    if (file) {
    const reader = new FileReader();
    reader.onloadend = async () => {
        setProfileImage(reader.result);
        try {
          await updateActiveProfile?.({ avatar_url: reader.result });
        } catch (err) {
          console.error("Failed to save archive profile image", err);
        }
    };
    reader.readAsDataURL(file);
    }
};    
useEffect(() => {
  setProfileImage(activeProfile?.avatar_url || "/images/misc/profilepictureBlank.webp");
}, [activeProfile?.avatar_url]);
useEffect(() => {
  if (backdropPage <= totalBackdropPages - 1) return;
  setBackdropPage(Math.max(0, totalBackdropPages - 1));
}, [backdropPage, totalBackdropPages]);
useEffect(() => {
  if (!isBackdropPickerOpen) return;
  setBackdropPage(0);
  requestAnimationFrame(() => scrollBackdropToPage(0, "auto"));
}, [isBackdropPickerOpen]);
useEffect(() => {
  if (!isBackdropPickerOpen) return;
  const maxPageIndex = Math.max(0, totalBackdropPages - 1);
  if (backdropPage > maxPageIndex) {
    setBackdropPage(maxPageIndex);
    requestAnimationFrame(() => scrollBackdropToPage(maxPageIndex, "auto"));
  }
}, [backdropPage, totalBackdropPages, isBackdropPickerOpen]);
useEffect(() => {
  return () => {
    if (backdropScrollRafRef.current) {
      cancelAnimationFrame(backdropScrollRafRef.current);
      backdropScrollRafRef.current = null;
    }
  };
}, [videos]);
const handleBackdropImageChange = (e) => {
  const file = e.target.files?.[0];
  if (!file) return;
  const reader = new FileReader();
  reader.onloadend = async () => {
    if (typeof reader.result === "string") {
      setSelectedBackdrop(reader.result);
      setIsBackdropPickerOpen(false);
      try {
        await updateActiveProfile?.({ archive_backdrop: reader.result });
      } catch (err) {
        console.error("Failed to save custom backdrop", err);
      }
    }
  };
  reader.readAsDataURL(file);
  e.target.value = "";
};



{/* Profile/User Interaction */}
const [expanded, setExpanded] = useState(false);
const profileRef = useRef(null);
useEffect(() => {
const handleClick = (e) => {
    if (profileRef.current && !profileRef.current.contains(e.target)) {
    setExpanded(false);
    }
};
document.addEventListener("mousedown", handleClick);
return () => document.removeEventListener("mousedown", handleClick);
}, []);


{/* Back to Users */}
const handleBackToProfiles = () => {
sessionStorage.removeItem("showIntroFromUser");
navigate("/home");
};

{/* Card Loader */}
const [loadedImages, setLoadedImages] = useState({});
const handleImageLoad = (id) => {
  setLoadedImages((prev) => ({
    ...prev,
    [id]: true,
  }));
};
const getCardImage = (media) => media.card || media.keyart || media.mobilebackground;
const setImageResolved = (id) => {
  setLoadedImages((prev) => ({
    ...prev,
    [id]: true,
  }));
};



{/* Cloudfront */}
const cloudFrontDomain = "https://d20honz3pkzrs8.cloudfront.net";
const getPlaceholderPath = (media) => {
  const cleanId = media.id.replace(/-/g, "");
  if (media.type === "Movies" || media.type === "movie") {
    return moviePlaceholder(cleanId);
  }

  const seasonNumber = Number(media.lastSeason) || 1;
  const episodeNumber = Number(media.lastEpisode) || 1;

  const cleanedSeason = `S${seasonNumber}`; 

  return `${cloudFrontDomain}/${cleanId}/placeholders/season${seasonNumber}/${cleanedSeason}E${episodeNumber}_${cleanId}_placeholder.png`;
};


{/* Continue Watching Data */}
const [recentlyWatched, setRecentlyWatched] = useState([]);
const [watchRevision, setWatchRevision] = useState(0);
useEffect(() => {
  const refresh = () => setWatchRevision(value => value + 1);
  window.addEventListener("watchprogress:update", refresh);
  return () => window.removeEventListener("watchprogress:update", refresh);
}, []);
useEffect(() => {
  const getProgressForEntry = (showId, season, episode) => {
    const key =
      season && episode
        ? `watchProgress-${showId}-S${String(season).padStart(2, "0")}-E${String(episode).padStart(2, "0")}`
        : `watchProgress-${showId}`;

    try {
      const raw = localStorage.getItem(key);
      if (!raw) return 0;

      const data = JSON.parse(raw);
      const currentTime = Number(data.currentTime ?? data.t ?? 0);
      const duration = Number(data.duration ?? data.d ?? 0);
      if (!duration || duration <= 0) return 0;

      const fraction = currentTime / duration;
      return Math.min(1, Math.max(0, fraction));
    } catch (err) {
      console.error("Failed to read progress", err);
      return 0;
    }
  };

  try {
    const raw = JSON.stringify(continueWatchingEntries());
    if (!raw) return;

    const history = JSON.parse(raw);
    const byShow = new Map();

    for (const entry of history) {
      if (!entry?.showId || !entry?.watchedAt) continue;
      const existing = byShow.get(entry.showId);
      if (!existing || entry.watchedAt > existing.watchedAt) {
        byShow.set(entry.showId, entry);
      }
    }
const merged = Array.from(byShow.values())
  .map((entry) => {
    const meta = videos.find((v) => v.id === entry.showId);
    if (!meta) return null;

    // treat both "TV" and "show" as series
    const isSeries = meta.type === "TV" || meta.type === "show";

    const titlesBySeason = isSeries
      ? allEpisodeTitles?.[entry.showId] || {}
      : null;

    let episodeTitle = null;

    if (isSeries && titlesBySeason && entry.lastSeason && entry.lastEpisode) {
      // try several possible season key formats:
      const seasonKeyNum   = entry.lastSeason;                  // 5
      const seasonKeyStr   = String(entry.lastSeason);          // "5"
      const seasonKeyPref  = `season${entry.lastSeason}`;       // "season5"

      const titlesForSeason =
        titlesBySeason[seasonKeyNum] ||
        titlesBySeason[seasonKeyStr] ||
        titlesBySeason[seasonKeyPref] ||
        [];

      episodeTitle = titlesForSeason[entry.lastEpisode - 1] || null;

      if (episodeTitle) {
        episodeTitle = episodeTitle
          .replace(/_/g, " ")
          .replace(/\b\w/g, (c) => c.toUpperCase());
      }
    }

    const progress = getProgressForEntry(
      entry.showId,
      entry.lastSeason,
      entry.lastEpisode
    );

    return {
      ...meta,
      lastSeason: entry.lastSeason,
      lastEpisode: entry.lastEpisode,
      watchedAt: entry.watchedAt,
      episodeTitle,
      progress,
    };
  })
  .filter(Boolean)
  .sort((a, b) => b.watchedAt - a.watchedAt);

setRecentlyWatched(merged.slice(0, 10));
  } catch (err) {
    console.error("Failed to load recently watched", err);
  }
}, [videos, watchRevision]);






  return (
    <div className="relative w-full min-h-dvh alexandria-font">
        <style>
          {`
            .archive-all-media-scroll {
              scrollbar-width: none;
              -ms-overflow-style: none;
            }
            .archive-all-media-scroll::-webkit-scrollbar {
              width: 0 !important;
              height: 0 !important;
              display: none !important;
            }
          `}
        </style>
        {/* Home Nav */}
        <div className="flex flex-row z-90 fixed items-center">
            <motion.div
                whileTap={{ scale: 0.9, color: "color-mix(in oklab, var(--color-white) 60%, transparent)" }} 
                transition={{
                    type: "spring",
                    stiffness: 600,
                    damping: 20    
                }}     
                onClick={handleNavigate}
                className="size-10 z-90 m-2 text-white bg-white/20 backdrop-blur-sm flex items-center justify-center rounded-full shadow-md"
            >
                {homeIcon}
            </motion.div>
        </div>
        {/* Search Icon */}
        <div className="flex justify-end">
          <div className="fixed z-90 m-2 text-white flex flex-row items-center gap-2">
              <motion.div
                  ref={profileRef}
                  className="flex flex-row items-center bg-white/20 gap-2 px-2 py-1 rounded-full cursor-pointer overflow-hidden"
                  initial={false}
                  animate={{ width: expanded ? 184 : 70 }}  
                  transition={{ type: "spring", stiffness: 200, damping: 25 }}
                  onClick={() => setExpanded(true)}
              >
                  {/* Profile Image */}
                  <div
                  className={
                      expanded
                      ? "pointer-events-auto w-8 h-8 flex-shrink-0"
                      : "pointer-events-none w-8 h-8 flex-shrink-0"
                  }
                  >
                  <img
                      src={profileImage}
                      alt="Profile"
                      className="w-8 h-8 rounded-full object-cover border border-white/20 shadow-md"
                      onClick={() => fileInputRef.current.click()}
                  />
                  <input
                      type="file"
                      ref={fileInputRef}
                      accept="image/*"
                      className="hidden"
                      onChange={handleImageChange}
                  />
                  </div>

                  {/* Ping dot */}
                  <div className="size-2 rounded-full bg-green-400/40">
                  <div className="size-2 rounded-full bg-green-400 animate-ping" />
                  </div>

                  {/* Right-side content – always rendered, just animated */}
                  <motion.div
                  className="flex flex-row items-center gap-4 ml-1"
                  initial={false}
                  animate={{
                      opacity: expanded ? 1 : 0,
                      x: expanded ? 0 : 8,
                  }}
                  style={{ pointerEvents: expanded ? "auto" : "none" }}
                  transition={{ duration: 0.2 }}
                  >
                  <motion.span 
                      className="text-white flex justify-end"
                      whileTap={{ scale: 0.9 }}
                      onClick={handleBackToProfiles}
                  >
                      {profileIcon}
                  </motion.span>
                  <motion.span
                      className="text-white flex justify-end"
                      whileTap={{ scale: 0.9 }}
                      onClick={(e) => {
                        e.stopPropagation();
                        setBackdropPage(0);
                        setIsBackdropPickerOpen(true);
                      }}
                  >
                      {backgroundIcon}
                  </motion.span>
                  <button
                      onClick={(e) => {
                      e.stopPropagation();
                      setExpanded(false);
                      }}
                      className="text-white/50"
                  >
                      ✕
                  </button>
                  </motion.div>
              </motion.div>

              <motion.span
                  whileTap={{ scale: 0.9, color: "color-mix(in oklab, var(--color-white) 60%, transparent)" }}
                  transition={{
                  type: "spring",
                  stiffness: 600,
                  damping: 20,
                  }}
                  onClick={() => setIsSearchOpen(!isSearchOpen)}
              >
                  {searchIcon}
              </motion.span>
          </div>
        </div>


        <AnimatePresence>
          {isBackdropPickerOpen && (
            <motion.div
              className="fixed inset-0 z-[120] overscroll-contain bg-black/80 text-white backdrop-blur-2xl"
              initial={{ opacity: 0 }}
              animate={{ opacity: 1 }}
              exit={{ opacity: 0 }}
            >
              <motion.div
                initial={{ opacity: 0 }}
                animate={{ opacity: 1 }}
                exit={{ opacity: 0 }}
                transition={{ duration: 0.2, ease: "easeOut" }}
                className="flex h-full w-full flex-col px-5 pb-8 pt-6"
              >
                <div className="flex items-center justify-between gap-4 mb-2">
                  <div>
                    <div className="text-2xl">Choose Backdrop</div>
                  </div>
                  <button
                    type="button"
                    onClick={() => setIsBackdropPickerOpen(false)}
                    className="rounded-full bg-white/10 p-2 text-white/70"
                  >
                    {closeIcon}
                  </button>
                </div>

                <input
                  ref={backdropInputRef}
                  type="file"
                  accept="image/*"
                  className="hidden"
                  onChange={handleBackdropImageChange}
                />

                <div
                  ref={backdropSliderRef}
                  onScroll={() => {
                    if (backdropScrollRafRef.current) {
                      cancelAnimationFrame(backdropScrollRafRef.current);
                    }
                    backdropScrollRafRef.current = requestAnimationFrame(() => {
                      const slider = backdropSliderRef.current;
                      if (!slider) return;
                      const pageWidth = slider.clientWidth || 1;
                      const newPage = Math.round(slider.scrollLeft / pageWidth);
                      setBackdropPage((prev) => (prev === newPage ? prev : newPage));
                    });
                  }}
                  className="w-full flex overflow-x-auto overflow-y-hidden snap-x snap-mandatory scrollbar-hidden touch-pan-x overscroll-x-contain overscroll-y-contain"
                >
                  <motion.div className="flex w-full">
                    {backdropPages.map((page, pageIndex) => (
                      <motion.div
                        key={`backdrop-page-${pageIndex}`}
                        className="grid min-w-full snap-start grid-cols-2 grid-rows-2 gap-3 pr-1"
                        variants={backdropPageVariants}
                        initial="hidden"
                        animate={pageIndex === backdropPage ? "visible" : "hidden"}
                      >
                        {page.map((item) => {
                          if (item.type === "custom") {
                            return (
                              <button
                                key="custom-backdrop"
                                type="button"
                                onClick={() => backdropInputRef.current?.click()}
                                className="flex flex-col items-center justify-center rounded-2xl border border-dashed border-white/20 bg-white/5 px-3 text-center text-sm text-white/80"
                              >
                                <span className="mb-2 text-white">{uploadIcon}</span>
                                <span>Select Your Own Image</span>
                              </button>
                            );
                          }

                          const isActive = selectedBackdrop === item.src;
                          const isBackdropLoading = !loadedImages[item.src];
                          return (
                            <motion.button
                              key={item.src}
                              type="button"
                              variants={backdropItemVariants}
                              onClick={async () => {
                                setSelectedBackdrop(item.src);
                                setIsBackdropPickerOpen(false);
                                try {
                                  await updateActiveProfile?.({ archive_backdrop: item.src });
                                } catch (err) {
                                  console.error("Failed to save selected backdrop", err);
                                }
                              }}
                              className={`overflow-hidden rounded-2xl border text-left transition ${
                                isActive
                                  ? "border-white shadow-[0_0_0_1px_rgba(87,189,109,0.45)]"
                                  : "border-white/10"
                              }`}
                            >
                              <div className={`relative bg-black ${isBackdropLoading ? "animate-pulse" : ""}`}>
                                {isBackdropLoading && (
                                  <div className="absolute inset-0 bg-white/10" />
                                )}
                                <img
                                  src={item.src}
                                  alt={item.label}
                                  className={`h-full w-full object-cover transition-opacity duration-300 ${
                                    isBackdropLoading ? "opacity-0" : "opacity-100"
                                  }`}
                                  onLoad={() => setImageResolved(item.src)}
                                  onError={() => setImageResolved(item.src)}
                                />
                                <div className="absolute inset-0 bg-gradient-to-t from-black/80 via-black/10 to-transparent" />
                              </div>
                            </motion.button>
                          );
                        })}
                      </motion.div>
                    ))}
                  </motion.div>
                </div>

                <div className="mt-5 flex items-center justify-center gap-2">
                  {backdropPages.map((_, index) => (
                    <span
                      key={`backdrop-dot-${index}`}
                      className={`h-2.5 rounded-full transition-all ${
                        index === backdropPage ? "w-6 bg-white" : "w-2.5 bg-white/25"
                      }`}
                    />
                  ))}
                </div>

                <div className="mt-4 flex justify-between gap-3">
                  <button
                    type="button"
                    onClick={async () => {
                      setSelectedBackdrop("");
                      try {
                        await updateActiveProfile?.({ archive_backdrop: "" });
                      } catch (err) {
                        console.error("Failed to reset backdrop", err);
                      }
                    }}
                    className="rounded-full border border-white/15 px-4 py-2 text-sm text-white/70"
                  >
                    Use Default Carousel
                  </button>
                  <button
                    type="button"
                    onClick={() => setIsBackdropPickerOpen(false)}
                    className="rounded-full bg-white/10 px-4 py-2 text-sm font-medium text-white"
                  >
                    Done
                  </button>
                </div>
              </motion.div>
            </motion.div>
          )}
        </AnimatePresence>

        {/* Search Dropdown */}
        <AnimatePresence>
            {isSearchOpen && (
                <motion.div
                ref={searchRef}
                key="searchInput"
                initial={{ opacity: 0, y: -20 }}
                animate={{ opacity: 1, y: 0 }}
                exit={{ opacity: 0, y: -20 }}
                transition={{ duration: 0.3 }}
                className="fixed w-full flex items-center p-6 z-100  bg-black/20 backdrop-blur-2xl rounded-b-2xl"
                >
                <div className="flex flex-row w-full gap-4 items-center">
                    <input
                        type="text"
                        placeholder="Search..."
                        value={searchTerm}
                        onChange={(e) => setSearchTerm(e.target.value)}
                        className="w-full p-2 relative rounded-xl bg-white/10 text-white backdrop-blur-md focus:outline-none"
                    />
                    <motion.span
                        whileTap={{ scale: 0.86, color: "color-mix(in oklab, var(--color-white) 60%, transparent)" }}
                        className="text-white"
                        onClick={() => setIsSearchOpen(!isSearchOpen)}
                    >
                        {closeIcon}
                    </motion.span>
                </div>
                </motion.div>
            )}
        </AnimatePresence>
        {filteredVideos.length === 0 && (
        <div className="absolute flex w-full h-dvh z-80 bg-white/20 backdrop-blur-lg text-white/60 text-sm">
            <div className='flex flex-col w-full items-center justify-center'>
            <span className='text-2xl font-medium'>No results found.</span> 
            <span className='mt-2 font-medium text-white/40'>
                We can't find any media matching your search.
            </span>
            <div 
                onClick={() => setSearchTerm('')} 
                className='mt-8 flex gap-2 bg-gray-400/40 shadow-lg rounded-full p-4 items-center justify-center'
            >
                <span>{resetIcon}</span> 
                <span className='font-bold'>Reset search</span>
            </div>
            </div>
        </div>
        )}

        {/* Background Carousel Images */}
        <div className="absolute inset-0 -z-10 flex overflow-hidden min-h-full">
        {selectedBackdrop ? (
            <div className="w-full h-full">
              <img
                src={selectedBackdrop}
                className="w-full h-full object-cover"
                style={{ aspectRatio: "16/9" }}
                alt={selectedBackdropLabel || "Selected backdrop"}
              />
            </div>
          ) : carouselShows.length > 0 && (
            <motion.div
            className="flex w-full h-full"
            initial={false}
            animate={{ 
                x: `-${currentIndex * 100}%`,
            }}
            transition={{ 
                x: { duration: 0.45, ease: "easeInOut" },
            }}
            style={{ width: `${carouselShows.length * 100}%` }}
            >
            {carouselShows.map((show) => (
                <div key={show.id} className="w-full h-full flex-shrink-0">
                <img 
                    src={show.background} 
                    className="w-full h-full object-cover" 
                    style={{ aspectRatio: "16/9" }} 
                    alt={show.title} 
                />
                </div>
            ))}
            </motion.div>
        )}
        </div>

        {/* Centered overlay card */}
       <div className="relative z-10 flex items-start justify-center w-full min-h-dvh">
             <div className="w-full min-h-dvh bg-black/20 backdrop-blur-sm">
               <motion.div
                className="flex flex-col p-6 mt-8 gap-8"
                layout
                transition={{
                    layout: { duration: 0.45, ease: "easeInOut" },
                }}
                >
                    
                    {/* New Media */}
                    <AnimatePresence mode="wait">
                    {searchTerm.trim() === "" && (
                        <motion.div
                        key="new-media"
                        layout
                        initial={{ opacity: 0 }}
                        animate={{ opacity: 1 }}
                        exit={{ opacity: 0 }}
                        transition={{ duration: 0.8, ease: "easeInOut" }}
                        className="mt-2"
                        >
                        <div className="flex flex-row justify-between items-center">
                            <span className="text-white text-2xl">New Media</span>
                            <div className="flex flex-row gap-2 text-white/80 text-sm items-center">
                                Recently added {folderIcon}
                            </div>
                        </div>

                        <div className="flex flex-row items-center justify-center gap-2 mt-2">
                            {latestThree[0] && (
                            (() => {
                              const imageSrc = getCardImage(latestThree[0]);
                              const isLoading = !loadedImages[imageSrc];
                              return (
                            <motion.div
                                variants={newest1Variants}
                                initial="hidden"
                                animate="visible"
                                onClick={() => navigate(`/mobile-shows/${latestThree[0].id}`)}
                                className={`relative size-60 overflow-hidden rounded-2xl shadow-xl bg-cover bg-center ${
                                  isLoading ? "animate-pulse bg-white/10" : ""
                                }`}
                            >
                                {imageSrc && (
                                  <img
                                    src={imageSrc}
                                    alt={latestThree[0].title}
                                    className={`absolute inset-0 h-full w-full object-cover transition-opacity duration-300 ${
                                      isLoading ? "opacity-0" : "opacity-100"
                                    }`}
                                    onLoad={() => setImageResolved(imageSrc)}
                                    onError={() => setImageResolved(imageSrc)}
                                  />
                                )}
                                {isLoading && <div className="absolute inset-0 bg-white/10" />}
                                <div className="size-12 p-2 bg-black/20 backdrop-blur-xs border border-white/30 rounded-tl-2xl rounded-br-2xl text-white text-xl">
                                {latestThree[0].ratings}
                                </div>
                            </motion.div>
                              );
                            })()
                            )}

                            <div className="flex flex-col gap-2">
                            {latestThree[1] && (
                                (() => {
                                  const imageSrc = getCardImage(latestThree[1]);
                                  const isLoading = !loadedImages[imageSrc];
                                  return (
                                <motion.div
                                variants={newest2Variants}
                                initial="hidden"
                                animate="visible"
                                onClick={() => navigate(`/mobile-shows/${latestThree[1].id}`)}
                                className={`relative size-30 overflow-hidden rounded-2xl shadow-lg bg-cover bg-center ${
                                  isLoading ? "animate-pulse bg-white/10" : ""
                                }`}
                                >
                                {imageSrc && (
                                  <img
                                    src={imageSrc}
                                    alt={latestThree[1].title}
                                    className={`absolute inset-0 h-full w-full object-cover transition-opacity duration-300 ${
                                      isLoading ? "opacity-0" : "opacity-100"
                                    }`}
                                    onLoad={() => setImageResolved(imageSrc)}
                                    onError={() => setImageResolved(imageSrc)}
                                  />
                                )}
                                {isLoading && <div className="absolute inset-0 bg-white/10" />}
                                <div className="size-12 p-2 bg-black/20 backdrop-blur-xs border border-white/30 rounded-tl-2xl rounded-br-2xl text-white text-xl">
                                    {latestThree[1].ratings}
                                </div>
                                </motion.div>
                                  );
                                })()
                            )}

                            {latestThree[2] && (
                                (() => {
                                  const imageSrc = getCardImage(latestThree[2]);
                                  const isLoading = !loadedImages[imageSrc];
                                  return (
                                <motion.div
                                variants={newest3Variants}
                                initial="hidden"
                                animate="visible"
                                onClick={() => navigate(`/mobile-shows/${latestThree[2].id}`)}
                                className={`relative size-30 overflow-hidden rounded-2xl shadow-lg bg-cover bg-center ${
                                  isLoading ? "animate-pulse bg-white/10" : ""
                                }`}
                                >
                                {imageSrc && (
                                  <img
                                    src={imageSrc}
                                    alt={latestThree[2].title}
                                    className={`absolute inset-0 h-full w-full object-cover transition-opacity duration-300 ${
                                      isLoading ? "opacity-0" : "opacity-100"
                                    }`}
                                    onLoad={() => setImageResolved(imageSrc)}
                                    onError={() => setImageResolved(imageSrc)}
                                  />
                                )}
                                {isLoading && <div className="absolute inset-0 bg-white/10" />}
                                <div className="size-12 p-2 bg-black/20 backdrop-blur-xs border border-white/30 rounded-tl-2xl rounded-br-2xl text-white text-xl">
                                    {latestThree[2].ratings}
                                </div>
                                </motion.div>
                                  );
                                })()
                            )}
                            </div>
                        </div>
                        </motion.div>
                    )}
                    </AnimatePresence>



                    {/* Continue Watching */}
                    {recentlyWatched.length > 0 && searchTerm.trim() === "" && (
                    <div className="mt-6">
                        <div className="flex flex-row justify-between items-center mb-2">
                        <span className="text-white text-2xl">Continue Watching</span>
                        </div>

                        <div className="flex flex-row gap-3 overflow-x-auto pb-3 -mx-6 px-6 no-scrollbar">
                        {recentlyWatched.map((media) => {
                            const placeholderPath = getPlaceholderPath(media);
                            const isLoading = !loadedImages[placeholderPath];

                            return (
                            <motion.div
                                key={media.id}
                                whileTap={{ scale: 0.96 }}
                                onClick={() =>
                                navigate(`/mobile-shows/${media.id}`, {
                                    state: {
                                    autoplaySeason: media.lastSeason || null,
                                    autoplayEpisode: media.lastEpisode || null,
                                    fromContinueWatching: true,
                                    },
                                })
                                }
                                className="flex-shrink-0 w-68 h-38 rounded-2xl overflow-hidden border border-white/15  bg-white/5 relative cursor-pointer"
                            >
                                {/* Placeholder background with MobileShows-style loader */}
                                <div
                                className={`w-full h-full ${
                                    isLoading ? "animate-pulse bg-white/5" : ""
                                }`}
                                style={
                                    loadedImages[placeholderPath]
                                    ? {
                                        backgroundImage: `url(${placeholderPath})`,
                                        backgroundSize: "cover",
                                        backgroundPosition: "center",
                                        }
                                    : {}
                                }
                                >
                                {/* Hidden img to trigger load state */}
                                <img
                                    src={placeholderPath}
                                    alt={media.title}
                                    className="hidden"
                                    onLoad={() =>
                                    setLoadedImages((prev) => ({
                                        ...prev,
                                        [placeholderPath]: true,
                                    }))
                                    }
                                    onError={() =>
                                    setLoadedImages((prev) => ({
                                        ...prev,
                                        [placeholderPath]: true, // stop pulsing on error
                                    }))
                                    }
                                />
                                </div>

                                {/* Subtle bottom gradient with title */}
                                <div className="absolute inset-x-0 bottom-0 h-16 bg-gradient-to-t from-black/80 via-black/40 to-transparent flex flex-col justify-end">
                                    <span className="px-3 pb-1 text-md text-white font-semibold truncate">
                                        {media.title}
                                    </span>
                                    {(media.type === "TV" || media.type === "show") && media.lastSeason && media.lastEpisode && (
                                        <span className="px-3 pb-2 text-[14px] text-white/70 truncate">
                                        S{media.lastSeason} · E{media.lastEpisode}
                                        {media.episodeTitle ? ` · ${media.episodeTitle}` : ""}
                                        </span>
                                    )}
                                    {/* Progress bar */}
                                    <div className="w-full h-1 rounded-full bg-white/20 overflow-hidden">
                                        <div
                                            className="h-full bg-white"
                                            style={{ width: `${Math.round((media.progress || 0) * 100)}%` }}
                                        />
                                    </div>
                                </div>

                            </motion.div>
                            );
                        })}
                        </div>
                    </div>
                    )}

                    


                    {/* All Media */}
                    <motion.div layout className={searchTerm.trim() ? "mt-6" : "mt-0"}>
                        <div className="flex flex-row justify-between items-center mt-2 relative">
                            <span className="text-white text-2xl">All Media</span>

                            <div className="flex flex-row text-white/80 text-lg items-center relative">
                                <motion.button
                                type="button"
                                whileTap={{ scale: 0.9 }}
                                onClick={() => setFilterOpen((v) => !v)}
                                className={searchTerm.trim() ? "hidden" : "visible"}
                                >
                                {filterIcon}
                                </motion.button>

                                <AnimatePresence>
                                {filterOpen && (
                                    <motion.div
                                    ref={filterRef}
                                    initial={{ opacity: 0, x: 10, }}
                                    animate={{ opacity: 1, x: 0, scale: 1 }}
                                    exit={{ opacity: 0, x: 10 }}
                                    transition={{ duration: 0.28 }}
                                    className="absolute right-10 z-900 w-56 rounded-2xl bg-black/90 backdrop-blur-xl border border-white/20 p-3 text-sm text-white space-y-2"
                                    >
                                    <div className="text-xs uppercase tracking-wide text-white/60 mb-1">
                                        Sort by
                                    </div>
                                    {[
                                        { id: "newest", label: "Newest" },
                                        { id: "oldest", label: "Oldest" },
                                        { id: "ratingHigh", label: "Highest Rated" },
                                        { id: "ratingLow", label: "Lowest Rated" },
                                        { id: "alpha", label: "Alphabetical (A–Z)" },
                                    ].map((opt) => (
                                        <button
                                        key={opt.id}
                                        type="button"
                                        onClick={() => {
                                            setSortMode(opt.id);
                                            setFilterOpen(false);
                                        }}
                                        className={`w-full text-left px-2 py-1.5 rounded-xl transition ${
                                            sortMode === opt.id
                                            ? "bg-white/15 text-white"
                                            : "text-white/70 hover:bg-white/10"
                                        }`}
                                        >
                                        {opt.label}
                                        </button>
                                    ))}

                                    <div className="mt-2 text-xs uppercase tracking-wide text-white/60">
                                        Type
                                    </div>

                                    <div className="flex gap-2 mt-1">
                                        <button
                                        type="button"
                                        onClick={() => setTypeFilter("all")}
                                        className={`flex-1 px-2 py-1.5 rounded-xl text-xs transition ${
                                            typeFilter === "all"
                                            ? "bg-white/20 text-white"
                                            : "bg-white/5 text-white/70 hover:bg-white/10"
                                        }`}
                                        >
                                        All
                                        </button>

                                        <button
                                        type="button"
                                        onClick={() => setTypeFilter("TV")}
                                        className={`flex-1 px-2 py-1.5 rounded-xl text-xs transition ${
                                            typeFilter === "TV" 
                                            ? "bg-white/20 text-white"
                                            : "bg-white/5 text-white/70 hover:bg-white/10"
                                        }`}
                                        >
                                        TV
                                        </button>

                                        <button
                                        type="button"
                                        onClick={() => setTypeFilter("Movies")}
                                        className={`flex-1 px-2 py-1.5 rounded-xl text-xs transition ${
                                            typeFilter === "Movies" 
                                            ? "bg-white/20 text-white"
                                            : "bg-white/5 text-white/70 hover:bg-white/10"
                                        }`}
                                        >
                                        Movies
                                        </button>
                                    </div>
                                    </motion.div>
                                )}
                                </AnimatePresence>
                            </div>
                        </div>
                    </motion.div>

                    <div
                        ref={allMediaSliderRef}
                        onScroll={() => {
                          if (allMediaScrollRafRef.current) {
                            cancelAnimationFrame(allMediaScrollRafRef.current);
                          }
                          allMediaScrollRafRef.current = requestAnimationFrame(() => {
                            const slider = allMediaSliderRef.current;
                            if (!slider) return;
                            const pageWidth = slider.clientWidth || 1;
                            const newPage = Math.round(slider.scrollLeft / pageWidth);
                            setAllMediaPage((prev) => (prev === newPage ? prev : newPage));
                          });
                        }}
                        className="archive-all-media-scroll w-full overflow-x-auto overflow-y-hidden snap-x snap-mandatory no-scrollbar touch-pan-x overscroll-x-contain"
                    >
                      <motion.div
                          key={`${sortMode}-${typeFilter}-${searchTerm.trim()}`} 
                          className="flex w-full"
                      >
                          {(allMediaPages.length ? allMediaPages : [[]]).map((page, pageIndex) => (
                            <motion.div
                              key={`all-media-page-${pageIndex}`}
                              className="snap-start shrink-0 w-full flex flex-col gap-2 pr-0.5 overflow-y-hidden"
                              variants={allMediaPageVariants}
                              initial="hidden"
                              animate={pageIndex === allMediaPage ? "visible" : "hidden"}
                            >
                              {page.map((media) => (
                                  (() => {
                                    const imageSrc = getCardImage(media);
                                    const isLoading = !loadedImages[imageSrc];
                                    return (
                                  <motion.div
                                  key={media.id}
                                  variants={allMediaItemVariants}
                                  whileTap={{ scale: 0.97 }}
                                  onClick={() => navigate(`/mobile-shows/${media.id}`)}
                                  className="flex flex-row items-center bg-white/10 backdrop-blur-xl rounded-2xl p-2 border border-white/20 shadow-lg"
                                  >
                                      <div className={`relative size-20 flex-shrink-0 overflow-hidden rounded-xl shadow-xl mb-2 ${
                                        isLoading ? "animate-pulse bg-white/10" : ""
                                      }`}>
                                          {imageSrc && (
                                            <img
                                                src={imageSrc}
                                                alt={media.title}
                                                className={`size-20 object-cover rounded-xl transition-opacity duration-300 ${
                                                  isLoading ? "opacity-0" : "opacity-100"
                                                }`}
                                                onLoad={() => setImageResolved(imageSrc)}
                                                onError={() => setImageResolved(imageSrc)}
                                            />
                                          )}
                                          {isLoading && <div className="absolute inset-0 bg-white/10" />}
                                      </div>

                                      <div className="ml-2 flex min-w-0 flex-col">
                                          <span className="text-white text-xl font-bold">
                                              {media.title}
                                          </span>
                                          <div className="flex flex-row items-center gap-2">
                                              <span className="text-white/60 text-sm">{media.creator}</span>
                                              <div className="flex flex-row text-sm items-center gap-1 text-white/60 font-light relative ">
                                                  <span>{starIcon}</span>
                                                  <span className="">{media.ratings}</span>
                                              </div>
                                          </div>
                                      </div>
                                  </motion.div>
                                    );
                                  })()
                              ))}
                            </motion.div>
                          ))}
                      </motion.div>
                    </div>

                    {totalAllMediaPages > 1 && (
                      <div className="flex items-center justify-center gap-2 pt-3">
                        {Array.from({ length: totalAllMediaPages }).map((_, i) => (
                          <button
                            key={`all-media-dot-${i}`}
                            type="button"
                            onClick={() => {
                              setAllMediaPage(i);
                              scrollAllMediaToPage(i, "smooth");
                            }}
                            className={`h-2 rounded-full transition-all ${
                              allMediaPage === i ? "w-5 bg-white" : "w-2 bg-white/45"
                            }`}
                            aria-label={`Go to media page ${i + 1}`}
                          />
                        ))}
                      </div>
                    )}
                </motion.div>
            </div>
        </div>
    </div>

  )
}

export default Archive
