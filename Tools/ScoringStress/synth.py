"""Makes squat pose clips with known reps, depth, lean and camera angle, and runs them
through the app's SquatAnalyzer. Set WEB_DIR to a checkout with prototype/move-analyzer
to run the web engine on the same poses."""
import json, math, os, random, subprocess
D=math.radians
def pose(d,p):
    """d 0..1 squat progress -> 3D joints {name:(fwd,lat,up)} metres"""
    sh,fe,to=p['shin'],p['femur'],p['torso']
    a=D(p['stand_shin']+(p['shin_ang']-p['stand_shin'])*d); t=D(3+(p['thigh']-3)*d); l=D(p['stand_lean']+(p['lean']-p['stand_lean'])*d)
    J={}
    for s,sg in(('left',1),('right',-1)):
        st=p['stance']/2; kl=st*(1-(1-p['knee_ratio'])*d) 
        J[s+'Ankle']=(0,sg*st,.08+p['heel']*d)
        kx,ku=sh*math.sin(a),.08+p['heel']*d+sh*math.cos(a); J[s+'Knee']=(kx,sg*kl,ku)
        hx,hu=kx-fe*math.sin(t),ku+fe*math.cos(t); J[s+'Hip']=(hx,sg*.10,hu)
        sx,su=hx+to*math.sin(l),hu+to*math.cos(l); J[s+'Shoulder']=(sx,sg*.19,su)
        J[s+'Elbow']=(sx+.05,sg*.28,su-.2); J[s+'Wrist']=(sx+.1,sg*.25,su-.02)
    m=lambda n:tuple((J['left'+n][i]+J['right'+n][i])/2 for i in range(3))
    J['root']=m('Hip'); J['neck']=m('Shoulder'); n=J['neck']; J['nose']=(n[0]+.08,0,n[2]+.2)
    return J
BASE=dict(shin=.43,femur=.43,torso=.50,stand_shin=3,stand_lean=4,shin_ang=30,thigh=100,lean=35,stance=.40,knee_ratio=1.0,heel=0)
def clip(name,reps=5,fps=30,rep_s=2.4,pause=.8,lead=1.0,tail=1.0,yaw=0,aspect=9/16,fill=.6,cx=.5,cy=.15,noise=.004,conf=.9,far=.55,seed=1,per=None,camfn=None,mirror=False,keepfn=None,swap=0.0,bottom_hold=.15,partial_return=1.0,**kw):
    rnd=random.Random(seed); p=dict(BASE,**kw); T=lead+reps*(rep_s+pause)-pause*(reps>0)+tail
    fr=[]; H=1.75; n=int(T*fps)
    for i in range(n):
        t=i/fps; d=0; q=p; u=t-lead
        if u>=0:
            r=int(u//(rep_s+pause)); v=u-r*(rep_s+pause)
            if r<reps and v<rep_s:
                x=v/rep_s; h=bottom_hold/rep_s/2
                if x<.5-h: d=(1-math.cos(math.pi*x/(.5-h)))/2
                elif x>.5+h: d=(1+math.cos(math.pi*(x-.5-h)/(.5-h)))/2
                else: d=1
                if per: q=dict(p,**per(r))
            if partial_return<1 and 0<=r<reps and (v>=rep_s/2) : d=max(d,1-partial_return)
            if partial_return<1 and 0<r<reps and v<rep_s/2: d=max(d,1-partial_return)
        J=pose(d,q); k={}
        z,ox,oy=1,0,0
        if camfn: z,ox,oy=camfn(t)
        c,s=math.cos(D(yaw)),math.sin(D(yaw)); sc=fill/H*z
        for nme,(f,l,up) in J.items():
            x=(f*c+l*s)*sc/aspect+cx+ox; y=up*sc+cy+oy
            jn=noise*(1.0)
            x+=rnd.gauss(0,jn)*fill/aspect; y+=rnd.gauss(0,jn)*fill
            if mirror: x=1-x
            cf=conf
            # far-side joints (left when camera on right) less sure in side view
            if abs(yaw)<30 and nme.startswith('left'): cf=far
            k[nme]=[round(x,5),round(y,5),cf]
        if swap and rnd.random()<swap:
            k={(('right'+a[4:]) if a.startswith('left') else ('left'+a[5:]) if a.startswith('right') else a):v for a,v in k.items()}
        if keepfn: k=keepfn(i,t,k)
        fr.append(dict(i=i,t=t,k=k))
    return dict(name=name,aspect=aspect,frames=fr)
HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.environ['STRESS_OUT']
def run(cases, tag='x'):
    """Returns (app results, web results or None)."""
    src = f'{OUT}/{tag}.json'
    with open(src, 'w') as f: json.dump(cases, f)
    subprocess.run([os.environ['STRESS_BIN'], src, f'{OUT}/{tag}.app.json'], check=True, stdout=subprocess.DEVNULL)
    app, web = json.load(open(f'{OUT}/{tag}.app.json')), None
    if os.environ.get('WEB_DIR'):
        subprocess.run(['node', f'{HERE}/web.mjs', src, f'{OUT}/{tag}.web.json'], check=True)
        web = json.load(open(f'{OUT}/{tag}.web.json'))
    return app, web
def s1(r):
    if r is None: return '-'
    if 'error' in r: return 'ERR '+r['error'][:60]
    R=r['reps']; 
    from collections import Counter
    fb=Counter(f"{f['kind'].replace('squat.','')}/{f['sev'][:4]}" for f in r['fb'])
    return f"score {r['score']:.0f} {r['view']} reps {len(R)} full {sum(x['full'] for x in R)} atD {sum(x['atDepth'] for x in R)} max% {[round(x['maxDepth']) for x in R][:5]} {dict(fb)}"
