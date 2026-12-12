// Emit the post-combat Duardin capture migrations as one PostgreSQL transaction.
import {readFileSync} from 'node:fs';
import assert from 'node:assert/strict';

const migrations=[
 'duardin-capture.sql',
 'duardin-scanner.sql',
 'duardin-scanner-map.sql',
 'duardin-album.sql',
 'duardin-combat-provenance.sql'
];

function migrationBody(file){
 const source=readFileSync(new URL(file,import.meta.url),'utf8');
 const outer=/^((?:[ \t]*--[^\n]*\n|[ \t]*\n)*)[ \t]*begin;[ \t]*\r?\n([\s\S]*?)\n[ \t]*commit;[ \t]*(?:\r?\n[ \t]*)*$/i.exec(source);
 assert.ok(outer,file+' must have exactly one outer BEGIN and COMMIT');
 const body=outer[1]+outer[2];
 const statements=body
  .replace(/\$([a-zA-Z0-9_]*)\$[\s\S]*?\$\1\$/g,'')
  .replace(/--[^\n]*|\/\*[\s\S]*?\*\//g,'');
 assert.ok(!/(?:^|;)\s*(?:begin|start\s+transaction|commit|end|rollback)\b/i.test(statements)
  &&!/^\s*\\/m.test(statements),file+' has an unexpected transaction or psql command');
 return body.trim();
}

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

const bundle=migrations.map(file=>'-- '+file+'\n'+migrationBody(file)).join('\n\n');
process.stdout.write([
 'begin;',
 "select pg_advisory_xact_lock(hashtextextended('chaotic-go:duardin:capture-bundle',0));",
 preflight,
 bundle,
 'commit;',
 ''
].join('\n\n'));
