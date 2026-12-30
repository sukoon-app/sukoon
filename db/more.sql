begin;
-- ١) ربط إشعارات الجوال بالحساب
alter table public.push_subs add column if not exists user_id uuid references auth.users (id) on delete set null;
create index if not exists push_subs_user on public.push_subs (user_id);
create or replace function public.push_link(ep text, yes boolean) returns boolean language plpgsql security definer set search_path = '' as $$
begin
  if yes and auth.uid() is null then return false; end if;
  update public.push_subs s set user_id = case when yes then auth.uid() else null end where s.endpoint = ep;
  return found;
end $$;
create or replace function public.push_to(uid uuid, t text, b text, u text, g text) returns integer language plpgsql security definer set search_path = '' as $$
declare n int;
begin
  insert into public.push_queue (sub_id, at, title, body, url, tag) select s.id, now(), left(t, 60), left(coalesce(b, ''), 200), left(coalesce(u, './#/home'), 120), left(g, 40) from public.push_subs s where s.user_id = uid;
  get diagnostics n = row_count; return n;
end $$;
create or replace function public.card_push() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  begin
    if new.c ->> 'k' = 'note' then perform public.push_to(new.to_user, coalesce(nullif(new.c ->> 't', ''), 'سِدرة'), new.c ->> 'b', './#/home', 'nt-' || left(new.id::text, 8));
    else perform public.push_to(new.to_user, 'لك رسالة من سِدرة', 'افتحها وشوف بطاقتك', './#/home', 'cd-' || left(new.id::text, 8)); end if;
  exception when others then null; end;
  return new;
end $$;
drop trigger if exists card_push on public.member_cards;
create trigger card_push after insert on public.member_cards for each row execute function public.card_push();
create or replace function public.card_reach(uids uuid[]) returns integer language plpgsql stable security definer set search_path = '' as $$
begin if not public.is_reel_admin() then raise exception 'admin only'; end if; return (select count(distinct s.user_id) from public.push_subs s where s.user_id = any (uids)); end $$;

-- ٢) أمانة: مجموعة تتشارك برابط ينلغي
create table if not exists public.shared_sets (id uuid primary key default gen_random_uuid(), tok text not null unique, owner uuid not null references auth.users (id) on delete cascade, n text not null check (char_length(n) between 1 and 60), d jsonb not null check (jsonb_typeof(d) = 'array' and octet_length(d::text) <= 120000), who text not null default 'all' check (who in ('all', 'mem')), opens int not null default 0, at timestamptz not null default now(), upd timestamptz not null default now());
alter table public.shared_sets enable row level security;
create or replace function public.set_put(t text, nm text, dt jsonb, w text) returns text language plpgsql security definer set search_path = '' as $$
declare k text;
begin
  if auth.uid() is null then raise exception 'login'; end if;
  if t is not null then
    update public.shared_sets s set n = trim(nm), d = dt, who = w, upd = now() where s.tok = t and s.owner = auth.uid() returning s.tok into k;
    if k is null then raise exception 'not found'; end if; return k;
  end if;
  if (select count(*) from public.shared_sets s where s.owner = auth.uid()) >= 40 then raise exception 'limit'; end if;
  k := replace(gen_random_uuid()::text, '-', '');
  insert into public.shared_sets (tok, owner, n, d, who) values (k, auth.uid(), trim(nm), dt, w); return k;
end $$;
create or replace function public.set_get(t text) returns jsonb language plpgsql security definer set search_path = '' as $$
declare r public.shared_sets;
begin
  select * into r from public.shared_sets s where s.tok = t;
  if r.id is null then return null; end if;
  if r.who = 'mem' and auth.uid() is null then return jsonb_build_object('need', 'login'); end if;
  if r.owner is distinct from auth.uid() then update public.shared_sets s set opens = opens + 1 where s.id = r.id; end if;
  return jsonb_build_object('n', r.n, 'd', r.d, 'upd', r.upd, 'by', (select p.username from public.profiles p where p.user_id = r.owner));
