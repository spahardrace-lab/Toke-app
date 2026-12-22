-- TOKE 1.9.5+20: два отдельных GPS-трекера в одной команде и категории награждения.
-- Выполнить один раз в Supabase → SQL Editor → Run.

alter table if exists public.teams
  add column if not exists cat text default 'mix';

alter table if exists public.events
  add column if not exists member_index smallint default 0;

update public.teams
set cat = 'mix'
where cat is null or cat = '';

-- cat: mix = смешанная, fem = женская, male = мужская.
-- member_index: 0 = участник 1, 1 = участник 2.
