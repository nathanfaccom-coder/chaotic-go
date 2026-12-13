-- Keep a paid 1x1 hit available for Duardin even before the choice is opened.
begin;
set local search_path=pg_catalog,public,pg_temp;

do $install$
declare
 turn_sql text:=pg_get_functiondef('chaotic_internal.duardin_106_pass_turn(uuid,integer,jsonb,boolean)'::regprocedure);
begin
 if md5(turn_sql) is distinct from 'a9030282740159845855279d9b4ed835'
  or md5(pg_get_functiondef('public.chaotic_apply_preview_hp_projection(uuid,integer)'::regprocedure))
    is distinct from '7e9803f596ac5ea0e25c26a5b862d3d4'
 then raise exception 'A passagem ou a projeção 1x1 mudou; revise a escolha do Duardin';end if;

 -- The native preview already certifies payment and damage. Only stop a
 -- positive paid hit against a living Duardin with a reaction to offer.
 execute replace(turn_sql,$old$ elsif lobby.mode='1x1' then$old$,$new$ elsif lobby.mode='1x1' then
  if exists(select 1 from public.chaotic_preview_individual_damage d
   join public.chaotic_preview_mugic_token_wallets w on (w.lobby_id,w.actor_id,w.creature_instance_id)
    =(d.lobby_id,d.defender_id,d.defender_instance_id)
   join public.chaotic_preview_hp_wallets hp on (hp.lobby_id,hp.actor_id,hp.creature_instance_id)
    =(d.lobby_id,d.defender_id,d.defender_instance_id)
   where (d.lobby_id,d.turn_no,d.attacker_id)=(p_lobby_id,p_expected_turn,actor)
    and w.creature_name='Duardin' and w.remaining_tokens>0 and hp.hp_remaining>0
    and d.cost_status='test_spent' and d.calculation_status='partial_estimate'
    and d.preview_subtotal between 1 and 1500
    and not exists(select 1 from public.chaotic_preview_hp_events e
     where (e.lobby_id,e.turn_no)=(d.lobby_id,d.turn_no))
    and not exists(select 1 from public.chaotic_preview_duardin_1x1_reactions r
     where (r.lobby_id,r.turn_no)=(d.lobby_id,d.turn_no)))
  then raise exception 'Resolva o dano de treino para abrir a escolha do Duardin antes de passar o turno';end if;$new$);
end;
$install$;

create function public.chaotic_begin_preview_duardin_1x1(p_lobby_id uuid,p_expected_turn integer)
returns jsonb language sql security definer set search_path=''
as $fn$
 select chaotic_internal.settle_duardin_1x1(p_lobby_id,p_expected_turn,null,false)
$fn$;
revoke all on function public.chaotic_begin_preview_duardin_1x1(uuid,integer) from public,anon,authenticated,service_role;
grant execute on function public.chaotic_begin_preview_duardin_1x1(uuid,integer) to authenticated;

-- Old clients display every successful result as applied damage. Require a
-- compatible client before committing a newly opened reaction in that path.
create or replace function public.chaotic_apply_preview_hp_projection(p_lobby_id uuid,p_expected_turn integer)
returns jsonb language plpgsql security definer set search_path=''
as $fn$
declare
 result jsonb;
begin
 result:=chaotic_internal.settle_duardin_1x1(p_lobby_id,p_expected_turn,null,false);
 if result->>'status' in ('awaiting_choice','awaiting_reflection') then
  raise exception 'Atualize o Chaotic GO para continuar a reação de Duardin no 1x1';
 end if;
 return result;
end;
$fn$;

commit;
