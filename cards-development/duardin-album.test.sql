-- Use a disposable PostgreSQL database. The same stale write reproduced the bug before the migration.
begin;

create function pg_temp.fail_duardin_album_save() returns trigger language plpgsql as $fail$
begin
 if current_setting('duardin_test.fail_album_save',true)='on'
 then raise exception 'Falha sintética ao salvar o descarte';end if;
 return new;
end;
$fail$;
create trigger test_fail_album_save before update on public.chaotic_game_nodes
 for each row execute function pg_temp.fail_duardin_album_save();

do $album$
declare
 owner uuid:=gen_random_uuid();
 outsider uuid:=gen_random_uuid();
 capture uuid:=gen_random_uuid();
 receipt jsonb;
 card jsonb;
 stored jsonb;
 unchanged jsonb;
 snapshot jsonb:='[{"id":101,"nome":"Johnes","favorito":true},{"id":103,"nome":"Kiru","quantidade":2}]';
begin
 if has_function_privilege('anon','public.chaotic_discard_duardin(text)','execute')
  or has_function_privilege('authenticated','chaotic_internal.protect_claimed_duardin_album()','execute')
 then raise exception 'Unexpected discard privileges';end if;
 insert into auth.users(id) values(owner),(outsider);
 insert into public.chaotic_game_nodes(user_id,node_path,data)
  values(owner,'album','[{"id":101,"nome":"Johnes","favorito":false},{"id":102,"nome":"Alakazaz"}]');
 set local role service_role;
 perform public.chaotic_authorize_duardin_capture(capture,owner,statement_timestamp()+interval '1 hour');
 reset role;

 set local role authenticated;
 perform set_config('request.jwt.claim.sub',owner::text,true);
 receipt:=public.chaotic_claim_duardin_capture(capture);
 card:=receipt->'card';
 update public.chaotic_game_nodes set data=snapshot where user_id=owner and node_path='album' returning data into stored;
 if stored is distinct from snapshot||jsonb_build_array(card)
 then raise exception 'A gravação legada baseada numa cópia antiga perdeu Duardin ou mudou as demais cartas: %',stored;end if;
 raise notice 'PASS: stale legacy write preserved Duardin, a favorite edit, a removal and a new legacy card';

 perform set_config('request.jwt.claim.sub',outsider::text,true);
 begin
  perform public.chaotic_discard_duardin(card->>'id');
  raise exception using errcode='ZT017',message='Unexpected discard';
 exception when raise_exception then
  if position('não autorizado' in sqlerrm)=0 then raise;end if;
 end;
 perform set_config('request.jwt.claim.sub',owner::text,true);
 update public.chaotic_game_nodes set data=jsonb_build_object('old',snapshot->0,'copy',card||'{"favorito":true}'::jsonb)
  where user_id=owner and node_path='album' returning data into stored;
 if stored->'copy' is distinct from card||'{"favorito":true}'::jsonb then
  raise exception 'A favorite edit or the object key of Duardin was lost: %',stored;
 end if;
 update public.chaotic_game_nodes set data=stored-'copy' where user_id=owner and node_path='album' returning data into unchanged;
 if unchanged is distinct from stored then
  raise exception 'Omitting an object entry lost its existing favorite status: %',unchanged;
 end if;
 snapshot:=stored-'copy';
 begin
  delete from public.chaotic_game_nodes where user_id=owner and node_path='album';
  raise exception using errcode='ZT017',message='Unexpected album deletion';
 exception when raise_exception then
  if position('descarte explícito' in sqlerrm)=0 then raise;end if;
 end;
 perform set_config('duardin_test.fail_album_save','on',true);
 begin
  perform public.chaotic_discard_duardin(card->>'id');
  raise exception using errcode='ZT017',message='Unexpected successful discard';
 exception when raise_exception then
  if position('Falha sintética' in sqlerrm)=0 then raise;end if;
 end;
 perform set_config('duardin_test.fail_album_save','off',true);
 if (select data from public.chaotic_game_nodes where user_id=owner and node_path='album') is distinct from stored
  or public.chaotic_preview_duardin_capture(capture) is distinct from receipt
 then raise exception 'A failing discard changed the album or the capture status';end if;
 unchanged:=public.chaotic_discard_duardin(card->>'id');
 if unchanged is distinct from snapshot
  or public.chaotic_discard_duardin(card->>'id') is distinct from snapshot
  or public.chaotic_claim_duardin_capture(capture) is distinct from receipt
  or public.chaotic_preview_duardin_capture(capture) is distinct from receipt||'{"discarded":true}'::jsonb
 then raise exception 'Discard and claim replays did not preserve their committed outcome';end if;
 update public.chaotic_game_nodes set data=stored where user_id=owner and node_path='album' returning data into stored;
 if stored is distinct from snapshot then raise exception 'A stale copy restored a discarded Duardin: %',stored;end if;
 raise notice 'PASS: ownership, favorite edit, explicit discard, rollback and stale replay after discard';
 reset role;
 capture:=gen_random_uuid();
 perform public.chaotic_authorize_duardin_capture(capture,owner,statement_timestamp()+interval '1 hour');
 perform public.chaotic_claim_duardin_capture(capture);
 delete from auth.users where id=owner;
 if exists(select 1 from public.chaotic_game_nodes where user_id=owner)
  or exists(select 1 from chaotic_internal.duardin_capture_receipts where owner_id=owner)
 then raise exception 'Account cleanup left captured cards or receipts';end if;
end;
$album$;
rollback;
