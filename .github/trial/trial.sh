#!/bin/bash
# Runs the built app against a pretend switcher and a pretend second display.
cd "$(dirname "$0")/../.."
S="$HOME/Library/Application Support/CueVideo"; mkdir -p "$S"
clang -fobjc-arc -framework Cocoa .github/trial/vdisplay.m -o /tmp/vdisplay || exit 1
swift .github/trial/movie.swift /tmp/once.mp4 8; swift .github/trial/movie.swift /tmp/loop.mp4 2; ls -l /tmp/*.mp4
python3 -u Tools/fake_atem.py > /tmp/atem.log 2>&1 &
rm -f /tmp/display-id; /tmp/vdisplay & VD=$!
for i in $(seq 20); do [ -s /tmp/display-id ] && break; sleep 0.5; done
ID=$(cat /tmp/display-id)
cat > "$S/config.json" <<J
{"atemHost":"127.0.0.1","sources":[{"input":1,"label":"Wide"},{"input":2,"label":"Left"},{"input":5,"label":"Bumpers"}],
 "freeshow":{"host":"10.0.0.60","input":3,"bumpers":[{"name":"Old one","path":"/x.mp4"}]},
 "bumperScreen":{"on":true,"display":"$ID","displayName":"Pretend ATEM","input":5,"bumpers":[{"name":"Welcome","path":"/tmp/once.mp4"},{"name":"Countdown","path":"/tmp/loop.mp4","loop":true},{"name":"Gone","path":"/tmp/gone.mp4"}]}}
J
call() { A="$2"; [ -n "$A" ] || A='{}'; curl -s -m 25 -H "X-CueVideo-Token: $(cat "$S/control-token")" -H 'Content-Type: application/json' -d "{\"name\":\"$1\",\"arguments\":$A}" http://127.0.0.1:9911/call; echo; }
st() { sleep 0.3; call get_status | python3 -c "
import json,sys
t=json.dumps(json.load(sys.stdin)); d=json.loads(t)
out={}
def f(o):
    if isinstance(o,str) and o.startswith('{'): o=json.loads(o)
    if isinstance(o,dict):
        for k,v in o.items():
            if k in('live','next','phase','playing','problem','screen_problem','in_transition') and k not in out: out[k]=v.get('input',v) if isinstance(v,dict) else v
            f(v)
    elif isinstance(o,list):
        for v in o: f(v)
f(d); print('STATE $1', out or t[:300])"; }
shot() { screencapture -x -D $1 /tmp/$2.png && sips -Z ${3:-480} -s format jpeg /tmp/$2.png --out /tmp/$2.jpg >/dev/null && echo "IMG $2 $(base64 -i /tmp/$2.jpg | tr -d '\n')"; }
open "Cue Live.app"; sleep 8
st idle; shot 1 operate 1400; shot 2 idle2
echo "-- missing file"; call play_bumper '{"bumper":"Gone"}'; st after-missing
echo "-- plays once"; call play_bumper '{"bumper":"Welcome"}'; st playing; sleep 1.5; shot 2 playing2; shot 1 operate-playing 1400
sleep 8; st ended; shot 2 after2
echo "-- loop, switch, stop"; call play_bumper '{"bumper":"Countdown"}'; sleep 5; st looping; shot 2 loop2
call play_bumper '{"bumper":"Welcome"}'; st switched; call stop_bumper; sleep 3; st stopped
echo "-- stop during the fade in"; call play_bumper '{"bumper":"Countdown"}'; call stop_bumper; sleep 4; st stopped-early
echo "-- unplugged"; call play_bumper '{"bumper":"Countdown"}'; sleep 2; kill $VD; sleep 5; st unplugged; shot 1 unplugged 900
echo "-- plugged back, then quit mid-bumper"; /tmp/vdisplay & sleep 5; st replugged; call play_bumper '{"bumper":"Countdown"}'; sleep 2
osascript -e 'tell application "Cue Live" to quit'; sleep 5; pgrep -x CueVideo && echo "STILL OPEN" || echo "closed"
echo "-- FreeShow, as before"; python3 -u Tools/fake_freeshow.py > /tmp/freeshow.log 2>&1 & sleep 1
python3 - "$S/config.json" <<'P'
import json,sys
c=json.load(open(sys.argv[1])); c["bumperScreen"]["on"]=False; c["freeshow"].update(host="127.0.0.1",input=2); json.dump(c,open(sys.argv[1],"w"))
P
curl -s -m 5 -w ' curl took %{time_total}s, %{http_code}\n' -d '{"action":"get_cleared"}' http://127.0.0.1:5506/
curl -sL -o /tmp/old.zip https://github.com/eugeno191-cloud/cueline-downloads/releases/download/cue-live/Cue-Live-mac.zip; mkdir -p /tmp/old; ditto -x -k /tmp/old.zip /tmp/old
for APP in "/tmp/old/Cue Live.app" "Cue Live.app"; do
  echo "---- $(defaults read "$(cd "$APP"; pwd)/Contents/Info" CFBundleShortVersionString)"
  open "$APP"; sleep 8; st freeshow-idle
  for n in 1 2; do call play_bumper '{"bumper":"Old one"}'; sleep 2; st "freeshow-playing-$n"; done
  call stop_bumper; sleep 5; st freeshow-stopped
  osascript -e 'tell application "Cue Live" to quit'; sleep 4; pgrep -x CueVideo && echo "STILL OPEN"
  echo "freeshow heard:"; cat /tmp/freeshow.log | cut -d' ' -f1 | uniq -c; : > /tmp/freeshow.log
done
echo "== switcher"; grep -E 'CPvI|DAut|CPgI|DCut|CTPs' /tmp/atem.log
echo "== bumpers.log"; cat ~/Library/Logs/CueVideo/bumpers.log
defaults write org.localchurch.cuelive setupPage keys
CUEVIDEO_HOST=127.0.0.1 CUEVIDEO_VIEW=engineer:setup "Cue Live.app/Contents/MacOS/CueVideo" > /tmp/setup.log 2>&1 & sleep 7; shot 1 setup 1500; kill %% 2>/dev/null
ls ~/Library/Logs/DiagnosticReports 2>/dev/null
exit 0
