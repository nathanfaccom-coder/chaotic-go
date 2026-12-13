-- This fixture receives the owner and the encounter played in the browser.
-- Pay the actual Vento Forte; only the starting wounds are fixture state.
\set viper_1x1_seed_only 1
\ir duardin-1x1-viper.test.sql

select pg_temp.seed_viper_1x1(:'protect_room',:'protect_host',:'owner',p_captured_guest=>true);
select pg_temp.seed_viper_1x1(:'reflect_room',:'reflect_host',:'owner',p_host=>'Duardin',p_captured_guest=>true);
update public.chaotic_preview_hp_wallets set hp_remaining=case when actor_id=:'owner' then 5 else 10 end
 where lobby_id in (:'protect_room',:'reflect_room');
select pg_temp.prepare_viper_1x1_hit(:'protect_room',:'protect_host',:'owner',p_slot=>3);
select pg_temp.prepare_viper_1x1_hit(:'reflect_room',:'reflect_host',:'owner',p_slot=>3);

\ir duardin-journey-3x3.fixture.sql

select (
 (select count(*) from chaotic_internal.duardin_1x1_identity i
  join chaotic_internal.duardin_capture_receipts c on i.actor_id=c.owner_id
   and i.creature_instance_id='duardin-'||c.instance_id and i.dna=c.dna
  join public.chaotic_preview_mugic_token_wallets w on w.lobby_id=i.lobby_id and w.actor_id=i.actor_id
  where i.lobby_id in (:'protect_room',:'reflect_room') and c.capture_id=:'encounter'
   and c.claimed_at is not null and w.remaining_tokens=2)=2
 and (select count(*) from chaotic_internal.duardin_3x3_identity i
  join chaotic_internal.duardin_capture_receipts c on i.actor_id=c.owner_id
   and i.creature_instance_id='duardin-'||c.instance_id and i.dna=c.dna
  join public.chaotic_preview_3x3_allies a on a.lobby_id=i.lobby_id and a.actor_id=i.actor_id and a.position=i.position
  where i.lobby_id in (:'team_room',:'team_reflect_room',:'team_draw_room')
   and i.position=4 and c.capture_id=:'encounter' and a.remaining_tokens=2)=3
) as same_instance \gset
\if :same_instance
commit;
\else
do $$begin raise exception 'Os decks do navegador não levaram o mesmo DNA e duas fichas ao 1x1 e 3x3';end$$;
\endif
