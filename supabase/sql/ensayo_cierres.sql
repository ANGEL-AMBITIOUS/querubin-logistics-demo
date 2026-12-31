-- Solo lectura en Studio. Documentos cuenta las filas visibles en el proyecto.
-- Cada ejemplo cambia un dato crítico. Las cifras de ensayo no acreditan movimientos.
with ejemplos(caso, neto, dias, retenido) as (
  values ('Válido', 1375.00, 1, 150.00),
         ('Error',  1374.99, 2, 149.99)
), pruebas as (
  select e.caso, p.*
  from ejemplos e cross join lateral (values
    ('Pagos_RH', (select count(*) from privado.rh_pagos),
     'Neto MXN = 1,500 − 120 − 5 − 0 − 0', e.neto::text,
     1500 = 120 + 5 + 0 + 0 + e.neto, 'Válido'),
    ('Vacaciones_RH', (select count(*) from privado.rh_vacaciones),
     'Días disfrutados del 18 al 18 dic 2026', e.dias::text,
     e.dias between 1 and date '2026-12-18' - date '2026-12-18' + 1, 'Válido'),
    ('Creditos_RH', (select count(*) from privado.rh_creditos),
     'Retención MXN igual a cuota de 150.00', e.retenido::text,
     150.00 - e.retenido = 0 and e.retenido = 150.00, 'Cuadra')
  ) as p(hoja, documentos, regla, dato_sintetico, cumple, control)
)
select hoja, documentos, caso as ensayo, regla, dato_sintetico,
       case when cumple then control else 'Rechazar' end as resultado,
       (caso='Válido') = cumple as coincide
from pruebas order by hoja, caso desc;
