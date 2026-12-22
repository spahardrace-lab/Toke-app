-- ============================================================
--  ТОКЕ — боевая схема Supabase (выполнить в SQL Editor → Run)
--  Универсальная таблица событий + справочники команд и КП.
--  Приложение пишет всё в `events` и читает оттуда же,
--  поэтому «отправка» и «приём» работают в обе стороны.
-- ============================================================

-- 1) Единая таблица событий ───────────────────────────────
--    kind: 0 = приход, 1 = уход, 2 = ночёвка, 3 = SOS,
--          4 = SOS снят, 5 = GPS-точка трекера, 6 = комментарий гонщика,
--          7 = сход с сохранением последнего КП, 8 = общий старт гонки,
--          9 = фактический старт команды с КП1, 10 = сообщение штаба,
--          11 = подтверждение прочтения срочного сообщения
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
  member_index smallint default 0, -- 0/1: участник 1/2, только для GPS-точек
  fix_at      timestamptz,
  accuracy_m  double precision,
  speed_mps   double precision,
  heading_deg double precision,
  altitude_m  double precision,
  acked       boolean default false,
  created_at  timestamptz default now()
);

-- Добавочные поля для уже развёрнутой базы.
alter table events add column if not exists member_index smallint default 0;

create index if not exists events_team_idx on events (team_id, created_at desc);
create index if not exists events_kind_idx on events (kind, created_at desc);
create index if not exists events_cp_idx   on events (cp_id, created_at desc);

-- 2) Справочник команд ────────────────────────────────────
create table if not exists teams (
  id            text primary key,
  name          text not null,
  members       text default '',
  start_number  int  default 0,
  cat           text default 'mix', -- mix / fem / male
  color         bigint default 3869408384,
  progress      double precision default 0,
  status        text default 'На дистанции',
  updated_at    timestamptz default now()
);

-- Миграция для уже созданной базы: сохраняем отдельный зачёт команды.
alter table teams add column if not exists cat text default 'mix';
update teams set cat = 'mix' where cat is null or cat = '';

-- TOKE: скрытый тест GPS-расхождения участников одной команды.
-- Сравнение синхронизированных точек: временной разрыв не более 60 секунд.
-- Порог расхождения: 500 м. Приложение ничего из этого не показывает.
-- Выполнить один раз в Supabase → SQL Editor → Run.
-- Добавляется время фикса GPS и качество/движение, чтобы синхронизировать пары
-- по времени измерения, а не по времени отправки на сервер.
alter table public.events
  add column if not exists member_index smallint default 0,
  add column if not exists fix_at timestamptz,
  add column if not exists accuracy_m double precision,
  add column if not exists speed_mps double precision,
  add column if not exists heading_deg double precision,
  add column if not exists altitude_m double precision;

create index if not exists events_team_member_fix_idx
  on public.events(team_id, member_index, fix_at desc) where kind = 5;

create table if not exists public.team_separation_test_log (
  id bigserial primary key,
  team_id text not null,
  member1_event_id bigint not null,
  member2_event_id bigint not null,
  member1_at timestamptz not null,
  member2_at timestamptz not null,
  time_delta_seconds numeric(10,3) not null,
  member1_lat double precision not null,
  member1_lng double precision not null,
  member2_lat double precision not null,
  member2_lng double precision not null,
  member1_accuracy_m double precision,
  member2_accuracy_m double precision,
  member1_speed_mps double precision,
  member2_speed_mps double precision,
  member1_heading_deg double precision,
  member2_heading_deg double precision,
  member1_altitude_m double precision,
  member2_altitude_m double precision,
  distance_m numeric(12,2) not null,
  limit_m integer not null default 500,
  exceeded_limit boolean not null,
  -- Приблизительный пройденный отрезок между соседними парными GPS-замерами.
  member1_segment_m numeric(12,2) not null default 0,
  member2_segment_m numeric(12,2) not null default 0,
  segment_delta_m numeric(12,2) not null default 0,
  member1_cumulative_m numeric(14,2) not null default 0,
  member2_cumulative_m numeric(14,2) not null default 0,
  cumulative_delta_m numeric(14,2) not null default 0,
  segment_elapsed_seconds numeric(12,3) not null default 0,
  paired_at timestamptz not null default now(),
  constraint team_separation_events_differ check (member1_event_id <> member2_event_id)
);

