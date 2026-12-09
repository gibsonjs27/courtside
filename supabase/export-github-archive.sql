-- Run read-only in the existing project's SQL Editor.
-- Save the archive value as courtside.json in the private GitHub repository.
-- Only the published property belongs in the public repository.
select jsonb_build_object(
  'version', 1,
  'games', coalesce((
    select jsonb_agg(data order by id) from public.private_games
    where not (data @> '{"deleted":true}'::jsonb)
  ), '[]'::jsonb),
  'clips', coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', id, 'game_id', game_id, 'title', title, 'item_id', item_id,
      'embed_url', coalesce(video_url, embed_url), 'permission_id', coalesce(video_permission_id, permission_id),
      'inline_player', inline_player
    ) order by created_at desc, id) from public.game_clips
  ), '[]'::jsonb),
  'published', jsonb_build_object(
    'version', 1, 'revision', 0,
    'profile', (select to_jsonb(p) - 'id' from public.public_profile p where id = 1),
    'games', coalesce((
      select jsonb_agg(to_jsonb(g) order by date desc, id) from public.approved_games g
    ), '[]'::jsonb),
    'highlights', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', id, 'game_id', game_id, 'title', title, 'embed_url', embed_url, 'inline_player', inline_player
      ) order by created_at desc, id) from public.published_highlights
    ), '[]'::jsonb)
  )
) as archive;
