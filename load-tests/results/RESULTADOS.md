# Resultados de las pruebas de carga, estrés y recuperación (generado)

Generado: 2026-12-06T12:44:03 por `load-tests/scripts/analyze.py`.
Fuente: `load-tests/results/<corrida>/<fase>/` (k6 CSV, logs del servicio GPU, nvidia-smi, docker stats).

## Fases ejecutadas

| Corrida | Fase | Inicio (UTC) | Duración (s) | Código k6 | ¿Condición de parada? |
|---|---|---|---|---|---|
| run1 | warmup | 2026-12-06T17:07:46.834+00:00 | 36.9 | 0 | no |
| run1 | load | 2026-12-06T17:08:37.527+00:00 | 206.7 | 0 | no |
| run1 | stress | 2026-12-06T17:12:37.491+00:00 | 158.5 | 0 | no |
| run1 | recovery | 2026-12-06T17:16:23.646+00:00 | 68.3 | 0 | no |
| run2 | warmup | 2026-12-06T17:17:41.202+00:00 | 36.3 | 0 | no |
| run2 | load | 2026-12-06T17:18:30.836+00:00 | 207.2 | 0 | no |
| run3 | warmup | 2026-12-06T17:22:31.285+00:00 | 35.4 | 0 | no |
| run3 | stress | 2026-12-06T17:23:21.223+00:00 | 308.3 | 0 | no |
| run3 | recovery | 2026-12-06T17:29:14.076+00:00 | 69.5 | 0 | no |
| exp_pool10 | warmup | 2026-12-06T17:31:28.057+00:00 | 37.4 | 0 | no |
| exp_pool10 | probe | 2026-12-06T17:32:20.046+00:00 | 85.4 | 0 | no |
| exp_pool15 | warmup | 2026-12-06T17:34:37.407+00:00 | 36.0 | 0 | no |
| exp_pool15 | probe | 2026-12-06T17:35:27.424+00:00 | 85.6 | 0 | no |

## Procesamiento completo por etapa (POST /api/process + descarga del resultado)

Mediana y p95 calculados solo con procesamientos **exitosos y verificados**. ok/s = exitosos / ventana medida.

