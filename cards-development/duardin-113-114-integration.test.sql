-- Run only against the isolated 3x3 training schema and staged resolvers.
-- Set -v viper_integration=1 after installing both original v0.1.89 poison files
-- and the staged Viper payment RPC to include its authenticated cases.
begin;

create function pg_temp.seed_duardin_fallen_allies(
 room uuid,host uuid,guest uuid,slot integer default 4,
 target_hp integer default 50,source_hp integer default 50,
 leader_tokens integer default 2,host_protector_slot integer default null,
 defender_terminal boolean default false,attacker_terminal boolean default false,
 defender_has_duardin boolean default true,defender_visible boolean default true,
 p_catalog_id text default '113',p_fallen integer default 0,target_creature text default null,host_creature text default null
) returns void language plpgsql as $seed$
declare
 t constant integer:=1;
 i constant integer:=1;
 instance constant text:='duardin-fallen-allies';
 fixture_owner uuid;
 base integer:=case p_catalog_id when '113' then 0 when '105' then 5 when '106' then 15 else 10 end;
 cost integer:=case p_catalog_id when '113' then 0 when '105' then 1 when '106' then 3 else 2 end;
 card_name text:=case p_catalog_id when '105' then 'Vento Forte' when '106' then 'Armadilha de Víbora'
  when '113' then 'PURGATÓRIO' else 'ESQUELETO' end;
 attacker_name text:=case when host_protector_slot=4 then 'Duardin' else coalesce(host_creature,'Johnes') end;
 attacker_elements jsonb:=case when host_protector_slot=4 then '["fogo","terra"]'::jsonb else '["terra"]'::jsonb end;
