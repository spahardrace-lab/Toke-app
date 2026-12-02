-- Выполни этот SQL в Supabase (SQL Editor -> New query -> Run),
-- чтобы поднять боевую базу для ТОКЕ.

create table if not exists visits (
  id bigint generated always as identity primary key,
  team_id text not null,
  cp_id int not null,
  is_arrival boolean not null,
  time_label text not null,
  comment text default '',
  created_at timestamptz default now()
);

create table if not exists nights (
  id bigint generated always as identity primary key,
  team_id text not null,
  lat double precision not null,
  lng double precision not null,
  time_label text not null,
  created_at timestamptz default now()
);

create table if not exists tracks (
  id bigint generated always as identity primary key,
  team_id text not null,
  imei text,
  lat double precision not null,
  lng double precision not null,
  recorded_at timestamptz default now()
);

-- Разрешаем чтение и запись по anonKey (для старта гонки; потом можно ужесточить RLS)
alter table visits enable row level security;
alter table nights enable row level security;
alter table tracks enable row level security;

create policy "public_all_visits" on visits for all using (true) with check (true);
create policy "public_all_nights" on nights for all using (true) with check (true);
create policy "public_all_tracks" on tracks for all using (true) with check (true);
