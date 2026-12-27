-- Una restricción validada examina también las filas que el dueño no ve
-- mediante SELECT bajo FORCE RLS. Solo dentro de la transacción de reversión.
set local lock_timeout = '5s';
set local statement_timeout = '30s';
lock table privado.rh_pagos,privado.rh_vacaciones,privado.rh_salarios,privado.rh_creditos,privado.rh_patronal
  in access exclusive mode;
do $$
declare t text;
begin
  foreach t in array array['rh_pagos','rh_vacaciones','rh_salarios','rh_creditos','rh_patronal'] loop
    execute format('alter table privado.%I add constraint exigir_archivo_vacio check (false)',t);
    execute format('alter table privado.%I drop constraint exigir_archivo_vacio',t);
  end loop;
exception when check_violation then raise exception 'Existen cierres registrados';
end $$;
create or replace function privado.validacion(persona text, desde date, hasta date, excluir text)
returns text language plpgsql stable security invoker set search_path = '' as $$
declare
    equipo text;
    derecho integer;
    dias integer;
    usados integer;
begin
    if privado.fecha('DesdeVac') is null or privado.fecha('HastaVac') is null or desde is null or hasta is null or desde < privado.fecha('DesdeVac')
       or hasta > privado.fecha('HastaVac') or hasta < desde then
        return 'Revisar fechas';
    end if;
    select e.area,privado.derecho(extract(year from age(privado.fecha('Corte'),e.ingreso))::integer)
    into strict equipo,derecho
    from public.tbl_empleados e where e.emp_id=persona;
    if derecho is null or derecho < 1 then
        return 'Antigüedad';
    end if;
    dias := privado.habiles(desde,hasta);
    if dias < 1 then
        return 'Revisar fechas';
    end if;
    select coalesce(sum(s.dias),0) into usados
    from public.tbl_solicitudes_vac s
    where s.emp_id=persona and s.estado='Aprobada' and s.sol_id is distinct from excluir;
    if usados+dias > derecho then
        return 'Sin saldo';
    end if;
    if exists (
        select from public.tbl_solicitudes_vac s where s.emp_id=persona
          and s.estado in ('Aprobada','Pendiente') and s.sol_id is distinct from excluir
          and s.inicio <= hasta and s.fin >= desde
    ) then
        return 'Solapada';
    end if;
    if exists (
        select from generate_series(0,hasta-desde) d
        where privado.habiles(desde+d,desde+d)=1 and (
          select count(*) from public.tbl_empleados e where e.area=equipo and e.emp_id<>persona and not exists(
            select from public.tbl_solicitudes_vac s where s.emp_id=e.emp_id and s.estado='Aprobada' and desde+d between s.inicio and s.fin
          )
        ) < (select a.minimo_presentes from public.areas_cobertura a where a.area=equipo)
    ) then
        return 'Cobertura';
    end if;
    return 'Viable';
end;
$$;
create or replace view public.saldos with (security_invoker=true) as
with personal as (
    select emp_id,alias,area,ingreso,
           extract(year from age(privado.fecha('Corte'),ingreso))::integer as anios
    from public.tbl_empleados
), calendario as (
    select p.*,privado.derecho(p.anios) as derecho,
           coalesce((select sum(s.dias) from public.tbl_solicitudes_vac s
                     where s.emp_id=p.emp_id and s.estado='Aprobada'),0)::integer as aprobados
    from personal p
)
select c.*,derecho-aprobados as saldo from calendario c;

comment on column public.saldos.saldo is 'Días disponibles sin descontar permisos pendientes';
drop function privado.dias_cerrados(text);
drop table privado.rh_pagos,privado.rh_vacaciones,privado.rh_salarios,privado.rh_creditos,privado.rh_patronal;
drop domain privado.rh_monto,privado.rh_texto;
