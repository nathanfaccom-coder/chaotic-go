-- Staging only. Reserve a verified Bomb 205 for the eventual 3x3 settlement.
-- A reservation has no effect on HP, public equipment, knockouts or outcomes.
begin;

create table chaotic_internal.duardin_3x3_bomb_205_reservations (
 lobby_id uuid not null references public.chaotic_match_turns(lobby_id) on delete cascade,
 turn_no integer not null check(turn_no between 1 and 120),
 owner_id uuid not null references auth.users(id),
 creature_slot smallint not null check(creature_slot between 4 and 6),
 creature_instance_id text not null,
 equipment_instance_id text not null,
 attack_instance_id text not null,
 hp_before integer not null check(hp_before between 1 and 500),
 hp_max_before integer not null check(hp_max_before between hp_before and 500),
 primary key(lobby_id,turn_no),
 unique(lobby_id,owner_id,creature_instance_id),
 unique(lobby_id,owner_id,equipment_instance_id),
 foreign key(lobby_id,turn_no)
  references public.chaotic_preview_3x3_private_equipment_checks(lobby_id,turn_no) on delete cascade
);
alter table chaotic_internal.duardin_3x3_bomb_205_reservations enable row level security;
revoke all on chaotic_internal.duardin_3x3_bomb_205_reservations from public,anon,authenticated;

create function public.chaotic_reserve_preview_3x3_bomb_205(
 p_lobby_id uuid,p_expected_turn integer,p_equipment_instance_id text
) returns jsonb language plpgsql security definer set search_path=''
as $fn$
declare
 actor uuid:=auth.uid();
 m public.chaotic_match_turns;
 l public.chaotic_lobbies;
 w public.chaotic_preview_3x3_defense_windows;
 contact public.chaotic_preview_3x3_contact_intents;
 equipment public.chaotic_preview_3x3_private_equipment_checks;
 hp public.chaotic_preview_3x3_hp_wallets;
 reservation chaotic_internal.duardin_3x3_bomb_205_reservations;
 deck jsonb;
 album jsonb;
 matching_cards integer;
