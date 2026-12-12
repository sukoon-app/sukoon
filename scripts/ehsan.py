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
            raise ValueError("numbers not found")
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
if not out["cases"]:
    raise SystemExit(1)
json.dump(out, open("ehsan.json", "w", encoding="utf-8"), ensure_ascii=False, indent=1)