end $$;
create or replace function public.set_mine() returns jsonb language sql stable security definer set search_path = '' as $$ select coalesce(jsonb_agg(jsonb_build_object('t', s.tok, 'n', s.n, 'w', s.who, 'o', s.opens, 'c', jsonb_array_length(s.d), 'upd', s.upd) order by s.upd desc), '[]'::jsonb) from public.shared_sets s where s.owner = auth.uid() $$;
create or replace function public.set_del(t text) returns void language sql security definer set search_path = '' as $$ delete from public.shared_sets s where s.tok = t and s.owner = auth.uid() $$;

-- ٣) الأفكار والتصويت
create table if not exists public.ideas (id uuid primary key default gen_random_uuid(), user_id uuid not null references auth.users (id) on delete cascade, t text not null check (char_length(t) between 4 and 80), b text not null default '' check (char_length(b) <= 500), st text not null default 'new' check (st in ('new', 'open', 'doing', 'done', 'no')), reply text check (char_length(reply) <= 300), at timestamptz not null default now());
create table if not exists public.idea_votes (idea uuid not null references public.ideas (id) on delete cascade, user_id uuid not null references auth.users (id) on delete cascade, primary key (idea, user_id));
alter table public.ideas enable row level security; alter table public.idea_votes enable row level security;
create or replace function public.idea_list() returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(x order by (x ->> 'n')::int desc, x ->> 'at' desc), '[]'::jsonb) from (select jsonb_build_object('id', i.id, 't', i.t, 'b', i.b, 'st', i.st, 'r', i.reply, 'at', i.at, 'n', (select count(*) from public.idea_votes v where v.idea = i.id), 'v', exists (select 1 from public.idea_votes v where v.idea = i.id and v.user_id = auth.uid()), 'me', i.user_id = auth.uid()) x
  from public.ideas i where i.st in ('open', 'doing', 'done') or i.user_id = auth.uid() or public.is_reel_admin() limit 200) z $$;
create or replace function public.idea_add(tt text, bb text) returns void language plpgsql security definer set search_path = '' as $$
begin if auth.uid() is null then raise exception 'login'; end if; if (select count(*) from public.ideas i where i.user_id = auth.uid() and i.at > now() - interval '1 day') >= 3 then raise exception 'rate'; end if;
  insert into public.ideas (user_id, t, b, st) values (auth.uid(), trim(tt), trim(coalesce(bb, '')), case when public.is_reel_admin() then 'open' else 'new' end); end $$;
create or replace function public.idea_vote(iid uuid) returns boolean language plpgsql security definer set search_path = '' as $$
begin if auth.uid() is null then raise exception 'login'; end if; if not exists (select 1 from public.ideas i where i.id = iid and i.st in ('open', 'doing')) then raise exception 'closed'; end if;
  delete from public.idea_votes v where v.idea = iid and v.user_id = auth.uid(); if found then return false; end if; insert into public.idea_votes values (iid, auth.uid()); return true; end $$;
create or replace function public.idea_set(iid uuid, s text, r text) returns void language plpgsql security definer set search_path = '' as $$
declare u uuid; ti text; o text;
begin if not public.is_reel_admin() then raise exception 'admin only'; end if; select i.user_id, i.t, i.st into u, ti, o from public.ideas i where i.id = iid; update public.ideas i set st = s, reply = nullif(trim(r), '') where i.id = iid;
  if o <> s then begin perform public.push_to(u, case s when 'open' then 'انقبلت فكرتك' when 'doing' then 'فكرتك قيد التنفيذ' when 'done' then 'فكرتك صارت في سِدرة' else 'رد على فكرتك' end, ti, './#/plus', 'idea'); exception when others then null; end; end if; end $$;
create or replace function public.idea_del(iid uuid) returns void language sql security definer set search_path = '' as $$ delete from public.ideas i where i.id = iid and (i.user_id = auth.uid() or public.is_reel_admin()) $$;

