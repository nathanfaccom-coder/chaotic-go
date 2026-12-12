import {readFileSync} from 'node:fs';
import assert from 'node:assert/strict';

function migrationBody(file){
 const source=readFileSync(new URL(file,import.meta.url),'utf8');
 const outer=/^((?:[ \t]*--[^\n]*\n|[ \t]*\n)*)[ \t]*begin;[ \t]*\r?\n([\s\S]*?)\n[ \t]*commit;[ \t]*(?:\r?\n[ \t]*)*$/i.exec(source);
 assert.ok(outer||file==='duardin-reaction-plan.sql',file+' must have exactly one outer BEGIN and COMMIT');
 const body=outer?outer[1]+outer[2]:source;
 const statements=body
  .replace(/\$([a-zA-Z0-9_]*)\$[\s\S]*?\$\1\$/g,'')
  .replace(/--[^\n]*|\/\*[\s\S]*?\*\//g,'');
 assert.ok(!/(?:^|;)\s*(?:begin|start\s+transaction|commit|end|rollback)\b/i.test(statements)
  &&!/^\s*\\/m.test(statements),file+' has an unexpected transaction or psql command');
 return body.trim();
}

export function renderDuardinBundle(...sections){
 const statements=sections.flatMap(({preflight,migrations})=>[
  ...(preflight?[preflight]:[]),
  ...migrations.map(file=>'-- '+file+'\n'+migrationBody(file))
 ]);
 return [
  'begin;',
  // PostgreSQL qualifies type and constraint names according to the session path.
  'set local search_path = pg_catalog, public, pg_temp;',
  // Serialize both entry points even when the full release includes capture.
  "select pg_advisory_xact_lock(hashtextextended('chaotic-go:duardin:capture-bundle',0));",
  ...statements,
  'commit;',
  ''
 ].join('\n\n');
}
