set local plpgsql.check_asserts = on;
do $$
begin
    assert not exists (select from public.tbl_auditoria where nuevo ? 'area' and nuevo->>'area' !~ '^Grupo 0[1-5]$'),
           'Bitácora con etiqueta de área heredada';
    assert (select bool_and(a.nuevo->>'area' = e.area) from public.tbl_auditoria a
              join public.tbl_empleados e on e.emp_id = a.nuevo->>'emp_id'), 'Bitácora con grupo distinto al de la clave';
    assert (select count(*) = 1 from pg_trigger where tgrelid = 'public.tbl_auditoria'::regclass
              and tgname = 'inmutable' and tgenabled = 'O'), 'Bitácora sin inmutabilidad';
    assert obj_description('public.areas_cobertura'::regclass, 'pg_class') !~* '\malmac[eé]n\M',
           'Comentario de cobertura con terminología de almacén';
end $$;
rollback;
