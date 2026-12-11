-- Staging only. Install after the private 3x3 reservation and the 1x1 Bomb pilot.
begin;

create table chaotic_internal.duardin_3x3_bomb_205_reveals (
 lobby_id uuid not null,
 turn_no integer not null,
 owner_id uuid not null,
 creature_slot smallint not null,
 creature_instance_id text not null,
 equipment_instance_id text not null,
 hp_before integer not null check(hp_before between 1 and 495),
 hp_max_before integer not null check(hp_max_before between hp_before and 495),
 primary key(lobby_id,turn_no),
 unique(lobby_id,turn_no,owner_id,creature_slot,creature_instance_id),
 foreign key(lobby_id,turn_no) references
  chaotic_internal.duardin_3x3_bomb_205_reservations(lobby_id,turn_no) on delete cascade
);
alter table chaotic_internal.duardin_3x3_bomb_205_reveals enable row level security;
revoke all on chaotic_internal.duardin_3x3_bomb_205_reveals from public,anon,authenticated;

alter table public.chaotic_preview_3x3_hp_wallets
 add column bomb_205_revealed_turn integer,
 add constraint chaotic_preview_3x3_bomb_205_hp_source
 foreign key(lobby_id,bomb_205_revealed_turn,actor_id,position,creature_instance_id)
 references chaotic_internal.duardin_3x3_bomb_205_reveals(lobby_id,turn_no,owner_id,creature_slot,creature_instance_id)
 deferrable initially deferred,
 drop constraint chaotic_preview_3x3_training_hp_bounds,
 add constraint chaotic_preview_3x3_training_hp_bounds check(
  hp_max=hp_initial+case when bomb_205_revealed_turn is null then 0 else 5 end
  and hp_remaining<=hp_max and damage_events between 0 and 120
  and (damage_events>0 or hp_remaining=hp_max)
 );

create table chaotic_internal.duardin_3x3_bomb_205_pending (
 lobby_id uuid not null,
 turn_no integer not null,
 owner_id uuid not null,
 creature_slot smallint not null,
 creature_instance_id text not null,
 revealed_turn integer not null,
 target_id uuid,
 target_slot smallint check(target_slot between 4 and 6),
 target_instance_id text,
 primary key(lobby_id,turn_no),
 foreign key(lobby_id,turn_no) references public.chaotic_preview_3x3_training_damage_events(lobby_id,turn_no) on delete cascade,
 foreign key(lobby_id,owner_id,creature_slot)
  references public.chaotic_preview_3x3_training_knockouts(lobby_id,defender_id,defender_slot) on delete cascade,
 foreign key(lobby_id,revealed_turn,owner_id,creature_slot,creature_instance_id)
  references chaotic_internal.duardin_3x3_bomb_205_reveals(lobby_id,turn_no,owner_id,creature_slot,creature_instance_id)
  on delete cascade,
 check(revealed_turn<=turn_no),
 check((target_id is null and target_slot is null and target_instance_id is null)
    or (target_id is not null and target_slot is not null and target_instance_id is not null))
);
alter table chaotic_internal.duardin_3x3_bomb_205_pending enable row level security;
revoke all on chaotic_internal.duardin_3x3_bomb_205_pending from public,anon,authenticated;

create function chaotic_internal.duardin_3x3_bomb_205_verified(
 gear public.chaotic_preview_3x3_private_equipment_checks,
 w public.chaotic_preview_3x3_defense_windows,
 p_catalog_attack_id text
) returns boolean language sql stable set search_path=''
as $fn$
 select p_catalog_attack_id='106'
  and gear.catalog_equipment_id='205'
  and gear.equipment_status='owned_original_equipment_in_slot'
  and exists(
   select 1 from chaotic_internal.duardin_3x3_bomb_205_reservations b
   where b.lobby_id=w.lobby_id and b.owner_id=w.defender_id and b.creature_slot=w.defender_slot
    and b.creature_instance_id=gear.defender_creature_instance_id
    and b.equipment_instance_id=gear.equipment_instance_id
    and ((b.turn_no=w.turn_no and b.attack_instance_id=w.attack_instance_id)
     or (b.turn_no<w.turn_no and exists(
      select 1 from public.chaotic_preview_3x3_hp_wallets h
      where h.lobby_id=b.lobby_id and h.actor_id=b.owner_id and h.position=b.creature_slot
       and h.creature_instance_id=b.creature_instance_id and h.bomb_205_revealed_turn=b.turn_no
     )))
  )
