-- Personas sintéticas para el laboratorio de identidad (Auth y PostgREST locales). Sin datos reales.
insert into public.tbl_empleados(emp_id,alias,rfc,area,rol,ingreso,sd,anios,derecho,laborados,factor,sbc)
select 'E0'||i, 'Prueba '||i, 'XXXX00000000'||i, area, rol, date '2025-12-18',400,1,12,365,1.05,420
from (values (1,'Grupo 01','empleado'), (2,'Grupo 01','supervisor'), (3,'Grupo 02','rh')) p(i,area,rol);

-- Cierres de vacaciones de un ciclo vigente y otro anterior para el empleado.
insert into privado.rh_vacaciones(folio,clave,inicio,fin,dias,ciclo,control)
select folio, emp_id, inicio, inicio+1, 2, ciclo, 'Válido' from public.tbl_empleados
cross join (values ('actual',date '2026-12-10',date '2026-01-01'),
                   ('anterior',date '2026-01-07',date '2025-12-18')) v(folio,inicio,ciclo)
where rol='empleado';