-- Позволяет применить обновлённый скрипт поверх ранней версии теста.
alter table public.team_separation_test_log
  add column if not exists member1_segment_m numeric(12,2) not null default 0,
  add column if not exists member2_segment_m numeric(12,2) not null default 0,
  add column if not exists segment_delta_m numeric(12,2) not null default 0,
  add column if not exists member1_cumulative_m numeric(14,2) not null default 0,
  add column if not exists member2_cumulative_m numeric(14,2) not null default 0,
  add column if not exists cumulative_delta_m numeric(14,2) not null default 0,
  add column if not exists segment_elapsed_seconds numeric(12,3) not null default 0;

alter table public.team_separation_test_log
  add column if not exists member1_accuracy_m double precision,
  add column if not exists member2_accuracy_m double precision,
  add column if not exists member1_speed_mps double precision,
  add column if not exists member2_speed_mps double precision,
  add column if not exists member1_heading_deg double precision,
  add column if not exists member2_heading_deg double precision,
  add column if not exists member1_altitude_m double precision,
  add column if not exists member2_altitude_m double precision;

-- Один фикс участвует максимум в одной паре.
create unique index if not exists team_separation_member1_event_uq
  on public.team_separation_test_log(member1_event_id);
create unique index if not exists team_separation_member2_event_uq
  on public.team_separation_test_log(member2_event_id);
create index if not exists team_separation_team_paired_idx
  on public.team_separation_test_log(team_id, paired_at desc);

alter table public.team_separation_test_log enable row level security;

create or replace function public.log_team_separation_test()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  partner public.events%rowtype;
  previous_pair public.team_separation_test_log%rowtype;
  m1_id bigint;
  m2_id bigint;
  m1_at timestamptz;
  m2_at timestamptz;
  m1_lat double precision;
  m1_lng double precision;
  m2_lat double precision;
  m2_lng double precision;
  m1_accuracy double precision;
  m2_accuracy double precision;
  m1_speed double precision;
  m2_speed double precision;
  m1_heading double precision;
  m2_heading double precision;
  m1_altitude double precision;
  m2_altitude double precision;
  new_fix_at timestamptz;
  hav double precision;
  hav1 double precision;
  hav2 double precision;
  dist_m double precision;
  seg1_m double precision := 0;
  seg2_m double precision := 0;
  cum1_m double precision := 0;
  cum2_m double precision := 0;
  elapsed_s double precision := 0;
  delta_s double precision;
  pair_midpoint timestamptz;
  previous_midpoint timestamptz;
