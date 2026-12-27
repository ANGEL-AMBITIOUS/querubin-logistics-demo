set local lock_timeout='5s';
set local statement_timeout='30s';
-- Retirar la proyección sin afectar las solicitudes ni los cinco registros de cierre.
drop function public.operacion_excel(date,text,text,date);
drop function privado.simular_jornada(date,text,text);
drop function privado.diarios_visibles();
-- Conservar la trazabilidad anterior al retirar el complemento.
do $$
declare previo record;
begin
 select h.* into previo from privado.historial_lotes h
 join public.meta_carga m on m.lote=h.sustituido_por
 where h.sustituido_por='34cfe896ae0211803ccc5fb02a7dc67bf5ffdafb2791270237241e8b083cff6d'
 and h.lote='fcc6088415e6eb5668e90eba8d30251a09181586561f25d4316bc5aeec29e129';
 if found then
    update staging.registros set _lote=previo.lote where _lote=previo.sustituido_por;
    update public.meta_carga set lote=previo.lote,workbook_sha256=previo.lote,
     fecha=(previo.comprobante->>'fecha')::timestamptz,verificaciones=previo.comprobante->'verificaciones'
     where lote=previo.sustituido_por;
    delete from privado.historial_lotes where lote=previo.lote;
 elsif exists(select from privado.rh_altas) or exists(select from public.controles_excel) then
    raise exception 'Resguardar altas y controles antes de revertir';
 end if;
end $$;
drop function privado.completar_libro(text);
drop table public.controles_excel;
drop table public.libro_hojas;
drop table privado.rh_configuracion;
drop table privado.rh_altas;
notify pgrst,'reload schema';
