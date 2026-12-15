-- DJ Davindski verzoekjesportal. Uitvoeren in Supabase SQL Editor.
create table if not exists public.dj_admins (
  user_id uuid primary key references auth.users(id) on delete cascade
);
create table if not exists public.music_requests (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  artist text not null check (char_length(btrim(artist)) between 1 and 100),
  track text not null check (char_length(btrim(track)) between 1 and 120),
  guest text check (guest is null or char_length(guest) <= 60),
  status text not null default 'new' check (status in ('new','queued','played'))
);
alter table public.dj_admins enable row level security;
alter table public.music_requests enable row level security;
revoke all on public.dj_admins from anon, authenticated;
grant select on public.dj_admins to authenticated;
grant insert on public.music_requests to anon, authenticated;
grant select, update on public.music_requests to authenticated;
drop policy if exists "DJ can see own admin role" on public.dj_admins;
create policy "DJ can see own admin role" on public.dj_admins for select to authenticated
using (user_id = (select auth.uid()));
drop policy if exists "Guests can send requests" on public.music_requests;
create policy "Guests can send requests" on public.music_requests for insert to anon, authenticated
with check (status = 'new' and created_at <= now() + interval '10 seconds');
drop policy if exists "DJ can read requests" on public.music_requests;
create policy "DJ can read requests" on public.music_requests for select to authenticated
using (exists (select 1 from public.dj_admins a where a.user_id = (select auth.uid())));
drop policy if exists "DJ can mark requests" on public.music_requests;
create policy "DJ can mark requests" on public.music_requests for update to authenticated
using (exists (select 1 from public.dj_admins a where a.user_id = (select auth.uid())))
with check (exists (select 1 from public.dj_admins a where a.user_id = (select auth.uid())));
-- Maak in Supabase Authentication > Users een DJ-gebruiker aan.
-- Kopieer diens UUID (NIET zijn e-mailadres) en voer daarna uit:
-- insert into public.dj_admins(user_id) values ('DJ_USER_UUID_HIER');
