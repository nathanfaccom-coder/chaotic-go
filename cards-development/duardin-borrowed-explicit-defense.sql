-- The borrowed attack has a separate defense window and custody receipt.
begin;

create function chaotic_internal.guard_duardin_borrowed_defense_choice()
returns trigger language plpgsql security definer set search_path=''
as $fn$
declare
 offer jsonb;
begin
 offer:=public.chaotic_preview_duardin_borrowed_105_protection(old.lobby_id,old.turn_no);
 if coalesce(offer->>'status','') not in ('chosen','unavailable') then
  raise exception 'Atualize o Chaotic GO para escolher a reação de Duardin antes de passar a defesa';
 end if;
 return new;
end;
$fn$;
revoke all on function chaotic_internal.guard_duardin_borrowed_defense_choice() from public,anon,authenticated,service_role;
create trigger chaotic_guard_duardin_borrowed_defense_choice
 before update of state on public.chaotic_preview_3x3_borrowed_105_plans
 for each row when (old.state='awaiting_defender' and new.state='defender_passed_preview')
 execute function chaotic_internal.guard_duardin_borrowed_defense_choice();

commit;
