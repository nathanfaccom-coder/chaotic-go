-- Staging only. Install after the poison-origin Bomb pilot.
begin;

-- A reflection has its own verified knockout receipt. It cannot reuse the
-- original defender's knockout row or pose as a second paid attack.
create table chaotic_internal.duardin_3x3_bomb_205_reflected_origins (
 lobby_id uuid not null,
 turn_no integer not null,
 owner_id uuid not null,
 owner_slot smallint not null check(owner_slot between 4 and 6),
 owner_instance_id text not null,
 revealed_turn integer not null check(revealed_turn between 1 and turn_no-1),
 attack_instance_id text not null,
 catalog_attack_id text not null check(catalog_attack_id in('105','106')),
 raw_damage integer not null,
 hp_before integer not null check(hp_before between 1 and 2*raw_damage),
 damage_events_before integer not null check(damage_events_before between 0 and 119),
 primary key(lobby_id,turn_no),
 unique(lobby_id,turn_no,owner_id,owner_slot,owner_instance_id),
 foreign key(lobby_id,turn_no) references
  public.chaotic_preview_3x3_training_damage_events(lobby_id,turn_no) on delete cascade,
 foreign key(lobby_id,revealed_turn,owner_id,owner_slot,owner_instance_id) references
  chaotic_internal.duardin_3x3_bomb_205_reveals(lobby_id,turn_no,owner_id,creature_slot,creature_instance_id) on delete cascade,
 check((catalog_attack_id='105' and raw_damage=5) or (catalog_attack_id='106' and raw_damage=15))
);
alter table chaotic_internal.duardin_3x3_bomb_205_reflected_origins enable row level security;
revoke all on chaotic_internal.duardin_3x3_bomb_205_reflected_origins from public,anon,authenticated;

alter table chaotic_internal.duardin_3x3_bomb_205_pending
 add column reflection_origin boolean not null default false,
 add constraint chaotic_bomb_205_reflected_origin_shape check(not reflection_origin or poison_source_turn is null),
 drop constraint chaotic_bomb_205_root_knockout_fk,
 drop column root_owner_id,
 drop column root_creature_slot;
alter table chaotic_internal.duardin_3x3_bomb_205_pending
 add column root_owner_id uuid generated always as
  (case when blast_no=1 and poison_source_turn is null and not reflection_origin then owner_id end) stored,
 add column root_creature_slot smallint generated always as
  (case when blast_no=1 and poison_source_turn is null and not reflection_origin then creature_slot end) stored,
 add column reflected_owner_id uuid generated always as (case when reflection_origin then owner_id end) stored,
 add column reflected_creature_slot smallint generated always as (case when reflection_origin then creature_slot end) stored,
 add column reflected_instance_id text generated always as (case when reflection_origin then creature_instance_id end) stored,
 add constraint chaotic_bomb_205_root_knockout_fk foreign key(lobby_id,root_owner_id,root_creature_slot)
  references public.chaotic_preview_3x3_training_knockouts(lobby_id,defender_id,defender_slot) on delete cascade,
 add constraint chaotic_bomb_205_root_reflection_fk
  foreign key(lobby_id,turn_no,reflected_owner_id,reflected_creature_slot,reflected_instance_id)
  references chaotic_internal.duardin_3x3_bomb_205_reflected_origins(lobby_id,turn_no,owner_id,owner_slot,owner_instance_id)
  on delete cascade;

create function chaotic_internal.open_next_duardin_3x3_reflected_bomb_205(m public.chaotic_match_turns)
returns boolean language plpgsql set search_path=''
as $fn$
declare
 origin chaotic_internal.duardin_3x3_bomb_205_reflected_origins;
