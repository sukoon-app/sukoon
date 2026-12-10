-- عدّاد الزوار الدقيق: كل شخص يُحسب مرة وحدة (الحساب الواحد مرة حتى لو دخل من أكثر من جهاز، والزائر بدون حساب مرة لكل جهاز)
-- إضافة فقط: جدولين ودالتين جديدة، وما يغيّر أي جدول أو بيانات موجودة.
create table if not exists public.site_live (vid text primary key, user_id uuid, seen timestamptz not null default now(), first_seen timestamptz not null default now());
create index if not exists site_live_seen_idx on public.site_live (seen desc);
create table if not exists public.site_people (day date not null, pid text not null, primary key (day, pid));
alter table public.site_live enable row level security;
alter table public.site_people enable row level security;
create or replace function public.beat(vid text) returns void language plpgsql security definer set search_path = public as $$
#variable_conflict use_column
declare d date := (now() at time zone 'Asia/Riyadh')::date; u uuid := auth.uid();
begin
  if beat.vid is null or char_length(beat.vid) not between 6 and 40 then return; end if;
  insert into site_live as l (vid, user_id) values (beat.vid, u) on conflict (vid) do update set seen = now(), user_id = coalesce(u, l.user_id);
  insert into site_people (day, pid) values (d, coalesce(u::text, 'v:' || beat.vid)) on conflict do nothing;
end $$;
create or replace function public.admin_live() returns jsonb language plpgsql stable security definer set search_path = public as $$
declare d date := (now() at time zone 'Asia/Riyadh')::date; r jsonb;
begin
  if not public.is_reel_admin() then raise exception 'not admin'; end if;
  with p as (select p.day, coalesce(l.user_id::text, p.pid) as who, (l.user_id is not null or p.pid !~ '^v:') as acc from site_people p left join site_live l on p.pid = 'v:' || l.vid),
       o as (select coalesce(user_id::text, 'v:' || vid) as who, user_id is not null as acc from site_live where seen > now() - interval '5 minutes')
  select jsonb_build_object(
    'online', (select count(distinct who) from o), 'online_acc', (select count(distinct who) from o where acc), 'online_anon', (select count(distinct who) from o where not acc),
    'today', (select count(distinct who) from p where day = d), 'today_acc', (select count(distinct who) from p where day = d and acc), 'today_anon', (select count(distinct who) from p where day = d and not acc),
    'week', (select count(distinct who) from p where day > d - 7), 'month', (select count(distinct who) from p where day > d - 30), 'all', (select count(distinct who) from p),
    'days', (select coalesce(jsonb_agg(jsonb_build_object('d', g::date, 'n', (select count(distinct who) from p where p.day = g::date)) order by g), '[]'::jsonb) from generate_series(d - 13, d, interval '1 day') g),
    'at', now()) into r;
  return r;
end $$;
grant execute on function public.beat(text) to anon, authenticated;
grant execute on function public.admin_live() to authenticated;
