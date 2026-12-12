-- Run only in disposable PostgreSQL with the native 1x1 and 3x3 RPCs installed.
begin;

do $test$
declare
 cases text[]:=array['capturado','dna divergente','sem recibo','outro titular','sem resgate','descartada',
                    'legado aprovado','legado sem aprovação','legado dna divergente','criatura comum'];
 mode_name text;
 scenario text;
 owner uuid;
 guest uuid;
 claimant uuid;
 capture uuid;
 room uuid;
 card jsonb;
 stats jsonb;
 album jsonb;
 affected_stat integer;
 expected_error text;
 actual_error text;
begin
 if has_table_privilege('authenticated','chaotic_internal.duardin_combat_legacy_copies','select,insert,update,delete')
  or has_table_privilege('service_role','chaotic_internal.duardin_combat_legacy_copies','select,insert,update,delete')
  or has_function_privilege('authenticated','chaotic_internal.assert_duardin_combat_provenance(uuid,text,jsonb)','execute')
  or has_function_privilege('anon','public.chaotic_prepare_preview_3x3_allies(uuid,integer,integer)','execute')
  or not has_function_privilege('authenticated','public.chaotic_prepare_preview_3x3_allies(uuid,integer,integer)','execute')
 then raise exception 'Permissões da procedência de Duardin divergentes';end if;

 foreach mode_name in array array['1x1','3x3'] loop
  foreach scenario in array cases loop
   owner:=gen_random_uuid();
   guest:=gen_random_uuid();
   capture:=gen_random_uuid();
   room:=gen_random_uuid();
   stats:='{"c":90,"p":55,"s":70,"v":40,"e":65}';
   card:=jsonb_build_object('id',1011,'nome','Duardin','tipoCarta','Criatura','tribo','Azul','tipo','Líder','stats',stats);
   expected_error:=null;
   insert into auth.users(id) values(owner),(guest);
   insert into public.chaotic_lobbies(id,code,host_id,guest_id,mode,status)
    values(room,upper(right(room::text,12)),owner,guest,mode_name,'ready');

   if scenario in ('capturado','dna divergente','outro titular','sem resgate','descartada') then
    claimant:=case when scenario='outro titular' then guest else owner end;
    set local role service_role;
    perform public.chaotic_authorize_duardin_capture(capture,claimant,statement_timestamp()+interval '1 hour');
    reset role;
    perform set_config('request.jwt.claim.sub',claimant::text,true);
    set local role authenticated;
    if scenario='sem resgate' then
     card:=public.chaotic_preview_duardin_capture(capture)->'card';
    else
     card:=public.chaotic_claim_duardin_capture(capture)->'card';
    end if;
    if scenario='descartada' then
     perform public.chaotic_discard_duardin(card->>'id');
    end if;
    reset role;
    if scenario='dna divergente' then
     affected_stat:=case when (card->'stats'->>'c')::integer=90 then 85 else 90 end;
     card:=jsonb_set(card,'{stats,c}',to_jsonb(affected_stat));
     expected_error:='DNA do Duardin diverge do recibo ou da aprovação';
    elsif scenario in ('outro titular','sem resgate','descartada') then
     expected_error:='Recibo de Duardin inválido para combate';
    end if;
   elsif scenario='sem recibo' then
    card:=jsonb_set(card,'{id}',to_jsonb('duardin-'||gen_random_uuid()::text));
    expected_error:='Recibo de Duardin inválido para combate';
   elsif scenario in ('legado aprovado','legado dna divergente') then
    insert into chaotic_internal.duardin_combat_legacy_copies(owner_id,creature_instance_id,dna)
     values(owner,card->>'id',stats);
    card:=jsonb_set(card,'{stats,e}','"065"');
    if scenario='legado dna divergente' then
     card:=jsonb_set(card,'{stats,c}','85');
     expected_error:='DNA do Duardin diverge do recibo ou da aprovação';
    end if;
   elsif scenario='legado sem aprovação' then
    expected_error:='Cópia antiga de Duardin sem procedência aprovada';
   else
    card:=jsonb_set(card,'{nome}','"Johnes"');
   end if;

   album:=jsonb_build_array(card)||
    '[{"id":1012,"nome":"Promos","tipoCarta":"Criatura","tribo":"Azul","stats":{"e":45}},
      {"id":1013,"nome":"Alakazaz","tipoCarta":"Criatura","tribo":"Azul","stats":{"e":25}}]'::jsonb;
   -- The fixture can represent a preexisting album row, including data that
   -- would already be ignored by the ordinary stale-write reconciliation.
   if scenario='descartada' then
    alter table public.chaotic_game_nodes disable trigger protect_claimed_duardin_album;
    update public.chaotic_game_nodes set data=album where user_id=owner and node_path='album';
    alter table public.chaotic_game_nodes enable trigger protect_claimed_duardin_album;
   else
    insert into public.chaotic_game_nodes(user_id,node_path,data) values(owner,'album',album)
     on conflict(user_id,node_path) do update set data=excluded.data;
   end if;
   insert into public.chaotic_game_nodes(user_id,node_path,data) values (owner,'decks/'||mode_name||'_1',
    jsonb_build_object('criaturas',case when mode_name='1x1' then jsonb_build_array(null,null,null,null,null,card->'id')
     else jsonb_build_array(null,null,null,card->'id',1012,1013) end));
   perform set_config('request.jwt.claim.sub',owner::text,true);
   set local role authenticated;
   perform public.chaotic_start_match(room);
   actual_error:=null;
   begin
    if mode_name='1x1' then
     perform public.chaotic_declare_combat_action(room,1,'creature',1,6);
     perform public.chaotic_place_preview_creature(room,1);
     perform public.chaotic_capture_preview_loadout(room,1);
    else
     perform public.chaotic_prepare_preview_3x3_allies(room,1,1);
     if expected_error is not null then
      raise exception 'Formação 3x3 aceitou a entrada antes de validar o recibo';
     end if;
     perform public.chaotic_prepare_preview_3x3_hp(room,1);
    end if;
   exception when raise_exception then
    get stacked diagnostics actual_error=message_text;
   end;
   reset role;

   if actual_error is distinct from expected_error then
    raise exception '% / %: esperado %, retornado %',mode_name,scenario,expected_error,actual_error;
   end if;
   if expected_error is not null then
    if exists(select 1 from public.chaotic_preview_loadouts where lobby_id=room)
     or exists(select 1 from public.chaotic_preview_mugic_token_wallets where lobby_id=room)
     or exists(select 1 from public.chaotic_preview_3x3_allies where lobby_id=room)
     or exists(select 1 from public.chaotic_preview_3x3_hp_wallets where lobby_id=room)
    then raise exception 'A entrada rejeitada deixou um estado da partida';end if;
   elsif scenario<>'criatura comum' then
    if mode_name='1x1' then
     if not exists(select 1 from public.chaotic_preview_mugic_token_wallets where lobby_id=room and actor_id=owner
       and creature_instance_id=card->>'id' and starting_tokens=2 and remaining_tokens=2)
     then raise exception 'Entrada autorizada no 1x1 sem as duas fichas';end if;
    elsif not exists(select 1 from public.chaotic_preview_3x3_allies where lobby_id=room and actor_id=owner
       and creature_instance_id=card->>'id' and starting_tokens=2 and remaining_tokens=2)
    then raise exception 'Entrada autorizada no 3x3 sem as duas fichas';end if;
   end if;
  end loop;
 end loop;
