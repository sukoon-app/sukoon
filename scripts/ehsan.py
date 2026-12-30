# Fetches live numbers for featured Ehsan cases and writes ehsan.json (run by GitHub Actions).
import json, re, urllib.request, urllib.error, datetime
CASES = {"P84158": "https://ehsan.sa/projects/0/83160", "P84081": "https://ehsan.sa/projects/0/83082"}
# cases set by the owner from the site's control panel (public read; only the admin can write)
try:
    _r = urllib.request.Request("https://sgndqaovouvoixgtyint.supabase.co/rest/v1/site_config?key=eq.cases&select=value",
                                headers={"apikey": "sb_publishable_gn7kvN0F3jsWY1URmaeA-w_YoNVfP6u", "User-Agent": "sidra-bot"})
    _rows = json.loads(urllib.request.urlopen(_r, timeout=20).read().decode("utf-8"))
    for _c in (_rows[0]["value"] if _rows else []):
        _no, _pg = str(_c.get("no", "")).strip(), str(_c.get("page", "")).strip()
        if _no and re.match(r"^https://ehsan\.sa/(projects|orphans)/", _pg):
            CASES[_no] = _pg
except Exception as _e:
    print("site_config:", _e)
out = {"updated": datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="seconds"), "cases": {}}
try:
    old = json.load(open("ehsan.json", encoding="utf-8"))
except Exception:
    old = {"cases": {}}
LOG = []
_print = print
def print(*a):
    _print(*a); LOG.append(" ".join(str(x) for x in a)[:300])
def snip(h):
    i = h.find("تم جمع"); return "len=%d title=%s near=%s" % (len(h), (re.search(r"<title>([^<]{0,80})", h) or [0, ""])[1].strip(), re.sub(r"\s+", " ", h[i-80:i+260]) if i >= 0 else re.sub(r"\s+", " ", h[:200]))
num = lambda s: int(re.sub(r"[^\d]", "", s))
for no, url in CASES.items():
    try:
        req = urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126 Safari/537.36", "Accept-Language": "ar"})
        h = urllib.request.urlopen(req, timeout=40).read().decode("utf-8", "ignore")
        if "/orphans/" in url:
            # orphan sponsorship: months covered / months left / complete badge (first match = the main case)
            t = re.sub(r"<[^>]+>", " ", h).replace("&nbsp;", " ").translate(str.maketrans("٠١٢٣٤٥٦٧٨٩", "0123456789"))
            t = re.sub(r"\s+", " ", t)
            cov = re.search(r"الفترة المكفولة\s*(\d+)", t)
            lft = re.search(r"فترة الكفالة المتبقية\s*(\d+)", t)
            if not (cov or lft):
                raise ValueError("orphan numbers not found")
            mo = int(cov.group(1)) if cov else 0
            ml = int(lft.group(1)) if lft else 0
            done = ("complete-case-badge" in h) or (ml == 0 and mo > 0)
            out["cases"][no] = {"kind": "orphan", "mo": mo, "mleft": ml, "done": bool(done), "asof": out["updated"]}
            print(no, out["cases"][no])
            continue
        got = re.search(r"تم جمع\s*</span>\s*<label[^>]*>\s*([\d][\d,]*)", h)
        left = re.search(r"المبلغ المتبقي\s*</span>\s*<label[^>]*>\s*([\d][\d,]*)", h)
        if not (got and left):
            raise ValueError("numbers not found " + snip(h))
        if num(got.group(1)) + num(left.group(1)) < 1000:
            raise ValueError("numbers look wrong")
        out["cases"][no] = {"got": num(got.group(1)), "left": num(left.group(1)), "asof": out["updated"]}
        print(no, out["cases"][no])
    except urllib.error.HTTPError as e:
        # 404/410 = the case was closed and removed from Ehsan: keep the last numbers, mark it ended
        print(no, "HTTP", e.code)
        prev = dict(old.get("cases", {}).get(no, {}))
        if e.code in (404, 410):
            prev.update({"ended": True, "done": True, "checked": out["updated"]})
            out["cases"][no] = prev
        elif prev:
            out["cases"][no] = prev
    except Exception as e:
        print(no, "FAILED:", e)
        if no in old.get("cases", {}):
            out["cases"][no] = old["cases"][no]
