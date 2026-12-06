-- Trading Journal (Candlebook) — Initial Supabase Schema, RLS, and Storage Policies
-- Run via `supabase db push` or Supabase SQL Editor.

create extension if not exists "pgcrypto";

-- ============================================================================
-- 1. Helper trigger for updated_at
-- ============================================================================
create or replace function public.set_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at = timezone('utc', now());
  return new;
end;
$$;

-- ============================================================================
-- 2. Profiles
-- ============================================================================
create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  display_name text not null default '',
  email text not null default '',
  avatar_url text,
  created_at timestamptz not null default timezone('utc', now()),
  updated_at timestamptz not null default timezone('utc', now())
);

alter table public.profiles enable row level security;

create policy "Users can view their own profile"
  on public.profiles for select
  using (auth.uid() = id);

create policy "Users can insert their own profile"
  on public.profiles for insert
  with check (auth.uid() = id);

create policy "Users can update their own profile"
  on public.profiles for update
  using (auth.uid() = id)
  with check (auth.uid() = id);

drop trigger if exists trg_profiles_updated_at on public.profiles;
create trigger trg_profiles_updated_at
  before update on public.profiles
  for each row execute function public.set_updated_at();

create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.profiles (id, display_name, email)
  values (
    new.id,
    coalesce(new.raw_user_meta_data ->> 'display_name', split_part(coalesce(new.email, ''), '@', 1)),
    coalesce(new.email, '')
  )
  on conflict (id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- ============================================================================
-- 3. Journal Entries
-- ============================================================================
create table if not exists public.journal_entries (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  entry_date date not null,
  title text not null default '',
  content_json jsonb not null default '[{"insert":"\n"}]'::jsonb,
  plain_text text not null default '',
  mood text,
  show_margin_line boolean not null default true,
  created_at timestamptz not null default timezone('utc', now()),
  updated_at timestamptz not null default timezone('utc', now()),
  deleted_at timestamptz
);

create unique index if not exists idx_journal_entries_user_date_active
  on public.journal_entries (user_id, entry_date)
  where deleted_at is null;

create index if not exists idx_journal_entries_user_updated
  on public.journal_entries (user_id, updated_at desc);

alter table public.journal_entries enable row level security;

create policy "Users can view own journal entries"
  on public.journal_entries for select
  using (auth.uid() = user_id);

create policy "Users can create own journal entries"
  on public.journal_entries for insert
  with check (auth.uid() = user_id);

create policy "Users can update own journal entries"
  on public.journal_entries for update
  using (auth.uid() = user_id)
  with check (auth.uid() = user_id);

create policy "Users can delete own journal entries"
  on public.journal_entries for delete
  using (auth.uid() = user_id);

drop trigger if exists trg_journal_entries_updated_at on public.journal_entries;
create trigger trg_journal_entries_updated_at
  before update on public.journal_entries
  for each row execute function public.set_updated_at();

-- ============================================================================
-- 4. Journal Tags & Entry Tags
-- ============================================================================
create table if not exists public.journal_tags (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  name text not null,
  color text not null default '#704628',
  created_at timestamptz not null default timezone('utc', now()),
  updated_at timestamptz not null default timezone('utc', now())
);

create unique index if not exists idx_journal_tags_user_lower_name
  on public.journal_tags (user_id, lower(name));

alter table public.journal_tags enable row level security;

create policy "Users can view own tags"
  on public.journal_tags for select
  using (auth.uid() = user_id);

create policy "Users can insert own tags"
  on public.journal_tags for insert
  with check (auth.uid() = user_id);

create policy "Users can update own tags"
  on public.journal_tags for update
  using (auth.uid() = user_id)
  with check (auth.uid() = user_id);

create policy "Users can delete own tags"
  on public.journal_tags for delete
  using (auth.uid() = user_id);

drop trigger if exists trg_journal_tags_updated_at on public.journal_tags;
create trigger trg_journal_tags_updated_at
  before update on public.journal_tags
  for each row execute function public.set_updated_at();

create table if not exists public.entry_tags (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  entry_id uuid not null references public.journal_entries(id) on delete cascade,
  tag_id uuid not null references public.journal_tags(id) on delete cascade,
  created_at timestamptz not null default timezone('utc', now()),
  unique (entry_id, tag_id)
);

create index if not exists idx_entry_tags_entry_id on public.entry_tags (entry_id);
create index if not exists idx_entry_tags_tag_id on public.entry_tags (tag_id);

alter table public.entry_tags enable row level security;

create policy "Users can view own entry tags"
  on public.entry_tags for select
  using (auth.uid() = user_id);

create policy "Users can insert own entry tags"
  on public.entry_tags for insert
  with check (
    auth.uid() = user_id
    and exists (
      select 1 from public.journal_entries e
      where e.id = entry_id and e.user_id = auth.uid()
    )
    and exists (
      select 1 from public.journal_tags t
      where t.id = tag_id and t.user_id = auth.uid()
    )
  );

create policy "Users can delete own entry tags"
  on public.entry_tags for delete
  using (auth.uid() = user_id);

-- ============================================================================
-- 5. Journal Images
-- ============================================================================
create table if not exists public.journal_images (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  entry_id uuid not null references public.journal_entries(id) on delete cascade,
  storage_path text not null,
  original_filename text,
  width integer,
  height integer,
  display_width double precision,
  created_at timestamptz not null default timezone('utc', now()),
  deleted_at timestamptz
);

create index if not exists idx_journal_images_user_entry
  on public.journal_images (user_id, entry_id);

alter table public.journal_images enable row level security;

create policy "Users can view own journal images"
  on public.journal_images for select
  using (auth.uid() = user_id);

create policy "Users can insert own journal images"
  on public.journal_images for insert
  with check (
    auth.uid() = user_id
    and exists (
      select 1 from public.journal_entries e
      where e.id = entry_id and e.user_id = auth.uid()
    )
  );

create policy "Users can update own journal images"
  on public.journal_images for update
  using (auth.uid() = user_id)
  with check (auth.uid() = user_id);

create policy "Users can delete own journal images"
  on public.journal_images for delete
  using (auth.uid() = user_id);

-- ============================================================================
-- 6. Storage Bucket & Object Policies (private per-user folder: <user_id>/...)
-- ============================================================================
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'journal-images',
  'journal-images',
  false,
  26214400,
  array['image/png', 'image/jpeg', 'image/webp']
)
on conflict (id) do nothing;