begin
 if host_creature is not null and host_protector_slot is distinct from 4 then
  select c.creature_elements into strict attacker_elements from public.chaotic_preview_card_reference c
  where c.kind='creature' and c.card_name=attacker_name;
 end if;
 insert into auth.users(id,instance_id,role,aud,email,created_at,updated_at)
 select id,'00000000-0000-0000-0000-000000000000','authenticated','authenticated',id::text||'@example.invalid',now(),now()
 from unnest(array[host,guest]) u(id);
  insert into public.chaotic_lobbies(id,code,host_id,guest_id,mode,status)
   values(room,upper(right(replace(room::text,'-',''),12)),host,guest,'3x3','ready');
  insert into public.chaotic_match_turns(lobby_id,host_id,guest_id,current_player,turn_no)
   values(room,host,guest,host,t);
  insert into public.chaotic_preview_3x3_allies
   (lobby_id,actor_id,position,deck_slot,creature_instance_id,creature_name,starting_tokens,remaining_tokens)
   select room,actor,pos,1,(case when actor=host then 'H' else 'G' end)||pos::text,
    case when actor=guest and pos=slot and target_creature is not null then target_creature
     when actor=guest and pos=4 and defender_has_duardin then 'Duardin' when actor=host and pos=host_protector_slot then 'Duardin' when actor=host and pos=4 then attacker_name when pos=4 then 'Johnes' when pos=5 then 'Promos' else 'Alakazaz' end,
    case when actor=host and pos=host_protector_slot then 2 when actor=host and pos=4 and attacker_name='Lion' then 1 else case pos when 4 then 2 when 5 then 3 else 5 end end,
    case when actor=guest and pos=4 then leader_tokens when actor=host and pos=host_protector_slot then 2 when actor=host and pos=4 and attacker_name='Lion' then 1 when pos=4 then 2 when pos=5 then 3 else 5 end
   from (select x.actor,y.pos from (values(host),(guest)) x(actor) cross join (values(4),(5),(6)) y(pos)) q;
  for fixture_owner in select unnest(array[host,guest]) loop
   perform set_config('request.jwt.claim.sub',fixture_owner::text,true);
   update public.chaotic_match_turns set current_player=fixture_owner where lobby_id=room;
   delete from public.chaotic_game_nodes where user_id=fixture_owner
    and node_path in ('decks/3x3_slot_1','decks/3x3_1','album');
   insert into public.chaotic_game_nodes(user_id,node_path,data)
   select fixture_owner,'decks/3x3_slot_1',
    jsonb_build_object('criaturas','[null,null,null]'::jsonb||jsonb_agg(creature_instance_id order by position))
   from public.chaotic_preview_3x3_allies where lobby_id=room and actor_id=fixture_owner;
   insert into public.chaotic_game_nodes(user_id,node_path,data)
   select fixture_owner,'album',jsonb_agg(entry)
   from (
    select a.creature_instance_id,jsonb_build_object(
     'id',a.creature_instance_id,'tipoCarta','Criatura','nome',a.creature_name,
     'tribo','Azul','tipo',
     case when a.creature_name='Duardin' then 'Lider' else 'Subordinado' end,
     'stats',jsonb_build_object('c','70','p','40','s','65','v','30','e',case
      when fixture_owner=host and position=4 then greatest(15,source_hp)
      when fixture_owner=guest and position=slot then greatest(15,target_hp) else 40 end)
    ) as entry
    from public.chaotic_preview_3x3_allies a where lobby_id=room and actor_id=fixture_owner
   ) cards;
   if to_regclass('chaotic_internal.duardin_combat_legacy_copies') is not null then
    -- Register only the synthetic Duardin copies created by this fixture.
    insert into chaotic_internal.duardin_combat_legacy_copies(owner_id,creature_instance_id,dna)
    select g.user_id,c.card->>'id',chaotic_internal.normalize_duardin_combat_dna(c.card->'stats')
     from public.chaotic_game_nodes g
     cross join lateral chaotic_internal.duardin_album_entries(g.data) c
     where g.user_id=fixture_owner and g.node_path='album' and c.card->>'nome'='Duardin'
    on conflict(owner_id,creature_instance_id) do update set dna=excluded.dna;
   end if;
   insert into public.chaotic_preview_3x3_hp_wallets
    (lobby_id,actor_id,position,creature_instance_id,creature_name,hp_initial,hp_max,hp_remaining,initialized_turn,damage_events)
   select room,actor_id,position,creature_instance_id,creature_name,
     case when creature_name='Duardin' then greatest(hp,15) else hp end,
     case when creature_name='Duardin' then greatest(hp,15) else hp end,
     case when fallen then 0 else hp end,1,
     case when fallen or (creature_name='Duardin' and hp<15) then 1 else 0 end
   from (select a.*,case when actor_id=host and position=4 then source_hp
     when actor_id=guest and position=slot then target_hp else 40 end as hp,
     ((defender_terminal and actor_id=guest and position<>slot)
      or (actor_id=host and position<>4 and (attacker_terminal or position>6-p_fallen))) as fallen
     from public.chaotic_preview_3x3_allies a where lobby_id=room and actor_id=fixture_owner) h;
  end loop;
  update public.chaotic_match_turns set current_player=host where lobby_id=room;
  insert into public.chaotic_preview_3x3_board_positions
   (lobby_id,actor_id,formation_slot,creature_instance_id,hex_position)
   select room,actor_id,position,creature_instance_id,
     case when actor_id=guest and position=slot then 4
       when actor_id=guest and position=4 and slot=5 then 5
       when position=4 then 4 when position=5 then 5 else 1 end
   from public.chaotic_preview_3x3_allies where lobby_id=room;
  insert into public.chaotic_preview_3x3_attack_wallets
   (lobby_id,actor_id,deck_slot,prepared_turn,last_draw_turn,total_cards)
   values(room,host,1,1,1,3);
  perform set_config('request.jwt.claim.sub',host::text,true);
  insert into public.chaotic_preview_3x3_contact_intents
  (lobby_id,turn_no,attacker_id,defender_id,attacker_slot,defender_slot,
   attacker_creature_instance_id,defender_creature_instance_id,
   attacker_hex,defender_hex,attacker_hp_at_contact,defender_hp_at_contact)
  values(room,t,host,guest,4,slot,'H4','G'||slot,4,4,source_hp,target_hp);
  -- Formation and contact triggers create the face states and reveal the
  -- combatants. An allied leader can separately have been revealed earlier.
  if slot<>4 and defender_visible then
   update public.chaotic_preview_3x3_face_states
    set face_up=true,revealed_turn=t,reveal_reason='combat'
    where lobby_id=room and actor_id=guest and position=4;
  end if;
  if host_protector_slot=5 then
   update public.chaotic_preview_3x3_face_states set face_up=true,revealed_turn=t,reveal_reason='combat'
    where lobby_id=room and actor_id=host and position=host_protector_slot;
  end if;
  insert into public.chaotic_preview_3x3_attack_projections
  (lobby_id,turn_no,actor_id,attack_deck_slot,attack_card_slot,attack_instance_id,
   catalog_attack_id,attack_name,base_damage,attack_cost,
   attacker_slot,defender_id,defender_slot,defender_hp_before,
   defender_hp_projected,projected_hp_loss,hypothetical_knockout)
  values(room,t,host,1,i,instance,p_catalog_id,card_name,base,cost,4,guest,slot,target_hp,greatest(0,target_hp-base),least(target_hp,base),target_hp<=base);
  insert into public.chaotic_preview_3x3_attack_hand
  (lobby_id,actor_id,card_slot,attack_instance_id,draw_position,card_state,spent_turn,spent_reason)
  values(room,host,i,instance,i,case when p_catalog_id in('105','106') then 'hand' else 'spent' end,
   case when p_catalog_id not in('105','106') then t end,case when p_catalog_id not in('105','106') then 'attack' end);
  insert into public.chaotic_preview_3x3_cost_inspections
  (lobby_id,turn_no,actor_id,attack_instance_id,card_slot,catalog_attack_id,
   attack_cost,points_available,can_afford,points_after_if_paid,hand_verified)
  values(room,t,host,instance,i,p_catalog_id,cost,3,true,3-cost,true);
  if p_catalog_id='105' then
   perform public.chaotic_spend_preview_3x3_attack(room,t);
   perform public.chaotic_open_preview_3x3_defense_window(room,t);
  elsif p_catalog_id='106' then
   begin
    perform public.chaotic_spend_preview_3x3_attack(room,t);
    raise exception 'Original payment accepted Viper without the staging RPC';
   exception when raise_exception then
    if position('ainda não possui dano experimental 3x3' in sqlerrm)=0 then raise;end if;
   end;
   perform public.chaotic_spend_preview_3x3_viper(room,t);
   perform public.chaotic_open_preview_3x3_defense_window(room,t);
  else
   insert into public.chaotic_preview_3x3_attack_spends
    (lobby_id,turn_no,actor_id,attack_deck_slot,card_slot,attack_instance_id,
     catalog_attack_id,training_attack_cost,points_before,points_after)
   values(room,t,host,1,i,instance,p_catalog_id,cost,3,3-cost);
   insert into public.chaotic_preview_3x3_defense_windows
    (lobby_id,turn_no,attacker_id,defender_id,attacker_slot,defender_slot,
     attack_instance_id,training_attack_cost,status,defender_passed_at)
   values(room,t,host,guest,4,slot,instance,cost,'awaiting_defender',null);
  end if;
  insert into public.chaotic_preview_3x3_elemental_inspections
  (lobby_id,turn_no,attacker_id,defender_id,attacker_slot,defender_slot,
   attack_instance_id,catalog_attack_id,attack_name,base_damage,
   fire_component,water_component,earth_component,air_component,
   special_resolution,attacker_hp_at_contact,defender_hp_at_contact)
  values(room,t,host,guest,4,slot,instance,p_catalog_id,card_name,base,0,0,0,0,'none',source_hp,target_hp);
  insert into public.chaotic_preview_3x3_creature_element_checks
  (lobby_id,turn_no,attacker_id,defender_id,attacker_slot,defender_slot,
   attacker_creature_instance_id,defender_creature_instance_id,
   attacker_creature_name,defender_creature_name,
   attacker_base_elements,defender_base_elements,
   fire_base_match,water_base_match,earth_base_match,air_base_match)
  values(room,t,host,guest,4,slot,'H4','G'||slot,attacker_name,
   coalesce(target_creature,case when slot=5 then 'Promos' when not defender_has_duardin then 'Johnes' else 'Duardin' end),
   attacker_elements,coalesce((select c.creature_elements from public.chaotic_preview_card_reference c
    where c.kind='creature' and c.card_name=target_creature),
    case when slot=5 then '[]'::jsonb when not defender_has_duardin then '["terra"]'::jsonb
    else '["fogo","terra"]'::jsonb end),false,false,false,false);
  insert into public.chaotic_preview_3x3_private_equipment_checks
  (lobby_id,turn_no,attacker_id,defender_id,defender_slot,
   defender_creature_instance_id,source_deck_slot,equipment_status)
  values(room,t,host,guest,slot,'G'||slot,1,'no_equipment_in_slot');

