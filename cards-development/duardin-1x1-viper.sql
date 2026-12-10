-- STAGING ONLY. Install after the original 1x1 HP ledger and the Duardin pilot.
begin;

create table public.chaotic_preview_1x1_viper_statuses (
 lobby_id uuid not null,
 victim_id uuid not null references auth.users(id),
 victim_creature_instance_id text not null check(length(victim_creature_instance_id) between 1 and 48),
 source_turn integer not null check(source_turn between 1 and 120),
 source_attacker_id uuid not null references auth.users(id),
 source_attack_instance_id text not null check(length(source_attack_instance_id) between 1 and 48),
 recorded_at timestamptz not null default now(),
 primary key(lobby_id,victim_id,victim_creature_instance_id),
 foreign key(lobby_id,source_turn) references public.chaotic_preview_hp_events(lobby_id,turn_no)
  on delete cascade,
 check(source_attacker_id<>victim_id)
);
alter table public.chaotic_preview_1x1_viper_statuses enable row level security;
revoke all on public.chaotic_preview_1x1_viper_statuses from public,anon,authenticated;
grant select on public.chaotic_preview_1x1_viper_statuses to authenticated;
create policy chaotic_1x1_viper_victim_read on public.chaotic_preview_1x1_viper_statuses
 for select to authenticated using(victim_id=(select auth.uid()));

-- The 1x1 ledger records the original blow after protection, in the same
-- transaction as the token debit. Reflected damage has its own receipt.
create function chaotic_internal.record_preview_1x1_viper()
returns trigger language plpgsql security definer set search_path=''
as $fn$
declare
 dmg public.chaotic_preview_individual_damage;
 source_hp integer;
begin
 select * into dmg from public.chaotic_preview_individual_damage
 where lobby_id=new.lobby_id and turn_no=new.turn_no;
 if dmg.catalog_attack_id is distinct from '106' then return new;end if;

 select src.hp_remaining into source_hp
 from public.chaotic_match_turns m
 join public.chaotic_lobbies l on l.id=m.lobby_id
 join public.chaotic_preview_attack_instances a on a.lobby_id=m.lobby_id and a.turn_no=m.turn_no
 join public.chaotic_preview_attack_wallets w on w.lobby_id=m.lobby_id and w.actor_id=a.actor_id
 join public.chaotic_preview_attack_hand h
  on h.lobby_id=m.lobby_id and h.actor_id=a.actor_id and h.card_slot=a.card_slot
 join public.chaotic_preview_card_reference model on model.kind='attack' and model.card_id=a.catalog_attack_id
 join public.chaotic_preview_hp_wallets src on src.lobby_id=m.lobby_id and src.actor_id=new.attacker_id
 join public.chaotic_preview_hp_wallets dst on dst.lobby_id=m.lobby_id and dst.actor_id=new.victim_id
 where m.lobby_id=new.lobby_id and m.turn_no=new.turn_no and m.status='active'
  and m.current_player=new.attacker_id and new.attacker_id in(m.host_id,m.guest_id)
  and new.victim_id=case when new.attacker_id=m.host_id then m.guest_id else m.host_id end
  and auth.uid() in(new.attacker_id,new.victim_id)
  and l.mode='1x1' and l.status='ready' and l.expires_at>now()
  and l.host_id=m.host_id and l.guest_id=m.guest_id
  and a.actor_id=new.attacker_id and a.attack_instance_id=new.attack_instance_id
  and a.catalog_attack_id='106' and a.attack_name='Armadilha de Víbora'
  and a.base_damage=15 and a.attack_cost=3
  and model.card_name=a.attack_name and model.base_damage=a.base_damage and model.attack_cost=a.attack_cost
  and w.deck_slot=a.deck_slot and w.last_draw_turn=new.turn_no and w.spent_points>=a.attack_cost
  and h.attack_instance_id=a.attack_instance_id and h.card_state='spent'
  and h.spent_reason='attack' and h.spent_turn=new.turn_no
  and dmg.attacker_id=new.attacker_id and dmg.defender_id=new.victim_id
  and dmg.attack_instance_id=a.attack_instance_id and dmg.attack_cost=a.attack_cost
  and dmg.cost_status='test_spent' and dmg.calculation_status='partial_estimate'
  and dmg.preview_subtotal=new.indicative_damage
  and src.creature_instance_id=dmg.attacker_instance_id and src.location_id=dmg.location_id
  and dst.creature_instance_id=new.victim_creature_instance_id
  and dst.creature_instance_id=dmg.defender_instance_id and dst.location_id=dmg.location_id
  and dst.hp_remaining=new.hp_after;
 if not found then raise exception 'Veneno 106 exige dano 1x1 de treino com origem paga e verificada';end if;

 -- A lethal reflection has already reduced the attacker to zero before the
 -- original combat receipt arrives. That attack ends the training session.
 if source_hp>0 then
  insert into public.chaotic_preview_1x1_viper_statuses(
   lobby_id,victim_id,victim_creature_instance_id,source_turn,source_attacker_id,source_attack_instance_id
  ) values(new.lobby_id,new.victim_id,new.victim_creature_instance_id,new.turn_no,new.attacker_id,new.attack_instance_id)
  on conflict(lobby_id,victim_id,victim_creature_instance_id) do nothing;
 end if;
 return new;
end;
$fn$;
revoke all on function chaotic_internal.record_preview_1x1_viper() from public,anon,authenticated;
create trigger chaotic_record_preview_1x1_viper
 after insert on public.chaotic_preview_hp_events for each row
 when (new.hypothetical_applied_damage>0 and new.hp_after>0)
 execute function chaotic_internal.record_preview_1x1_viper();
commit;
