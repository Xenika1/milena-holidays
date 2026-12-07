begin;

-- Milena Holidays: initial Supabase schema
-- Run once in Supabase Dashboard → SQL Editor → New query.
-- All application rows and uploaded files are private to the signed-in owner.

create table if not exists public.orders (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  event_date date not null,
  event_time time not null,
  place text not null default '',
  child_name text not null default '',
  child_age integer check (child_age is null or child_age >= 0),
  guest_count integer check (guest_count is null or guest_count >= 0),
  program text not null default '',
  additional_services text not null default '',
  costumes text not null default '',
  comments text not null default '',
  animator_name text not null default '',
  sound_name text not null default '',
  admin_name text not null default '',
  deposit numeric(12,2) not null default 0 check (deposit >= 0),
  cash numeric(12,2) not null default 0 check (cash >= 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (id, owner_id)
);

create table if not exists public.purchases (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  name text not null default '',
  quantity numeric(10,2) not null default 1 check (quantity >= 0),
  unit_price numeric(12,2) not null default 0 check (unit_price >= 0),
  is_done boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.reviews (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  author text not null default '',
  rating smallint not null default 5 check (rating between 1 and 5),
  review_date date,
  content text not null,
  created_at timestamptz not null default now()
);

-- Private image buckets: paths must begin with the owner's auth UUID.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values
  ('party-photos', 'party-photos', false, 10485760, array['image/jpeg','image/png','image/webp','image/gif']),
  ('program-assets', 'program-assets', false, 20971520, array['image/jpeg','image/png','image/webp','image/gif','audio/mpeg','audio/mp4','audio/wav','application/pdf','application/vnd.ms-powerpoint','application/vnd.openxmlformats-officedocument.presentationml.presentation','text/plain'])
on conflict (id) do update set
  public = false,
  file_size_limit = excluded.file_size_limit,
  allowed_mime_types = excluded.allowed_mime_types;

-- Photo metadata stays linked to an order and the actual image stays in Storage.
create table if not exists public.order_photos (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  order_id uuid not null,
  storage_path text not null unique,
  original_name text not null default '',
  content_type text not null default 'image/jpeg',
  created_at timestamptz not null default now(),
  foreign key (order_id, owner_id) references public.orders(id, owner_id) on delete cascade
);

create table if not exists public.program_assets (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  category text not null check (category in ('music','slides','scripts')),
  storage_path text not null unique,
  original_name text not null,
  content_type text not null default 'application/octet-stream',
  created_at timestamptz not null default now()
);

create or replace function public.set_updated_at()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

drop trigger if exists orders_set_updated_at on public.orders;
create trigger orders_set_updated_at before update on public.orders
  for each row execute function public.set_updated_at();
drop trigger if exists purchases_set_updated_at on public.purchases;
create trigger purchases_set_updated_at before update on public.purchases
  for each row execute function public.set_updated_at();
create index if not exists orders_owner_date_idx on public.orders (owner_id, event_date, event_time);
create index if not exists purchases_owner_created_idx on public.purchases (owner_id, created_at desc);
create index if not exists reviews_owner_date_idx on public.reviews (owner_id, review_date desc);
create index if not exists order_photos_order_idx on public.order_photos (owner_id, order_id, created_at);
create index if not exists program_assets_category_idx on public.program_assets (owner_id, category, created_at desc);

-- Enable row-level security on every table exposed through the API.
alter table public.orders enable row level security;
alter table public.purchases enable row level security;
alter table public.reviews enable row level security;
alter table public.order_photos enable row level security;
alter table public.program_assets enable row level security;

-- Remove these policies first so the script can be safely re-run.
drop policy if exists "Owner manages orders" on public.orders;
drop policy if exists "Owner manages purchases" on public.purchases;
drop policy if exists "Owner manages reviews" on public.reviews;
drop policy if exists "Owner manages order photos" on public.order_photos;
drop policy if exists "Owner manages program assets" on public.program_assets;
drop policy if exists "Owner manages party photo files" on storage.objects;
drop policy if exists "Owner manages program asset files" on storage.objects;

create policy "Owner manages orders" on public.orders
  for all to authenticated
  using (owner_id = (select auth.uid()))
  with check (owner_id = (select auth.uid()));

create policy "Owner manages purchases" on public.purchases
  for all to authenticated
  using (owner_id = (select auth.uid()))
  with check (owner_id = (select auth.uid()));

create policy "Owner manages reviews" on public.reviews
  for all to authenticated
  using (owner_id = (select auth.uid()))
  with check (owner_id = (select auth.uid()));

create policy "Owner manages order photos" on public.order_photos
  for all to authenticated
  using (owner_id = (select auth.uid()))
  with check (
    owner_id = (select auth.uid())
    and exists (
      select 1 from public.orders o
      where o.id = order_id and o.owner_id = (select auth.uid())
    )
  );

create policy "Owner manages program assets" on public.program_assets
  for all to authenticated
  using (owner_id = (select auth.uid()))
  with check (owner_id = (select auth.uid()));

create policy "Owner manages party photo files" on storage.objects
  for all to authenticated
  using (
    bucket_id = 'party-photos'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  )
  with check (
    bucket_id = 'party-photos'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );

create policy "Owner manages program asset files" on storage.objects
  for all to authenticated
  using (
    bucket_id = 'program-assets'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  )
  with check (
    bucket_id = 'program-assets'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );

-- Give signed-in users API privileges; RLS above still limits every row to its owner.
grant select, insert, update, delete on public.orders to authenticated;
grant select, insert, update, delete on public.purchases to authenticated;
grant select, insert, update, delete on public.reviews to authenticated;
grant select, insert, update, delete on public.order_photos to authenticated;
grant select, insert, update, delete on public.program_assets to authenticated;

commit;