end;
$seed$;

\if :{?duardin_seed_only}
\else
\if :{?fallen_allies_concurrency}
select pg_temp.seed_duardin_fallen_allies(:'lobby',:'host',:'guest',
 target_hp=>5,source_hp=>5,defender_terminal=>true,attacker_terminal=>true,p_catalog_id=>:'attack_id');
commit;
\else
\if :{?viper_integration}
set local duardin.test_viper = 'on';
\endif

create function pg_temp.expect_fallen_allies_error(statement text,message text)
returns void language plpgsql as $check$
begin
 begin execute statement;
 exception when raise_exception then
  if position(message in sqlerrm)>0 then return;end if;
  raise;
 end;
 raise exception 'Expected rejection (%): %',message,statement;
end;
$check$;

create function pg_temp.reject_fallen_allies_archive()
returns trigger language plpgsql as $fail$
begin
 if current_setting('duardin.test_reject_fallen_allies_archive',true)='on' then
  raise exception 'Falha sintética ao arquivar a partida';
 end if;
 return new;
end;
$fail$;
create trigger test_reject_fallen_allies_archive
 before insert on public.chaotic_training_match_history
 for each row execute function pg_temp.reject_fallen_allies_archive();

do $test$
declare
 model text;
 s record;
 room uuid;
 host uuid;
 guest uuid;
 expected_base integer;
 expected_bonus integer;
 expected_damage integer;
 hp_d integer;
 hp_a integer;
 offer jsonb;
 reflection_offer jsonb;
 dmg public.chaotic_preview_3x3_training_damage_events;
 result public.chaotic_preview_3x3_training_outcomes;
 winner uuid;
 cost integer;
 reflected boolean;
 protected_reflection boolean;
 poison_preview jsonb;
 poison_expected boolean;
 expected_fallen integer;
 spend public.chaotic_preview_3x3_attack_spends;
