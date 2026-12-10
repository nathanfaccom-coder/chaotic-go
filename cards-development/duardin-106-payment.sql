-- STAGING ONLY. Install after the shared Duardin 113/114 pilot updated for 106
-- and the original v0.1.89 Viper poison provenance. Original payment stays intact.
begin;
do $viper_payment$
declare
 native text:=pg_get_functiondef('public.chaotic_spend_preview_3x3_attack(uuid,integer)'::regprocedure);
 matchup_lock constant text:=' select * into m from public.chaotic_match_turns where lobby_id=p_lobby_id for update;';
begin
 if md5(native) is distinct from 'd91c9ae476033d6e1922eea0cc88dd90'
 then raise exception 'A RPC de pagamento 3x3 mudou; revise a integração da Víbora';end if;
 if not exists(select 1 from pg_trigger
  where tgrelid='public.chaotic_preview_3x3_poison_statuses'::regclass
   and tgname='chaotic_preview_3x3_poison_source_required' and tgenabled='O')
 then raise exception 'A Víbora exige a validação da origem do veneno';end if;
 if not exists(select 1 from pg_constraint
  where conrelid='public.chaotic_preview_3x3_attack_spends'::regclass
   and conname='chaotic_preview_3x3_training_settlement_consistency'
   and strpos(pg_get_constraintdef(oid),'training_viper_106_initial_resolved')>0)
 then raise exception 'Instale primeiro a liquidação da Víbora';end if;
 native:=replace(native,'public.chaotic_spend_preview_3x3_attack(',
  'public.chaotic_spend_preview_3x3_viper(');
 native:=replace(native,matchup_lock,matchup_lock||$replay$
 -- The lobby lock serializes requests. Only the player who paid for this
 -- contact can retrieve its receipt after a retry or reconnect.
 if m.lobby_id is not null and actor in(m.host_id,m.guest_id) then
  select * into spend_event from public.chaotic_preview_3x3_attack_spends
   where lobby_id=p_lobby_id and turn_no=p_expected_turn and actor_id=actor
    and catalog_attack_id='106';
  if found then return spend_event;end if;
 end if;$replay$);
 native:=replace(native,
  $old$if not found or m.status<>'active'$old$,
  $new$if m.lobby_id is null or m.status<>'active'$new$);
 native:=replace(native,
  $old$if projection.catalog_attack_id not in('101','104','105','107','108','109','110','111','112','113','114','115')$old$,
  $new$if projection.catalog_attack_id is distinct from '106'
  or projection.attack_name is distinct from 'Armadilha de Víbora'
  or projection.attack_cost is distinct from 3 or projection.base_damage is distinct from 15$new$);
 native:=replace(native,
  substr(native,strpos(native,' -- TORNADO must not charge'),
   strpos(native,' select * into inspection')-strpos(native,' -- TORNADO must not charge')),
  '');
 execute native;
end;
$viper_payment$;
revoke all on function public.chaotic_spend_preview_3x3_viper(uuid,integer) from public,anon,authenticated;
grant execute on function public.chaotic_spend_preview_3x3_viper(uuid,integer) to authenticated;
commit;
