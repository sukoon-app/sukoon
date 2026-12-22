# Downloads word-level timing (segments) for Mishary Alafasy (quran.com reciter id 7) for all 114 surahs.
# Output: segments/{n}.json = {"u": full-surah audio url, "v": [[from_ms, to_ms, [[word, start_ms, end_ms], ...]], ...]}
import json, os, time, urllib.request
os.makedirs("segments", exist_ok=True)
H = {"User-Agent": "sidra-bot (sidraapp.com)", "Accept": "application/json"}
URLS = ["https://api.quran.com/api/v4/chapter_recitations/7/{n}?segments=true",
        "https://api.qurancdn.com/api/qdc/audio/reciters/7/audio_files?chapter={n}&segments=true"]
ok = 0
for n in range(1, 115):
    out = f"segments/{n}.json"
    if os.path.exists(out) and os.path.getsize(out) > 200:
        ok += 1; continue
    data = None
    for u in URLS:
        try:
            j = json.loads(urllib.request.urlopen(urllib.request.Request(u.format(n=n), headers=H), timeout=40).read().decode("utf-8"))
            af = j.get("audio_file") or (j.get("audio_files") or [None])[0]
            if not af: continue
            ts = af.get("timestamps") or af.get("verse_timings") or []
            V = []
            for t in ts:
                segs = [[int(s[0]), int(s[-2]), int(s[-1])] for s in (t.get("segments") or []) if isinstance(s, list) and len(s) >= 3]
                V.append([int(t.get("timestamp_from", 0)), int(t.get("timestamp_to", 0)), segs])
            if V and af.get("audio_url"):
                data = {"u": af["audio_url"], "v": V}; break
        except Exception as e:
            print(n, u.split("/")[2], "ERR", e)
    if data:
        json.dump(data, open(out, "w"), separators=(",", ":")); ok += 1
        print(n, "ok", len(data["v"]), "verses", sum(len(x[2]) for x in data["v"]), "words")
    time.sleep(0.4)
print("done", ok)
