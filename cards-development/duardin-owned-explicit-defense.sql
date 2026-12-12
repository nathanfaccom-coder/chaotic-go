-- Keep the original defense window open while an owned attack offers a reaction.
begin;

create function chaotic_internal.duardin_owned_defense_response(
 p_lobby_id uuid,p_turn_no integer,p_attack_id text,p_choice text default null
) returns jsonb language sql security invoker set search_path=''
as $fn$
 select case
  when p_attack_id='101' then public.chaotic_preview_duardin_101_protection(p_lobby_id,p_turn_no,p_choice)
  when p_attack_id='104' then public.chaotic_preview_duardin_104_protection(p_lobby_id,p_turn_no,p_choice)
  when p_attack_id='107' then public.chaotic_preview_duardin_107_protection(p_lobby_id,p_turn_no,p_choice)
  when p_attack_id='110' then public.chaotic_preview_duardin_110_protection(p_lobby_id,p_turn_no,p_choice)
  when p_attack_id in ('111','112') then public.chaotic_preview_duardin_attack_lock_protection(p_lobby_id,p_turn_no,p_choice)
  when p_attack_id in ('106','113','114') then public.chaotic_preview_duardin_fallen_allies_protection(p_lobby_id,p_turn_no,p_choice)
 end;
$fn$;
revoke all on function chaotic_internal.duardin_owned_defense_response(uuid,integer,text,text) from public,anon,authenticated,service_role;

create function chaotic_internal.guard_duardin_owned_defense_choice()
returns trigger language plpgsql security definer set search_path=''
as $fn$
declare
 attack_id text;
 offer jsonb;
begin
 select s.catalog_attack_id into attack_id from public.chaotic_preview_3x3_attack_spends s
 where s.lobby_id=old.lobby_id and s.turn_no=old.turn_no and s.actor_id=old.attacker_id
  and s.attack_instance_id=old.attack_instance_id;
 if attack_id is null or attack_id not in ('101','104','106','107','110','111','112','113','114') then
  return new;
 end if;

 -- Leave equipment outside the supported training resolutions on its native path.
 if exists(select 1 from public.chaotic_preview_3x3_private_equipment_checks g
  where g.lobby_id=old.lobby_id and g.turn_no=old.turn_no and g.defender_id=old.defender_id
   and g.defender_slot=old.defender_slot
   and not ((g.equipment_status='no_equipment_in_slot' and g.equipment_instance_id is null)
    or case when attack_id='106' then coalesce(chaotic_internal.duardin_3x3_bomb_205_verified(g,old,attack_id),false)
            else chaotic_internal.vento_105_has_revealed_bomb(g) end)) then
  return new;
 end if;

 -- These RPCs already distinguish an unavailable reaction from a saved choice,
 -- and validate the defender, turn, identity, damage, tokens and equipment.
 -- A quote created by the fire RPC rolls back with a rejected defense pass.
 offer:=chaotic_internal.duardin_owned_defense_response(old.lobby_id,old.turn_no,attack_id);
 if coalesce(offer->>'status','') not in ('chosen','unavailable') then
  raise exception 'Atualize o Chaotic GO para escolher a reação de Duardin antes de passar a defesa';
 end if;
 return new;
end;
$fn$;
revoke all on function chaotic_internal.guard_duardin_owned_defense_choice() from public,anon,authenticated,service_role;
create trigger chaotic_guard_duardin_owned_defense_choice
 before update of status on public.chaotic_preview_3x3_defense_windows
 for each row when (old.status='awaiting_defender' and new.status='defender_passed_preview')
 execute function chaotic_internal.guard_duardin_owned_defense_choice();

commit;