| Corrida | Etapa | VU | Solicitudes | OK | Rechazos (503) | Errores | Mismatch | Ventana (s) | OK/s | Mediana (ms) | p95 (ms) | Máx (ms) |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| run1 | load_L1_2vu | 2 | 38 | 38 | 0 (0.0%) | 0 (0.0%) | 0 | 61.6 | 0.617 | 2 870 | 3 163 | 3 320 |
| run1 | load_L2_4vu | 4 | 78 | 78 | 0 (0.0%) | 0 (0.0%) | 0 | 61.3 | 1.272 | 2 574 | 3 550 | 3 739 |
| run1 | load_L3_8vu | 8 | 157 | 157 | 0 (0.0%) | 0 (0.0%) | 0 | 62.4 | 2.517 | 2 668 | 3 361 | 4 482 |
| run1 | stress_016vu | 16 | 160 | 160 | 0 (0.0%) | 0 (0.0%) | 0 | 32.2 | 4.961 | 2 564 | 3 156 | 3 584 |
| run1 | stress_024vu | 24 | 235 | 235 | 0 (0.0%) | 0 (0.0%) | 0 | 32.2 | 7.305 | 2 576 | 3 270 | 4 203 |
| run1 | stress_032vu | 32 | 310 | 310 | 0 (0.0%) | 0 (0.0%) | 0 | 32.2 | 9.632 | 2 534 | 3 388 | 4 864 |
| run1 | stress_040vu | 40 | 407 | 407 | 0 (0.0%) | 0 (0.0%) | 0 | 32.6 | 12.489 | 2 326 | 2 995 | 4 305 |
| run1 | stress_048vu | 48 | 448 | 448 | 0 (0.0%) | 0 (0.0%) | 0 | 33.3 | 13.446 | 2 649 | 3 416 | 4 715 |
| run1 | recovery_2vu | 2 | 39 | 39 | 0 (0.0%) | 0 (0.0%) | 0 | 62.3 | 0.626 | 2 780 | 3 290 | 3 398 |
| run2 | load_L1_2vu | 2 | 40 | 40 | 0 (0.0%) | 0 (0.0%) | 0 | 62.7 | 0.638 | 2 461 | 3 334 | 3 640 |
| run2 | load_L2_4vu | 4 | 78 | 78 | 0 (0.0%) | 0 (0.0%) | 0 | 61.4 | 1.271 | 2 454 | 3 794 | 7 548 |
| run2 | load_L3_8vu | 8 | 168 | 168 | 0 (0.0%) | 0 (0.0%) | 0 | 62.3 | 2.698 | 2 368 | 3 073 | 3 778 |
| run3 | stress_032vu | 32 | 319 | 319 | 0 (0.0%) | 0 (0.0%) | 0 | 32.7 | 9.742 | 2 515 | 3 315 | 4 286 |
| run3 | stress_048vu | 48 | 457 | 457 | 0 (0.0%) | 0 (0.0%) | 0 | 32.6 | 14.015 | 2 639 | 3 225 | 4 218 |
| run3 | stress_064vu | 64 | 490 | 490 | 0 (0.0%) | 0 (0.0%) | 0 | 35.0 | 13.996 | 3 432 | 4 174 | 5 595 |
| run3 | stress_080vu | 80 | 485 | 485 | 0 (0.0%) | 0 (0.0%) | 0 | 35.1 | 13.802 | 4 346 | 5 174 | 6 230 |
| run3 | stress_096vu | 96 | 494 | 494 | 0 (0.0%) | 0 (0.0%) | 0 | 36.2 | 13.63 | 5 384 | 6 106 | 7 229 |
| run3 | stress_112vu | 112 | 497 | 497 | 0 (0.0%) | 0 (0.0%) | 0 | 37.0 | 13.428 | 6 376 | 7 094 | 8 513 |
| run3 | stress_128vu | 128 | 491 | 491 | 0 (0.0%) | 0 (0.0%) | 0 | 38.8 | 12.67 | 7 421 | 8 096 | 9 559 |
| run3 | stress_144vu | 144 | 494 | 494 | 0 (0.0%) | 0 (0.0%) | 0 | 39.0 | 12.679 | 8 438 | 9 309 | 10 638 |
| run3 | stress_160vu | 160 | 491 | 491 | 0 (0.0%) | 0 (0.0%) | 0 | 36.2 | 13.559 | 9 227 | 10 151 | 11 070 |
| run3 | recovery_2vu | 2 | 38 | 38 | 0 (0.0%) | 0 (0.0%) | 0 | 62.1 | 0.612 | 2 706 | 3 593 | 4 218 |
| exp_pool10 | probe | 96 | 950 | 942 | 8 (0.84%) | 0 (0.0%) | 0 | 63.9 | 14.731 | 5 646 | 7 917 | 9 741 |
| exp_pool15 | probe | 96 | 1301 | 1286 | 14 (1.08%) | 1 (0.08%) | 0 | 62.9 | 20.442 | 3 867 | 6 358 | 8 233 |

## Métricas HTTP (separadas del procesamiento completo)

Cada procesamiento completo = 1 `POST /api/process` + 1 `GET` de la URL firmada. Las peticiones HTTP no son imágenes procesadas.