-- ٤) رِواق ومجلس التدارس: نادي قراءة، لقاءات، وسبورة مشتركة داخل المجلس الخاص
create table if not exists public.majlis_docs (majlis_id uuid not null references public.majlis (id) on delete cascade, k text not null check (k in ('club', 'meet', 'board')), d jsonb not null default '{}'::jsonb check (octet_length(d::text) <= 80000), v int not null default 1, by_user uuid references auth.users (id) on delete set null, at timestamptz not null default now(), primary key (majlis_id, k));
alter table public.majlis_docs enable row level security;
create or replace function public.mdoc_get(m uuid) returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin if public._mj_role(m) is null then raise exception 'not member'; end if; return coalesce((select jsonb_object_agg(x.k, jsonb_build_object('d', x.d, 'v', x.v, 'at', x.at)) from public.majlis_docs x where x.majlis_id = m), '{}'::jsonb); end $$;
create or replace function public.mdoc_set(m uuid, kk text, dt jsonb, ver int) returns int language plpgsql security definer set search_path = '' as $$
declare r text := public._mj_role(m); n int;
begin
  if r is null then raise exception 'not member'; end if;
  if kk <> 'board' and r not in ('owner', 'admin') then raise exception 'not allowed'; end if;
  if ver = 0 then insert into public.majlis_docs (majlis_id, k, d, by_user) values (m, kk, dt, auth.uid()) on conflict do nothing returning v into n;
  else update public.majlis_docs x set d = dt, v = x.v + 1, by_user = auth.uid(), at = now() where x.majlis_id = m and x.k = kk and x.v = ver returning x.v into n; end if;
  if n is null then raise exception 'stale'; end if; return n;
end $$;
create table if not exists public.majlis_talk (id bigint generated always as identity primary key, majlis_id uuid not null references public.majlis (id) on delete cascade, ch text not null check (char_length(ch) <= 80), user_id uuid not null references auth.users (id) on delete cascade, b text not null check (char_length(b) between 1 and 1000), at timestamptz not null default now());
create index if not exists majlis_talk_m on public.majlis_talk (majlis_id, ch, id);
alter table public.majlis_talk enable row level security;
create or replace function public.mtalk_get(m uuid, c text) returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin if public._mj_role(m) is null then raise exception 'not member'; end if; return coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'u', x.user_id, 'n', (select p.username from public.profiles p where p.user_id = x.user_id), 'b', x.b, 'at', x.at) order by x.id) from (select * from public.majlis_talk t where t.majlis_id = m and t.ch = c and not exists (select 1 from public.majlis_blocks k where k.user_id = auth.uid() and k.blocked = t.user_id) order by t.id desc limit 150) x), '[]'::jsonb); end $$;
create or replace function public.mtalk_add(m uuid, c text, bb text) returns void language plpgsql security definer set search_path = '' as $$
begin if public._mj_role(m) is null then raise exception 'not member'; end if; if (select count(*) from public.majlis_talk t where t.user_id = auth.uid() and t.at > now() - interval '1 day') >= 100 then raise exception 'rate'; end if; insert into public.majlis_talk (majlis_id, ch, user_id, b) values (m, c, auth.uid(), trim(bb)); end $$;
create or replace function public.mtalk_del(tid bigint) returns void language sql security definer set search_path = '' as $$ delete from public.majlis_talk t where t.id = tid and (t.user_id = auth.uid() or public._mj_role(t.majlis_id) in ('owner', 'admin')) $$;

-- ٥) الإرسال بين أجهزة نفس الحساب
create table if not exists public.handoff (id bigint generated always as identity primary key, user_id uuid not null references auth.users (id) on delete cascade, dev text not null, t text not null check (char_length(t) <= 120), u text not null check (u ~ '^#/' and char_length(u) <= 300), at timestamptz not null default now());
alter table public.handoff enable row level security;
create or replace function public.ho_send(dv text, tt text, uu text) returns integer language plpgsql security definer set search_path = '' as $$
begin if auth.uid() is null then raise exception 'login'; end if; delete from public.handoff h where h.user_id = auth.uid(); insert into public.handoff (user_id, dev, t, u) values (auth.uid(), left(dv, 40), tt, uu); return 1; end $$;
create or replace function public.ho_take(dv text) returns jsonb language plpgsql security definer set search_path = '' as $$
declare r public.handoff; begin if auth.uid() is null then return null; end if; delete from public.handoff h where h.user_id = auth.uid() and h.dev <> dv and h.at > now() - interval '1 day' returning * into r; if r.id is null then return null; end if; return jsonb_build_object('t', r.t, 'u', r.u, 'at', r.at); end $$;