# ---- حالات تلقائية: نختار ٣ حالات مفتوحة من إحسان، نحدّث أرقامها كل ساعة، وإذا اكتملت نجيب بدالها ----
UA = {"User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126 Safari/537.36", "Accept-Language": "ar"}
def fetch(u):
    return urllib.request.urlopen(urllib.request.Request(u, headers=UA), timeout=40).read().decode("utf-8", "ignore")
def meta(h, prop):
    for pat in (r'<meta[^>]+(?:property|name)=["\']%s["\'][^>]+content=["\']([^"\']*)["\']' % prop, r'<meta[^>]+content=["\']([^"\']*)["\'][^>]+(?:property|name)=["\']%s["\']' % prop):
        m = re.search(pat, h, re.I)
        if m: return html.unescape(m.group(1)).strip()
    return ""
def project(pid):
    url = "https://ehsan.sa/projects/0/%s" % pid
    h = fetch(url)
    got = re.search(r"تم جمع\s*</span>\s*<label[^>]*>\s*([\d][\d,]*)", h)
    left = re.search(r"المبلغ المتبقي\s*</span>\s*<label[^>]*>\s*([\d][\d,]*)", h)
    if not (got and left): raise ValueError("numbers not found " + snip(h))
    title = re.sub(r"\s*[-|]\s*منصة إحسان.*$", "", meta(h, "og:title") or meta(h, "title")).strip()
    if not title:
        m = re.search(r"<title>([^<]+)</title>", h); title = re.sub(r"\s*[-|]\s*منصة إحسان.*$", "", html.unescape(m.group(1))).strip() if m else ""
    desc = meta(h, "og:description") or meta(h, "description")
    img = meta(h, "og:image")
    cno = re.search(r"\b(P\d{4,7})\b", h)
    return {"pid": str(pid), "no": cno.group(1) if cno else "E" + str(pid), "url": url, "title": title[:90], "desc": re.sub(r"\s+", " ", desc)[:260],
            "img": img if img.startswith("https://") else "", "got": num(got.group(1)), "left": num(left.group(1))}
import html
now = out["updated"]; today = now[:10]
auto = old.get("auto", []) or []; gone = list(old.get("gone", []) or [])
keep = []
for a in auto:
    try:
        x = project(a["pid"])
        a.update({k: x[k] for k in ("got", "left") }); a["asof"] = now
        for k in ("title", "desc", "img", "no"):
            if x.get(k): a[k] = x[k]
    except urllib.error.HTTPError as e:
        if e.code in (404, 410): a["left"] = 0; a["ended"] = True
    except Exception as e:
        print("auto", a.get("pid"), "FAILED:", e)
    h = a.setdefault("hist", [])
    if not h or h[-1][0] != today: h.append([today, a.get("got", 0)])
    else: h[-1][1] = a.get("got", 0)
    a["hist"] = h[-30:]
    if a.get("left", 1) <= 0 or a.get("ended"):
        gone.append(a["pid"]); print("auto done:", a["pid"], a.get("title"))
        out["cases"][a["no"]] = {"got": a.get("got", 0), "left": 0, "asof": now, "done": True}
    else:
        keep.append(a)
if len(keep) < 3:
    seen = set(a["pid"] for a in keep) | set(gone)
    ids = []
    for pg in range(0, 4):
        try:
            for pid in re.findall(r"/projects/0/(\d{4,7})", fetch("https://ehsan.sa/projects?p=%d" % pg)):
                if pid not in ids: ids.append(pid)
        except Exception as e:
            print("list p", pg, e)
    for pid in ids:
        if len(keep) >= 3: break
        if pid in seen: continue
        seen.add(pid)
        try:
            x = project(pid)
        except Exception as e:
            print("cand", pid, e); continue
        tot = x["got"] + x["left"]
        if not x["title"] or x["left"] <= 0 or tot < 20000 or x["got"] / tot > 0.85: continue
        x.update({"asof": now, "added": today, "hist": [[today, x["got"]]]})
        keep.append(x); print("auto new:", pid, x["title"], x["got"], x["left"])
for a in keep:
    out["cases"][a["no"]] = {"got": a["got"], "left": a["left"], "asof": a.get("asof", now)}
out["auto"] = keep
out["gone"] = gone[-200:]
out["log"] = LOG[:25]
if not out["cases"]:
    raise SystemExit(1)
json.dump(out, open("ehsan.json", "w", encoding="utf-8"), ensure_ascii=False, indent=1)
