set local lock_timeout='5s';
set local statement_timeout='30s';
create or replace function privado.compensar_demo(folio text, recibo text) returns boolean
language plpgsql volatile security invoker set search_path='' as $$
declare
    s public.tbl_solicitudes_vac;
    equipo text;
begin
    if session_user <> 'postgres' or nullif(current_setting('request.jwt.claims',true),'') is not null then
        raise insufficient_privilege using message='Operador requerido';
    end if;
    if (folio ~ '^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
        and recibo ~ '^QL-DEMO-[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$') is not true then
        raise check_violation using message='Recibo de prueba inválido';
    end if;
    select v.area into strict equipo from public.tbl_solicitudes_vac v where v.sol_id=folio;
    perform privado.bloquear_area(equipo);
    select * into strict s from public.tbl_solicitudes_vac v where v.sol_id=folio and v.area=equipo for update;
    if s.motivo=recibo and s.estado='Rechazada' and s.validacion_cierre='Demo compensada' then return false; end if;
    if s.estado<>'Aprobada' or s.motivo is distinct from recibo or s.dias<>2
       or (select count(*) from public.tbl_auditoria a where a.sol_id=folio)<>2
       or not exists (
            select from public.tbl_auditoria a join public.tbl_auditoria b on a.sol_id=b.sol_id
            join privado.identidades i on i.usuario_id=a.actor and i.emp_id=s.emp_id
            join privado.identidades j on j.usuario_id=b.actor and j.emp_id<>i.emp_id
            join public.tbl_empleados owner_profile on owner_profile.emp_id=i.emp_id
            join public.tbl_empleados approver on approver.emp_id=j.emp_id and (
                (approver.rol='supervisor' and approver.area=s.area)
                or (owner_profile.rol='supervisor' and approver.rol='rh')
            )
            where a.sol_id=folio and a.anterior is null and a.nuevo->>'estado'='Pendiente'
              and a.nuevo=b.anterior and b.nuevo->>'estado'='Aprobada' and b.nuevo->>'motivo'=recibo
              and a.instante>=clock_timestamp()-interval '2 hours'
       ) then raise check_violation using message='La decisión no corresponde al ensayo'; end if;
    update public.tbl_solicitudes_vac set estado='Rechazada',validacion_cierre='Demo compensada',actualizado=clock_timestamp()
    where sol_id=folio;
    if (select count(*) from public.tbl_auditoria a where a.sol_id=folio)<>3 then
        raise check_violation using message='Falta el evento de compensación';
    end if;
    return true;
end;
$$;
