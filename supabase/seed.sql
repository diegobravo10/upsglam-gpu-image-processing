-- =============================================================================
-- UPSGlam · Seed del catálogo de filtros
-- Catálogo alineado con gpu-service/upsglam_gpu/filters.py y GET /filters.
-- Ejecutar después de schema.sql. Idempotente (upsert por code).
-- =============================================================================

insert into public.filters (code, name, category, description, official, params_schema, sort_order)
values
(
    'media', 'Media (desenfoque)', 'convolución',
    'Promedio de la vecindad k×k con máscara de coeficientes 1/k².',
    true,
    '[
      {"name":"k","type":"int","default":5,"description":"Tamaño de la máscara (impar)","min":3,"max":15,"odd":true},
      {"name":"borde","type":"choice","default":"replicar","description":"Tratamiento de bordes","choices":["replicar","espejo","cero"]}
    ]'::jsonb,
    1
),
(
    'nitidez', 'Nitidez', 'convolución',
    'Realce: identidad + a·(−laplaciano). La suma de coeficientes es 1.',
    true,
    '[
      {"name":"intensidad","type":"float","default":1.0,"description":"Factor a del realce","min":0.1,"max":5.0},
      {"name":"vecinos","type":"choice","default":"4","description":"Vecindad 4 u 8","choices":["4","8"]},
      {"name":"borde","type":"choice","default":"replicar","description":"Tratamiento de bordes","choices":["replicar","espejo","cero"]}
    ]'::jsonb,
    2
),
(
    'laplaciano', 'Laplaciano (bordes)', 'convolución',
    'Segunda derivada sobre escala de grises. Visualización |v|·g o v·g+128.',
    true,
    '[
      {"name":"vecinos","type":"choice","default":"8","description":"Vecindad 4 u 8","choices":["4","8"]},
      {"name":"modo","type":"choice","default":"absoluto","description":"Visualización","choices":["absoluto","desplazado"]},
      {"name":"ganancia","type":"float","default":2.0,"description":"Multiplicador de visualización","min":0.1,"max":10.0},
      {"name":"borde","type":"choice","default":"replicar","description":"Tratamiento de bordes","choices":["replicar","espejo","cero"]}
    ]'::jsonb,
    3
),
(
    'montaje_don_bosco', 'Montaje Don Bosco', 'composición + transformación geométrica',
    'Detecta el rostro (piel + reducción paralela en GPU) o usa la caja enviada por la app, y monta la máscara de Don Bosco escalada con contorno dorado, foco y fondo desenfocado.',
    true,
    '[
      {"name":"rostro_x","type":"float","default":-1.0,"description":"Centro X del rostro (0..1)","min":0.0,"max":1.0,"auto_value":-1},
      {"name":"rostro_y","type":"float","default":-1.0,"description":"Centro Y del rostro (0..1)","min":0.0,"max":1.0,"auto_value":-1},
      {"name":"rostro_ancho","type":"float","default":-1.0,"description":"Ancho del rostro (0..1 del ancho)","min":0.02,"max":1.0,"auto_value":-1},
      {"name":"estilo","type":"choice","default":"color","description":"Estilo de la máscara","choices":["color","poster","fusion"]},
      {"name":"opacidad","type":"float","default":1.0,"description":"Opacidad de la máscara","min":0.0,"max":1.0},
      {"name":"escala","type":"float","default":1.15,"description":"Escala relativa al rostro","min":0.5,"max":2.0},
      {"name":"contorno","type":"bool","default":true,"description":"Contorno dorado"},
      {"name":"foco","type":"float","default":0.6,"description":"Viñeta y halo alrededor del rostro","min":0.0,"max":1.0},
      {"name":"desenfoque_fondo","type":"int","default":9,"description":"Desenfoque de fondo (convolución kxk, impar)","min":3,"max":31,"odd":true}
    ]'::jsonb,
    5
),
(
    'firma_don_bosco', 'Firma Don Bosco', 'convolución + composición',
    'Realce por convolución 3×3 y la firma de Don Bosco con sombra suave (la firma convolucionada con una gaussiana en GPU) sobre un velo degradado.',
    true,
    '[
      {"name":"realce","type":"float","default":0.35,"description":"Intensidad del realce (nitidez)","min":0.0,"max":3.0},
      {"name":"posicion","type":"choice","default":"inferior_derecha","description":"Posición de la firma","choices":["inferior_derecha","inferior_izquierda","inferior_centro","superior_derecha"]},
      {"name":"color","type":"choice","default":"dorado","description":"Color de la firma","choices":["dorado","blanco","azul"]},
      {"name":"tamano","type":"float","default":0.48,"description":"Ancho de la firma (fracción del ancho)","min":0.15,"max":0.9},
      {"name":"opacidad","type":"float","default":0.95,"description":"Opacidad de la firma","min":0.0,"max":1.0},
      {"name":"velo","type":"float","default":0.6,"description":"Velo degradado bajo la firma","min":0.0,"max":1.0},
      {"name":"sombra_k","type":"int","default":9,"description":"Desenfoque de la sombra (gaussiana kxk, impar)","min":3,"max":31,"odd":true}
    ]'::jsonb,
    4
),
(
    'comic', 'Cómic pop-art', 'convolución (Sobel) + transformación de color',
    'Saturación y posterización, semitono a 45° y tinta negra en bordes Sobel.',
    true,
    '[
      {"name":"niveles","type":"int","default":5,"description":"Niveles de posterización por canal","min":2,"max":16},
      {"name":"umbral_borde","type":"float","default":120.0,"description":"Umbral de magnitud Sobel","min":10.0,"max":1000.0},
      {"name":"punto","type":"float","default":-1.0,"description":"Celda del semitono en px (-1 auto)","min":2.0,"max":64.0,"auto_value":-1},
      {"name":"saturacion","type":"float","default":1.4,"description":"Factor de saturación","min":0.0,"max":3.0},
      {"name":"tinta","type":"float","default":1.0,"description":"Intensidad de la tinta","min":0.0,"max":1.0}
    ]'::jsonb,
    6
),
(
    'glitch', 'Glitch', 'transformación',
    'Bandas desplazadas, separación RGB, líneas de barrido (extra).',
    false,
    '[
      {"name":"desplazamiento","type":"float","default":1.2,"description":"Separación RGB (% del ancho)","min":0.0,"max":10.0},
      {"name":"bandas","type":"int","default":40,"description":"Número de bandas","min":4,"max":400},
      {"name":"probabilidad","type":"float","default":0.25,"description":"Prob. de banda alterada","min":0.0,"max":1.0},
      {"name":"semilla","type":"int","default":7,"description":"Semilla","min":0,"max":1000000},
      {"name":"barrido","type":"float","default":0.18,"description":"Oscurecimiento de líneas","min":0.0,"max":1.0}
    ]'::jsonb,
    7
),
(
    'neon', 'Neón', 'convolución + transformación',
    'Bordes coloreados por orientación con resplandor (extra).',
    false,
    '[
      {"name":"resplandor","type":"int","default":9,"description":"Tamaño del resplandor (impar)","min":3,"max":15,"odd":true},
      {"name":"fondo","type":"float","default":0.25,"description":"Brillo de la foto de fondo","min":0.0,"max":1.0},
      {"name":"ganancia","type":"float","default":1.2,"description":"Ganancia de bordes","min":0.1,"max":5.0}
    ]'::jsonb,
    8
)
on conflict (code) do update set
    name          = excluded.name,
    category      = excluded.category,
    description   = excluded.description,
    official      = excluded.official,
    params_schema = excluded.params_schema,
    sort_order    = excluded.sort_order;
