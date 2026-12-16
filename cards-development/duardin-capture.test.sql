-- Run with psql -v ON_ERROR_STOP=1 in a disposable training database.
\if :{?duardin_capture_red}
do $red$
begin
 if to_regprocedure('public.chaotic_preview_duardin_capture(uuid)') is null
  or to_regprocedure('public.chaotic_claim_duardin_capture(uuid)') is null
 then raise exception 'RED: captura de Duardin sem emissão e recibo de DNA no servidor';end if;
end;
$red$;
\else
begin;

\if :{?duardin_capture_race}
insert into auth.users(id) values(:'owner');
insert into public.chaotic_game_nodes(user_id,node_path,data)
 values(:'owner','album','{"legacy":{"id":"legacy","nome":"Johnes"}}');
commit;
\else
create function pg_temp.expect_duardin_capture_error(statement text,message text,expected_code text default 'P0001')
returns void language plpgsql as $check$
begin
 begin
  execute statement;
 exception when others then
  if sqlstate=expected_code and position(message in sqlerrm)>0 then return;end if;
  raise;
 end;
 raise exception 'Expected error (%): %',message,statement;
end;
$check$;

do $exercise$
declare
 owner uuid:=gen_random_uuid(); other_owner uuid:=gen_random_uuid(); capture uuid:=gen_random_uuid();
 expires timestamptz:=statement_timestamp()+interval '1 hour';
 preview jsonb; receipt jsonb; model record; draw_id uuid; trait integer;
