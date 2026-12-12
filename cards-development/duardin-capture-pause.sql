-- Operator recovery. Keep the scanner, receipts and combat available.
begin;

update chaotic_internal.duardin_capture_control set enabled=false where singleton;

commit;
