-- Check selected native foreign-key relationships after a restore that suspended triggers.
begin isolation level repeatable read read only;
set local search_path = pg_catalog, pg_temp;
set local row_security = off;

with checks(relationship, orphan_rows) as (
 select 'game_node_owner', count(*) from public.chaotic_game_nodes n
 where n.user_id is not null
  and not exists(select 1 from auth.users u where u.id=n.user_id)
 union all
 select 'turn_lobby', count(*) from public.chaotic_match_turns t
 where t.lobby_id is not null
  and not exists(select 1 from public.chaotic_lobbies l where l.id=t.lobby_id)
 union all
 select 'match_event_turn', count(*) from public.chaotic_match_events e
 where e.lobby_id is not null
  and not exists(select 1 from public.chaotic_match_turns t where t.lobby_id=e.lobby_id)
 union all
 select 'loadout_actor', count(*) from public.chaotic_preview_loadouts l
 where l.actor_id is not null
  and not exists(select 1 from auth.users u where u.id=l.actor_id)
 union all
 select 'loadout_turn', count(*) from public.chaotic_preview_loadouts l
 where l.lobby_id is not null
  and not exists(select 1 from public.chaotic_match_turns t where t.lobby_id=l.lobby_id)
 union all
 select 'training_hp_loadout', count(*) from public.chaotic_preview_hp_wallets w
 where (w.lobby_id,w.actor_id) is not null
  and not exists(select 1 from public.chaotic_preview_loadouts l
   where (l.lobby_id,l.actor_id)=(w.lobby_id,w.actor_id))
 union all
 select '3x3_hp_formation', count(*) from public.chaotic_preview_3x3_hp_wallets w
 where (w.lobby_id,w.actor_id,w.position) is not null
  and not exists(select 1 from public.chaotic_preview_3x3_allies a
   where (a.lobby_id,a.actor_id,a.position)=(w.lobby_id,w.actor_id,w.position))
 union all
 select '3x3_defense_attack_payment', count(*) from public.chaotic_preview_3x3_defense_windows d
 where (d.lobby_id,d.turn_no) is not null
  and not exists(select 1 from public.chaotic_preview_3x3_attack_spends s
   where (s.lobby_id,s.turn_no)=(d.lobby_id,d.turn_no))
 union all
 select '3x3_outcome_turn', count(*) from public.chaotic_preview_3x3_training_outcomes o
 where o.lobby_id is not null
  and not exists(select 1 from public.chaotic_match_turns t where t.lobby_id=o.lobby_id)
)
select count(*) as checked,
 count(*) filter (where orphan_rows>0) as mismatches,
 coalesce(jsonb_agg(jsonb_build_object('relationship',relationship,'orphan_rows',orphan_rows)
  order by relationship collate "C") filter (where orphan_rows>0),'[]'::jsonb) as violations
from checks;
commit;
