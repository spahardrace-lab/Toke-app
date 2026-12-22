-- TOKE: выгрузка результатов скрытого теста.
-- Выполнять ПОСЛЕ накопления данных.
-- В Supabase → SQL Editor выберите один запрос, Run, затем Download CSV.
-- Сводка строится только по синхронным парам точек (временной разрыв до 60 сек).

-- 1) Итог по командам: расхождения, превышения 500 м и оценка пути по GPS-точкам.
with agg as (
  select
    team_id,
    count(*) as paired_samples,
    count(*) filter (where exceeded_limit) as samples_over_500m,
    round(100.0 * count(*) filter (where exceeded_limit) / nullif(count(*), 0), 2)
      as percent_over_500m,
    round(avg(distance_m), 2) as average_separation_m,
    round(max(distance_m), 2) as maximum_separation_m,
    round(avg(time_delta_seconds), 3) as average_time_skew_seconds,
    round(max(time_delta_seconds), 3) as maximum_time_skew_seconds,
    round(avg(member1_accuracy_m)::numeric, 2) as average_member1_gps_accuracy_m,
    round(avg(member2_accuracy_m)::numeric, 2) as average_member2_gps_accuracy_m,
    round(avg(member1_speed_mps)::numeric, 2) as average_member1_speed_mps,
    round(avg(member2_speed_mps)::numeric, 2) as average_member2_speed_mps,
    min(least(member1_at, member2_at)) as first_pair_at,
    max(greatest(member1_at, member2_at)) as last_pair_at
  from public.team_separation_test_log
  group by team_id
), latest as (
  select distinct on (team_id)
    team_id,
    member1_cumulative_m,
    member2_cumulative_m,
    cumulative_delta_m
  from public.team_separation_test_log
  order by team_id, paired_at desc, id desc
)
select
  a.team_id,
  a.paired_samples,
  a.samples_over_500m,
  a.percent_over_500m,
  a.average_separation_m,
  a.maximum_separation_m,
  round(l.member1_cumulative_m / 1000.0, 3) as member1_gps_km_estimate,
  round(l.member2_cumulative_m / 1000.0, 3) as member2_gps_km_estimate,
  round(l.cumulative_delta_m / 1000.0, 3) as within_team_gps_km_difference,
  a.average_time_skew_seconds,
  a.maximum_time_skew_seconds,
  a.average_member1_gps_accuracy_m,
  a.average_member2_gps_accuracy_m,
  a.average_member1_speed_mps,
  a.average_member2_speed_mps,
  a.first_pair_at,
  a.last_pair_at
from agg a
join latest l using (team_id)
order by a.team_id;

-- 2) Подробные синхронизированные пары. Это сырой диагностический протокол.
select
  team_id, member1_at, member2_at, time_delta_seconds,
  member1_lat, member1_lng, member2_lat, member2_lng,
  member1_accuracy_m, member2_accuracy_m,
  member1_speed_mps, member2_speed_mps,
  member1_heading_deg, member2_heading_deg,
  member1_altitude_m, member2_altitude_m,
  distance_m, limit_m, exceeded_limit,
  member1_segment_m, member2_segment_m, segment_delta_m,
  member1_cumulative_m, member2_cumulative_m, cumulative_delta_m,
  segment_elapsed_seconds
from public.team_separation_test_log
order by team_id, paired_at, id;

-- 3) Все исходные GPS-точки из приложения, включая точки,
-- которые не удалось сопоставить в пределах 60 секунд.
select
  team_id, member_index, imei, fix_at, created_at,
  lat, lng, accuracy_m, speed_mps, heading_deg, altitude_m,
  time_label, comment
from public.events
where kind = 5 and member_index in (0, 1)
order by team_id, created_at, id;
