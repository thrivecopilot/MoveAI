# Form review handoff for MoveAI

A web prototype ("Form review") has a better video review than the app. Bring the parts that matter into MoveAI, in Swift, with Apple frameworks only.

The prototype is a reference for behavior and look. Do not wrap it in a web view. Do not copy its coaching limits: they were set on one person and one camera position.

App facts below were read from commit 8eb6943 (2026-11-28). Check them first, because local code can be newer.

## What is in this folder

| Path | Use |
|---|---|
| `prototype/app.js` | Player, overlay, timeline, details sheet. See `frame()`, `body()`, `timeline()`, `seek()`, `setSheet()`. |
| `prototype/engine.js` | `clean()` smooths poses. `poseAt()` interpolates between frames. |
| `prototype/pose.js` | MediaPipe settings and sample rate. |
| `prototype/moves.js`, `rules.js` | Checks and wording for each movement. Background only. |
| `screens/` | Target look, 390 x 760 points. |
| `poses/` | MediaPipe Pose Landmarker (Full) output for 21 repo clips. |

Pose file format: `{w, h, frames: [{t, p}]}`. `t` is seconds. `p` has 17 points, each `[x, y, confidence]`, from 0 to 1, with y down. Order: nose, left/right shoulder, elbow, wrist, hip, knee, ankle, heel, toe. (Vision uses y up, and has no heel or toe.) These poses are a comparison, not ground truth.

## Known gaps, with likely causes

| # | What the user sees | App today | Prototype |
|---|---|---|---|
| 1 | Skeleton steps behind the body | `PlaybackController` updates `currentTime` every 0.1 s, so the overlay moves about 10 times a second | Draws on each screen refresh |
| 2 | Skeleton jumps | `currentPose` takes one frame by index | Interpolates between the two nearest frames by time |
| 3 | Joints shake | The overlay draws raw poses. Smoothing exists only in the analyzers | Median of 3, then a small Gaussian, for each joint |
| 4 | Scrubbing sticks | `PlaybackControlsBar` calls `performSeek` for each drag event. Each new seek cancels the one before it | One seek at a time. When it ends, go to the newest finger position |
| 5 | Pose can drift from the video | Frame index = time x (count / duration) | Looks up the pose by its timestamp |
| 6 | Weak joints on small bodies | Frames are scaled to fit 640 x 480 before Vision. A portrait phone video becomes about 640 x 360 | The model gets the full frame and finds the body first |
| 7 | Wrong person in a busy gym | Takes the first Vision result | One pose, tracked between frames |
| 8 | Busy screen | Tabs, bars and panels over the video | One fault, one cue, four buttons, one timeline |

Gaps 1 to 5 are in playback and drawing. They do not need a new pose model. Fix them first.

## Phase 0: assess. No app code changes

1. Read this file, `PROJECT_RULES.md`, `docs/screens/video-review.md`, `tasks/lessons.md` and the screens here.
2. Confirm or reject each gap above. Give file and line.
3. Capture the app's current review screens: `bash scripts/capture_screenshots.sh --only video-review`.
4. Extract Vision poses for the same clips with `Tools/MoveAICLI`. Compare them with `poses/`:
   - jitter: median size of the second difference of each joint, divided by torso length
   - missing joints: share of frames where shoulder, hip, knee, ankle or wrist is absent
   - agreement: median distance between the two models, divided by torso length
   Do this for 640 x 480 and for a larger input, and with and without smoothing.
5. Write `docs/form-review-gap.md`: each gap, evidence, fix, size (S, M, L), risk. Then stop and ask for a decision.

## Phase 1: playback and overlay

- Put the seek logic in a small type with tests: one seek in flight, newest target wins, exact seek at the end of the drag.
- Drive the overlay from `CADisplayLink` while the video plays. Do not publish `currentTime` 60 times a second to the whole view tree.
- Add a pure `PoseTrack` type: smooth once, then `pose(at: seconds)` with interpolation. Unit test it.
- Keep analysis input unchanged, so scores do not move. Run the regression scripts to prove it.

Done when: the skeleton stays on the body at 1x and 0.25x, a fast drag shows new frames all the time, and existing tests pass.

## Phase 2: the review screen

- Video fills the screen, plays at once, and loops. Tap to pause.
- On the video: movement name, one fault, its cue, score, overlay button, fit button, speed button, timeline.
- Timeline draws the movement signal (hip height, reach). Dots mark faults. Tap a dot to play that rep.
- Zoom to the body from the pose bounds, and keep it clear of the controls.
- Swipe up for details. The video moves to the top and keeps playing. Half and full height.
- Details: one fault open at a time. Other sections stay closed.
- "Watch rep 3" plays into the fault in slow motion and holds there.
- Keep the app's own type, color and accessibility rules. Support Dynamic Type, VoiceOver and Reduce Motion.
- Update `docs/screens/video-review.md` and the structural snapshots on purpose, in their own commit.

## Phase 3: pose model. Decide with data

First test Vision with a larger input and with the largest or tracked person. Move to MediaPipe for iOS only if Phase 0 numbers show a clear gain after smoothing. It breaks the "no external dependencies" rule in `PROJECT_RULES.md`, adds app size, and means that all analyzer limits need a new check. Ask before you add it.

## Working rules

- One branch and one pull request for each phase. Small commits.
- There are no GitHub Actions minutes. Run tests on this Mac.
- Compare screenshots with `screens/` after each UI change, and list what still differs.
- This folder is reference material. Do not add it to the Xcode target. Delete it when the work is complete.