begin
 insert into auth.users(id) values(owner),(other_owner);
 if has_function_privilege('authenticated','public.chaotic_authorize_duardin_capture(uuid,uuid,timestamptz)','execute')
  or has_function_privilege('anon','public.chaotic_claim_duardin_capture(uuid)','execute')
  or has_function_privilege('anon','public.chaotic_preview_duardin_capture(uuid)','execute')
  or has_table_privilege('authenticated','chaotic_internal.duardin_capture_receipts','select,insert,update,delete')
  or has_table_privilege('service_role','chaotic_internal.duardin_capture_receipts','select,insert,update,delete')
 then raise exception 'Unexpected capture privilege';end if;

 set local role service_role;
 if public.chaotic_authorize_duardin_capture(capture,owner,expires) is distinct from capture
  or public.chaotic_authorize_duardin_capture(capture,owner,expires) is distinct from capture
 then raise exception 'The verified encounter did not receive a stable authorization';end if;
 perform pg_temp.expect_duardin_capture_error(format('select public.chaotic_authorize_duardin_capture(%L,%L,%L)',
  capture,other_owner,expires),'dados diferentes');
 perform pg_temp.expect_duardin_capture_error(format('select public.chaotic_authorize_duardin_capture(%L,%L,%L)',
  capture,owner,expires+interval '1 second'),'dados diferentes');
 perform pg_temp.expect_duardin_capture_error(format('select public.chaotic_authorize_duardin_capture(%L,%L,%L)',
  gen_random_uuid(),owner,statement_timestamp()-interval '1 second'),'expirada');
 reset role;

 set local role authenticated;
 perform set_config('request.jwt.claim.sub','',true);
 perform pg_temp.expect_duardin_capture_error(format('select public.chaotic_claim_duardin_capture(%L)',capture),'Faça login');
 perform set_config('request.jwt.claim.sub',other_owner::text,true);
 perform pg_temp.expect_duardin_capture_error(format('select public.chaotic_preview_duardin_capture(%L)',capture),'não autorizada');
 perform pg_temp.expect_duardin_capture_error(format('select public.chaotic_claim_duardin_capture(%L)',capture),'não autorizada');
 perform set_config('request.jwt.claim.sub',owner::text,true);
 perform pg_temp.expect_duardin_capture_error(format('select public.chaotic_claim_duardin_capture(%L)',gen_random_uuid()),'não autorizada');
 preview:=public.chaotic_preview_duardin_capture(capture);
 if not preview @> jsonb_build_object('capture_id',capture,'catalog_id',17,'claimed_at',null)
  or not preview->'card' @> '{"nome":"Duardin","tribo":"Azul","tipoCarta":"Criatura","tipo":"Líder","quantidade":1,
     "img":"cartas/criaturas/azul/duardin.png","elementos":["Fogo","Terra"]}'::jsonb
  or preview->'card'->>'id' not like 'duardin-%'
  or public.chaotic_preview_duardin_capture(capture) is distinct from preview
  or exists(select 1 from public.chaotic_game_nodes where user_id=owner and node_path='album')
 then raise exception 'Viewing DNA changed the album or the authorization: %',preview;end if;
 receipt:=public.chaotic_claim_duardin_capture(capture);
 if receipt->>'claimed_at' is null or receipt->'card' is distinct from preview->'card'
  or public.chaotic_claim_duardin_capture(capture) is distinct from receipt
  or public.chaotic_preview_duardin_capture(capture) is distinct from receipt
  or (select data from public.chaotic_game_nodes where user_id=owner and node_path='album')
     is distinct from jsonb_build_array(receipt->'card')
 then raise exception 'Guardar created a different DNA or more than one copy: %',receipt;end if;
 set local timezone='America/Sao_Paulo';
 if public.chaotic_claim_duardin_capture(capture) is distinct from receipt
 then raise exception 'The session time zone changed the stored receipt';end if;
 set local timezone='UTC';
 reset role;

 update chaotic_internal.duardin_capture_receipts set expires_at=statement_timestamp()-interval '1 second' where capture_id=capture;
 set local role authenticated;
 if (public.chaotic_claim_duardin_capture(capture)-'expires_at') is distinct from (receipt-'expires_at')
  or (select data from public.chaotic_game_nodes where user_id=owner and node_path='album')
     is distinct from jsonb_build_array(receipt->'card')
 then raise exception 'Retry after expiry did not preserve the redeemed capture';end if;
 reset role;
 update chaotic_internal.duardin_capture_receipts set expires_at=expires where capture_id=capture;

 -- If the player later discards the card, replay still returns the receipt.
 if to_regprocedure('public.chaotic_discard_duardin(text)') is not null then
  perform public.chaotic_discard_duardin(receipt->'card'->>'id');
  if public.chaotic_preview_duardin_capture(capture) is distinct from receipt||'{"discarded":true}'::jsonb
  then raise exception 'Preview did not report the committed discard';end if;
 else
  update public.chaotic_game_nodes set data='[]' where user_id=owner and node_path='album';
 end if;
 if public.chaotic_claim_duardin_capture(capture) is distinct from receipt
  or (select data from public.chaotic_game_nodes where user_id=owner and node_path='album') is distinct from '[]'::jsonb
 then raise exception 'Retry re-added a card the player discarded';end if;

 for i in 1..64 loop
  draw_id:=gen_random_uuid();
  perform public.chaotic_authorize_duardin_capture(draw_id,owner,expires);
  preview:=public.chaotic_preview_duardin_capture(draw_id)->'card'->'stats';
  for model in select * from (values ('c',0,90),('p',0,55),('s',0,70),('v',0,40),('e',15,70)) v(key,minimum,maximum) loop
   trait:=(preview->>model.key)::integer;
   if trait is null or trait not between model.minimum and model.maximum or trait%5<>0
   then raise exception 'DNA violated the original range: %',preview;end if;
  end loop;
 end loop;
 if (select count(*) from chaotic_internal.duardin_capture_receipts where owner_id=owner and claimed_at is not null)<>1
 then raise exception 'An authorization without Guardar granted a card';end if;
end;
$exercise$;

do $albums$
declare
 owner uuid; capture uuid; inserted jsonb; baseline jsonb; s record;
 expires timestamptz:=statement_timestamp()+interval '1 hour';
