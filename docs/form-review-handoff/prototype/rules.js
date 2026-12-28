// Coaching rules. Change numbers and words here. No other file needs an edit.
// Angles are in degrees. Depth is hip height above the knee, as a share of thigh length (0 = level).
export const LIMITS = {
  depthGood: 0.06,      // hip at or below this: full depth
  depthMiss: 0.20,      // hip above this: clearly high
  leanWatch: 10,        // torso leans this much more than the target
  leanFix: 18,
  hipsWatch: 6,         // torso tips forward this much as the lifter starts up
  hipsFix: 12,
  caveWatch: 0.12,      // knees move in by this share of stance width
  caveFix: 0.22,
  shiftWatch: 0.09,     // hips move sideways by this share of leg length
  shiftFix: 0.15,
  dropSeconds: 0.7,     // descent faster than this
  shinTarget: 33        // shin angle of the target pose at the bottom
};
// Limits for the other movements. Lengths are shares of torso length, unless noted.
export const LIM = {
  dlHips: [8, 15], dlBar: [.2, .3], dlLock: [165, 155], dlBack: [-8, -14],          // degrees, share of leg, degrees, degrees
  bpHigh: [105, 120], bpStack: [14, 24], bpLock: [155, 145], bpDrop: .6,             // degrees, seconds
  guard: [.02, .2], pull: [-.38, -.6], back: [.42, .75], push: [.4, .55],            // below chin, behind chest, below shoulder, seconds
  lean: [23, 32], hip: [.55, .38],                                                  // degrees, rear hip ahead of rear foot
  turn: [.215, .1], arm: [.4, .15],                                                  // hip width shown, arm travel
  cad: [160, 148], over: [.34, .45], runLean: [2, 16]                                // steps a minute, share of leg, degrees
};
// The movement menu. "checks" names the faults above. "samples" are clips beside the page.
export const MOVES = {
  squat: { name: 'Squat', group: 'Lifting', unit: 'rep', variants: ['Front squat', 'Back squat', 'Goblet squat'], phase: ['down', 'bottom', 'up'], curve: 'Hip height', guide: 'Body + target', checks: ['depth', 'hips', 'lean', 'cave', 'shift', 'drop'], fps: 12, samples: [['sample', 'Front squat']] },
  deadlift: { name: 'Deadlift', group: 'Lifting', unit: 'rep', variants: ['Conventional', 'Sumo', 'Romanian'], phase: ['pull', 'lockout', 'lower'], curve: 'Bar height', guide: 'Body + bar path', checks: ['dl_hips', 'dl_bar', 'dl_lock', 'dl_back'], fps: 12, samples: [], limit: 'The camera cannot measure a rounded back, because the pose model has no points on the spine.' },
  bench: { name: 'Bench press', group: 'Lifting', unit: 'rep', variants: ['Flat', 'Incline', 'Close grip'], phase: ['down', 'chest', 'press'], curve: 'Bar height', guide: 'Body + bar path', checks: ['bp_high', 'bp_stack', 'bp_lock', 'bp_drop'], fps: 12, samples: [] },
  jab: { name: 'Jab', group: 'Muay Thai', unit: 'jab', variants: ['Jab'], phase: ['out', 'impact', 'return'], curve: 'Reach', guide: 'Body + hand path', checks: ['st_guard', 'st_pull', 'st_return', 'st_push', 'st_lean'], fps: 24, samples: [['jab_fault', 'Rear hand drops'], ['jab_clean', 'Clean']] },
  cross: { name: 'Cross', group: 'Muay Thai', unit: 'cross', variants: ['Cross'], phase: ['out', 'impact', 'return'], curve: 'Reach', guide: 'Body + hand path', checks: ['cr_hip', 'st_lean'], fps: 24, samples: [['cross_fault', 'Overreach'], ['cross_clean', 'Clean']] },
  kick: { name: 'Round kick', group: 'Muay Thai', unit: 'kick', variants: ['Round kick'], phase: ['swing', 'impact', 'return'], curve: 'Foot height', guide: 'Body + foot path', checks: ['kk_turn', 'kk_arm'], fps: 24, samples: [['kick_fault', 'No hip turn'], ['kick_clean', 'Clean']] },
  run: { name: 'Running', group: 'Running', unit: 'step', variants: ['Easy run', 'Fast run'], phase: ['swing', 'landing', 'push'], curve: 'Stride width', guide: 'Body + foot path', checks: ['rn_cad', 'rn_over', 'rn_lean'], fps: 24, samples: [] }
};
export const plural = (m, n) => n === 1 ? MOVES[m].unit : MOVES[m].unit + (m === 'cross' ? 'es' : 's');
// Points taken from a rep.
export const POINTS = { fix: 25, watch: 10 };