$fn$;
revoke all on function chaotic_internal.duardin_3x3_bomb_205_verified(
 public.chaotic_preview_3x3_private_equipment_checks,public.chaotic_preview_3x3_defense_windows,text
) from public,anon,authenticated;

create function chaotic_internal.activate_duardin_3x3_bomb_205(
 hp public.chaotic_preview_3x3_hp_wallets,p_turn integer,p_attack_instance text
) returns public.chaotic_preview_3x3_hp_wallets language plpgsql set search_path=''
as $fn$
declare
 b chaotic_internal.duardin_3x3_bomb_205_reservations;
begin
 -- Called only after the 106 context, combat reaction and payment are validated.
 select * into b from chaotic_internal.duardin_3x3_bomb_205_reservations
 where lobby_id=hp.lobby_id and turn_no=p_turn;
 if not found then return hp;end if;
 if b.owner_id is distinct from hp.actor_id or b.creature_slot is distinct from hp.position
  or b.creature_instance_id is distinct from hp.creature_instance_id or b.attack_instance_id is distinct from p_attack_instance
  or b.hp_before is distinct from hp.hp_remaining or b.hp_max_before is distinct from hp.hp_max
  or hp.bomb_205_revealed_turn is not null or hp.hp_max>495
 then raise exception 'O portador ou o HP original da Bomba mudou antes da revelação';end if;
 insert into chaotic_internal.duardin_3x3_bomb_205_reveals(
  lobby_id,turn_no,owner_id,creature_slot,creature_instance_id,equipment_instance_id,hp_before,hp_max_before
 ) values(b.lobby_id,b.turn_no,b.owner_id,b.creature_slot,b.creature_instance_id,b.equipment_instance_id,b.hp_before,b.hp_max_before);
 update public.chaotic_preview_3x3_hp_wallets
 set hp_max=hp.hp_max+5,hp_remaining=hp.hp_remaining+5,bomb_205_revealed_turn=p_turn
 where lobby_id=hp.lobby_id and actor_id=hp.actor_id and position=hp.position returning * into hp;
 return hp;
end;
$fn$;
revoke all on function chaotic_internal.activate_duardin_3x3_bomb_205(public.chaotic_preview_3x3_hp_wallets,integer,text)
 from public,anon,authenticated;

create function chaotic_internal.open_duardin_3x3_bomb_205(
 hp public.chaotic_preview_3x3_hp_wallets,e public.chaotic_preview_3x3_training_damage_events
) returns boolean language plpgsql set search_path=''
as $fn$
begin
 insert into chaotic_internal.duardin_3x3_bomb_205_pending(
  lobby_id,turn_no,owner_id,creature_slot,creature_instance_id,revealed_turn
 )
 select e.lobby_id,e.turn_no,hp.actor_id,hp.position,hp.creature_instance_id,hp.bomb_205_revealed_turn
 where e.catalog_attack_id='106' and e.hp_after=0 and hp.bomb_205_revealed_turn is not null
  and exists(select 1 from public.chaotic_preview_3x3_training_knockouts k
   where k.lobby_id=e.lobby_id and k.turn_no=e.turn_no and k.catalog_attack_id='106'
    and k.attacker_id=e.attacker_id and k.attack_instance_id=e.attack_instance_id
    and k.defender_id=hp.actor_id and k.defender_slot=hp.position
    and k.defender_creature_instance_id=hp.creature_instance_id and k.hp_before=e.hp_before)
  and exists(select 1 from public.chaotic_preview_3x3_hp_wallets h
   where h.lobby_id=e.lobby_id and h.hp_remaining>0 and h.actor_id in(e.attacker_id,e.defender_id));
 return found;
end;
$fn$;
revoke all on function chaotic_internal.open_duardin_3x3_bomb_205(
 public.chaotic_preview_3x3_hp_wallets,public.chaotic_preview_3x3_training_damage_events
) from public,anon,authenticated;

create function public.chaotic_get_preview_3x3_bomb_205(p_lobby_id uuid)
returns jsonb language plpgsql stable security definer set search_path=''
as $fn$
declare
 actor uuid:=auth.uid();
 m public.chaotic_match_turns;
 b chaotic_internal.duardin_3x3_bomb_205_pending;
 candidates jsonb;
