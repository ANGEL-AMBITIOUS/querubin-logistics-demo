-- Operator only: one aggregate row, no employee identifiers or amounts. Do not grant new access.
select (select count(*) from public.meta_carga) as batches,
       (select min(workbook_sha256) from public.meta_carga) as sha256,
       (select count(*) from public.libro_hojas) as sheets,
       (select count(*) from staging.rechazos) as rejected,
       count(*) as controls,
       count(*) filter(where c.resultado is distinct from 0) as wrong,
       count(*) filter(where m.lote is null or m.workbook_sha256 is distinct from c.libro_sha256) as orphans
  from public.controles_excel c left join public.meta_carga m on m.lote=c.libro_sha256;
