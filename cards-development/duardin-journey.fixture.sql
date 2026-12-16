-- Seed one match at a time for the captured card's owner.
-- Pay the actual Vento Forte; only the starting wounds are fixture state.
select :'scenario' in ('team','team-reflect','team-draw') as team_match,
       :'scenario'='team' as first_team_match,
       :'scenario' in ('team-reflect','team-draw') as terminal_match
\gset
\if :team_match
begin;
\ir duardin-journey-3x3.fixture.sql
select (
 (select count(*) from chaotic_internal.duardin_3x3_identity i
  join chaotic_internal.duardin_capture_receipts c on i.actor_id=c.owner_id
   and i.creature_instance_id='duardin-'||c.instance_id and i.dna=c.dna
  join public.chaotic_preview_3x3_allies a on a.lobby_id=i.lobby_id and a.actor_id=i.actor_id and a.position=i.position
  where i.lobby_id=:'match_room' and i.position=4
   and c.capture_id=:'encounter' and a.remaining_tokens=2)=1
) as same_instance \gset
\else
\set viper_1x1_seed_only 1
\ir duardin-1x1-viper.test.sql
select pg_temp.seed_viper_1x1(:'match_room',:'match_host',:'owner',
 p_host=>case when :'scenario'='protect' then 'Johnes' else 'Duardin' end,p_captured_guest=>true);
update public.chaotic_preview_hp_wallets set hp_remaining=case when actor_id=:'owner' then 5 else 10 end
 where lobby_id=:'match_room';
select pg_temp.prepare_viper_1x1_hit(:'match_room',:'match_host',:'owner',p_slot=>3);
select (
 (select count(*) from chaotic_internal.duardin_1x1_identity i
  join chaotic_internal.duardin_capture_receipts c on i.actor_id=c.owner_id
   and i.creature_instance_id='duardin-'||c.instance_id and i.dna=c.dna
  join public.chaotic_preview_mugic_token_wallets w on w.lobby_id=i.lobby_id and w.actor_id=i.actor_id
  where i.lobby_id=:'match_room' and c.capture_id=:'encounter'
   and c.claimed_at is not null and w.remaining_tokens=2)=1
) as same_instance \gset
\endif
\if :same_instance
commit;
\else
do $$begin raise exception 'Os decks do navegador não levaram o mesmo DNA e duas fichas ao 1x1 e 3x3';end$$;
\endif