begin
 select * into m from public.chaotic_match_turns where lobby_id=p_lobby_id;
 if actor is null or m.lobby_id is null or actor not in(m.host_id,m.guest_id)
  or not exists(select 1 from public.chaotic_lobbies l where l.id=m.lobby_id and l.mode='3x3'
    and l.host_id=m.host_id and l.guest_id=m.guest_id)
 then raise exception 'Bomba de Fogo restrita aos participantes do treino 3x3';end if;
 if m.status<>'active' then return null;end if;
 select * into b from chaotic_internal.duardin_3x3_bomb_205_pending
 where lobby_id=p_lobby_id and turn_no=m.turn_no;
 if not found then return null;end if;
 if actor=b.owner_id and b.target_id is null then
  select coalesce(jsonb_agg(jsonb_build_object('actor_id',h.actor_id,'slot',h.position)
    order by h.actor_id,h.position),'[]'::jsonb) into candidates
  from public.chaotic_preview_3x3_hp_wallets h
  where h.lobby_id=b.lobby_id and h.actor_id in(m.host_id,m.guest_id) and h.hp_remaining>0;
 end if;
 return jsonb_build_object('status',case when b.target_id is null then 'awaiting_target' else 'target_selected' end,
  'turn_no',b.turn_no,'owner_id',b.owner_id,'owner_slot',b.creature_slot,'damage',25,'training_only',true,
  'candidates',candidates,'target_id',b.target_id,'target_slot',b.target_slot);
end;
$fn$;
revoke all on function public.chaotic_get_preview_3x3_bomb_205(uuid) from public,anon,authenticated;
grant execute on function public.chaotic_get_preview_3x3_bomb_205(uuid) to authenticated;

create function public.chaotic_target_preview_3x3_bomb_205(
 p_lobby_id uuid,p_expected_turn integer,p_target_id uuid,p_target_slot integer
) returns jsonb language plpgsql security definer set search_path=''
as $fn$
declare
 actor uuid:=auth.uid();
 m public.chaotic_match_turns;
 b chaotic_internal.duardin_3x3_bomb_205_pending;
 target public.chaotic_preview_3x3_hp_wallets;
begin
 if actor is null or p_target_id is null or p_target_slot is null or p_target_slot not between 4 and 6
 then raise exception 'Alvo da Bomba de Fogo 3x3 inválido';end if;
 select * into m from public.chaotic_match_turns where lobby_id=p_lobby_id for update;
 if m.lobby_id is null or m.status<>'active' or m.turn_no is distinct from p_expected_turn
  or actor not in(m.host_id,m.guest_id) or p_target_id not in(m.host_id,m.guest_id)
  or not exists(select 1 from public.chaotic_lobbies l where l.id=m.lobby_id and l.mode='3x3'
    and l.status='ready' and l.expires_at>now() and l.host_id=m.host_id and l.guest_id=m.guest_id)
 then raise exception 'A escolha exige o turno ativo do treino 3x3';end if;
 select * into b from chaotic_internal.duardin_3x3_bomb_205_pending
 where lobby_id=p_lobby_id and turn_no=p_expected_turn;
 if b.owner_id is distinct from actor then raise exception 'Somente o dono da Bomba de Fogo escolhe o alvo';end if;
 if b.target_id is not null then
  if b.target_id is distinct from p_target_id or b.target_slot is distinct from p_target_slot
  then raise exception 'O alvo da Bomba de Fogo já foi escolhido';end if;
  return public.chaotic_get_preview_3x3_bomb_205(p_lobby_id);
 end if;
 select * into target from public.chaotic_preview_3x3_hp_wallets
 where lobby_id=p_lobby_id and actor_id=p_target_id and position=p_target_slot for update;
 if target.lobby_id is null or target.hp_remaining<1
 then raise exception 'A Bomba de Fogo exige um campeão vivo como alvo';end if;
 update chaotic_internal.duardin_3x3_bomb_205_pending
 set target_id=p_target_id,target_slot=p_target_slot,target_instance_id=target.creature_instance_id
 where lobby_id=p_lobby_id and turn_no=p_expected_turn;
 return public.chaotic_get_preview_3x3_bomb_205(p_lobby_id);
end;
$fn$;
revoke all on function public.chaotic_target_preview_3x3_bomb_205(uuid,integer,uuid,integer) from public,anon,authenticated;
grant execute on function public.chaotic_target_preview_3x3_bomb_205(uuid,integer,uuid,integer) to authenticated;

