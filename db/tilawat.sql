-- تلاوات: جدول + تخزين. أي تلاوة يرسلها مستخدم تنتظر موافقة المشرف، والمشرف تنزل تلاوته مباشرة.
-- إضافة فقط: ما يغيّر أي جدول أو بيانات موجودة.
create table if not exists public.tilawat ( id uuid primary key default gen_random_uuid(), user_id uuid not null default auth.uid() references auth.users(id) on delete cascade, username text check (username is null or char_length(username) <= 60), reciter text check (reciter is null or char_length(reciter) between 2 and 60), title text check (title is null or char_length(title) <= 200), thumb text check (thumb is null or char_length(thumb) <= 300), s int check (s is null or s between 1 and 114), a1 int check (a1 is null or a1 >= 1), a2 int check (a2 is null or a1 is null or a2 >= a1), topic text check (topic is null or char_length(topic) <= 40), kind text not null check (kind in ('file','yt')), path text check (path is null or char_length(path) <= 300), yt text check (yt is null or yt ~ '^[A-Za-z0-9_-]{11}$'), src text check (src is null or char_length(src) <= 200), status text not null default 'pending' check (status in ('pending','approved','rejected')), created_at timestamptz not null default now(), check ((kind = 'file' and path is not null) or (kind = 'yt' and yt is not null)) );
create index if not exists tilawat_status_idx on public.tilawat (status, created_at desc);
alter table public.tilawat enable row level security;
drop policy if exists tilawat_read on public.tilawat;
create policy tilawat_read on public.tilawat for select using (status = 'approved' or user_id = auth.uid() or public.is_reel_admin());
drop policy if exists tilawat_ins on public.tilawat;
create policy tilawat_ins on public.tilawat for insert to authenticated with check (user_id = auth.uid() and (status = 'pending' or public.is_reel_admin()));
drop policy if exists tilawat_upd on public.tilawat;
create policy tilawat_upd on public.tilawat for update to authenticated using (public.is_reel_admin()) with check (public.is_reel_admin());
drop policy if exists tilawat_del on public.tilawat;
create policy tilawat_del on public.tilawat for delete to authenticated using (user_id = auth.uid() or public.is_reel_admin());
grant select on public.tilawat to anon, authenticated;
grant insert, update, delete on public.tilawat to authenticated;
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types) values ('tilawat', 'tilawat', true, 52428800, array['audio/mpeg','audio/mp4','audio/x-m4a','audio/aac','audio/ogg','audio/wav','audio/webm','video/mp4','video/quicktime','video/webm']) on conflict (id) do nothing;
drop policy if exists tilawat_obj_read on storage.objects;
create policy tilawat_obj_read on storage.objects for select using (bucket_id = 'tilawat');
drop policy if exists tilawat_obj_ins on storage.objects;
create policy tilawat_obj_ins on storage.objects for insert to authenticated with check (bucket_id = 'tilawat' and (storage.foldername(name))[1] = auth.uid()::text);
drop policy if exists tilawat_obj_del on storage.objects;
create policy tilawat_obj_del on storage.objects for delete to authenticated using (bucket_id = 'tilawat' and ((storage.foldername(name))[1] = auth.uid()::text or public.is_reel_admin()));
