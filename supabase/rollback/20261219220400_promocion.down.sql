set local lock_timeout='5s';
lock table privado.historial_lotes in access exclusive mode;
alter table privado.historial_lotes add constraint historial_vacio check(false);
drop function privado.promover_maestro(text,jsonb,text,jsonb);
drop table privado.historial_lotes;