begin
 if actor is null or p_lobby_id is null or p_expected_turn is null or p_expected_turn not between 1 and 120
  or p_equipment_instance_id is null or p_equipment_instance_id !~ '^[A-Za-z0-9_-]{1,48}$'
 then raise exception 'Reserva de Bomba de Fogo inválida';end if;

 -- Keep the same lock order as payments and defense. The room lock
 -- serializes duplicate requests before they can create a second reservation.
 select * into m from public.chaotic_match_turns where lobby_id=p_lobby_id for update;
 select * into l from public.chaotic_lobbies where id=m.lobby_id and mode='3x3'
  and host_id=m.host_id and guest_id=m.guest_id;
 if l.id is null or actor not in(m.host_id,m.guest_id)
 then raise exception 'Reserva restrita aos participantes do treino 3x3';end if;

 select * into reservation from chaotic_internal.duardin_3x3_bomb_205_reservations
 where lobby_id=p_lobby_id and turn_no=p_expected_turn and owner_id=actor;
 if found then
  if reservation.equipment_instance_id is distinct from p_equipment_instance_id
  then raise exception 'Reserva de Bomba de Fogo já registrada para outra escolha';end if;
 else
  if m.status<>'active' or m.turn_no<>p_expected_turn or l.status<>'ready' or l.expires_at<=now()
  then raise exception 'Reserva exige o turno ativo do treino 3x3';end if;
  select * into w from public.chaotic_preview_3x3_defense_windows
  where lobby_id=p_lobby_id and turn_no=p_expected_turn for update;
  if w.status is distinct from 'awaiting_defender' or w.defender_id is distinct from actor
   or w.attacker_id is distinct from m.current_player or w.attacker_id=actor
  then raise exception 'Somente o defensor com prioridade aberta pode reservar a Bomba de Fogo';end if;

  select * into contact from public.chaotic_preview_3x3_contact_intents
  where lobby_id=p_lobby_id and turn_no=p_expected_turn;
  if contact.lobby_id is null or contact.attacker_id is distinct from w.attacker_id
   or contact.defender_id is distinct from actor or contact.defender_slot is distinct from w.defender_slot
   or contact.attacker_slot is distinct from w.attacker_slot or contact.damage_applied or contact.official_match_modified
   or not exists(select 1 from public.chaotic_preview_3x3_attack_spends s
    where s.lobby_id=p_lobby_id and s.turn_no=p_expected_turn and s.actor_id=w.attacker_id
     and s.attack_instance_id=w.attack_instance_id
     and (s.catalog_attack_id,s.training_attack_cost) in (('105',1),('106',3))
     and s.training_points_paid and s.training_card_spent
     and not s.training_damage_applied and not s.official_match_modified)
  then raise exception 'Reserva exige contato e pagamento originais do Vento Forte 105 ou da Víbora 106';end if;

  select * into equipment from public.chaotic_preview_3x3_private_equipment_checks
  where lobby_id=p_lobby_id and turn_no=p_expected_turn;
  if not found then
   equipment:=public.chaotic_inspect_preview_3x3_private_defender_equipment(p_lobby_id,p_expected_turn);
  end if;
  if equipment.defender_id is distinct from actor or equipment.attacker_id is distinct from w.attacker_id
   or equipment.defender_slot is distinct from w.defender_slot
   or equipment.defender_creature_instance_id is distinct from contact.defender_creature_instance_id
   or equipment.equipment_status is distinct from 'owned_original_equipment_in_slot'
   or equipment.catalog_equipment_id is distinct from '205'
   or equipment.equipment_name is distinct from 'Bomba de Fogo'
   or equipment.rule_code is distinct from 'increase_energy_5_death_damage_25'
   or equipment.equipment_instance_id is distinct from p_equipment_instance_id
  then raise exception 'A escolha precisa ser a Bomba de Fogo 205 original no defensor';end if;

  select * into hp from public.chaotic_preview_3x3_hp_wallets
  where lobby_id=p_lobby_id and actor_id=actor and position=w.defender_slot for update;
  if hp.creature_instance_id is distinct from equipment.defender_creature_instance_id
   or hp.hp_remaining is distinct from contact.defender_hp_at_contact or hp.hp_remaining<1
   or not exists(select 1 from public.chaotic_preview_3x3_allies a
    join public.chaotic_preview_3x3_face_states f using(lobby_id,actor_id,position)
    where a.lobby_id=p_lobby_id and a.actor_id=actor and a.position=w.defender_slot
     and a.deck_slot=equipment.source_deck_slot and a.creature_instance_id=hp.creature_instance_id
     and a.creature_name=hp.creature_name and f.face_up)
  then raise exception 'O portador original da Bomba mudou ou não está vivo e revelado';end if;

  -- Recheck ownership under locks if the defender made the original
  -- private inspection in a previous request.
  select data into deck from public.chaotic_game_nodes
  where user_id=actor and node_path in('decks/3x3_slot_'||equipment.source_deck_slot,'decks/3x3_'||equipment.source_deck_slot)
  order by (node_path='decks/3x3_slot_'||equipment.source_deck_slot) desc limit 1 for share;
  select data into album from public.chaotic_game_nodes
  where user_id=actor and node_path='album' for share;
  if deck->'criaturas'->>(w.defender_slot-1) is distinct from hp.creature_instance_id
   or deck->'equipamentos'->>(w.defender_slot-1) is distinct from p_equipment_instance_id
   or jsonb_typeof(album) is null or jsonb_typeof(album) not in('array','object')
  then raise exception 'O deck ou o álbum mudou depois da conferência da Bomba';end if;
  if jsonb_typeof(album)='object' then
   select coalesce(jsonb_agg(e.value),'[]'::jsonb) into album from jsonb_each(album) e;
  end if;
  select count(*) into matching_cards from jsonb_array_elements(album) e
  where e.value->>'id'=p_equipment_instance_id and e.value->>'tipoCarta'='Equipamento'
   having count(*)=1 and min(e.value->>'nome')='Bomba de Fogo';
  if matching_cards is null then raise exception 'A Bomba de Fogo deixou de ser uma carta original única no álbum';end if;

  if exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_reservations b
   where b.lobby_id=p_lobby_id and b.owner_id=actor
    and (b.creature_instance_id=hp.creature_instance_id or b.equipment_instance_id=p_equipment_instance_id))
  then raise exception 'A Bomba de Fogo já foi reservada para este treino';end if;
  insert into chaotic_internal.duardin_3x3_bomb_205_reservations(
   lobby_id,turn_no,owner_id,creature_slot,creature_instance_id,equipment_instance_id,
   attack_instance_id,hp_before,hp_max_before
  ) values(p_lobby_id,p_expected_turn,actor,w.defender_slot,hp.creature_instance_id,p_equipment_instance_id,
   w.attack_instance_id,hp.hp_remaining,hp.hp_max) returning * into reservation;
 end if;
 return jsonb_build_object(
  'status','reserved','turn_no',reservation.turn_no,'defender_slot',reservation.creature_slot,
  'catalog_equipment_id','205','equipment_instance_id',reservation.equipment_instance_id,
  'hp_before',reservation.hp_before,'hp_max_before',reservation.hp_max_before,'hp_bonus',5,
  'projected_hp',reservation.hp_before+5,'projected_hp_max',reservation.hp_max_before+5,
  'training_only',true
 );
end;
$fn$;
revoke all on function public.chaotic_reserve_preview_3x3_bomb_205(uuid,integer,text) from public,anon,authenticated;
grant execute on function public.chaotic_reserve_preview_3x3_bomb_205(uuid,integer,text) to authenticated;

commit;
