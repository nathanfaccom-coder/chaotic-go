with scenarios(label,catalog_attack_id,base_damage,bonus_damage,elemental_bonus_damage,
 immunity_prevented_damage,hp_before,hp_after,damage_dealt,duardin_prevented_damage,
 optional_reveal_pending,effects_fully_resolved,expected) as (values
 ('original_105','105',5,0,0,0,40,35,5,0,true,false,true),
 ('original_lethal','105',5,0,0,0,3,0,3,0,true,false,true),
 ('protection','105',5,0,0,0,40,40,0,5,false,true,true),
 ('protect_lethal','105',5,0,0,0,3,3,0,5,false,true,true),
 ('protected_reveal','105',5,0,0,0,40,40,0,5,true,false,false),
 ('wrong_attack','101',10,0,0,0,40,35,5,5,false,true,false),
 ('wrong_prevented','105',5,0,0,0,40,37,3,2,false,true,false),
 ('wrong_hp','105',5,0,0,0,40,39,1,5,false,true,false),
 ('ordinary_acid','101',10,0,5,0,40,25,15,0,false,true,true),
 ('ordinary_sonar','110',0,0,0,20,40,40,0,0,false,false,true),
 ('ordinary_conditional','114',10,10,0,0,40,20,20,0,false,true,true),
 ('negative_prevented','105',5,0,0,0,40,40,0,-5,false,true,false))
select label,((hp_after=greatest(0,hp_before-base_damage-bonus_damage-elemental_bonus_damage+duardin_prevented_damage)
 and hp_after between 0 and 500
 and (duardin_prevented_damage=0 or (duardin_prevented_damage=5 and catalog_attack_id='105'
 and base_damage=5 and bonus_damage=0 and elemental_bonus_damage=0 and immunity_prevented_damage=0
 and hp_before=hp_after and damage_dealt=0 and not optional_reveal_pending and effects_fully_resolved))) is true)=expected as passed from scenarios order by label;