begin
 for s in select * from (values
  ('[{"id":"legacy","favorito":true,"nome":"Johnes","stats":{"e":"35"}},null]'::jsonb),
  ('{"old-key":{"id":142,"favorito":false,"nome":"Kiru"},"empty":null}'::jsonb),
  ('true'::jsonb)
 ) v(initial_album) loop
  owner:=gen_random_uuid();
  insert into auth.users(id) values(owner);
  perform set_config('request.jwt.claim.sub',owner::text,true);
  capture:=gen_random_uuid();
  baseline:=s.initial_album;
  insert into public.chaotic_game_nodes(user_id,node_path,data) values(owner,'album',baseline)
   on conflict(user_id,node_path) do update set data=excluded.data;
  perform public.chaotic_authorize_duardin_capture(capture,owner,expires);
  if jsonb_typeof(baseline)='boolean' then
   perform pg_temp.expect_duardin_capture_error(format('select public.chaotic_claim_duardin_capture(%L)',capture),'Formato do álbum');
   if (select data from public.chaotic_game_nodes where user_id=owner and node_path='album') is distinct from baseline
    or exists(select 1 from chaotic_internal.duardin_capture_receipts where capture_id=capture and claimed_at is not null)
   then raise exception 'An unsupported album was overwritten or a claim was consumed';end if;
   continue;
  end if;
  inserted:=public.chaotic_claim_duardin_capture(capture)->'card';
  if (select data from public.chaotic_game_nodes where user_id=owner and node_path='album') is distinct from
   (case jsonb_typeof(baseline) when 'array' then baseline||jsonb_build_array(inserted)
    else baseline||jsonb_build_object(inserted->>'id',inserted) end)
  then raise exception 'Existing album entries or its format changed';end if;
 end loop;

 owner:=gen_random_uuid();
 insert into auth.users(id) values(owner);
 perform set_config('request.jwt.claim.sub',owner::text,true);
 capture:=gen_random_uuid();
 perform public.chaotic_authorize_duardin_capture(capture,owner,expires);
 update chaotic_internal.duardin_capture_receipts set expires_at=statement_timestamp()-interval '1 second' where capture_id=capture;
 perform pg_temp.expect_duardin_capture_error(format('select public.chaotic_preview_duardin_capture(%L)',capture),'expirada','PDU01');
 perform pg_temp.expect_duardin_capture_error(format('select public.chaotic_claim_duardin_capture(%L)',capture),'expirada','PDU01');

 capture:=gen_random_uuid();
 perform public.chaotic_authorize_duardin_capture(capture,owner,expires);
 inserted:=public.chaotic_preview_duardin_capture(capture)->'card';
 baseline:=jsonb_build_array(jsonb_build_object('id',inserted->>'id','nome','Johnes'));
 insert into public.chaotic_game_nodes(user_id,node_path,data) values(owner,'album',baseline);
 perform pg_temp.expect_duardin_capture_error(format('select public.chaotic_claim_duardin_capture(%L)',capture),'já existe no álbum');
 if (select data from public.chaotic_game_nodes where user_id=owner and node_path='album') is distinct from baseline
  or exists(select 1 from chaotic_internal.duardin_capture_receipts where capture_id=capture and claimed_at is not null)
 then raise exception 'An instance collision replaced an existing card';end if;

 begin
  update public.chaotic_preview_card_reference set creature_stats=jsonb_set(creature_stats,'{coragem}','95')
   where kind='creature' and card_id='17';
  perform pg_temp.expect_duardin_capture_error(format('select public.chaotic_authorize_duardin_capture(%L,%L,%L)',
   gen_random_uuid(),owner,expires),'Catálogo do Duardin divergente');
  raise exception using errcode='ZC017';
 exception when sqlstate 'ZC017' then
  null; -- Roll back the intentionally invalid catalog entry.
 end;
end;
$albums$;

create function pg_temp.reject_duardin_capture_receipt() returns trigger language plpgsql as $trigger$
begin
 if current_setting('duardin_test.reject_capture_receipt',true)='on'
 then raise exception 'Falha sintética ao gravar o recibo da captura';end if;
 return new;
end;
$trigger$;
create trigger test_reject_duardin_capture_receipt before update of claimed_at on chaotic_internal.duardin_capture_receipts
 for each row execute function pg_temp.reject_duardin_capture_receipt();

do $rollback$
declare
 owner uuid:=gen_random_uuid(); capture uuid:=gen_random_uuid(); preview jsonb; receipt jsonb;
begin
 insert into auth.users(id) values(owner);
 perform set_config('request.jwt.claim.sub',owner::text,true);
 perform public.chaotic_authorize_duardin_capture(capture,owner,statement_timestamp()+interval '1 hour');
 preview:=public.chaotic_preview_duardin_capture(capture);
 perform set_config('duardin_test.reject_capture_receipt','on',true);
 perform pg_temp.expect_duardin_capture_error(format('select public.chaotic_claim_duardin_capture(%L)',capture),'Falha sintética');
 perform set_config('duardin_test.reject_capture_receipt','off',true);
 if public.chaotic_preview_duardin_capture(capture) is distinct from preview
  or exists(select 1 from public.chaotic_game_nodes where user_id=owner and node_path='album')
 then raise exception 'A failing receipt left an album change or a consumed claim';end if;
 receipt:=public.chaotic_claim_duardin_capture(capture);
 if receipt->'card' is distinct from preview->'card'
  or receipt->>'claimed_at' is null
  or (select data from public.chaotic_game_nodes where user_id=owner and node_path='album')
    is distinct from jsonb_build_array(receipt->'card')
 then raise exception 'The retry rerolled or failed to store the same DNA';end if;
