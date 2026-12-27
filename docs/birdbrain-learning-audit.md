# BirdBrain daily lesson audit

Run `sh ios/tests/audit-learning.sh > /tmp/birdbrain-results.json` at the repository root with Swift and Node 24. The accompanying birdbrain-learning-results.json is a snapshot of the 24 main runs. No sign-in, downloads, or saved profiles are used.

## Method and limits

One 10-question lesson per day for 90 days, starting March 1, with seven sight and three ear questions. Each profile starts empty in each scenario. Global uses the whole catalog. NY uses New York in spring, and scrub adds the Scrub habitat filter (33 sight, 21 ear). Both regional runs hold the season fixed. The Apple runner calls PerchLesson.next and PerchProgress.record. The browser runner calls draw and updateRecord with the lesson's two-card preload sequence. No optional extra reviews, skips, confidence changes, or second sessions.

Synthetic first-attempt sight probabilities are 45%, 70%, 93%, and 80%. Subtract ten percentage points for audio, add four per previous exposure up to twenty, cap at 98%. The fourth profile keeps its first five distinct species and modality combinations at 10% success. Wrong answers take the first available wrong option. The same seeded response stream is used on each platform. Browser draws are seeded. Apple uses production randomness, so exact results vary. These are stress tests of selection and scheduling, not measurements of human recall, sound quality or actual user behavior.

## Main results

| Global profile | Apple top five | Web top five | Apple pending day 90 | Web pending day 90 |
|---|---:|---:|---:|---:|
| Beginner | 186 | 44 | 435 | 397 |
| Intermediate | 103 | 33 | 415 | 347 |
| Advanced | 58 | 36 | 319 | 280 |
| Persistent difficulty | 257 | 36 | 423 | 312 |

Top five counts the most frequently asked species across both modes out of 900. Pending counts due sight and ear records separately. Repeating the Apple global profile twice gave 257 and 260 for the persistent learner. Counting only the five intentionally difficult species-mode combinations yielded 253, 257 and 260 across the three Apple runs versus 34 on web.

1. **Spread Apple reviews across days.** In the global lesson PerchLesson.next maximizes a weight that includes cumulative errors and lifetime miss rate. A few difficult birds can keep winning while older reviews wait. The regional path uses a different picker. Prefer overdue age with bounded mistake influence and a recent-exposure penalty. Preserve fresh birds. Verify against both top-five share and oldest pending age.
2. **Balance intake against review capacity.** Both engines alternate new and due questions while both exist. Beginner global queues grew from 133 to 282 to 435 on Apple and 122 to 251 to 397 on web at days 30, 60 and 90. Some items waited over 80 days beyond their due date. Try reducing new slots when queues grow, while guaranteeing continued discovery. Do not shorten the post-miss interval.
3. **Avoid cross-mode giveaways.** Apple excludes recent targets within a modality. In the small habitat, 67 consecutive same-species pairs occurred across 3,600 questions within lessons versus zero on web. Exclude the immediately previous species across modes when alternatives exist. Across all main runs only 51 of 6,006 misses were followed by that species within three slots in the same lesson. No ten-question lesson contained five or fewer distinct species.
4. **Vary distractors.** A guesser choosing uniformly among options in the most represented catalog group scored an expected 36.6% on global web versus 25% random, and 33.4% on Apple versus 28.7% random. This assumes the guesser knows the groups. It does not prove users exploit the cue. The same unordered option set recurred on about 58% of small-habitat returns on both platforms. Vary equally plausible distractors while retaining meaningful confusion pairs.
5. **Recheck difficulty after queue changes.** The advanced global simulation still saw 171 Apple and 162 browser Beginner-rated encounters in the final 300. These are species-specific levels, including first encounters and audio, not an overall learner rating. Retest with established histories before changing thresholds.

No options outside the selected pools or duplicate taxa within a question were observed across 21,600 main questions. Global four-choice positions ranged from 24.0% to 26.3% on web and 24.0% to 25.9% on Apple. No obvious global position shortcut.

## Snapshot fields

bb means Apple. Pool and backlog pairs are sight then ear. Backlogs are days 30, 60, 90. Rapid counts same-mode returns within three turns after a miss, including across days. RecentMiss counts same-lesson returns in either mode within three slots after a miss. Within and adjacent count repeated species inside one lesson. Repeat, early, late and repeatSet compare same-mode encounters, with late meaning over seven days overdue. Positions are ordered from the first option. Level counts use the underlying pre-answer record. Synthetic hits are inputs to the scheduler and should never be interpreted as a learning gain.

## Follow-up after scheduling and question changes

The original snapshot remains in birdbrain-learning-results.json. The rerun in birdbrain-learning-after.json uses the same 24 scenarios, response seeds, and 21,600 question budget. The browser harness now passes the same recent-question trail as the preloader. Difficulty reporting includes the learner's history in the tested modality. Swift draws remain stochastic.

| Measure | Original | Rerun |
|---|---:|---:|
| Consecutive same species within lessons | 80 | 0 |
| Returns within three slots of a miss in that lesson | 51 | 0 |
| Same options on return in that mode | 40.3% | 13.5% |
| Maximum overdue age at day 90 across profiles | 87.8 days | 12 days |
| Off-pool choices or duplicate taxa inside questions | 0 | 0 |

| Global daily lessons | Apple before → after | Browser before → after |
|---|---:|---:|
| Beginner pending sight + ear records | 435 → 80 | 397 → 79 |
| Beginner distinct sight targets | 321 → 108 | 321 → 108 |
| Persistent learner top five appearances | 257 → 105 | 36 → 93 |
| Advanced profile Beginner encounters in last 300 | 171 → 17 | 162 → 13 |
| Group guessing accuracy | 33.4% → 27.5% | 36.6% → 26.5% |
| Chance based on option count | 28.7% → 26.3% | 25% → 25% |

Daily lessons prioritize the earliest due window and reserve discovery slots at one in two, four or eight attempts per modality depending on queue size. Free practice retains its discovery cadence. Repeated misses rest in lessons until 30 more attempts in that mode or six days, subject to available alternatives. Explicit reviews still use the stored due date. New birds can start at Intermediate after at least 30 attempts with 85% accuracy in that mode. This changes question presentation without awarding mastery.

The extra reviews mean less breadth and more concentration for some profiles, particularly on web. The repeat guard relaxes for very small pools. The simulation measures selection behavior, not human memory gains. Recheck with real activity before further tuning.