| Corrida | Etapa | Petición | Cantidad | 2xx | 503 | Otros | Mediana (ms) | p95 (ms) |
|---|---|---|---|---|---|---|---|---|
| exp_pool10 | probe | GET resultado (Storage) | 942 | 942 | 0 | 0 | 847 | 1 311 |
| exp_pool10 | probe | POST /api/process | 950 | 942 | 8 | 0 | 4 764 | 7 074 |
| exp_pool15 | probe | GET resultado (Storage) | 1286 | 1286 | 0 | 0 | 780 | 1 316 |
| exp_pool15 | probe | POST /api/process | 1301 | 1286 | 14 | 1 | 3 006 | 5 222 |
| run1 | load_L1_2vu | GET resultado (Storage) | 38 | 38 | 0 | 0 | 1 136 | 1 305 |
| run1 | load_L1_2vu | POST /api/process | 38 | 38 | 0 | 0 | 1 716 | 2 073 |
| run1 | load_L2_4vu | GET resultado (Storage) | 78 | 78 | 0 | 0 | 909 | 1 282 |
| run1 | load_L2_4vu | POST /api/process | 78 | 78 | 0 | 0 | 1 628 | 2 266 |
| run1 | load_L3_8vu | GET resultado (Storage) | 157 | 157 | 0 | 0 | 1 061 | 1 391 |
| run1 | load_L3_8vu | POST /api/process | 157 | 157 | 0 | 0 | 1 559 | 2 362 |
| run1 | recovery_2vu | GET resultado (Storage) | 39 | 39 | 0 | 0 | 936 | 1 324 |
| run1 | recovery_2vu | POST /api/process | 39 | 39 | 0 | 0 | 1 785 | 2 053 |
| run1 | stress_016vu | GET resultado (Storage) | 379 | 379 | 0 | 0 | 979 | 1 313 |
| run1 | stress_024vu | GET resultado (Storage) | 528 | 528 | 0 | 0 | 932 | 1 313 |
| run1 | stress_032vu | GET resultado (Storage) | 704 | 704 | 0 | 0 | 827 | 1 309 |
| run1 | stress_040vu | GET resultado (Storage) | 844 | 844 | 0 | 0 | 759 | 1 322 |
| run1 | stress_048vu | GET resultado (Storage) | 477 | 477 | 0 | 0 | 787 | 1 327 |
| run1 | stress_016vu | POST /api/process | 384 | 384 | 0 | 0 | 1 540 | 2 042 |
| run1 | stress_024vu | POST /api/process | 530 | 530 | 0 | 0 | 1 573 | 2 158 |
| run1 | stress_032vu | POST /api/process | 711 | 711 | 0 | 0 | 1 570 | 2 082 |
| run1 | stress_040vu | POST /api/process | 846 | 846 | 0 | 0 | 1 676 | 2 150 |
| run1 | stress_048vu | POST /api/process | 465 | 465 | 0 | 0 | 1 809 | 2 306 |
| run2 | load_L1_2vu | GET resultado (Storage) | 40 | 40 | 0 | 0 | 840 | 1 504 |
| run2 | load_L1_2vu | POST /api/process | 40 | 40 | 0 | 0 | 1 672 | 2 030 |
| run2 | load_L2_4vu | GET resultado (Storage) | 78 | 78 | 0 | 0 | 731 | 1 824 |
| run2 | load_L2_4vu | POST /api/process | 78 | 78 | 0 | 0 | 1 562 | 2 081 |
| run2 | load_L3_8vu | GET resultado (Storage) | 168 | 168 | 0 | 0 | 743 | 1 313 |
| run2 | load_L3_8vu | POST /api/process | 168 | 168 | 0 | 0 | 1 534 | 2 136 |
| run3 | recovery_2vu | GET resultado (Storage) | 38 | 38 | 0 | 0 | 1 071 | 1 295 |
| run3 | recovery_2vu | POST /api/process | 38 | 38 | 0 | 0 | 1 673 | 2 624 |
| run3 | stress_032vu | GET resultado (Storage) | 743 | 743 | 0 | 0 | 880 | 1 377 |
| run3 | stress_048vu | GET resultado (Storage) | 915 | 915 | 0 | 0 | 808 | 1 307 |
| run3 | stress_064vu | GET resultado (Storage) | 951 | 951 | 0 | 0 | 706 | 1 300 |
| run3 | stress_080vu | GET resultado (Storage) | 953 | 953 | 0 | 0 | 651 | 1 297 |
| run3 | stress_096vu | GET resultado (Storage) | 957 | 957 | 0 | 0 | 670 | 1 302 |
| run3 | stress_112vu | GET resultado (Storage) | 954 | 954 | 0 | 0 | 741 | 1 311 |
| run3 | stress_128vu | GET resultado (Storage) | 963 | 963 | 0 | 0 | 761 | 1 309 |
| run3 | stress_144vu | GET resultado (Storage) | 964 | 964 | 0 | 0 | 739 | 1 310 |
| run3 | stress_160vu | GET resultado (Storage) | 604 | 604 | 0 | 0 | 764 | 1 311 |
| run3 | stress_032vu | POST /api/process | 753 | 753 | 0 | 0 | 1 660 | 2 157 |
| run3 | stress_048vu | POST /api/process | 924 | 924 | 0 | 0 | 2 002 | 2 924 |
| run3 | stress_064vu | POST /api/process | 958 | 958 | 0 | 0 | 2 949 | 3 921 |
| run3 | stress_080vu | POST /api/process | 948 | 948 | 0 | 0 | 3 996 | 4 873 |
| run3 | stress_096vu | POST /api/process | 955 | 955 | 0 | 0 | 4 902 | 5 785 |
| run3 | stress_112vu | POST /api/process | 960 | 960 | 0 | 0 | 5 784 | 6 750 |
| run3 | stress_128vu | POST /api/process | 961 | 961 | 0 | 0 | 6 749 | 7 812 |
| run3 | stress_144vu | POST /api/process | 956 | 956 | 0 | 0 | 7 796 | 8 842 |
| run3 | stress_160vu | POST /api/process | 591 | 591 | 0 | 0 | 8 413 | 8 977 |