do $install$
declare
 context_sql text:=pg_get_functiondef('chaotic_internal.duardin_fallen_allies_context(uuid,integer,boolean)'::regprocedure);
 settle text:=pg_get_functiondef('public.chaotic_apply_preview_3x3_training_fallen_allies(uuid,integer)'::regprocedure);
 knockout text:=pg_get_functiondef('chaotic_internal.duardin_fallen_allies_knockout_matches(public.chaotic_preview_3x3_hp_wallets,public.chaotic_preview_3x3_hp_wallets,public.chaotic_preview_3x3_defense_windows)'::regprocedure);
 identity_sql text:=pg_get_functiondef('chaotic_internal.assert_duardin_3x3_champion(public.chaotic_preview_3x3_hp_wallets)'::regprocedure);
 pass_turn text:=pg_get_functiondef('chaotic_internal.duardin_106_pass_turn(uuid,integer,jsonb)'::regprocedure);
 outcome text:=pg_get_functiondef('public.chaotic_validate_3x3_training_outcome_source()'::regprocedure);
begin
 if md5(context_sql) is distinct from '47ac55b856dcd91b3d0b599a160459a7'
  or md5(settle) is distinct from 'f280e4967eaf79d623e7c8bd524b7d7f'
  or md5(knockout) is distinct from '61f95ddceeb4ff1e0381d3c98557465f'
  or md5(identity_sql) is distinct from '8549234cda503d81f875f91bd5383d73'
  or md5(pass_turn) is distinct from '671200ce2a4d32de9832d19e387025b2'
  or md5(outcome) is distinct from '76a17c943aad64714ba79ea1359ac8e1'
 then raise exception 'O esquema de Víbora, DNA ou passagem mudou; revise a ativação da Bomba 205';end if;

 execute replace(context_sql,$old$
  or gear.equipment_status<>'no_equipment_in_slot'
  or gear.equipment_instance_id is not null$old$,$new$
  or ((gear.equipment_status<>'no_equipment_in_slot' or gear.equipment_instance_id is not null)
   and not coalesce(chaotic_internal.duardin_3x3_bomb_205_verified(gear,w,proj.catalog_attack_id),false))$new$);

 execute replace(identity_sql,' and p_hp.hp_max=p_hp.hp_initial',$new$
    and p_hp.hp_max=p_hp.hp_initial+case when p_hp.bomb_205_revealed_turn is null then 0 else 5 end$new$);

 execute replace(knockout,'and c.defender_hp_at_contact=p_old.hp_remaining',$new$
   and c.defender_hp_at_contact=p_old.hp_remaining-case
    when e.catalog_attack_id='106' and p_old.bomb_205_revealed_turn=e.turn_no and exists(
     select 1 from chaotic_internal.duardin_3x3_bomb_205_reveals b
     where b.lobby_id=e.lobby_id and b.turn_no=e.turn_no and b.owner_id=p_old.actor_id
      and b.creature_slot=p_old.position and b.creature_instance_id=p_old.creature_instance_id
      and b.hp_before=c.defender_hp_at_contact and b.hp_max_before+5=p_old.hp_max
    ) then 5 else 0 end$new$);

 settle:=replace(settle,' after_hp:=greatest(0,dst.hp_remaining',$new$
 if attack.catalog_attack_id='106' then
  dst:=chaotic_internal.activate_duardin_3x3_bomb_205(dst,p_expected_turn,attack.attack_instance);
 end if;
 after_hp:=greatest(0,dst.hp_remaining$new$);
 execute replace(settle,' if after_hp=0 or source_after_hp=0 then',$new$
 if after_hp=0 and chaotic_internal.open_duardin_3x3_bomb_205(dst,event_row) then return event_row;end if;
 if after_hp=0 or source_after_hp=0 then$new$);

 execute replace(pass_turn,$old$ if lobby.mode='1x1' and exists(select 1 from chaotic_internal.duardin_1x1_bomb_205_events b$old$,$new$
 if lobby.mode='3x3' and exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending b
  where b.lobby_id=p_lobby_id and b.turn_no=p_expected_turn)
 then raise exception 'Conclua o efeito da Bomba de Fogo 3x3 antes de passar o turno';end if;
 if lobby.mode='1x1' and exists(select 1 from chaotic_internal.duardin_1x1_bomb_205_events b$new$);

 execute replace(outcome,' if new.viper_source_turn is not null then',$new$
 if exists(select 1 from chaotic_internal.duardin_3x3_bomb_205_pending b
  where b.lobby_id=new.lobby_id and b.turn_no=new.decided_turn)
 then raise exception 'Resultado exige a liquidação da Bomba de Fogo 3x3';end if;
 if new.viper_source_turn is not null then$new$);
end;
$install$;
commit;