create policy "Users can read own journal images in storage"
  on storage.objects for select
  to authenticated
  using (
    bucket_id = 'journal-images'
    and (storage.foldername(name))[1] = auth.uid()::text
  );

create policy "Users can upload own journal images to storage"
  on storage.objects for insert
  to authenticated
  with check (
    bucket_id = 'journal-images'
    and (storage.foldername(name))[1] = auth.uid()::text
  );

create policy "Users can update own journal images in storage"
  on storage.objects for update
  to authenticated
  using (
    bucket_id = 'journal-images'
    and (storage.foldername(name))[1] = auth.uid()::text
  )
  with check (
    bucket_id = 'journal-images'
    and (storage.foldername(name))[1] = auth.uid()::text
  );

create policy "Users can delete own journal images in storage"
  on storage.objects for delete
  to authenticated
  using (
    bucket_id = 'journal-images'
    and (storage.foldername(name))[1] = auth.uid()::text
  );

-- ============================================================================
-- 7. Synchronized User Settings (Website <-> Android)
-- ============================================================================
create table if not exists public.user_settings (
  user_id uuid primary key references auth.users(id) on delete cascade,
  settings_json jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default timezone('utc', now())
);

alter table public.user_settings enable row level security;

create policy "Users can view own settings"
  on public.user_settings for select
  using (auth.uid() = user_id);

create policy "Users can insert own settings"
  on public.user_settings for insert
  with check (auth.uid() = user_id);

create policy "Users can update own settings"
  on public.user_settings for update
  using (auth.uid() = user_id)
  with check (auth.uid() = user_id);

drop trigger if exists trg_user_settings_updated_at on public.user_settings;
create trigger trg_user_settings_updated_at
  before update on public.user_settings
  for each row execute function public.set_updated_at();
