-- A generic defense pass from an older client cannot skip an eligible reaction.
begin;

create table chaotic_internal.duardin_105_declines (
 lobby_id uuid not null,
 turn_no integer not null,
 defender_id uuid not null,
 attack_instance text not null,
 primary key(lobby_id,turn_no),
 foreign key(lobby_id,turn_no) references public.chaotic_preview_3x3_defense_windows(lobby_id,turn_no) on delete cascade
);
alter table chaotic_internal.duardin_105_declines enable row level security;
revoke all on chaotic_internal.duardin_105_declines from public,anon,authenticated,service_role;

create function chaotic_internal.guard_duardin_105_defense_choice()
returns trigger language plpgsql security definer set search_path=''
as $fn$
begin
 if exists(select 1 from public.chaotic_preview_3x3_attack_spends s
   where s.lobby_id=old.lobby_id and s.turn_no=old.turn_no
    and s.catalog_attack_id='105' and s.attack_instance_id=old.attack_instance_id)
  and not exists(select 1 from chaotic_internal.duardin_105_intents i
   where i.lobby_id=old.lobby_id and i.turn_no=old.turn_no and i.defender_id=old.defender_id
    and i.attack_instance=old.attack_instance_id and i.state='pending')
  and not exists(select 1 from chaotic_internal.duardin_105_declines d
   where d.lobby_id=old.lobby_id and d.turn_no=old.turn_no and d.defender_id=old.defender_id
    and d.attack_instance=old.attack_instance_id)
  and not exists(select 1 from public.chaotic_preview_3x3_private_equipment_checks g
   where g.lobby_id=old.lobby_id and g.turn_no=old.turn_no
    and g.defender_id=old.defender_id and g.defender_slot=old.defender_slot
    and not ((g.equipment_status='no_equipment_in_slot' and g.equipment_instance_id is null)
      or chaotic_internal.vento_105_has_revealed_bomb(g)))
 then
  if chaotic_internal.duardin_105_context(old.lobby_id,old.turn_no) is not null then
   raise exception 'Atualize o Chaotic GO para escolher a reação de Duardin antes de passar a defesa';
  end if;
 end if;
 return new;
end;
$fn$;
revoke all on function chaotic_internal.guard_duardin_105_defense_choice() from public,anon,authenticated,service_role;
create trigger chaotic_guard_duardin_105_defense_choice
 before update of status on public.chaotic_preview_3x3_defense_windows
 for each row when (old.status='awaiting_defender' and new.status='defender_passed_preview')
 execute function chaotic_internal.guard_duardin_105_defense_choice();

create function public.chaotic_preview_duardin_105_decline(p_lobby_id uuid,p_expected_turn integer)
returns jsonb language plpgsql security definer set search_path=''
as $fn$
declare
 actor uuid:=auth.uid();
 context jsonb;
begin
 -- Serialize a refusal with other responses and with the original pass RPC.
 perform 1 from public.chaotic_match_turns where lobby_id=p_lobby_id
  and actor in(host_id,guest_id) for update;
 if not found then raise exception 'Somente o defensor na partida pode recusar a reação';end if;
 if not exists(select 1 from chaotic_internal.duardin_105_declines d
   where d.lobby_id=p_lobby_id and d.turn_no=p_expected_turn and d.defender_id=actor)
 then
  context:=chaotic_internal.duardin_105_context(p_lobby_id,p_expected_turn);
  if context is null then raise exception 'Nenhuma reação de Duardin disponível para recusar';end if;
  insert into chaotic_internal.duardin_105_declines(lobby_id,turn_no,defender_id,attack_instance)
   values(p_lobby_id,p_expected_turn,actor,context->>'attack_instance');
  perform public.chaotic_pass_preview_3x3_defense(p_lobby_id,p_expected_turn);
 end if;
 return jsonb_build_object('status','declined','turn_no',p_expected_turn);
end;
$fn$;
revoke all on function public.chaotic_preview_duardin_105_decline(uuid,integer) from public,anon,authenticated,service_role;
grant execute on function public.chaotic_preview_duardin_105_decline(uuid,integer) to authenticated;

commit;
