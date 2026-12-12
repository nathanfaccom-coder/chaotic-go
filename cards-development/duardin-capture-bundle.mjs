// Emit the post-combat Duardin capture migrations as one PostgreSQL transaction.
import {pathToFileURL} from 'node:url';
import {renderDuardinBundle} from './duardin-sql-bundle.mjs';

const migrations=[
 'duardin-capture.sql',
 'duardin-scanner.sql',
 'duardin-scanner-map.sql',
 'duardin-album.sql',
 'duardin-combat-provenance.sql',
 'duardin-capture-pause.sql'
];

const preflight=`do $preflight$
declare
 relation text;
 routine text;
begin
 foreach relation in array array[
  'auth.users','public.chaotic_game_nodes','public.chaotic_preview_card_reference',
  'chaotic_internal.duardin_1x1_identity','chaotic_internal.duardin_3x3_identity'
 ] loop
  if to_regclass(relation) is null then raise exception 'Pré-requisito da captura de Duardin ausente: %',relation;end if;
 end loop;
 foreach routine in array array[
  'auth.uid()','public.chaotic_prepare_preview_3x3_allies(uuid,integer,integer)'
 ] loop
  if to_regprocedure(routine) is null then raise exception 'Pré-requisito da captura de Duardin ausente: %',routine;end if;
 end loop;

 if to_regclass('chaotic_internal.duardin_capture_receipts') is not null
  or to_regclass('chaotic_internal.duardin_capture_control') is not null
  or to_regclass('chaotic_internal.duardin_scanner_encounters') is not null
  or to_regclass('chaotic_internal.duardin_scanner_presses') is not null
  or to_regclass('chaotic_internal.duardin_combat_legacy_copies') is not null
  or to_regprocedure('public.chaotic_discard_duardin(text)') is not null
 then raise exception 'A captura de Duardin já possui uma instalação total ou parcial';end if;
 if not exists(select 1 from public.chaotic_preview_card_reference where kind='creature'
  and card_id='17' and card_name='Duardin' and energy_base=70
  and creature_elements='["fogo","terra"]'::jsonb
  and creature_stats='{"coragem":90,"poder":55,"sabedoria":70,"velocidade":40,"energia":70}'::jsonb)
 then raise exception 'Catálogo do Duardin divergente';end if;
end;
$preflight$;`;

export const captureMigrations={preflight,migrations};

if(process.argv[1]&&import.meta.url===pathToFileURL(process.argv[1]).href){
 process.stdout.write(renderDuardinBundle(captureMigrations));
}
