set local lock_timeout = '5s';
set local statement_timeout = '30s';
-- Restore the exact previous receipt. Never overwrite a later migration or changed source rows.
do $$
declare
  anterior constant text := '34cfe896ae0211803ccc5fb02a7dc67bf5ffdafb2791270237241e8b083cff6d';
  nueva constant text := '018e99a38d65e1e36bb24b18c1b1b10b30b6e367ed11a19dd81a39c5c86ead0e';
  h privado.historial_lotes;
  origen jsonb;
begin
  perform pg_advisory_xact_lock(46173,1);
  lock table public.meta_carga, staging.registros, public.controles_excel,
    privado.historial_lotes in share row exclusive mode;
  select * into h from privado.historial_lotes where lote=anterior and sustituido_por=nueva;
  if not found then
    if exists(select from public.meta_carga where lote=nueva) then
      raise exception 'Original receipt is missing';
    end if;
    return;
  end if;
  select jsonb_object_agg(f,items) into origen from (
    select _origen f,jsonb_agg(dato order by _fila) items from staging.registros
    where _lote=nueva group by _origen having min(_fila)=2 and max(_fila)=count(*)+1
  ) s;
  if (select count(*) from public.meta_carga)<>1 or not exists(select from public.meta_carga where lote=nueva)
     or h.comprobante->>'workbook_sha256' is distinct from anterior or origen is distinct from h.proyeccion
     or (select count(*) from staging.registros)<>56 or (select count(*) from public.controles_excel where libro_sha256=nueva)<>33 then
    raise exception 'Review batch before rollback';
  end if;
  update staging.registros set _lote=anterior where _lote=nueva;
  update public.controles_excel set libro_sha256=anterior where libro_sha256=nueva;
  update public.meta_carga set lote=anterior,workbook_sha256=anterior,
    fecha=(h.comprobante->>'fecha')::timestamptz,verificaciones=h.comprobante->'verificaciones' where lote=nueva;
  delete from privado.historial_lotes where lote=anterior and sustituido_por=nueva;
end $$;
set constraints all immediate;
drop function privado.promover_revision_excel(text,jsonb,text);
alter table public.controles_excel drop constraint controles_revision_fk;
drop index public.controles_excel_revision_idx;