begin
  -- Только координатные GPS-точки участников 1 и 2.
  if new.kind <> 5 or new.member_index is null or new.member_index not in (0, 1)
     or new.lat is null or new.lng is null or new.team_id is null then
    return new;
  end if;

  new_fix_at := coalesce(new.fix_at, new.created_at);

  -- Ближайший по времени ещё не использованный фикс второго участника,
  -- не дальше 60 секунд от этой точки.
  select e.* into partner
  from public.events e
  where e.kind = 5
    and e.team_id = new.team_id
    and e.member_index = (1 - new.member_index)
    and e.lat is not null and e.lng is not null
    and abs(extract(epoch from (coalesce(e.fix_at, e.created_at) - new_fix_at))) <= 60
    and not exists (
      select 1 from public.team_separation_test_log l
      where l.member1_event_id = e.id or l.member2_event_id = e.id
    )
  order by abs(extract(epoch from (coalesce(e.fix_at, e.created_at) - new_fix_at))), e.id desc
  limit 1;

  if not found then return new; end if;

  if new.member_index = 0 then
    m1_id := new.id; m1_at := new_fix_at;
    m1_lat := new.lat; m1_lng := new.lng;
    m1_accuracy := new.accuracy_m; m1_speed := new.speed_mps;
    m1_heading := new.heading_deg; m1_altitude := new.altitude_m;
    m2_id := partner.id; m2_at := coalesce(partner.fix_at, partner.created_at);
    m2_lat := partner.lat; m2_lng := partner.lng;
    m2_accuracy := partner.accuracy_m; m2_speed := partner.speed_mps;
    m2_heading := partner.heading_deg; m2_altitude := partner.altitude_m;
  else
    m1_id := partner.id; m1_at := coalesce(partner.fix_at, partner.created_at);
    m1_lat := partner.lat; m1_lng := partner.lng;
    m1_accuracy := partner.accuracy_m; m1_speed := partner.speed_mps;
    m1_heading := partner.heading_deg; m1_altitude := partner.altitude_m;
    m2_id := new.id; m2_at := new_fix_at;
    m2_lat := new.lat; m2_lng := new.lng;
    m2_accuracy := new.accuracy_m; m2_speed := new.speed_mps;
    m2_heading := new.heading_deg; m2_altitude := new.altitude_m;
  end if;

  delta_s := abs(extract(epoch from (m1_at - m2_at)));
  -- Расстояние между участниками на синхронизированной паре (Haversine).
  hav := power(sin(radians(m2_lat - m1_lat) / 2), 2)
       + cos(radians(m1_lat)) * cos(radians(m2_lat))
       * power(sin(radians(m2_lng - m1_lng) / 2), 2);
  hav := least(1.0, greatest(0.0, hav));
  dist_m := 6371000.0 * 2.0 * asin(sqrt(hav));

  pair_midpoint := m1_at + ((m2_at - m1_at) / 2);
  select l.* into previous_pair
  from public.team_separation_test_log l
  where l.team_id = new.team_id
  order by l.paired_at desc, l.id desc
  limit 1;

  if found then
    -- Длина GPS-отрезка каждого участника от предыдущей парной записи.
    -- Это оценка по сохранённым точкам, не длина прямой между КП.
    hav1 := power(sin(radians(m1_lat - previous_pair.member1_lat) / 2), 2)
          + cos(radians(previous_pair.member1_lat)) * cos(radians(m1_lat))
          * power(sin(radians(m1_lng - previous_pair.member1_lng) / 2), 2);
    hav1 := least(1.0, greatest(0.0, hav1));
    seg1_m := 6371000.0 * 2.0 * asin(sqrt(hav1));

    hav2 := power(sin(radians(m2_lat - previous_pair.member2_lat) / 2), 2)
          + cos(radians(previous_pair.member2_lat)) * cos(radians(m2_lat))
          * power(sin(radians(m2_lng - previous_pair.member2_lng) / 2), 2);
    hav2 := least(1.0, greatest(0.0, hav2));
    seg2_m := 6371000.0 * 2.0 * asin(sqrt(hav2));

    cum1_m := previous_pair.member1_cumulative_m + seg1_m;
    cum2_m := previous_pair.member2_cumulative_m + seg2_m;
    previous_midpoint := previous_pair.member1_at
                         + ((previous_pair.member2_at - previous_pair.member1_at) / 2);
    elapsed_s := abs(extract(epoch from (pair_midpoint - previous_midpoint)));
  end if;

  insert into public.team_separation_test_log (
    team_id, member1_event_id, member2_event_id,
    member1_at, member2_at, time_delta_seconds,
    member1_lat, member1_lng, member2_lat, member2_lng,
    member1_accuracy_m, member2_accuracy_m,
    member1_speed_mps, member2_speed_mps,
    member1_heading_deg, member2_heading_deg,
    member1_altitude_m, member2_altitude_m,
    distance_m, limit_m, exceeded_limit,
    member1_segment_m, member2_segment_m, segment_delta_m,
    member1_cumulative_m, member2_cumulative_m, cumulative_delta_m,
    segment_elapsed_seconds
  ) values (
    new.team_id, m1_id, m2_id,
    m1_at, m2_at, round(delta_s::numeric, 3),
    m1_lat, m1_lng, m2_lat, m2_lng,
    m1_accuracy, m2_accuracy, m1_speed, m2_speed,
    m1_heading, m2_heading, m1_altitude, m2_altitude,
    round(dist_m::numeric, 2), 500, dist_m > 500,
    round(seg1_m::numeric, 2), round(seg2_m::numeric, 2),
    round(abs(seg1_m - seg2_m)::numeric, 2),
    round(cum1_m::numeric, 2), round(cum2_m::numeric, 2),
    round(abs(cum1_m - cum2_m)::numeric, 2), round(elapsed_s::numeric, 3)
  ) on conflict do nothing;

  return new;
end;
$$;

drop trigger if exists events_team_separation_test on public.events;
create trigger events_team_separation_test
after insert on public.events
for each row execute function public.log_team_separation_test();

-- Результаты смотрит организатор в Supabase SQL Editor, приложение их не читает:
-- select team_id, member1_at, member2_at, time_delta_seconds, distance_m,
--        member1_accuracy_m, member2_accuracy_m, member1_speed_mps, member2_speed_mps,
--        exceeded_limit, member1_segment_m, member2_segment_m, segment_delta_m,
--        member1_cumulative_m, member2_cumulative_m, cumulative_delta_m
-- from public.team_separation_test_log order by paired_at desc;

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