begin
 foreach model in array (case when current_setting('duardin.test_viper',true)='on'
    then array['106','113','114'] else array['113','114'] end) loop
  expected_base:=case model when '106' then 15 when '113' then 0 else 10 end;
  for s in select * from (values
   (4,50,50,true,2,'pass',null,null,false,false,0),
   (4,50,50,true,2,'duardin_proteger',null,null,false,false,1),
   (5,50,50,true,2,'duardin_proteger',null,null,false,false,2),
   (4,50,50,true,1,'duardin_proteger',null,null,false,false,2),
   (4,50,50,true,2,'pass',null,null,false,false,2),
   (4,50,50,false,2,null,null,null,false,false,1),
   (4,50,50,true,2,'duardin_refletir',null,null,false,false,2),
   (4,50,50,true,2,'duardin_refletir',5,'duardin_proteger',false,false,1),
   (4,50,5,true,2,'duardin_refletir',null,null,false,true,2),
   (4,5,50,true,2,'duardin_refletir',4,'duardin_proteger',true,false,1),
   (4,5,5,true,2,'duardin_refletir',null,null,true,true,2),
   (4,5,5,true,2,'duardin_refletir',4,'pass',true,true,2),
   (4,5,50,false,2,null,null,null,true,false,1),
   (4,50,50,true,0,null,null,null,false,false,0)
  ) as cases(slot,hp_d,hp_a,duardin,tokens,choice,host_protector,response,last_d,last_a,fallen)
  loop
   if s.tokens=0 and model<>'106' then continue;end if;
   room:=gen_random_uuid();host:=gen_random_uuid();guest:=gen_random_uuid();
   expected_fallen:=case when model='106' then 0 else s.fallen end;
   expected_bonus:=5*expected_fallen;
   expected_damage:=expected_base+expected_bonus;
   reflected:=s.choice is not distinct from 'duardin_refletir';
   protected_reflection:=s.response is not distinct from 'duardin_proteger';
   cost:=case s.choice when 'duardin_proteger' then 1 when 'duardin_refletir' then 2 else 0 end;
   hp_d:=case when s.choice='duardin_proteger' then s.hp_d else greatest(0,s.hp_d-expected_damage) end;
   hp_a:=case when reflected and not protected_reflection then greatest(0,s.hp_a-2*expected_damage) else s.hp_a end;

   perform pg_temp.seed_duardin_fallen_allies(room,host,guest,s.slot,s.hp_d,s.hp_a,s.tokens,
    s.host_protector,s.last_d,s.last_a,s.duardin,p_catalog_id=>model,p_fallen=>s.fallen);
   if model='106' then
    spend:=public.chaotic_spend_preview_3x3_viper(room,1);
    if spend.points_before<>3 or spend.points_after<>0 or spend.training_attack_cost<>3
     or (select spent_points from public.chaotic_preview_3x3_attack_wallets where lobby_id=room and actor_id=host)<>3
     or (select card_state from public.chaotic_preview_3x3_attack_hand where lobby_id=room and actor_id=host and card_slot=1)<>'spent'
    then raise exception 'Viper did not pay exactly once';end if;
    if exists(select 1 from public.chaotic_preview_3x3_poison_statuses where lobby_id=room)
    then raise exception 'Payment alone applied poison';end if;
    perform set_config('request.jwt.claim.sub',guest::text,true);
    perform pg_temp.expect_fallen_allies_error(
     format('select public.chaotic_spend_preview_3x3_viper(%L,1)',room),'Somente o atacante');
    perform pg_temp.expect_fallen_allies_error(format(
     'insert into public.chaotic_preview_3x3_poison_statuses(lobby_id,actor_id,position,creature_instance_id,source_turn,source_attacker_id) values(%L,%L,%L,%L,1,%L)',
     room,guest,s.slot,'G'||s.slot,host),'Veneno 106 requer dano real');
    perform set_config('request.jwt.claim.sub',host::text,true);
   end if;
   perform pg_temp.expect_fallen_allies_error(
    format('select public.chaotic_preview_duardin_fallen_allies_protection(%L,1)',room),'Somente o defensor');
   perform set_config('request.jwt.claim.sub',gen_random_uuid()::text,true);
   perform pg_temp.expect_fallen_allies_error(
    format('select public.chaotic_apply_preview_3x3_training_fallen_allies(%L,1)',room),'Apenas o atacante');
   perform set_config('request.jwt.claim.sub',guest::text,true);
   offer:=public.chaotic_preview_duardin_fallen_allies_protection(room,1);
   if model in ('113','114') and offer->>'status'='awaiting_choice'
    and to_regprocedure('chaotic_internal.guard_duardin_owned_defense_choice()') is not null then
    perform pg_temp.expect_fallen_allies_error(
     format('select public.chaotic_pass_preview_3x3_defense(%L,1)',room),'Atualize o Chaotic GO');
   end if;
   if s.duardin and s.tokens>0 and expected_damage>0 then
    if offer->>'raw_damage' is distinct from expected_damage::text
     or offer->>'target_slot' is distinct from s.slot::text
     or offer->>'reflect_available' is distinct from (s.slot=4 and s.tokens>=2)::text
    then raise exception 'Incorrect offer for % in %: %',model,s,offer;end if;
    if s.slot=5 or s.tokens=1 then
     perform pg_temp.expect_fallen_allies_error(format(
      'select public.chaotic_preview_duardin_fallen_allies_protection(%L,1,%L)',room,'duardin_refletir'),'indisponível');
    end if;
    perform public.chaotic_preview_duardin_fallen_allies_protection(room,1,s.choice);
    if public.chaotic_preview_duardin_fallen_allies_protection(room,1)->>'choice' is distinct from s.choice
     or (select remaining_tokens from public.chaotic_preview_3x3_allies
          where lobby_id=room and actor_id=guest and position=4) is distinct from s.tokens
    then raise exception 'Choice replay failed or reservation consumed tokens';end if;
    if model='106' then
     perform pg_temp.expect_fallen_allies_error(format(
      'select public.chaotic_preview_duardin_fallen_allies_protection(%L,1,%L)',room,
      case when s.choice='pass' then 'duardin_proteger' else 'pass' end),'já foi reservada');
    end if;
   else
    if offer->>'status' is distinct from 'unavailable'
     or exists(select 1 from chaotic_internal.duardin_fallen_allies_intents where lobby_id=room)
    then raise exception 'Unexpected choice for zero damage or ordinary defender: %',offer;end if;
    perform public.chaotic_pass_preview_3x3_defense(room,1);
   end if;
   perform set_config('request.jwt.claim.sub',host::text,true);
   if s.host_protector is not null then
    reflection_offer:=public.chaotic_preview_duardin_fallen_allies_reflection(room,1);
    if reflection_offer->>'raw_damage' is distinct from (2*expected_damage)::text
    then raise exception 'Incorrect reflected damage for %: %',model,reflection_offer;end if;
    perform pg_temp.expect_fallen_allies_error(
     format('select public.chaotic_apply_preview_3x3_training_fallen_allies(%L,1)',room),'Escolha a reação');
    perform pg_temp.expect_fallen_allies_error(format(
     'select public.chaotic_preview_duardin_fallen_allies_reflection(%L,1,%L)',room,'duardin_refletir'),'Escolha inválida');
    perform public.chaotic_preview_duardin_fallen_allies_reflection(room,1,s.response);
   end if;

   if reflected and s.last_d and not s.last_a then
    perform set_config('duardin.test_reject_fallen_allies_archive','on',true);
    perform pg_temp.expect_fallen_allies_error(
     format('select public.chaotic_apply_preview_3x3_training_fallen_allies(%L,1)',room),'Falha sintética');
    perform set_config('duardin.test_reject_fallen_allies_archive','off',true);
    if exists(select 1 from public.chaotic_preview_3x3_training_damage_events where lobby_id=room)
     or exists(select 1 from chaotic_internal.duardin_fallen_allies_reflections where lobby_id=room)
     or exists(select 1 from public.chaotic_preview_3x3_training_knockouts where lobby_id=room)
     or exists(select 1 from public.chaotic_preview_3x3_training_outcomes where lobby_id=room)
     or (select remaining_tokens from public.chaotic_preview_3x3_allies
         where lobby_id=room and actor_id=guest and position=4) is distinct from 2
     or (select remaining_tokens from public.chaotic_preview_3x3_allies
         where lobby_id=room and actor_id=host and position=4) is distinct from 2
    then raise exception 'Archive failure left a partial settlement';end if;
   end if;

   dmg:=public.chaotic_apply_preview_3x3_training_fallen_allies(room,1);
   if dmg is distinct from public.chaotic_apply_preview_3x3_training_fallen_allies(room,1)
    or dmg.catalog_attack_id is distinct from model or dmg.base_damage is distinct from expected_base
    or dmg.bonus_damage is distinct from expected_bonus or dmg.defeated_allies_count is distinct from expected_fallen
    or dmg.hp_after is distinct from hp_d or dmg.damage_dealt is distinct from s.hp_d-hp_d
    or dmg.duardin_prevented_damage is distinct from (case when s.choice='duardin_proteger' then expected_damage else 0 end)
    or (select hp_remaining from public.chaotic_preview_3x3_hp_wallets
        where lobby_id=room and actor_id=host and position=4) is distinct from hp_a
    or (select remaining_tokens from public.chaotic_preview_3x3_allies
        where lobby_id=room and actor_id=guest and position=4) is distinct from s.tokens-cost
    or (select damage_events from public.chaotic_preview_3x3_hp_wallets
        where lobby_id=room and actor_id=guest and position=s.slot)
       is distinct from ((s.duardin and s.hp_d<15 and s.slot=4)::integer+(hp_d<s.hp_d)::integer)
   then raise exception 'Wrong damage, debit or replay for % in %: %',model,s,row_to_json(dmg);end if;
   if reflected and not exists(select 1 from chaotic_internal.duardin_fallen_allies_reflections
    where lobby_id=room and raw_damage=expected_damage and hp_after=hp_a
     and prevented_damage=(case when protected_reflection then expected_damage*2 else 0 end))
   then raise exception 'Wrong reflected result for % in %',model,s;end if;
   if s.host_protector is not null and (select remaining_tokens from public.chaotic_preview_3x3_allies
     where lobby_id=room and actor_id=host and position=s.host_protector)
     is distinct from (case when protected_reflection then 1 else 2 end)
   then raise exception 'Wrong reflected protection cost for %',model;end if;

   if exists(select 1 from public.chaotic_preview_3x3_training_attack_locks where lobby_id=room)
   then raise exception 'Attack % introduced an unrelated lock',model;end if;
   if (select count(*) from public.chaotic_preview_3x3_training_knockouts
        where lobby_id=room and catalog_attack_id=model)<>(hp_d=0)::integer
    or (select count(*) from public.chaotic_preview_duardin_105_knockouts(room)
        where duardin_reflection and catalog_attack_id=model and defender_id=host)<>(hp_a=0)::integer
   then raise exception 'Incorrect knockout evidence for % in %',model,s;end if;
   if model='106' then
    poison_expected:=hp_d>0 and dmg.damage_dealt>0 and not (s.last_d or s.last_a);
    if (select count(*) from public.chaotic_preview_3x3_poison_statuses where lobby_id=room)<>poison_expected::integer
     or (poison_expected and not exists (
      select 1 from public.chaotic_preview_3x3_poison_statuses
      where lobby_id=room and actor_id=guest and position=s.slot and creature_instance_id='G'||s.slot
       and source_turn=1 and source_attacker_id=host and source_catalog_attack_id='106'
       and base_energy_loss_per_victim_turn=5 and not curable and not crystal_206_cure_allowed
       and not next_tick_enabled and ticks_applied=0
     ))
     or dmg.effects_fully_resolved is distinct from (hp_d=0 or dmg.damage_dealt=0)
     or (public.chaotic_spend_preview_3x3_viper(room,1)).resolution_status is distinct from 'training_viper_106_initial_resolved'
    then raise exception 'Viper poison or payment did not match the original hit in %',s;end if;
    if poison_expected then
     perform set_config('request.jwt.claim.sub',guest::text,true);
     poison_preview:=public.chaotic_inspect_preview_3x3_poison_crystal_206(room,s.slot);
     if poison_preview->>'reason_code' is distinct from 'viper_106_cannot_be_cured'
      or poison_preview->>'creature_hp' is distinct from hp_d::text
      or (poison_preview->>'poison_tick_enabled')::boolean is distinct from
       (to_regprocedure('public.chaotic_preview_duardin_106_poison(uuid,integer)') is not null)
      or not poison_preview @> '{"poisoned":true,
             "poison_curable":false,"crystal_cure_enabled":false,"equipment_sacrificed":false,"hp_modified":false}'
     then raise exception 'Crystal inspection did not preserve the Viper effect: %',poison_preview;end if;
     perform set_config('request.jwt.claim.sub',host::text,true);
    end if;
   end if;
   if s.last_d or s.last_a then
    winner:=case when s.last_d and not s.last_a then host when s.last_a and not s.last_d then guest end;
    select * into result from public.chaotic_preview_3x3_training_outcomes where lobby_id=room;
    if result.lobby_id is null or result.winner_id is distinct from winner
     or result.duardin_reflection is distinct from reflected
     or (select status from public.chaotic_match_turns where lobby_id=room) is distinct from 'finished'
     or (select count(*) from public.chaotic_training_match_history where lobby_id=room)
        <>(case when winner is null then 0 else 1 end)
    then raise exception 'Incorrect terminal outcome for % in %: %',model,s,row_to_json(result);end if;
   end if;
  end loop;
 end loop;
