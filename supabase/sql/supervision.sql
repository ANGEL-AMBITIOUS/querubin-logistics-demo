-- Control de la simulación del 18 dic 2026. No sustituye el recálculo del libro.
with pruebas(control,ok,accion) as (values
 ('Origen', (select count(*)=1 and bool_and(workbook_sha256='018e99a38d65e1e36bb24b18c1b1b10b30b6e367ed11a19dd81a39c5c86ead0e') from public.meta_carga),'Verificar el maestro antes de publicar'),
 ('Carga', (select count(*)=56 and bool_and(_lote=(select min(lote) from public.meta_carga)) from staging.registros) and not exists(select from staging.rechazos),'Revisar rechazos y claves del lote'),
 ('Libro', (select count(*)=18 from public.libro_hojas) and (select count(*)=33 and bool_and(resultado=0 and libro_sha256=(select min(workbook_sha256) from public.meta_carga)) from public.controles_excel),'Reconciliar las hojas y los controles con la huella'),
 ('Personal', (select count(*)=10 from public.tbl_empleados) and (select count(*)=10 from privado.rh_altas),'Cotejar las claves de altas y personal'),
 ('Capacitación', (select count(*)=13 and sum(horas)=87 from public.tbl_certificados),'Comparar folios y horas con el origen'),
 ('Nómina', (select count(*)=1 and bool_and(estado_global='GATE OK' and diff::numeric=0 and recibos_recalculados=20) from public.v_auditoria_control),'Suspender el cierre y revisar la consulta 01'),
 ('Seguridad', (select count(*)=26 and bool_and(relrowsecurity and relforcerowsecurity and not has_table_privilege('anon',oid,'INSERT,UPDATE,DELETE') and not has_table_privilege('authenticated',oid,'INSERT,UPDATE,DELETE')) from pg_class where relnamespace in ('public'::regnamespace,'privado'::regnamespace,'staging'::regnamespace) and relkind='r'),'Revisar RLS y permisos en la consulta 05')
)
select control,case when ok then 'Conforme' else 'Revisar' end estado,
 case when ok then 'Sin intervención' else accion end respuesta,
 count(*) filter(where ok is not true) over () as fallos
from pruebas order by ok is true,control;
