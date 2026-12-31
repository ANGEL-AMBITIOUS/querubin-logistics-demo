-- Las identidades del proveedor y los atributos de sesión son dobles de Auth.
-- Se ejercitan las funciones, disparadores, vistas y políticas SQL publicadas.
begin;
set local plpgsql.check_asserts = on;

insert into public.tbl_empleados(emp_id,alias,rfc,area,rol,ingreso,sd,anios,derecho,laborados,factor,sbc)
values ('E10','Prueba RH','XXXX000000010','Grupo 02','rh',date '2025-12-18',400,1,12,365,1.05,420),
       ('E01','Prueba 1','XXXX000000001','Grupo 01','empleado',date '2025-12-18',400,1,12,365,1.05,420);
insert into privado.correos_autorizados(email,emp_id,rol) values ('rrhh@example.invalid','E10','rh');

do $$
declare
    titular uuid := gen_random_uuid();
    local_rh uuid := gen_random_uuid();
    sesion uuid := gen_random_uuid();
    proveedor jsonb := '{"provider":"google","providers":["google"]}';
    verificada jsonb := '{"email":"rrhh@example.invalid","email_verified":true}';
    datos jsonb;
    variante jsonb;
begin
    insert into auth.users(id,email,raw_app_meta_data) values (local_rh,'rh@example.invalid','{"role":"rh"}');
    insert into privado.identidades(usuario_id,emp_id) values (local_rh,'E10');
    begin
        insert into auth.users(id,email,raw_app_meta_data) values (gen_random_uuid(),'otro@example.invalid',proveedor);
        raise exception 'Alta sin admisión';
    exception when insufficient_privilege then null;
    end;
    insert into auth.users(id,email,raw_app_meta_data) values (titular,'rrhh@example.invalid',proveedor);
    assert (select count(*)=2 from privado.identidades where emp_id='E10'), 'Falta uno de los dos accesos RH';
    begin
        insert into auth.identities(user_id,provider,identity_data) values (local_rh,'google',verificada);
        raise exception 'Enlace automático a otro usuario';
    exception when insufficient_privilege then null;
    end;
    begin
        insert into auth.identities(user_id,provider,identity_data)
        values (titular,'google',verificada || '{"email_verified":false}'::jsonb);
        raise exception 'Correo sin verificar admitido';
    exception when insufficient_privilege then null;
    end;
    insert into auth.identities(user_id,provider,identity_data) values (titular,'google',verificada);
    insert into auth.sessions(id,user_id) values (sesion,titular);
    select jsonb_build_object('sub',u.id,'session_id',sesion,'email',u.email,
           'role','authenticated','is_anonymous',false,'app_metadata',u.raw_app_meta_data,
           'amr',jsonb_build_array(jsonb_build_object('method','oauth')))
    into datos from auth.users u where u.id=titular;

    perform set_config('request.jwt.claims', datos::text, true);
    set local role authenticated;
    assert (select count(*)=1 and min(emp_id)='E10' and min(rol)='rh' from public.mi_perfil), 'Perfil Google incorrecto';
    assert (select count(*)=2 from public.saldos), 'Directorio RH incompleto';
    for variante in select value from jsonb_array_elements('[
        {"amr":[{"method":"password"}]},
        {"amr":[]},
        {"email":"otro@example.invalid"},
        {"app_metadata":{"provider":"otro","role":"rh"}},
        {"app_metadata":{"provider":"google"},"user_metadata":{"role":"rh"}},
        {"is_anonymous":true}
    ]'::jsonb)
    loop
        perform set_config('request.jwt.claims', (datos || variante)::text, true);
        assert not exists(select from public.saldos), 'Sesión Google incongruente conserva datos';
    end loop;
    reset role;

    perform set_config('request.jwt.claims', datos::text, true);
    update privado.correos_autorizados set activo=false where emp_id='E10';
    set local role authenticated;
    assert not exists(select from public.mi_perfil), 'Permiso retirado conserva acceso';
    reset role;
    update privado.correos_autorizados set activo=true where emp_id='E10';
    insert into auth.identities(user_id,provider,identity_data) values (titular,'otro',verificada);
    set local role authenticated;
    assert not exists(select from public.mi_perfil), 'Proveedor adicional confundido con Google';
    reset role;
    delete from auth.identities where user_id=titular and provider='otro';
    set local role authenticated;
    assert (select count(*)=2 from public.saldos), 'Acceso no recuperado';
    reset role;
    delete from auth.identities where user_id=titular;
    set local role authenticated;
    assert not exists(select from public.mi_perfil), 'Google desvinculado conserva acceso';
    reset role;
end $$;
rollback;