end;
$rollback$;

\if :{?duardin_capture_loadout}
do $loadout$
declare
 owner uuid:=gen_random_uuid(); guest uuid:=gen_random_uuid(); visit uuid:=gen_random_uuid(); capture uuid:=gen_random_uuid();
 team_visit uuid:=gen_random_uuid();
 card jsonb; loadout public.chaotic_preview_loadouts;
begin
 insert into auth.users(id) values(owner),(guest);
 set local role service_role;
 perform public.chaotic_authorize_duardin_capture(capture,owner,statement_timestamp()+interval '1 hour');
 reset role;
 insert into public.chaotic_lobbies(id,code,host_id,guest_id,mode,status)
  values(visit,upper(right(visit::text,12)),owner,guest,'1x1','ready');
 perform set_config('request.jwt.claim.sub',owner::text,true);
 set local role authenticated;
 card:=public.chaotic_claim_duardin_capture(capture)->'card';
 if to_regprocedure('public.chaotic_discard_duardin(text)') is not null then
  -- A stale pre-capture album arrives before the two native deck reads.
  update public.chaotic_game_nodes set data='[]' where user_id=owner and node_path='album';
 end if;
 insert into public.chaotic_game_nodes(user_id,node_path,data)
  values(owner,'decks/1x1_1',jsonb_build_object('criaturas',jsonb_build_array(null,null,null,null,null,card->>'id')));
 perform public.chaotic_start_match(visit);
 perform public.chaotic_declare_combat_action(visit,1,'creature',1,6);
 perform public.chaotic_place_preview_creature(visit,1);
 loadout:=public.chaotic_capture_preview_loadout(visit,1);
 reset role;
 if loadout.card_instance_id is distinct from card->>'id' or loadout.stats is distinct from card->'stats'
  or not exists(select 1 from chaotic_internal.duardin_1x1_identity
   where lobby_id=visit and actor_id=owner and creature_instance_id=loadout.card_instance_id and dna=loadout.stats)
  or not exists(select 1 from public.chaotic_preview_mugic_token_wallets
   where lobby_id=visit and actor_id=owner and starting_tokens=2 and remaining_tokens=2)
 then raise exception 'The original 1x1 loadout did not preserve the captured instance, DNA and two tokens';end if;

 insert into public.chaotic_lobbies(id,code,host_id,guest_id,mode,status)
  values(team_visit,upper(right(team_visit::text,12)),owner,guest,'3x3','ready');
 set local role authenticated;
 update public.chaotic_game_nodes set data=data||'[
  {"id":1012,"nome":"Johnes","tipoCarta":"Criatura","tribo":"Azul","stats":{"e":45}},
  {"id":1013,"nome":"Alakazaz","tipoCarta":"Criatura","tribo":"Azul","stats":{"e":25}}]'::jsonb
  where user_id=owner and node_path='album';
 insert into public.chaotic_game_nodes(user_id,node_path,data) values(owner,'decks/3x3_slot_1',
  jsonb_build_object('criaturas',jsonb_build_array(null,null,null,card->>'id',1012,1013)));
 perform public.chaotic_start_match(team_visit);
 perform public.chaotic_prepare_preview_3x3_allies(team_visit,1,1);
 perform public.chaotic_prepare_preview_3x3_hp(team_visit,1);
 reset role;
 if not exists(select 1 from chaotic_internal.duardin_3x3_identity where lobby_id=team_visit
   and actor_id=owner and position=4 and creature_instance_id=card->>'id' and dna=card->'stats')
  or not exists(select 1 from public.chaotic_preview_3x3_allies where lobby_id=team_visit
   and actor_id=owner and position=4 and starting_tokens=2 and remaining_tokens=2)
 then raise exception 'The original 3x3 loadout did not preserve the emitted DNA and two tokens';end if;
end;
$loadout$;
select 'PASS: authenticated captured Duardin entered native 1x1 and 3x3 with the emitted DNA and two tokens' as result;
\endif

set constraints all immediate;
select 'PASS: capture authorization, 64 DNA draws, album formats, receipt replay and transactional rollback' as result;
rollback;
\endif
\endif
