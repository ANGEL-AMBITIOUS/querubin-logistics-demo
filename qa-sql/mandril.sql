-- Run only in the disposable SQL suite. No production records or credentials.
begin;
set local plpgsql.check_asserts = on;
do $$
begin
  assert (select count(*)=6 from pg_trigger where not tgisinternal and tgenabled='O'
    and tgname like 'mandril_%' and tgrelid in ('public.tbl_nomina_quincenal'::regclass,'public.tbl_certificados'::regclass)),
    'Missing scoped private change notifications';
  assert not has_function_privilege('anon','public.mis_canales()','execute');
  assert not has_function_privilege('authenticated','privado.avisar_mandril()','execute');
end $$;
-- Exercise the actual DC-3 table; synthetic employee, no production IDs or accounts.
insert into public.tbl_empleados(emp_id,alias,rfc,area,rol,ingreso,sd,anios,derecho,laborados,factor,sbc)
values ('E01','Prueba 1','XXXX000000001','Sector A','empleado',date '2025-12-18',400,1,12,365,1.05,420);
insert into public.tbl_certificados(folio,emp_id,area,curso,norma,horas,vence)
values ('PRUEBA','E01','Sector A','Seguridad','DC-3',6,date '2027-01-12');
update public.tbl_certificados set horas=7 where folio='PRUEBA';
update public.tbl_certificados set horas=7 where folio='PRUEBA';
delete from public.tbl_certificados where folio='PRUEBA';
do $$ begin
  assert (select count(*)=9 and bool_and(privado and datos='{}'::jsonb and evento='cambio')
    and count(*) filter(where canal='rh')=3 and count(*) filter(where canal='area:Sector A')=3
    and count(*) filter(where canal='emp:E01')=3 from realtime.avisos), 'DC-3 delivery scope or payload';
end $$;
truncate realtime.avisos;
-- Synthetic payroll exercise in the disposable cluster, never a payment.
insert into public.tbl_nomina_quincenal(emp_id,periodo_id,sd,sueldo,aguinaldo,prima,vales,gravado,mensual,
   isr_bruto,subsidio,isr,sbc,cotizados,imss,neto,area,tramo)
values ('E01','2026-Q23',400,6000,0,0,0,6000,12000,100,0,100,420,15,100,5800,'Sector A',1);
update public.tbl_nomina_quincenal set vales=10 where emp_id='E01';
update public.tbl_nomina_quincenal set vales=10 where emp_id='E01';
delete from public.tbl_nomina_quincenal where emp_id='E01';
do $$ begin
  assert (select count(*)=9 and bool_and(privado and datos='{}'::jsonb and evento='cambio')
    and count(*) filter(where canal='rh')=3 and count(*) filter(where canal='nomina')=3
    and count(*) filter(where canal='emp:E01')=3 from realtime.avisos), 'Payroll delivery scope or payload';
end $$;
rollback;
