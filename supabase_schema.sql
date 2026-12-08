-- ============================================================
--  ТОКЕ — боевая схема Supabase (выполнить в SQL Editor → Run)
--  Универсальная таблица событий + справочники команд и КП.
--  Приложение пишет всё в `events` и читает оттуда же,
--  поэтому «отправка» и «приём» работают в обе стороны.
-- ============================================================

-- 1) Единая таблица событий ───────────────────────────────
--    kind: 0 = приход, 1 = уход, 2 = ночёвка, 3 = SOS,
--          4 = ручная отметка, 5 = GPS-точка трекера
create table if not exists events (
  id          bigint generated always as identity primary key,
  team_id     text        not null,
  cp_id       int         default 0,
  kind        int         not null,
  time_label  text        default '',
  comment     text        default '',
  lat         double precision,
  lng         double precision,
  imei        text,
  acked       boolean default false,
  created_at  timestamptz default now()
);

create index if not exists events_team_idx on events (team_id, created_at desc);
create index if not exists events_kind_idx on events (kind, created_at desc);
create index if not exists events_cp_idx   on events (cp_id, created_at desc);

-- 2) Справочник команд ────────────────────────────────────
create table if not exists teams (
  id            text primary key,
  name          text not null,
  members       text default '',
  start_number  int  default 0,
  color         bigint default 3869408384,
  progress      double precision default 0,
  status        text default 'На дистанции',
  updated_at    timestamptz default now()
);

-- 3) Справочник КП ────────────────────────────────────────
create table if not exists checkpoints (
  id        int primary key,
  name      text not null,
  short     text default '',
  km        int  default 0,
  serviced  boolean default false,
  stop      int  default 0,
  lat       double precision not null,
  lng       double precision not null,
  updated_at timestamptz default now()
);

-- 4) Доступ для приложения (publishable key) ───────────────
alter table events      enable row level security;
alter table teams       enable row level security;
alter table checkpoints enable row level security;

drop policy if exists public_all_events on events;
drop policy if exists public_all_teams  on teams;
drop policy if exists public_all_cps    on checkpoints;

create policy public_all_events on events      for all using (true) with check (true);
create policy public_all_teams  on teams       for all using (true) with check (true);
create policy public_all_cps    on checkpoints for all using (true) with check (true);

-- 5) Включаем «живые» обновления (если нужно Realtime) ────
-- alter publication supabase_realtime add table events;

-- ============================================================
--  Старые таблицы (visits / nights / tracks) больше не нужны,
--  приложение версии 1.2 работает только с `events`.
--  Если хочешь начать с чистого листа:
--    truncate events;
--    delete from teams;
--    delete from checkpoints;
-- ============================================================
