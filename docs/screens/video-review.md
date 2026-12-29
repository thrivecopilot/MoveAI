Video Review Screen Requirements

Flow
1. Train: pick a movement, then record or choose a video.
2. The clip opens in `VideoReviewLayoutView`. Old clips open from Train, Trends and History.

What is on the video
1. The video covers the entire screen and stays dark in light mode.
2. One fault and one cue at a time. The most important fault comes first.
3. Yellow means "fix this" and nothing else: dots on the timeline, and the joint while the fault is happening.
4. The timeline is the movement itself: hip height, or reach for strikes. Drag to scrub, tap a dot to play that rep.
5. Right side: score, body lines, whole picture, speed.
6. The clip starts by itself and loops, unless Reduce Motion is on or video autoplay is off.

Details
1. Swipe up, tap the score, or tap Details.
2. The card slides over the video, which keeps its size and place. "Watch rep 2" closes the card, plays into the fault at quarter speed and holds.
3. Close leaves the review from either state.

Files
1. MoveAI/Features/Sessions/VideoReviewLayoutView.swift
2. MoveAI/Features/Sessions/ReviewDetailsView.swift
3. MoveAI/Features/Sessions/ReviewTimeline.swift, ReviewTimelineView.swift
4. MoveAI/Features/Sessions/VideoPlayerView.swift, SyncedPoseOverlayView.swift
5. MoveAI/Features/Coaching/ (faults, wording, body drawing, stills)
