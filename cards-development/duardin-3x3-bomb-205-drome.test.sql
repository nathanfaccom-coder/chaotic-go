-- Only for the isolated 3x3 training database.
\set bomb_viper_seed_only 1
\ir duardin-3x3-bomb-205-viper.test.sql

\if :{?bomb_drome_browser}
select pg_temp.seed_3x3_bomb_205(:'lobby',:'host',:'guest',attack_id=>'106',host_leader_slot=>4,other_team_terminal=>true);
select set_config('request.jwt.claim.sub',:'guest',true) as actor \gset
select public.chaotic_inspect_preview_3x3_private_defender_equipment(:'lobby',1);
commit;
\else
do $reconnect$
declare
 r uuid:=gen_random_uuid();
 h uuid:=gen_random_uuid();
 g uuid:=gen_random_uuid();
 offer jsonb;
 receipt jsonb;
begin
 perform pg_temp.seed_3x3_bomb_205(r,h,g,attack_id=>'106',host_leader_slot=>4,other_team_terminal=>true);
 if public.chaotic_get_preview_3x3_bomb_205(r) is not null
 then raise exception 'An uninspected equipment slot produced an offer';end if;
 perform public.chaotic_inspect_preview_3x3_private_defender_equipment(r,1);
 offer:=public.chaotic_get_preview_3x3_bomb_205(r);
 if offer is null or not offer @> jsonb_build_object('status','awaiting_reservation','turn_no',1,
  'equipment_instance_id','gear-205','hp_bonus',5)
 then raise exception 'RED: a leitura usada na reconexão não recupera a opção de reservar a Bomba original: %',offer;end if;
 perform set_config('request.jwt.claim.sub',h::text,true);
 if public.chaotic_get_preview_3x3_bomb_205(r) is not null
 then raise exception 'The rival learned the private equipment offer';end if;
 perform set_config('request.jwt.claim.sub',g::text,true);
 perform public.chaotic_reserve_preview_3x3_bomb_205(r,1,'gear-205');
 if public.chaotic_get_preview_3x3_bomb_205(r)->>'status' is distinct from 'reserved'
 then raise exception 'The defender cannot recover the reserved bonus';end if;
 perform public.chaotic_preview_duardin_fallen_allies_protection(r,1,'pass');
 perform set_config('request.jwt.claim.sub',h::text,true);
 perform public.chaotic_apply_preview_3x3_training_fallen_allies(r,1);
 if public.chaotic_get_preview_3x3_bomb_205(r)->>'candidates' is not null
 then raise exception 'The rival received targeting controls for the owner';end if;
 perform set_config('request.jwt.claim.sub',g::text,true);
 offer:=public.chaotic_get_preview_3x3_bomb_205(r);
 if offer->>'status' is distinct from 'awaiting_target' or jsonb_array_length(offer->'candidates')<>1
 then raise exception 'The reconnected owner lost the only living target';end if;
 perform public.chaotic_target_preview_3x3_bomb_205(r,1,h,4,1);
 if not public.chaotic_get_preview_3x3_bomb_205(r) @> '{"can_pass":false,"can_protect":false}'
 then raise exception 'The owner can answer on behalf of an opposing Duardin';end if;
 perform set_config('request.jwt.claim.sub',h::text,true);
 offer:=public.chaotic_get_preview_3x3_bomb_205(r);
 if not offer @> '{"blast_no":1,"status":"target_selected","can_pass":true,"can_protect":true}'
 then raise exception 'The reconnected target lost its response controls: %',offer;end if;
 receipt:=public.chaotic_respond_preview_3x3_bomb_205(r,1,1,'duardin_proteger');
 if receipt is distinct from public.chaotic_get_preview_3x3_bomb_205(r) or receipt->>'winner_id' is distinct from h::text
 then raise exception 'The final receipt changed on reconnect';end if;
 perform set_config('request.jwt.claim.sub',g::text,true);
 if receipt is distinct from public.chaotic_get_preview_3x3_bomb_205(r)
 then raise exception 'The other player did not recover the same final receipt';end if;
end;
$reconnect$;

do $scope$
declare
 s record;
 r uuid;
 h uuid;
 g uuid;
begin
 for s in select * from (values('105','Bomba de Fogo'),('106','Anel Precioso'),('106',null))
  v(attack_id,gear_name)
 loop
  r:=gen_random_uuid();h:=gen_random_uuid();g:=gen_random_uuid();
  perform pg_temp.seed_3x3_bomb_205(r,h,g,attack_id=>s.attack_id,gear_name=>s.gear_name);
  perform public.chaotic_inspect_preview_3x3_private_defender_equipment(r,1);
  if public.chaotic_get_preview_3x3_bomb_205(r) is not null
  then raise exception 'The Bomb panel became actionable for another attack or equipment: %',s;end if;
 end loop;
end;
$scope$;
select 'PASS: DROME recovers the private reserve, target, protection and identical final receipt in an isolated 3x3 match' as result;
rollback;
\endif