-- ٦) سلاسل أثر وومضة
create table if not exists public.series (id uuid primary key default gen_random_uuid(), owner uuid not null references auth.users (id) on delete cascade, t text not null check (char_length(t) between 3 and 70), b text not null default '' check (char_length(b) <= 300), c text not null default 'other' check (c in ('quran', 'hadith', 'sira', 'fiqh', 'dhikr', 'akhlaq', 'other')), items jsonb not null default '[]'::jsonb check (jsonb_typeof(items) = 'array' and jsonb_array_length(items) <= 60), hidden boolean not null default false, at timestamptz not null default now(), upd timestamptz not null default now());
create table if not exists public.series_follow (series uuid not null references public.series (id) on delete cascade, user_id uuid not null references auth.users (id) on delete cascade, primary key (series, user_id));
alter table public.series enable row level security; alter table public.series_follow enable row level security;
create or replace function public.series_list() returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(x order by x ->> 'upd' desc), '[]'::jsonb) from (select jsonb_build_object('id', s.id, 't', s.t, 'b', s.b, 'c', s.c, 'i', s.items, 'u', s.owner, 'n', (select p.username from public.profiles p where p.user_id = s.owner), 'upd', s.upd, 'h', s.hidden, 'f', (select count(*) from public.series_follow f where f.series = s.id), 'fm', exists (select 1 from public.series_follow f where f.series = s.id and f.user_id = auth.uid()), 'me', s.owner = auth.uid()) x
  from public.series s where s.owner = auth.uid() or public.is_reel_admin() or (not s.hidden and jsonb_array_length(s.items) > 0 and not (s.owner = any (public.hidden_accounts()))) order by s.upd desc limit 200) z $$;
create or replace function public.series_save(sid uuid, tt text, bb text, cc text, ii jsonb) returns uuid language plpgsql security definer set search_path = '' as $$
declare r uuid; o jsonb;
begin
  if auth.uid() is null then raise exception 'login'; end if;
  if exists (select 1 from jsonb_array_elements(ii) e where not ((e ->> 'k' = 'p' and exists (select 1 from public.posts p where p.id = (e ->> 'id')::uuid and p.user_id = auth.uid())) or (e ->> 'k' = 'r' and exists (select 1 from public.reels p where p.id = (e ->> 'id')::uuid and p.user_id = auth.uid())))) then raise exception 'not yours'; end if;
  if sid is null then if (select count(*) from public.series s where s.owner = auth.uid()) >= 20 then raise exception 'limit'; end if; insert into public.series (owner, t, b, c, items) values (auth.uid(), trim(tt), trim(coalesce(bb, '')), cc, ii) returning id into r; return r; end if;
  select s.items into o from public.series s where s.id = sid and s.owner = auth.uid(); if not found then raise exception 'not found'; end if;
  update public.series s set t = trim(tt), b = trim(coalesce(bb, '')), c = cc, items = ii, upd = now() where s.id = sid;
  if jsonb_array_length(ii) > jsonb_array_length(o) then begin perform public.push_to(f.user_id, 'جديد في سلسلة تتابعها', trim(tt), './#/posts', 'sr-' || left(sid::text, 8)) from public.series_follow f where f.series = sid; exception when others then null; end; end if;
  return sid;
end $$;
create or replace function public.series_fol(sid uuid) returns boolean language plpgsql security definer set search_path = '' as $$
begin if auth.uid() is null then raise exception 'login'; end if; delete from public.series_follow f where f.series = sid and f.user_id = auth.uid(); if found then return false; end if; insert into public.series_follow values (sid, auth.uid()); return true; end $$;
create or replace function public.series_del(sid uuid) returns void language sql security definer set search_path = '' as $$ delete from public.series s where s.id = sid and s.owner = auth.uid() $$;
create or replace function public.series_hide(sid uuid, y boolean) returns void language plpgsql security definer set search_path = '' as $$ begin if not public.is_reel_admin() then raise exception 'admin only'; end if; update public.series s set hidden = y where s.id = sid; end $$;

