// Emit the Duardin release as one transaction on a compatible native baseline.
import {captureMigrations} from './duardin-capture-bundle.mjs';
import {renderDuardinBundle} from './duardin-sql-bundle.mjs';

const combatMigrations={
 preflight:`do $combat_preflight$
declare
 relation text;
 routine text;
begin
 foreach relation in array array[
  'public.chaotic_game_nodes','public.chaotic_preview_card_reference','public.chaotic_preview_mugic_token_catalog',
  'public.chaotic_preview_loadouts','public.chaotic_preview_3x3_hp_wallets','public.chaotic_preview_3x3_training_outcomes'
 ] loop
  if to_regclass(relation) is null then raise exception 'Pré-requisito do combate de Duardin ausente: %',relation;end if;
 end loop;
 foreach routine in array array[
  'auth.uid()','public.chaotic_apply_preview_hp_projection(uuid,integer)',
  'public.chaotic_apply_preview_3x3_training_base_105(uuid,integer)',
  'public.chaotic_settle_preview_3x3_borrowed_105_base(uuid,integer)',
  'public.chaotic_apply_preview_3x3_training_speed_108(uuid,integer)',
  'public.chaotic_apply_preview_3x3_training_tornado_109(uuid,integer)',
  'public.chaotic_apply_preview_3x3_training_sopro_115(uuid,integer)'
 ] loop
  if to_regprocedure(routine) is null then raise exception 'Pré-requisito do combate de Duardin ausente: %',routine;end if;
 end loop;
 if to_regclass('chaotic_internal.duardin_1x1_identity') is not null
  or to_regclass('chaotic_internal.duardin_3x3_identity') is not null
  or to_regclass('chaotic_internal.duardin_105_intents') is not null
  or to_regclass('chaotic_internal.duardin_capture_receipts') is not null
  or to_regprocedure('public.chaotic_get_duardin_client_capabilities()') is not null
 then raise exception 'Duardin já possui uma instalação total ou parcial';end if;
end;
$combat_preflight$;`,
 migrations:[
  'duardin-catalog.sql',
  'duardin-reaction-plan.sql',
  'duardin-3x3-identity.sql',
  'duardin-105-priority.sql',
  'duardin-105-settlement.sql',
  'duardin-101-protection.sql',
  'duardin-104-reactions.sql',
  'duardin-107-reactions.sql',
  'duardin-110-reactions.sql',
  'duardin-111-112-reactions.sql',
  'duardin-113-114-reactions.sql',
  'duardin-106-payment.sql',
  'duardin-106-poison-turn.sql',
  'duardin-borrowed-105.sql',
  'duardin-1x1-protection.sql',
  'duardin-1x1-viper.sql',
  'duardin-3x3-bomb-205.sql',
  'duardin-1x1-viper-turn.sql',
  'duardin-1x1-bomb-205.sql',
  'duardin-3x3-bomb-205-viper.sql',
  'duardin-3x3-bomb-205-blast.sql',
  'duardin-3x3-bomb-205-drome.sql',
  'duardin-3x3-bomb-205-poison.sql',
  'duardin-3x3-bomb-205-reflection.sql',
  'duardin-3x3-bomb-205-vento.sql',
  'duardin-3x3-bomb-205-borrowed.sql',
  'duardin-3x3-bomb-205-borrowed-reflection.sql',
  'duardin-3x3-bomb-205-acid.sql',
  'duardin-3x3-bomb-205-fire.sql',
  'duardin-3x3-bomb-205-vine.sql',
  'duardin-3x3-bomb-205-sonar.sql',
  'duardin-3x3-bomb-205-hands.sql',
  'duardin-3x3-bomb-205-fallen.sql',
  'duardin-3x3-bomb-205-hand-effects.sql'
 ]
};

process.stdout.write(renderDuardinBundle(combatMigrations,captureMigrations,{
 migrations:['duardin-105-explicit-defense.sql','duardin-owned-explicit-defense.sql','duardin-borrowed-explicit-defense.sql',
  'duardin-1x1-explicit-defense.sql','duardin-poison-legacy-pass.sql','duardin-client-capabilities.sql']
}));
