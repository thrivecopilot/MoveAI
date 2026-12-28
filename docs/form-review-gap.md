# Form review: gap assessment (Phase 0)

Assessed 2026-12-28 against `main` (8eb6943) and `ui-modernization` (eb58240, PR #2). No app code was changed.
Line numbers are for `main`. The playback, overlay and extraction code cited here has the same logic on both branches; exceptions are noted.

## Result

Gaps 1 to 4 are confirmed. Gap 5 is wrong for imported videos and right, and worse than described, for videos recorded in the app. Gaps 6 to 8 are confirmed in code. On the clips tested, gap 7 has a visible effect and a larger input for gap 6 did not help (see Mac results).

**The planned fix for gap 5 needs to change.** Pose timestamps are saved as whole seconds (`.iso8601` at `MoveAI/Core/Models/Session.swift:345`), so in a reopened session about 30 poses share each timestamp. Looking poses up by timestamp, as the handoff suggests, would make the skeleton jump once a second. The Phase 1 design below avoids this.

| # | Gap | Verdict | Size | Risk |
|---|---|---|---|---|
| 1 | Skeleton steps behind the body | Confirmed | M | Medium |
| 2 | Skeleton jumps | Confirmed | S | Low |
| 3 | Joints shake | Confirmed, measured | S | Low |
| 4 | Scrubbing sticks | Confirmed in code | S | Low |
| 5 | Pose drifts from the video | Imported: rejected. Recorded in the app: confirmed | M | Medium |
| 6 | Weak joints on small bodies | Input size confirmed. Larger input did not help | M | High: scores move |
| 7 | Wrong person | Confirmed, seen on one clip | M | High: scores move |
| 8 | Busy screen | Confirmed in code | L | Medium |

## Evidence and fix

Paths: `VideoPlayerView.swift`, `PlaybackControlsBar.swift`, `VideoTimelineView.swift` and `VideoReviewLayoutView.swift` are in `MoveAI/Features/Sessions/`. `VideoProcessor.swift`, `PoseExtractor.swift` and `PoseAnalysisService.swift` are in `MoveAI/Core/Services/`.

### 1. Skeleton steps behind the body

- `VideoPlayerView.swift:493-502`: the time observer fires every 0.1 s and is the only thing that moves the overlay during playback. A 30 fps video shows about 3 frames for each overlay step.
- `VideoPlayerView.swift:446`: `currentTime` is `@Published`, and `VideoReviewLayoutView.swift:62,238` observes it, so each tick also re-evaluates the whole review screen. Raising the observer rate would multiply that work.
- Fix: a small overlay view with its own `CADisplayLink`, which reads the player's time and redraws only the skeleton. `currentTime` stays at 10 updates a second for the timeline and cues.

### 2. Skeleton jumps

- `VideoPlayerView.swift:335-352`: `currentPose` returns one stored frame by index, with no interpolation.
- Fix: `PoseTrack.pose(at:)` interpolates each joint between the two nearest samples. It does not bridge long gaps.

### 3. Joints shake

- `VideoPlayerView.swift:197,242,293` pass stored poses straight to `PoseOverlayView`. Smoothing is only in the analyzers, for example `SquatAnalyzer.swift:182`.
- The measurements below show smoothing cuts median jitter by about two thirds.
- Fix: smooth once when the track is built, for drawing only.

### 4. Scrubbing sticks

- `VideoTimelineView.swift:178-183` calls `onSeek` for each drag change, and `PlaybackControlsBar.swift:41` sends each one to `performSeek`.
- `VideoPlayerView.swift:561-587` starts a new `player.seek` each time. AVPlayer cancels the seek in progress when a new one arrives.
- `VideoPlayerView.swift:577` ignores every completion except the newest. The thumb and skeleton therefore also wait until the finger slows down.
- Fix: a small seek type with one seek in flight and the newest target kept. The end of the drag is always an exact seek.

### 5. Pose drifts from the video

**Imported videos: rejected.** `VideoProcessor.swift:175-176` samples at exactly 30 a second, so sample `i` is at `i / 30` s. `VideoPlayerView.swift:343` changes the rate only when it differs from 30 by more than 1, so lookup normally uses 30. The error is under one sample.

**Recorded in the app: confirmed.** Three causes:

- `PoseAnalysisService.swift:18` skips camera frames while Vision is busy, so samples are not evenly spaced. The index formula assumes they are.
- `PoseAnalysisService.swift:82,123` keeps only the last 1000 poses. In a longer recording the first poses are gone, but the overlay stretches the rest over the full video.
- The timestamps are clock times taken when Vision finishes, not video times. After saving they also lose their fraction of a second.

Fix: `PoseTrack` works out the time of each sample.

- Imported: the start of the video frame nearest to `frameIndex / 30`, which is the frame that extraction used. Phone videos have uneven frame times, so `frameIndex / 30` alone can be one frame off.
- Recorded in the app: clock time relative to the end of the recording. When saved timestamps repeat, samples are spread evenly inside each second. This is an estimate, and can be off by a fraction of a second.

Exact times for recordings need video time stored at capture. That changes saved data and possibly scores, so it is not in Phase 1.

### 6. Weak joints on small bodies

- `VideoProcessor.swift:186-190` fits frames inside 640 x 480 before Vision.
- The result depends on how the file stores rotation. A phone video stored sideways becomes 640 x 360. A file stored upright, like the 1080 x 1920 clips in this repo, becomes only 270 x 480.
- Fix belongs to Phase 3, because it changes analysis input.

### 7. Wrong person

- `PoseExtractor.swift:75`, `VideoProcessor.swift:282` and `PoseAnalysisService.swift:48` take the first Vision result. (On `ui-modernization` the last one is at line 29.)
- Fix belongs to Phase 3, because it changes analysis input.

### 8. Busy screen

- `VideoReviewLayoutView.swift` stacks a top bar, cue card, playback bar and a three-tab sheet over the video. `ui-modernization` restyles these and adds a share menu.
- Fix belongs to Phase 2.

## Measurements

Vision poses are the device cache already in `MoveAITests/TestVideos/cache_device` (640 x 480 path). MediaPipe poses are from the handoff `poses/` folder. This covers the 18 Muay Thai clips. The front squat clips are under Mac results.

Values are the median across clips, divided by torso length. Smoothing is the prototype's median of 3 plus small Gaussian.

| Measure | Vision, raw | Vision, smoothed | MediaPipe, raw |
|---|---|---|---|
| Jitter, median second difference | 0.016 | 0.005 | 0.011 |
| Jitter, 95th percentile | 0.097 | 0.027 | not computed |
| Distance to MediaPipe | 0.069 | 0.069 | |

- Vision joints absent (shoulder, hip, knee, ankle, wrist): median 0.2%, worst clip 2.5%. At the overlay's 0.3 confidence cut-off, the worst clip is 7.0%.
- Up to two frames of delay leaves a wrist up to 0.20 torso lengths behind on fast punches (95th percentile, median clip), and up to 0.50 for an ankle in the worst kick clip. The 0.1 s step can be about one frame worse than this.
- Smoothing moves fast wrists and ankles by about 0.05 torso lengths at the 95th percentile, so strike peaks are drawn slightly short.

With smoothing, Vision is steady enough on these clips to fix the overlay without a new pose model. MediaPipe would also get steadier with smoothing, so this does not rank the two models. It does not test small bodies, crowded gyms or squats.

## Also found

- **There is no speed control.** Nothing in the app sets the playback rate, so 0.25x cannot be reached today. The speed button is a Phase 2 item. Phase 1 can add the rate to `PlaybackController` and test the overlay at 0.25x without adding a button.
- **At the end of a video the skeleton stays on the last pose while the video returns to the first frame.** `VideoPlayerView.swift:546-547` seeks to zero without updating `currentTime`. Small, and in the same code, so Phase 1 should fix it.
- **PR #2 now changes how pose times are saved.** Commit 809c37d on `ui-modernization` (2026-12-28) saves fractions of a second and fixes the highlight export for sessions saved earlier in whole seconds. If it stays, new recordings keep exact clock times. Sessions already saved still have whole seconds, so `PoseTrack` handles both and does not depend on that commit.

## Phase 1 plan

1. `SeekCoordinator`: seek logic with no AVFoundation dependency, plus unit tests.
2. `PoseTrack`: sample times, smoothing and interpolation, plus unit tests. Tests include whole-second timestamps, trimmed recordings, gaps and missing joints.
3. Display-link overlay, used by all three places that draw the skeleton. It follows the player's time during playback, pause and scrubbing.
4. Reset at the end of playback, and a rate setting with no button.

Analyzers, extraction and saved pose data stay unchanged, so scores should not move. The regression scripts must confirm that.

**Base branch:** `ui-modernization` is recommended. It is the open PR #2, it is what is checked out on the Mac, and it changes the same review files. Starting from `main` means resolving those conflicts later.

## Mac results

Run on 2026-12-28 on `ui-modernization` at 4225df4, with Vision on macOS, not on an iPhone.

- The app builds. Of 242 unit tests, 228 passed, 14 were skipped and none failed.
- The review screenshots use a scenario with no video, so they show nothing about the skeleton.

Values are percentages of torso length, at 640 x 480 → 1280 x 1280. Distance is to raw MediaPipe poses.

| Clip | Jitter, raw | Jitter, smoothed | Joints absent | Distance, raw |
|---|---|---|---|---|
| Squat side | 2.4 → 2.4 | 0.5 → 0.5 | 9.3% → 11.7% | 10.7 → 9.8 |
| Squat front | 1.3 → 1.2 | 0.3 → 0.3 | 0.0% → 0.6% | 6.8 → 6.9 |
| Squat diagonal | 1.7 → 1.5 | 0.4 → 0.3 | 0.1% → 0.6% | 7.4 → 8.7 |
| jab_only | 1.8 → 1.8 | 0.6 → 0.6 | 0.4% → 0.3% | 6.6 → 6.7 |
| cross_only | 2.3 → 2.3 | 0.6 → 0.6 | 2.4% → 1.8% | 6.0 → 6.0 |
| roundhouse_clean | 1.9 → 1.9 | 0.6 → 0.6 | 1.5% → 1.2% | 7.5 → 7.5 |
| right_round_kick | 3.2 → 3.2 | 1.0 → 1.0 | 2.7% → 2.9% | 7.4 → 7.3 |

- **Gap 6:** the larger input gave no clear gain on these seven clips.
- **Gap 7 is real.** In the first 5.3 s of the side squat, Vision was more than half a torso from MediaPipe in 58 of 185 compared frames (45 at the larger size). In the frames checked by eye, Vision was on a rower in the background. Vision saw more than one body in 50 of those 58 frames, so picking the largest or tracked person may help. That was not tested.
- Phase 1 cannot fix gap 7. The skeleton will follow whichever person Vision picked.
