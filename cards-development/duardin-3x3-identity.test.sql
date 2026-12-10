-- Run against an isolated database with the game's 3x3 preparation RPCs.
begin;
do $test$
declare
 host uuid:=gen_random_uuid(); guest uuid:=gen_random_uuid(); room uuid;
 album jsonb; color text; card_class text; dna jsonb; err text;
 cases text[]:=array['tribo','classe','atributo','múltiplo','energia','duplicado',
                      'sem DNA','líder repetido','outro álbum','atual','legado'];
begin
 insert into auth.users(id,instance_id,role,aud,email,created_at,updated_at)
 select id,'00000000-0000-0000-0000-000000000000','authenticated','authenticated',id::text||'@example.invalid',now(),now()
 from unnest(array[host,guest]) u(id);
 perform set_config('request.jwt.claim.sub',host::text,true);
 foreach card_class in array cases loop
  room:=gen_random_uuid();
  insert into public.chaotic_lobbies(id,code,host_id,guest_id,mode,status)
   values(room,upper(left(replace(room::text,'-',''),12)),host,guest,'3x3','ready');
  insert into public.chaotic_match_turns(lobby_id,host_id,guest_id,current_player,turn_no)
   values(room,host,guest,host,1);
  color:=case when card_class='tribo' then 'Vermelho' else 'Azul' end;
  dna:='{"c":"90","p":55,"s":"70","v":40,"e":"65"}'::jsonb;
  case card_class
   when 'atributo' then dna:=jsonb_set(dna,'{c}','95');
   when 'múltiplo' then dna:=jsonb_set(dna,'{s}','69');
   when 'energia' then dna:=jsonb_set(dna,'{e}','10');
   when 'sem DNA' then dna:=dna-'p';
   else null;
  end case;
  album:=jsonb_build_array(
   jsonb_build_object('id',1011,'nome','Duardin','tipoCarta','Criatura','tribo','Azul',
    case when card_class='legado' then 'tipoClasse' else 'tipo' end,
    case when card_class='classe' then 'Mago' else 'Lider' end,'stats',dna),
   jsonb_build_object('id',1012,'nome',case when card_class='líder repetido' then 'Duardin' else 'Johnes' end,
    'tipoCarta','Criatura','tribo',color,'stats','{"e":"45"}'::jsonb),
   '{"id":1013,"nome":"Alakazaz","tipoCarta":"Criatura","stats":{"e":10}}'::jsonb
  );
  if card_class='duplicado' then
   album:=album||jsonb_build_array(album->0);
  elsif card_class='outro álbum' then
   insert into public.chaotic_game_nodes(user_id,node_path,data)
    values(guest,'album',jsonb_build_array(album->0));
   album:=album-0;
  elsif card_class='legado' then
   album:=jsonb_build_object('old01',album->0,'old02',album->1,'old03',album->2);
  end if;
  delete from public.chaotic_game_nodes where user_id=host
   and node_path in ('album','decks/3x3_slot_1','decks/3x3_1');
  insert into public.chaotic_game_nodes(user_id,node_path,data) values
   (host,'album',album),
   (host,case when card_class='legado' then 'decks/3x3_1' else 'decks/3x3_slot_1' end,
    '{"criaturas":[null,null,null,1011,1012,1013]}');
  err:=null;
  begin
   perform public.chaotic_prepare_preview_3x3_allies(room,1,1);
   perform public.chaotic_prepare_preview_3x3_hp(room,1);
  exception when others then get stacked diagnostics err=message_text;
  end;
  if card_class in('atual','legado') then
   if err is not null then raise exception 'Formato % foi recusado: %',card_class,err;end if;
   if not exists(select 1 from chaotic_internal.duardin_3x3_identity snapshot
    where lobby_id=room and actor_id=host and position=4 and creature_instance_id='1011'
     and snapshot.dna='{"c":90,"p":55,"s":70,"v":40,"e":65}'::jsonb)
   then raise exception 'Snapshot incorreto para o formato %',card_class;end if;
   update public.chaotic_game_nodes set data='[]'::jsonb
    where user_id=host and node_path in ('album','decks/3x3_slot_1','decks/3x3_1');
   perform chaotic_internal.assert_duardin_3x3_champion(h)
    from public.chaotic_preview_3x3_hp_wallets h
    where h.lobby_id=room and h.actor_id=host and h.position=4;
  else
   if err is null then raise exception 'Preparação deveria recusar %',card_class;end if;
   if (case card_class
    when 'tribo' then err not like '%tribo Azul%'
    when 'classe' then err not like '%líder Azul%'
    when 'líder repetido' then err not like '%único líder%'
    when 'duplicado' then err not like '%álbum%'
    when 'outro álbum' then err not like '%álbum%'
    else err not like '%DNA do Duardin%'
   end) then raise exception 'Erro inesperado para %: %',card_class,err;end if;
   if exists(select 1 from public.chaotic_preview_3x3_hp_wallets where lobby_id=room)
   then raise exception 'Preparação inválida gravou HP: %',card_class;end if;
  end if;
 end loop;
end $test$;
rollback;
select 'PASS: eleven Duardin formation and DNA scenarios, fixtures rolled back' as result;