## Tiempo GPU frente al tiempo completo (medianas de exitosos)

| Corrida | Etapa | Kernels GPU (ms) | p95 kernels | Espera cola GPU (ms) | p95 cola | Máx cola | Servicio GPU total (ms) | Flujo completo (ms) | % kernels / flujo |
|---|---|---|---|---|---|---|---|---|---|
| run1 | load_L1_2vu | 1.21 | 9.68 | 0.3 | 0.4 | 1.8 | 32.5 | 2 870 | 0.042 |
| run1 | load_L2_4vu | 1.30 | 9.41 | 0.3 | 1.1 | 9.1 | 34.3 | 2 574 | 0.051 |
| run1 | load_L3_8vu | 1.27 | 8.25 | 0.3 | 0.6 | 14.5 | 32.7 | 2 668 | 0.048 |
| run1 | stress_016vu | 1.23 | 10.41 | 0.3 | 1.6 | 13.6 | 34.7 | 2 564 | 0.048 |
| run1 | stress_024vu | 1.10 | 8.96 | 0.3 | 10.8 | 16.7 | 36.6 | 2 576 | 0.043 |
| run1 | stress_032vu | 1.03 | 8.96 | 0.3 | 14.1 | 39.9 | 37.0 | 2 534 | 0.041 |
| run1 | stress_040vu | 0.89 | 6.08 | 0.3 | 13.2 | 45.0 | 36.9 | 2 326 | 0.038 |
| run1 | stress_048vu | 0.82 | 5.44 | 0.3 | 18.6 | 52.8 | 40.1 | 2 649 | 0.031 |
| run1 | recovery_2vu | 1.27 | 11.38 | 0.2 | 0.4 | 0.5 | 32.7 | 2 780 | 0.046 |
| run2 | load_L1_2vu | 1.27 | 9.05 | 0.2 | 0.4 | 0.7 | 33.0 | 2 461 | 0.052 |
| run2 | load_L2_4vu | 2.50 | 16.56 | 0.2 | 0.4 | 0.6 | 32.9 | 2 454 | 0.102 |
| run2 | load_L3_8vu | 1.27 | 10.05 | 0.2 | 0.4 | 39.8 | 32.6 | 2 368 | 0.054 |
| run3 | stress_032vu | 0.92 | 7.71 | 0.3 | 22.9 | 73.5 | 35.8 | 2 515 | 0.036 |
| run3 | stress_048vu | 0.81 | 5.28 | 0.4 | 22.7 | 55.4 | 40.5 | 2 639 | 0.031 |
| run3 | stress_064vu | 0.79 | 5.88 | 0.3 | 18.0 | 39.2 | 40.9 | 3 432 | 0.023 |
| run3 | stress_080vu | 0.92 | 7.01 | 0.4 | 16.1 | 44.5 | 40.4 | 4 346 | 0.021 |
| run3 | stress_096vu | 0.78 | 6.16 | 0.3 | 13.7 | 42.2 | 38.1 | 5 384 | 0.014 |
| run3 | stress_112vu | 0.80 | 5.53 | 0.3 | 12.5 | 35.4 | 37.9 | 6 376 | 0.013 |
| run3 | stress_128vu | 0.82 | 5.35 | 0.4 | 15.8 | 46.0 | 39.3 | 7 421 | 0.011 |
| run3 | stress_144vu | 0.84 | 5.52 | 0.3 | 14.5 | 29.7 | 39.3 | 8 438 | 0.010 |
| run3 | stress_160vu | 0.83 | 5.81 | 0.4 | 20.8 | 47.6 | 41.7 | 9 227 | 0.009 |
| run3 | recovery_2vu | 1.30 | 8.84 | 0.2 | 0.4 | 0.9 | 33.4 | 2 706 | 0.048 |
| exp_pool10 | probe | 0.80 | 7.37 | 0.4 | 267.0 | 446.1 | 41.8 | 5 646 | 0.014 |
| exp_pool15 | probe | 0.81 | 5.02 | 0.5 | 174.5 | 476.3 | 51.9 | 3 867 | 0.021 |

