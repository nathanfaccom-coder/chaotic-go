-- STAGING ONLY: internal, pure damage planner. Not an exposed RPC.
-- Call only after server-side event/ownership/priority and row-lock validation.
-- Reject invalid_input or choice_accepted=false before applying any output.
-- The caller must commit HP, tokens, reaction ledger and all knockouts atomically.
-- Reflection uses incoming damage BEFORE the target HP clamp; does not cancel original damage.
-- A reflected event may be protected but never reflected again.
create schema if not exists chaotic_internal;
revoke all on schema chaotic_internal from public,anon,authenticated;
create or replace function chaotic_internal.plan_duardin_reaction(
 p_damage integer,
 p_target_hp integer,
 p_source_hp integer,
 p_tokens integer,
 p_kind text,
 p_leader_alive boolean,
 p_leader_revealed boolean,
 p_same_controller boolean,
 p_blocked boolean,
 p_target_is_leader boolean,
 p_already_reflected boolean,
 p_enemy_source boolean,
 p_choice text
) returns jsonb language sql immutable security invoker set search_path = pg_catalog
as $fn$
with eligible as (
 select
   coalesce(p_leader_alive and p_leader_revealed and p_same_controller
     and not p_blocked and p_target_hp between 1 and 500
     and p_damage between 1 and 500 and p_tokens between 1 and 20,false) as protect_ok,
   coalesce(p_leader_alive and p_leader_revealed and p_same_controller
     and not p_blocked and p_target_is_leader and p_kind='combat'
     and not p_already_reflected and p_enemy_source
     and p_source_hp between 1 and 500 and p_target_hp between 1 and 500
     and p_damage between 1 and 500 and p_tokens between 2 and 20,false) as reflect_ok
), choice as (
 select protect_ok,reflect_ok,
   case when p_choice='duardin_proteger' and protect_ok then 1
        when p_choice='duardin_refletir' and reflect_ok then 2
        else 0 end as cost,
   case when p_choice is null or p_choice='pass' then true
        when p_choice='duardin_proteger' then protect_ok
        when p_choice='duardin_refletir' then reflect_ok
        else false end as accepted
 from eligible
), damage as (
 select *,case when cost=1 then 0 else p_damage end as incoming,
          case when cost=2 then p_damage*2 else 0 end as reflected
 from choice
)
select jsonb_build_object(
 'valid_input', coalesce(p_damage between 0 and 500 and p_target_hp between 1 and 500
   and p_tokens between 0 and 20 and p_kind in ('combat','ability','mugic','poison','equipment','location')
   and (p_source_hp is null or p_source_hp between 0 and 500)
   and p_leader_alive is not null and p_leader_revealed is not null
   and p_same_controller is not null and p_blocked is not null
   and p_target_is_leader is not null and p_already_reflected is not null
   and p_enemy_source is not null,false),
 'protect_available',protect_ok,'reflect_available',reflect_ok,
 'choice_accepted',accepted,'token_cost',cost,'tokens_after',p_tokens-cost,
 'incoming_damage',incoming,'reflected_damage',reflected,
 'target_hp_after',greatest(0,p_target_hp-incoming),
 'source_hp_after',case when p_source_hp is null then null else greatest(0,p_source_hp-reflected) end,
 'target_ko',p_target_hp>0 and p_target_hp-incoming<=0,
 'source_ko',coalesce(reflected>0 and p_source_hp>0 and p_source_hp-reflected<=0,false)
) as result from damage;
$fn$;
revoke all on function chaotic_internal.plan_duardin_reaction(integer,integer,integer,integer,text,boolean,boolean,boolean,boolean,boolean,boolean,boolean,text) from public,anon,authenticated;
