-- The legacy pass cannot present the optional poison reaction.
begin;

do $install$
declare
 tick record;
 definition text;
 anchor text;
begin
 for tick in select * from (values
  ('chaotic_internal.settle_duardin_1x1_viper_tick(public.chaotic_match_turns,jsonb)',
   'Escolha proteger ou recusar o dano do veneno 1x1'),
  ('chaotic_internal.settle_duardin_106_tick(public.chaotic_match_turns,jsonb)',
   'Escolha proteger ou recusar cada dano do veneno antes de passar o turno')
 ) as source(signature,message) loop
  definition:=pg_get_functiondef(to_regprocedure(tick.signature));
  anchor:=format('raise exception %L;',tick.message);
  if length(definition)-length(replace(definition,anchor,'')) is distinct from length(anchor) then
   raise exception 'A escolha de veneno mudou em %; revise a integração com o passe legado',tick.signature;
  end if;
  execute replace(definition,anchor,format('raise exception %L using constraint = %L;',
   tick.message,'duardin_poison_choice_required'));
 end loop;
end;
$install$;

create or replace function public.chaotic_pass_turn(p_lobby_id uuid,p_expected_turn integer)
returns public.chaotic_match_turns language plpgsql security definer set search_path=''
as $fn$
declare
 violated_rule text;
begin
 return public.chaotic_pass_turn_with_duardin_106(p_lobby_id,p_expected_turn,'{}'::jsonb);
exception when raise_exception then
 get stacked diagnostics violated_rule = CONSTRAINT_NAME;
 if violated_rule='duardin_poison_choice_required' then
  raise exception 'Atualize o Chaotic GO para responder ao veneno da Víbora. %',sqlerrm;
 end if;
 raise;
end;
$fn$;

commit;