## Recursos por etapa

| Corrida | Etapa | GPU util. media/máx (%) | Mem. GPU máx (MiB) | CPU backend media/máx (%) | CPU servicio GPU media/máx (%) | CPU generador media/máx (%) |
|---|---|---|---|---|---|---|
| run1 | load_L1_2vu | 34.3 / 56 | 614 | 7.5 / 19.6 | 2.5 / 6.2 | 16.5 / 31.8 |
| run1 | load_L2_4vu | 33.7 / 69 | 619 | 11.1 / 28.0 | 4.4 / 9.5 | 16.9 / 33.0 |
| run1 | load_L3_8vu | 33.1 / 57 | 618 | 18.8 / 41.2 | 7.2 / 17.6 | 19.4 / 31.2 |
| run1 | stress_016vu | 35.5 / 63 | 619 | 22.5 / 46.6 | 22.8 / 36.7 | 34.0 / 44.0 |
| run1 | stress_024vu | 35.0 / 49 | 619 | 38.9 / 54.5 | 28.5 / 45.5 | 36.9 / 58.7 |
| run1 | stress_032vu | 34.9 / 51 | 619 | 41.1 / 60.5 | 38.0 / 56.4 | 36.3 / 50.7 |
| run1 | stress_040vu | 35.6 / 49 | 645 | 49.1 / 111.8 | 40.4 / 52.3 | 37.9 / 57.2 |
| run1 | stress_048vu | 35.0 / 45 | 619 | 36.5 / 46.5 | 54.9 / 65.3 | 42.3 / 55.3 |
| run1 | recovery_2vu | 32.7 / 55 | 595 | 1.9 / 7.0 | 2.4 / 6.4 | 17.4 / 34.5 |
| run2 | load_L1_2vu | 34.7 / 61 | 619 | 2.0 / 6.1 | 2.4 / 12.1 | 14.7 / 28.6 |
| run2 | load_L2_4vu | 34.6 / 75 | 619 | 8.2 / 40.8 | 3.6 / 10.6 | 15.3 / 25.8 |
| run2 | load_L3_8vu | 33.2 / 64 | 618 | 6.4 / 10.8 | 8.9 / 15.7 | 18.5 / 34.6 |
| run3 | stress_032vu | 34.2 / 49 | 619 | 17.8 / 25.2 | 38.3 / 56.6 | 36.5 / 52.8 |
| run3 | stress_048vu | 34.4 / 50 | 619 | 35.4 / 52.9 | 51.4 / 63.2 | 47.8 / 63.9 |
| run3 | stress_064vu | 33.6 / 50 | 626 | 40.3 / 59.6 | 54.0 / 63.2 | 48.0 / 69.1 |
| run3 | stress_080vu | 31.6 / 50 | 619 | 33.3 / 59.6 | 55.1 / 71.7 | 48.1 / 65.3 |
| run3 | stress_096vu | 31.5 / 50 | 619 | 34.7 / 57.0 | 47.9 / 81.4 | 44.7 / 58.3 |
| run3 | stress_112vu | 33.8 / 46 | 619 | 39.8 / 77.6 | 53.6 / 68.9 | 45.0 / 65.0 |
| run3 | stress_128vu | 35.5 / 50 | 618 | 43.9 / 77.6 | 58.8 / 78.1 | 47.6 / 65.0 |
| run3 | stress_144vu | 33.0 / 47 | 619 | 35.1 / 42.9 | 59.3 / 78.1 | 45.8 / 62.0 |
| run3 | stress_160vu | 31.8 / 49 | 619 | 30.4 / 33.3 | 59.7 / 71.1 | 51.3 / 62.8 |
| run3 | recovery_2vu | 34.1 / 68 | 603 | 3.1 / 24.3 | 2.4 / 6.7 | 19.1 / 35.6 |
| exp_pool10 | probe | 32.6 / 84 | 641 | 105.9 / 226.0 | 48.3 / 70.0 | 51.9 / 76.3 |
| exp_pool15 | probe | 31.1 / 54 | 663 | 148.7 / 324.2 | 66.6 / 98.3 | 61.3 / 80.2 |

