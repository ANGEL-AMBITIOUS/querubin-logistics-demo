-- Personas sintéticas para qa-sql/concurrencia.py. Dos personas del Grupo 01 (una con el cargo histórico de
-- supervisor, sin permisos de área) y dos responsables de RH en grupos distintos que deciden folios ajenos.
begin;
insert into public.tbl_empleados(emp_id,alias,rfc,area,rol,ingreso,sd,anios,derecho,laborados,factor,sbc)
values ('E01','Prueba 1','XXXX000000001','Grupo 01','empleado',date '2025-12-18',400,1,12,365,1.05,420),
       ('E02','Prueba 2','XXXX000000002','Grupo 01','supervisor',date '2025-12-18',400,1,12,365,1.05,420),
       ('E03','Prueba 3','XXXX000000003','Grupo 02','rh',date '2025-12-18',400,1,12,365,1.05,420),
       ('E04','Prueba 4','XXXX000000004','Grupo 03','rh',date '2025-12-18',400,1,12,365,1.05,420);
-- «actor» solo identifica la sesión en la prueba; los permisos salen de role y del padrón.
insert into auth.users(id,raw_app_meta_data)
select gen_random_uuid(), jsonb_build_object('role', rol, 'actor', actor)
from (values ('empleado','empleado'),('supervisor','colega'),('rh','rh'),('rh','rh2')) v(rol,actor);
insert into auth.sessions(id,user_id) select gen_random_uuid(), id from auth.users;
insert into privado.identidades(usuario_id,emp_id)
select u.id, v.emp from auth.users u
join (values ('empleado','E01'),('colega','E02'),('rh','E03'),('rh2','E04')) v(actor,emp) on v.actor=u.raw_app_meta_data->>'actor';
-- Dos días cerrados del ciclo vigente y dos del anterior para la persona empleada: saldo inicial 10.
insert into privado.rh_vacaciones(folio,clave,inicio,fin,dias,ciclo,control)
select folio, emp_id, inicio, inicio+1, 2, ciclo, 'Válido' from public.tbl_empleados
cross join (values ('actual',date '2026-12-10',date '2026-01-01'),
                   ('anterior',date '2026-01-07',date '2025-12-18')) v(folio,inicio,ciclo)
where emp_id='E01';
commit;

-- Simula los atributos que inyecta la API en PostgreSQL, sin firmar ni guardar JWT.
create function pg_temp.sesion(perfil text) returns void language sql as $$
    select set_config('request.jwt.claims',jsonb_build_object(
        'sub',u.id,'session_id',s.id,'role','authenticated','is_anonymous',false,
        'app_metadata',u.raw_app_meta_data)::text,true)
    from auth.users u join auth.sessions s on s.user_id=u.id
    where u.raw_app_meta_data->>'actor'=perfil
$$;
