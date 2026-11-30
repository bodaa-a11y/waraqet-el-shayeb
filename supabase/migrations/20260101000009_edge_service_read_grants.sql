-- Hosted projects may omit automatic Data API grants on newly created tables.
-- Edge Functions use SECURITY DEFINER RPCs for writes and need these explicit
-- reads for snapshots, action replays, challenges and media membership checks.
grant select on public.rooms,
  public.room_players,
  public.game_states,
  public.player_hands,
  public.game_actions,
  public.challenges,
  public.challenge_assignments
to service_role;
