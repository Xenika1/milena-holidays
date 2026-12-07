begin;

-- One private JSON document per signed-in account. This mirrors the app state
-- so the existing calendar, purchases, reviews, team rates, and photo data can
-- sync without exposing any rows to anonymous visitors.
create table if not exists public.user_site_data (
  user_id uuid primary key references auth.users(id) on delete cascade,
  payload jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now()
);

alter table public.user_site_data enable row level security;
revoke all on public.user_site_data from anon;
grant select, insert, update, delete on public.user_site_data to authenticated;
drop policy if exists "Users manage their own website data" on public.user_site_data;
create policy "Users manage their own website data" on public.user_site_data
  for all to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

commit;