end;
$test$;

do $test$
declare
 model text;
 room uuid;
 host uuid;
 guest uuid;
begin
 foreach model in array array['113','114'] loop
  room:=gen_random_uuid();host:=gen_random_uuid();guest:=gen_random_uuid();
  perform pg_temp.seed_duardin_fallen_allies(room,host,guest,p_catalog_id=>model,p_fallen=>1);
  perform set_config('request.jwt.claim.sub',guest::text,true);
  perform public.chaotic_preview_duardin_fallen_allies_protection(room,1,'duardin_proteger');
  perform set_config('request.jwt.claim.sub',host::text,true);
  update public.chaotic_preview_3x3_hp_wallets set hp_remaining=hp_initial
   where lobby_id=room and actor_id=host and position=6;
  perform pg_temp.expect_fallen_allies_error(format(
   'select public.chaotic_apply_preview_3x3_training_fallen_allies(%L,1)',room),'Reserva Duardin diverge');
  if exists(select 1 from public.chaotic_preview_3x3_training_damage_events where lobby_id=room)
   or (select remaining_tokens from public.chaotic_preview_3x3_allies
        where lobby_id=room and actor_id=guest and position=4) is distinct from 2
  then raise exception 'Stale graveyard settled an old reaction';end if;
 end loop;
end;
$test$;

rollback;
\if :{?viper_integration}
select 'PASS: 14 Viper cases for paid initial hit, authentic poison, protection, reflection, knockouts and replay' as result;
\endif
select 'PASS: 28 cases for attacks 113/114, frozen fallen allies, zero damage, protection, reflection, terminal results and replay' as result;
\endif
\endif