end;
$test$;

do $phases$
declare
 owner uuid:=gen_random_uuid();
 guest uuid:=gen_random_uuid();
 capture uuid:=gen_random_uuid();
 room uuid:=gen_random_uuid();
 card jsonb;
 saved_album jsonb;
 changed_coragem integer;
begin
 insert into auth.users(id) values(owner),(guest);
 insert into public.chaotic_lobbies(id,code,host_id,guest_id,mode,status)
  values(room,upper(right(room::text,12)),owner,guest,'3x3','ready');
 set local role service_role;
 perform public.chaotic_authorize_duardin_capture(capture,owner,statement_timestamp()+interval '1 hour');
 reset role;
 perform set_config('request.jwt.claim.sub',owner::text,true);
 set local role authenticated;
 card:=public.chaotic_claim_duardin_capture(capture)->'card';
 saved_album:=jsonb_build_array(card)||
  '[{"id":1012,"nome":"Promos","tipoCarta":"Criatura","tribo":"Azul","stats":{"e":45}},
    {"id":1013,"nome":"Alakazaz","tipoCarta":"Criatura","tribo":"Azul","stats":{"e":25}}]'::jsonb;
 update public.chaotic_game_nodes set data=saved_album where user_id=owner and node_path='album';
 insert into public.chaotic_game_nodes(user_id,node_path,data)
  values(owner,'decks/3x3_1',jsonb_build_object('criaturas',jsonb_build_array(null,null,null,card->'id',1012,1013)));
 perform public.chaotic_start_match(room);
 perform public.chaotic_prepare_preview_3x3_allies(room,1,1);
 changed_coragem:=case when (card->'stats'->>'c')::integer=90 then 85 else 90 end;
 update public.chaotic_game_nodes set data=jsonb_set(saved_album,'{0,stats,c}',to_jsonb(changed_coragem))
  where user_id=owner and node_path='album';
 begin
  perform public.chaotic_prepare_preview_3x3_hp(room,1);
  raise exception using errcode='ZT017',message='O 3x3 aceitou DNA alterado entre a formação e o HP';
 exception when raise_exception then
  if sqlerrm <> 'DNA do Duardin diverge do recibo ou da aprovação' then raise;end if;
 end;
 reset role;
 if exists(select 1 from public.chaotic_preview_3x3_hp_wallets where lobby_id=room)
  or exists(select 1 from chaotic_internal.duardin_3x3_identity where lobby_id=room)
 then raise exception 'DNA rejeitado deixou HP ou identidade em uma preparação parcial';end if;

 set local role authenticated;
 update public.chaotic_game_nodes set data=saved_album where user_id=owner and node_path='album';
 perform public.chaotic_prepare_preview_3x3_hp(room,1);
 perform public.chaotic_discard_duardin(card->>'id');
 reset role;
 if not exists(select 1 from chaotic_internal.duardin_3x3_identity where lobby_id=room and actor_id=owner
    and creature_instance_id=card->>'id' and dna=card->'stats')
 then raise exception 'O descarte após a preparação alterou a identidade congelada';end if;
end;
$phases$;

select 'PASS: native entry, captured and approved legacy DNA, rollback and provenance across 3x3 preparation phases' as result;
rollback;
