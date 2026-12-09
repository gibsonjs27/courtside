begin;

alter table public.approved_games
  add column label text check (label in ('district', 'tournament'));

-- Capture only the label when a game is published. Existing public rows
-- start unlabeled, including games with unpublished edits.
create function public.capture_approved_game_label() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  select case when data->>'label' in ('district', 'tournament') then data->>'label' end
    into new.label
    from public.private_games where id = new.id;
  return new;
end;
$$;

revoke all on function public.capture_approved_game_label() from public, anon, authenticated;
create trigger capture_approved_game_label before insert or update on public.approved_games
for each row execute function public.capture_approved_game_label();

commit;