export const ISSUES = {
  // ---------- Deadlift ----------
  dl_hips: {
    title: 'Hips rise first', order: 0, part: ['shoulder', 'hip'], views: ['side', 'angle'],
    why: 'The hips go up before the bar moves with them. The lift becomes all back.',
    cue: 'Push the floor away.',
    drills: [['Pause deadlift at the knee', '3 sets of 3. Hold 2 seconds below the knee.'], ['Slow-start deadlift', '3 sets of 3. Take 3 seconds from the floor to the knee.']]
  },
  dl_bar: {
    title: 'Bar moves away from you', order: 1, part: ['shoulder', 'elbow', 'wrist'], views: ['side'],
    why: 'The bar is in front of the middle of your foot, so it feels heavier.',
    cue: 'Drag the bar up your legs.',
    drills: [['Band-pulled deadlift', '3 sets of 5. Pull the bar back against the band.'], ['Straight-arm pulldown', '3 sets of 10.']]
  },
  dl_lock: {
    title: 'The lift stops before lockout', order: 1, part: ['shoulder', 'hip', 'knee'], views: ['side', 'angle'],
    why: 'The hips and knees are not straight at the top.',
    cue: 'Stand tall and squeeze.',
    drills: [['Hip thrust', '3 sets of 8. Hold the top for 1 second.'], ['Rack pull', '3 sets of 5 from the knee.']]
  },
  dl_back: {
    title: 'You lean back at the top', order: 2, part: ['shoulder', 'hip'], views: ['side'],
    why: 'The shoulders go behind the hips after the lift is complete.',
    cue: 'Ribs down at the top.',
    drills: [['Dead bug', '3 sets of 8 on each side.'], ['Hip thrust', '3 sets of 8. Stop when the hips are level.']]
  },
  // ---------- Bench press ----------
  bp_high: {
    title: 'The bar stops high', order: 1, part: ['shoulder', 'elbow'], views: ['side', 'angle', 'front'],
    why: 'The elbows do not bend far enough for the bar to reach the chest.',
    cue: 'Touch the shirt.',
    drills: [['Pause bench press', '3 sets of 4. Hold 1 second on the chest.'], ['Dumbbell press', '3 sets of 8 through the full range.']]
  },
  bp_stack: {
    title: 'Wrist is not over the elbow', order: 0, part: ['elbow', 'wrist'], views: ['side'],
    why: 'The forearm leans at the bottom, so some of your force is lost.',
    cue: 'Knuckles to the ceiling.',
    drills: [['Spoto press', '3 sets of 5. Stop just above the chest.'], ['Bottom-half press', '3 sets of 6 with a light bar.']]
  },
  bp_lock: {
    title: 'The press stops early', order: 2, part: ['shoulder', 'elbow', 'wrist'], views: ['side', 'angle', 'front'],
    why: 'The elbows are not straight at the top.',
    cue: 'Finish every press.',
    drills: [['Close-grip bench press', '3 sets of 6.'], ['Board press', '3 sets of 5.']]
  },
  bp_drop: {
    title: 'The bar drops too fast', order: 3, part: ['elbow', 'wrist'], views: ['side', 'angle', 'front'],
    why: 'A fast drop makes the touch point change on each rep.',
    cue: 'Row the bar down.',
    drills: [['Tempo bench press', '3 sets of 5. Take 3 seconds down.']]
  },
  // ---------- Jab, cross ----------
  st_guard: {
    title: 'Rear hand drops', order: 0, part: ['shoulder', 'elbow', 'wrist'],
    why: 'The hand that guards leaves your chin while you punch.',
    cue: 'Phone to your ear.',
    drills: [['Tennis ball under the chin hand', '3 rounds of 1 minute. Hold a ball to your cheek as you jab.'], ['Slow jab at a mirror', '3 sets of 10. Look only at the rear hand.']]
  },
  st_pull: {
    title: 'Rear hand pulls back', order: 1, part: ['shoulder', 'elbow', 'wrist'],
    why: 'The rear hand moves behind your face, like an archer who draws a bow.',
    cue: 'Glue the glove to your cheek.',
    drills: [['Jab with the rear shoulder at a wall', '3 sets of 10. The elbow must not touch the wall.'], ['Slow jab at a mirror', '3 sets of 10.']]
  },
  st_return: {
    title: 'Jab hand drops on the way back', order: 0, part: ['shoulder', 'elbow', 'wrist'],
    why: 'The hand returns below the shoulder and leaves the chin open.',
    cue: 'Same road out, same road back.',
    drills: [['Jab over a rope', '3 rounds of 1 minute. Set the rope at shoulder height.'], ['Double jab', '3 sets of 10. Return to the chin between punches.']]
  },
  st_push: {
    title: 'The punch pushes', order: 1, part: ['shoulder', 'elbow', 'wrist'],
    why: 'The hand stays on the target. A snap comes back at once.',
    cue: 'Touch a hot stove.',
    drills: [['Towel snap', '3 sets of 10. Snap a small towel with the jab.'], ['Light bag touch', '3 rounds of 1 minute. The bag must not swing.']]
  },
  st_lean: {
    title: 'You lean past your front foot', order: 0, part: ['shoulder', 'hip'],
    why: 'Your head moves over the front foot. That is easy to counter.',
    cue: 'Nose behind the knee.',
    drills: [['Step and jab', '3 sets of 10. Move the feet to close the distance.'], ['Punch from a wall', '3 sets of 10. Keep the hips near the wall.']]
  },
  cr_hip: {
    title: 'The hip does not come through', order: 0, part: ['hip', 'knee', 'ankle'],
    why: 'The rear hip stays behind, so only the arm hits.',
    cue: 'Put out the cigarette with your back foot.',
    drills: [['Hands-on-hips cross', '3 sets of 10. Turn the hip and foot with no punch.'], ['Medicine ball rotation throw', '3 sets of 6 on each side.']]
  },
  // ---------- Round kick ----------
  kk_turn: {
    title: 'The hips do not turn over', order: 0, part: ['hip', 'knee', 'ankle'],
    why: 'The kick goes up more than across, and the hips stay open.',
    cue: 'Show your back pocket to the bag.',
    drills: [['Pivot at a wall', '3 sets of 10 on each side. The heel points at the target.'], ['Slow kick with a chair', '3 sets of 5 on each side.']]
  },
  kk_arm: {
    title: 'The arm does not swing', order: 1, part: ['shoulder', 'elbow', 'wrist'],
    why: 'The arm on the kicking side stays still. The swing gives speed and balance.',
    cue: 'Throw the hand down as the leg goes up.',
    drills: [['Arm and hip swing', '3 sets of 10. No kick, only the arm and the pivot.'], ['Half-speed round kick', '3 sets of 8. Feel the hand pass the hip.']]
  },
  // ---------- Running ----------
  rn_cad: {
    title: 'Step rate is low', order: 1, part: ['hip', 'knee', 'ankle'],
    why: 'Fewer steps mean longer steps and harder landings.',
    cue: 'Quick, quiet feet.',
    drills: [['Metronome run', '4 blocks of 1 minute. Add 5% to your step rate.'], ['Fast feet on the spot', '4 sets of 20 seconds.']]
  },
  rn_over: {
    title: 'The foot lands too far ahead', order: 0, part: ['hip', 'knee', 'ankle'],
    why: 'The foot lands in front of the hips and slows you down.',
    cue: 'Land under your hips.',
    drills: [['A-skip', '3 sets of 20 metres.'], ['Short uphill run', '5 runs of 15 seconds.']]
  },
  rn_lean: {
    title: 'The torso is off its line', order: 2, part: ['shoulder', 'hip'],
    why: 'A small lean from the ankles helps. Too much or none does not.',
    cue: 'Run tall, fall forward a little.',
    drills: [['Wall lean march', '3 sets of 20 steps.'], ['Plank', '3 sets of 30 seconds.']]
  },
  // ---------- Squat ----------
  depth: {
    title: 'Hips stop above the knee', order: 1, part: ['hip', 'knee'], views: ['side', 'angle', 'front'],
    why: 'The rep ends before the hip is level with the knee.',
    cue: 'Sit down between your heels.',
    drills: [['Pause goblet squat', '3 sets of 5. Hold the bottom for 3 seconds.'], ['Box squat to parallel', '3 sets of 5. Touch the box, then stand.'], ['Ankle rock at a wall', '2 sets of 10 on each side.']]
  },
  hips: {
    title: 'Hips rise before the chest', order: 0, part: ['shoulder', 'hip'], views: ['side', 'angle'],
    why: 'The torso tips forward as you start up. The back then does work that the legs can do.',
    cue: 'Push your back up into the bar.',
    drills: [['Pause squat', '3 sets of 3. Hold 2 seconds, then rise at one speed.'], ['Tempo squat', '3 sets of 4. Take 3 seconds down and 3 seconds up.'], ['Heel-raised goblet squat', '3 sets of 8. Keep the chest tall.']]
  },
  lean: {
    title: 'Torso leans past the target', order: 2, part: ['shoulder', 'hip'], views: ['side'],
    why: 'At the bottom, the chest is lower than the target pose for your proportions.',
    cue: 'Show your chest to the wall.',
    drills: [['Front rack hold', '3 holds of 20 seconds. Keep the elbows high.'], ['Upper back extension on a roller', '2 sets of 8 slow breaths.'], ['Ankle rock at a wall', '2 sets of 10 on each side.']]
  },
  cave: {
    title: 'Knees move in', order: 0, part: ['knee', 'ankle'], views: ['front'],
    why: 'The knees come closer together as you drive up.',
    cue: 'Spread the floor with your feet.',
    drills: [['Banded goblet squat', '3 sets of 8. Push the band out for the full rep.'], ['Side-lying clam', '2 sets of 12 on each side.'], ['Split squat', '3 sets of 6 on each side.']]
  },
  shift: {
    title: 'Hips move to one side', order: 1, part: ['hip', 'ankle'], views: ['front'],
    why: 'One leg takes more of the load than the other.',
    cue: 'Press both feet down with equal force.',
    drills: [['Split squat', '3 sets of 6. Start with the weaker side.'], ['Pause squat with a light bar', '3 sets of 4. Check your position in the pause.']]
  },
  drop: {
    title: 'The descent is too fast', order: 3, part: ['hip', 'knee'], views: ['side', 'angle', 'front'],
    why: 'A fast drop makes the bottom position hard to repeat.',
    cue: 'Pull yourself down slowly.',
    drills: [['Tempo squat', '3 sets of 4. Take 3 seconds to go down.']]
  }
};
export const GOOD = {
  dl_hips: ['Hips and bar rise together', 'Your torso angle holds off the floor.'], dl_bar: ['Bar stays close', 'The bar is over the middle of your foot.'], dl_lock: ['Full lockout', 'Hips and knees are straight at the top.'], dl_back: ['Neutral finish', 'You stop when you stand tall.'],
  bp_high: ['Full range', 'The bar comes down to the chest.'], bp_stack: ['Wrist over elbow', 'The forearm is vertical at the bottom.'], bp_lock: ['Full lockout', 'The elbows are straight at the top.'], bp_drop: ['Controlled descent', 'You take time to reach the chest.'],
  st_guard: ['Rear hand guards', 'It stays at your chin.'], st_pull: ['Rear hand is quiet', 'It does not draw back.'], st_return: ['Straight return', 'The hand comes back at shoulder height.'], st_push: ['Good snap', 'The hand leaves the target at once.'], st_lean: ['Balanced', 'Your head stays behind the front foot.'],
  cr_hip: ['Hip comes through', 'The rear hip drives the punch.'], kk_turn: ['Hips turn over', 'The hips drive across the target.'], kk_arm: ['Strong arm swing', 'The arm balances the kick.'],
  rn_cad: ['Good step rate', 'Your steps are quick.'], rn_over: ['Lands under you', 'The foot lands near the hips.'], rn_lean: ['Good torso line', 'You run tall with a small lean.'],
  depth: ['Full depth', 'The hip is level with the knee, or close to it.'],
  hips: ['Hips and chest rise together', 'Your torso angle holds as you start up.'],
  lean: ['Torso matches the target', 'Your lean is in range for your proportions.'],
  cave: ['Knees stay in line', 'The knees keep their width on the way up.'],
  shift: ['Weight is even', 'The hips stay between the feet.'],
  drop: ['Controlled descent', 'You take time to reach the bottom.']
};
