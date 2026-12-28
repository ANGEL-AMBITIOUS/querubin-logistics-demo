set local lock_timeout='5s';
set local statement_timeout='30s';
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
select c.*,derecho-aprobados-privado.dias_cerrados(c.emp_id) as saldo from calendario c;
