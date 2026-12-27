set local lock_timeout='4s';
set local statement_timeout='20s';

create or replace function privado.contexto() returns privado.sujeto
language plpgsql stable security definer set search_path='' as $$
declare
    claims jsonb := (select auth.jwt());
    usuario uuid;
    sujeto privado.sujeto;
begin
    if claims->>'role' is distinct from 'authenticated'
       or claims->'is_anonymous' is distinct from 'false'::jsonb
       or pg_input_is_valid(claims->>'sub','uuid') is not true
       or pg_input_is_valid(claims->>'session_id','uuid') is not true then
        return null;
    end if;
    usuario := (select auth.uid());
    if usuario is distinct from (claims->>'sub')::uuid or not exists (
        select from auth.sessions s
        where s.user_id=usuario and s.id=(claims->>'session_id')::uuid
          and (s.not_after is null or s.not_after>statement_timestamp())
    ) then
        return null;
    end if;

    -- Una vinculación doble invalida ambos perfiles. Sin emp_id ni área no hay
    -- acceso a permisos, saldos, constancias, avisos o funciones de resolución.
    if exists (select from privado.operadores_nomina o where o.usuario_id=usuario) then
        if claims->'app_metadata'->>'role'='nomina'
           and not exists (select from privado.identidades i where i.usuario_id=usuario) then
            return row(null,null,'nomina')::privado.sujeto;
        end if;
        return null;
    end if;

    select e.emp_id,e.area,e.rol into sujeto
    from privado.identidades i join public.tbl_empleados e using(emp_id)
    where i.usuario_id=usuario and claims->'app_metadata'->>'role'=e.rol
      and (i.proveedor='email' or (
          -- El correo autorizado es un permiso revocable, nunca el identificador.
          i.proveedor='google' and claims->'app_metadata'->>'provider'='google'
          and claims->'amr' @> '[{"method":"oauth"}]'::jsonb
          and lower(claims->>'email')=i.correo_google
          and exists (
              select from privado.correos_autorizados c
              where c.email=i.correo_google and c.emp_id=e.emp_id and c.rol=e.rol and c.activo
          )
          -- El método OAuth puede representar distintos proveedores. Debe
          -- quedar exactamente una identidad y seguir verificada por Google.
          and exists (
              select from auth.identities g
              where g.user_id=i.usuario_id
              having count(*)=1 and bool_and(
                  g.provider='google'
                  and g.identity_data->'email_verified'='true'::jsonb
                  and lower(g.identity_data->>'email')=i.correo_google
              )
          )
      ));
    return sujeto;
end $$;
