-- Bitácora con las etiquetas de área previas a los grupos neutros, como quedó en producción.
-- El arnés agrega después la migración de etiquetas y etiquetas_comprobar.sql; todo se revierte.
begin;
alter table public.tbl_auditoria disable trigger inmutable;
update public.tbl_auditoria a
   set nuevo = jsonb_set(a.nuevo, '{area}', to_jsonb(v.etiqueta))
  from (values ('SV01', 'Embarques'), ('SV02', 'Inventarios'), ('SV03', 'Surtido'),
               ('SV04', 'Administracion'), ('SV06', 'Recibo')) as v(sol_id, etiqueta)
 where a.sol_id = v.sol_id;
alter table public.tbl_auditoria enable trigger inmutable;
do $$
begin
    if (select count(*) from public.tbl_auditoria where nuevo->>'area' !~ '^Grupo 0[1-5]$') < 5 then
        raise exception 'El arnés no sembró las etiquetas heredadas';
    end if;
end $$;