-- ٧) مسودات لوحة التحكم وجدولتها
create table if not exists public.cfg_drafts (id bigint generated always as identity primary key, key text not null, value jsonb not null, st text not null default 'draft' check (st in ('draft', 'sched', 'live', 'done')), go_at timestamptz, end_at timestamptz, prev jsonb, had boolean, at timestamptz not null default now());
alter table public.cfg_drafts enable row level security;
drop policy if exists cfg_drafts_admin on public.cfg_drafts;
create policy cfg_drafts_admin on public.cfg_drafts for all to authenticated using (public.is_reel_admin()) with check (public.is_reel_admin());
drop policy if exists site_config_del on public.site_config;
create policy site_config_del on public.site_config for delete to authenticated using (public.is_reel_admin());
create or replace function public.cfg_tick() returns void language plpgsql security definer set search_path = '' as $$
declare r record; o jsonb; h boolean;
begin
  for r in select * from public.cfg_drafts d where d.st = 'sched' and d.go_at <= now() order by d.go_at loop
    select c.value into o from public.site_config c where c.key = r.key; h := found;
    insert into public.site_config (key, value, updated_at) values (r.key, r.value, now()) on conflict (key) do update set value = excluded.value, updated_at = now();
    update public.cfg_drafts d set st = case when r.end_at is null then 'done' else 'live' end, prev = o, had = h where d.id = r.id;
  end loop;
  for r in select * from public.cfg_drafts d where d.st = 'live' and d.end_at <= now() loop
    if r.had then update public.site_config c set value = r.prev, updated_at = now() where c.key = r.key and c.value = r.value;
    else delete from public.site_config c where c.key = r.key and c.value = r.value; end if;
    update public.cfg_drafts d set st = 'done' where d.id = r.id;
  end loop;
end $$;
select cron.schedule('cfg-tick', '* * * * *', 'select public.cfg_tick()');

revoke all on public.shared_sets, public.ideas, public.idea_votes, public.majlis_docs, public.majlis_talk, public.handoff, public.series, public.series_follow, public.cfg_drafts from anon, authenticated;
grant select, insert, update, delete on public.cfg_drafts to authenticated;
revoke all on function public.push_to(uuid, text, text, text, text), public.card_push(), public.cfg_tick() from public, anon, authenticated;
revoke all on function public.card_reach(uuid[]), public.set_put(text, text, jsonb, text), public.set_mine(), public.set_del(text), public.idea_add(text, text), public.idea_vote(uuid), public.idea_set(uuid, text, text), public.idea_del(uuid), public.mdoc_get(uuid), public.mdoc_set(uuid, text, jsonb, int), public.mtalk_get(uuid, text), public.mtalk_add(uuid, text, text), public.mtalk_del(bigint), public.ho_send(text, text, text), public.ho_take(text), public.series_save(uuid, text, text, text, jsonb), public.series_fol(uuid), public.series_del(uuid), public.series_hide(uuid, boolean) from public, anon;
grant execute on function public.card_reach(uuid[]), public.set_put(text, text, jsonb, text), public.set_mine(), public.set_del(text), public.idea_add(text, text), public.idea_vote(uuid), public.idea_set(uuid, text, text), public.idea_del(uuid), public.mdoc_get(uuid), public.mdoc_set(uuid, text, jsonb, int), public.mtalk_get(uuid, text), public.mtalk_add(uuid, text, text), public.mtalk_del(bigint), public.ho_send(text, text, text), public.ho_take(text), public.series_save(uuid, text, text, text, jsonb), public.series_fol(uuid), public.series_del(uuid), public.series_hide(uuid, boolean) to authenticated;
grant execute on function public.push_link(text, boolean), public.set_get(text), public.idea_list(), public.series_list() to anon, authenticated;
commit;
