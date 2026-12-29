"""Shows the open scoring findings. Each line prints what is expected and what the analyzer gives."""
from synth import *

base = clip('six squats', reps=6)
cases = [('starts standing', '6 reps', base)]
for late in (0.0, 0.2, 0.4, 0.6):
    first = 30 + int(late * 96)  # one rep and its pause last 96 frames
    cases.append((f'same clip, starting {late:.0%} into rep 1', '5 or 6 reps', dict(base, frames=base['frames'][first:])))
for thigh in (80, 85, 95, 105, 115):
    deep = thigh > 90
    cases.append((f'thigh {thigh} deg ({"below" if deep else "above"} parallel)', 'deeper never scores lower', clip('depth', thigh=thigh)))
for thigh in (62, 68, 74, 100):
    cases.append((f'front view, thigh {thigh} deg', '5 reps', clip('front', thigh=thigh, yaw=90)))
for yaw in (0, 40, 50, 60, 90):
    cases.append((f'knees caving in (0.7), camera at {yaw} deg', 'flagged from 40 deg up, same in app and web', clip('valgus', knee_ratio=.7, yaw=yaw)))
app, web = run([c for _, _, c in cases], 'known')
for i, (name, expected, _) in enumerate(cases):
    print(f'{name}\n    expected  {expected}\n    app       {s1(app[i])}')
    if web: print(f'    web       {s1(web[i])}')
