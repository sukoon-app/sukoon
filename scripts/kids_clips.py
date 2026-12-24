# يجمع مقاطع الأطفال من قنوات موثوقة (بدون موسيقى) عبر خلاصات يوتيوب العامة، ويكتب kids-clips.json
import json, re, time, urllib.request, xml.etree.ElementTree as ET
CH = [  # (channel_id, اسم القناة, قاعدة: all = كل المقاطع، kw = فقط اللي عنوانها إسلامي)
    ('UCGAWwx_VrdiBawxxaQMBPug', 'أناشيد الروضة', 'all'),
    ('UClzEuix0DYhYTAgb1_kONpQ', 'قناة داوود للأطفال', 'quran'),
]
BAD = re.compile(r'(موسيق|music|إيقاع|ايقاع|beat|remix|ريمكس|dj\b|عزف|piano|guitar|رقص|dance|كريسماس|christmas|xmas|الميلاد المجيد|عيد الميلاد|halloween|هالوين|valentine|فالنتاين|santa|بابا نويل)', re.I)
SONG = re.compile(r'(song|songs|اغني|أغني|اغاني|أغاني|funny|chase|scenes|movie|trailer|shorts|انجليز|إنجليز|english|colou?rs|الألوان|الالوان|لعبة|العاب|ألعاب الذكاء|بازل|puzzle)', re.I)
ARW = re.compile(r'[\u0600-\u06FF]'); LAW = re.compile(r'[A-Za-z]')
REL = re.compile(r'(أنشود|انشود|نشيد|إسلام|اسلام|الله|النبي|قرآن|القران|سور|دعاء|ذكر|صلا|وضوء|أخلاق|اخلاق|آداب|اداب)')
def ok(t, tp): return (len(ARW.findall(t)) >= 12 or len(ARW.findall(t)) > len(LAW.findall(t))) and (tp != 'learn' or bool(REL.search(t))) and not SONG.search(t)
OKNEG = re.compile(r'(بدون\s*(موسيق|إيقاع|ايقاع)|no\s*music|music[\s-]*free|vocals?\s*only)', re.I)
TOP = [('quran', r'(سورة|سوره|القرآن|القران|قرآن|جزء عم|quran|qur\'an|surah|surat)'),
       ('prophets', r'(نبي|النبي|الأنبياء|الانبياء|رسول الله|صحاب|قصة|قصص|prophet|story|stories|sahab)'),
       ('manners', r'(الصلاة|صلاة|الوضوء|وضوء|أذكار|اذكار|ذكر|دعاء|آداب|اداب|أخلاق|اخلاق|بر الوالدين|صدق|سلام|manners|wudu|salah|salat|prayer|dua|adhkar|ramadan|رمضان|صيام|الحج|حج|العيد|عيد)'),
       ('names', r'(أسماء الله|اسماء الله|الله|خلق|سبحان|الحمد|allah|names of|creation|يا رب)')]
def topic(t):
    for k, rx in TOP:
        if re.search(rx, t, re.I): return k
    return 'learn'
def get(url, n=5):
    for i in range(n):
        try:
            req = urllib.request.Request(url, headers={'User-Agent': 'Mozilla/5.0 (sidraapp.com kids clips)'})
            return urllib.request.urlopen(req, timeout=25).read()
        except Exception as e:
            last = e; time.sleep(5 + i * i * 9 if i < n - 1 else 0)
    raise last
def embeddable(vid):
    try: get(f'https://www.youtube.com/oembed?url=https://www.youtube.com/watch?v={vid}&format=json', 1); return True
    except Exception: return False
try: old = json.load(open('kids-clips.json'))
except Exception: old = {'items': []}
try: block = set(json.load(open('kids-block.json')))
except Exception: block = set()
have = {x['id']: x for x in old.get('items', [])}
ns = {'a': 'http://www.w3.org/2005/Atom', 'yt': 'http://www.youtube.com/xml/schemas/2015', 'media': 'http://search.yahoo.com/mrss/'}
st = {}
for cid, cname, rule in CH:
    try:
        root = ET.fromstring(get(f'https://www.youtube.com/feeds/videos.xml?channel_id={cid}'))
        n = 0
        for e in root.findall('a:entry', ns):
            vid = e.find('yt:videoId', ns).text; t = (e.find('a:title', ns).text or '').strip(); pub = e.find('a:published', ns).text
            if vid in block or vid in have: continue
            if BAD.search(t) and not OKNEG.search(t): continue
            if not ok(t, topic(t)): continue
            tp = topic(t)
            if rule == 'kw' and tp == 'learn': continue
            if rule == 'quran' and tp != 'quran': continue
            if not embeddable(vid): continue
            have[vid] = {'id': vid, 't': t[:140], 'ch': cname, 'tp': tp, 'p': pub[:10]}; n += 1
        st[cname] = f'ok +{n}'
    except Exception as ex:
        st[cname] = 'fail: ' + str(ex)[:80]
items = sorted((x for x in have.values() if x['id'] not in block and ok(x['t'], x['tp'])), key=lambda x: x['p'], reverse=True)[:600]
out = {'u': time.strftime('%Y-%m-%d'), 'st': st, 'items': items}
if json.dumps(out.get('items')) != json.dumps(old.get('items')) or old.get('st') != st:
    json.dump(out, open('kids-clips.json', 'w'), ensure_ascii=False, separators=(',', ':'))
print(st, len(items))