## Correlación con el log del servicio GPU (por request_id)

- Procesamientos exitosos con `request_id`: **8741**
- Encontrados en el log del servicio GPU (`gpu_done` + `request_finished`): **8741**
- `gpu_time_ms` de la API (= almacenado en `processing_requests`) igual al del log: **8741**
- `user_id` del log = cuenta que envió la solicitud: **8741**
- Rechazos 503 de la API registrados como `REJECTED` en el log: **22** de 22

Detalle por solicitud en `gpu_correlation.csv`.

## Verificación de correspondencia

- Iteraciones totales: **8665**; mismatches (resultado ajeno o distinto de la referencia validada): **0**.

## Gráficas

![01_latencia_y_throughput_vs_usuarios](charts/01_latencia_y_throughput_vs_usuarios.png)
![02_experimento_pool_r2dbc](charts/02_experimento_pool_r2dbc.png)
![03_linea_tiempo_exp_pool10](charts/03_linea_tiempo_exp_pool10.png)
![03_linea_tiempo_exp_pool15](charts/03_linea_tiempo_exp_pool15.png)
![03_linea_tiempo_run1](charts/03_linea_tiempo_run1.png)
![03_linea_tiempo_run2](charts/03_linea_tiempo_run2.png)
![03_linea_tiempo_run3](charts/03_linea_tiempo_run3.png)
![04_descomposicion_tiempo_run1](charts/04_descomposicion_tiempo_run1.png)
![04_descomposicion_tiempo_run3](charts/04_descomposicion_tiempo_run3.png)
![05_recursos_run3](charts/05_recursos_run3.png)