begin
 -- Both HP transitions and the original paid attack are already settled.
 -- An all-dead board has no target and follows the original draw rules.
 if m.status<>'active' or not exists(select 1 from public.chaotic_preview_3x3_hp_wallets h
  where h.lobby_id=m.lobby_id and h.actor_id in(m.host_id,m.guest_id) and h.hp_remaining>0)
 then return false;end if;
 insert into chaotic_internal.duardin_3x3_bomb_205_reflected_origins(
  lobby_id,turn_no,owner_id,owner_slot,owner_instance_id,revealed_turn,
  attack_instance_id,catalog_attack_id,raw_damage,hp_before,damage_events_before
 )
 select r.lobby_id,r.turn_no,r.attacker_id,r.attacker_slot,r.attacker_instance,h.bomb_205_revealed_turn,
  r.attack_instance,r.catalog_attack_id,r.raw_damage,r.hp_before,r.damage_events_before
 from chaotic_internal.duardin_3x3_reflection_events r
 join public.chaotic_preview_3x3_training_damage_events e on (e.lobby_id,e.turn_no)=(r.lobby_id,r.turn_no)
 join public.chaotic_preview_3x3_attack_spends s on (s.lobby_id,s.turn_no)=(e.lobby_id,e.turn_no)
 join public.chaotic_preview_3x3_contact_intents c on (c.lobby_id,c.turn_no)=(e.lobby_id,e.turn_no)
 join public.chaotic_preview_3x3_hp_wallets h
  on (h.lobby_id,h.actor_id,h.position,h.creature_instance_id)=(r.lobby_id,r.attacker_id,r.attacker_slot,r.attacker_instance)
 where (r.lobby_id,r.turn_no,r.attacker_id)=(m.lobby_id,m.turn_no,m.current_player)
  and r.defender_id in(m.host_id,m.guest_id) and r.defender_id<>r.attacker_id
  and r.catalog_attack_id in('105','106') and r.settled and r.prevented_damage=0 and r.hp_after=0
  and h.hp_remaining=0 and h.damage_events=r.damage_events_before+1
  and h.bomb_205_revealed_turn is not null and h.bomb_205_revealed_turn<r.turn_no
  and (e.attacker_id,e.defender_id,e.attacker_slot,e.defender_slot,e.attack_instance_id,e.catalog_attack_id)
     =(r.attacker_id,r.defender_id,r.attacker_slot,r.defender_slot,r.attack_instance,r.catalog_attack_id)
  and (c.attacker_creature_instance_id,c.defender_creature_instance_id,c.attacker_hp_at_contact)
     =(r.attacker_instance,r.defender_instance,r.hp_before)
  and e.base_damage+e.bonus_damage+e.elemental_bonus_damage=r.raw_damage and e.duardin_prevented_damage=0
  and e.training_only and not e.official_hp_changed and not e.official_match_modified
  and (s.actor_id,s.attack_instance_id,s.catalog_attack_id)=(r.attacker_id,r.attack_instance,r.catalog_attack_id)
  and s.training_points_paid and s.training_card_spent and s.training_damage_applied and not s.official_match_modified
  and not exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending b
   where (b.lobby_id,b.owner_id,b.creature_instance_id)=(r.lobby_id,r.attacker_id,r.attacker_instance))
 returning * into origin;
 if not found then return false;end if;

 insert into chaotic_internal.duardin_3x3_bomb_205_pending(
  lobby_id,turn_no,blast_no,owner_id,creature_slot,creature_instance_id,revealed_turn,reflection_origin
 )
 select origin.lobby_id,origin.turn_no,coalesce(max(b.blast_no),0)+1,origin.owner_id,origin.owner_slot,
  origin.owner_instance_id,origin.revealed_turn,true
 from chaotic_internal.duardin_3x3_bomb_205_pending b
 where (b.lobby_id,b.turn_no)=(origin.lobby_id,origin.turn_no);
 return true;
end;
$fn$;
revoke all on function chaotic_internal.open_next_duardin_3x3_reflected_bomb_205(public.chaotic_match_turns)
 from public,anon,authenticated;

do $install$
declare
 vento text:=pg_get_functiondef('public.chaotic_apply_preview_3x3_training_base_105(uuid,integer)'::regprocedure);
 viper text:=pg_get_functiondef('public.chaotic_apply_preview_3x3_training_fallen_allies(uuid,integer)'::regprocedure);
 resolve text:=pg_get_functiondef('public.chaotic_respond_preview_3x3_bomb_205(uuid,integer,integer,text)'::regprocedure);
begin
 if md5(vento) is distinct from 'd63e0f944a5e23890fcfe3a1ad619eb5'
  or md5(viper) is distinct from 'ebb8985288d63855f48be3e01261b9fb'
  or md5(resolve) is distinct from '0fcdee59d96431d451d2e50b88b41868'
 then raise exception 'As liquidações 105, 106 ou da Bomba mudaram; revise a integração da reflexão';end if;

 execute replace(vento,$old$
  returning * into event_row;
  if cardinality(defeated_teams)>0 then$old$,$new$
  returning * into event_row;
  if chaotic_internal.open_next_duardin_3x3_reflected_bomb_205(m) then return event_row;end if;
  if cardinality(defeated_teams)>0 then$new$);

 viper:=replace(viper,' source_after_hp integer;',' source_after_hp integer; reflected_bomb_open boolean:=false;');
 -- Keep the original 106 infection if the defender survived while the
 -- reflected KO only postponed a result. The Bomb is a separate event.
 execute replace(viper,$old$
 if cardinality(defeated_teams)>0 then$old$,$new$
 if source_after_hp=0 and attack.catalog_attack_id='106' then
  reflected_bomb_open:=chaotic_internal.open_next_duardin_3x3_reflected_bomb_205(m);
 end if;
 if cardinality(defeated_teams)>0 and not reflected_bomb_open then$new$);

 -- When both combatants carried a revealed Bomb, the defender's direct
 -- knockout opens first. A reflected knockout can start the next window.
 execute replace(resolve,$old$
 elsif b.poison_source_turn is not null and chaotic_internal.open_next_duardin_3x3_poison_bomb_205(m) then$old$,$new$
 elsif b.poison_source_turn is null and chaotic_internal.open_next_duardin_3x3_reflected_bomb_205(m) then
  return chaotic_internal.describe_duardin_3x3_bomb_205(b,actor);
 elsif b.poison_source_turn is not null and chaotic_internal.open_next_duardin_3x3_poison_bomb_205(m) then$new$);
end;
$install$;
commit;
