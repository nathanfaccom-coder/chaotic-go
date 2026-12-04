-- STAGING ONLY. Not applied; install with the complete authoritative damage reaction migration.
-- ID 17; do not overwrite any existing identity or catalog entry.
begin;
do $guard$
begin
 if exists(select 1 from public.chaotic_preview_card_reference
   where kind='creature' and (card_id='17' or card_name='Duardin')
   and (card_id is distinct from '17' or card_name is distinct from 'Duardin'
     or energy_base is distinct from 70
     or creature_elements is distinct from '["fogo","terra"]'::jsonb
     or creature_stats is distinct from '{"coragem":90,"poder":55,"sabedoria":70,"velocidade":40,"energia":70}'::jsonb))
 then raise exception 'Duardin: conflicting canonical creature identity or stats'; end if;
 if exists(select 1 from public.chaotic_preview_mugic_token_catalog
   where creature_name='Duardin' and starting_tokens<>2)
 then raise exception 'Duardin: conflicting initial token count'; end if;
end $guard$;
insert into public.chaotic_preview_card_reference
 (kind,card_id,card_name,energy_base,creature_elements,creature_stats)
 values ('creature','17','Duardin',70,'["fogo","terra"]'::jsonb,
 '{"coragem":90,"poder":55,"sabedoria":70,"velocidade":40,"energia":70}'::jsonb)
 on conflict (kind,card_id,card_name) do nothing;
insert into public.chaotic_preview_mugic_token_catalog(creature_name,starting_tokens)
 values ('Duardin',2) on conflict(creature_name) do nothing;
commit;
