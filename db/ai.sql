begin;
create table if not exists public.ai_conf (id boolean primary key default true check (id), open boolean not null default false, per int not null default 40, total int not null default 2000);
insert into public.ai_conf (id) values (true) on conflict do nothing;
create table if not exists public.ai_usage (user_id uuid not null references auth.users (id) on delete cascade, day date not null, n int not null default 0, primary key (user_id, day));
alter table public.ai_conf enable row level security; alter table public.ai_usage enable row level security;
create or replace function public.ai_state() returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('on', auth.uid() is not null and (c.open or public.is_reel_admin()), 'open', c.open, 'per', c.per, 'used', coalesce((select u.n from public.ai_usage u where u.user_id = auth.uid() and u.day = (now() at time zone 'Asia/Riyadh')::date), 0), 'today', case when public.is_reel_admin() then (select sum(u.n) from public.ai_usage u where u.day = (now() at time zone 'Asia/Riyadh')::date) end) from public.ai_conf c $$;
create or replace function public.ai_take() returns int language plpgsql security definer set search_path = '' as $$
declare c public.ai_conf; d date := (now() at time zone 'Asia/Riyadh')::date; k int;
begin
  if auth.uid() is null then raise exception 'login'; end if;
  select * into c from public.ai_conf; if not (c.open or public.is_reel_admin()) then raise exception 'closed'; end if;
  if (select coalesce(sum(u.n), 0) from public.ai_usage u where u.day = d) >= c.total then raise exception 'limit'; end if;
  insert into public.ai_usage as u (user_id, day, n) values (auth.uid(), d, 1) on conflict (user_id, day) do update set n = u.n + 1 where u.n < c.per returning u.n into k;
  if k is null then raise exception 'limit'; end if; return c.per - k;
end $$;
create or replace function public.ai_set(o boolean) returns void language plpgsql security definer set search_path = '' as $$ begin if not public.is_reel_admin() then raise exception 'admin only'; end if; update public.ai_conf set open = o where id; end $$;
revoke all on public.ai_conf, public.ai_usage from anon, authenticated;
revoke all on function public.ai_state(), public.ai_take(), public.ai_set(boolean) from public, anon;
grant execute on function public.ai_state(), public.ai_take(), public.ai_set(boolean) to authenticated;
commit;
