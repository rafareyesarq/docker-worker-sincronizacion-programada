# worker-sincronizacion-programada

> Un pipeline completo dentro del Dockerfile: instalar, probar, depurar dependencias y ejecutar, en 4 etapas.

## El problema de negocio

Una empresa necesita sincronizar cada pocos segundos su base de datos con la de un sistema externo (inventario, pagos, CRM). El proceso corre en segundo plano, sin interfaz. Un error en esa sincronización no se ve de inmediato: aparece días después como datos inconsistentes, pedidos duplicados o reportes que no cuadran.

**Lo que está en juego:** integridad de los datos del negocio, conciliaciones manuales costosas y confianza de los usuarios en la información.

**La decisión de arquitectura:** **tratar los procesos en segundo plano como componentes de primera clase**: probados antes de existir como imagen, sin dependencias de desarrollo, con apagado ordenado para no dejar sincronizaciones a medias, y con la pregunta clave resuelta: *¿qué pasa si hay más de una réplica?*

## ¿Qué hace?

Un proceso en Node.js que ejecuta una tarea programada (`syncDB`) cada 5 segundos con [node-cron](https://www.npmjs.com/package/node-cron). Simula un *worker* de sincronización: un proceso en segundo plano, sin interfaz web.

Lo interesante es el Dockerfile: **la imagen no se construye si los tests fallan**, y la imagen final no incluye Jest ni ninguna otra dependencia de desarrollo.

```
worker-sincronizacion-programada/
├── .dockerignore
├── Dockerfile
├── app.js                  # Programa la tarea
├── package.json
├── package-lock.json
├── task/
│   └── sync-db.js          # Lógica de la tarea
└── tests/
    └── task/
        └── sync-db.test.js # Prueba con Jest
```

## Cómo ejecutarlo

```bash
docker build -t cron-ticker .
docker run --rm cron-ticker
```

Verás `Tick cada 5 segundos 1`, `2`, `3`… Detenlo con `Ctrl+C`.

## Las 4 etapas

```
┌──────────┐    ┌───────────┐
│  deps    │───▶│  builder  │  npm run test  ← si falla, el build se detiene
│ npm ci   │    └───────────┘
└──────────┘
┌───────────┐   ┌──────────┐
│ prod-deps │──▶│  runner  │  imagen final: solo node_modules de producción + código
│ npm ci    │   │ USER node│
│ --omit=dev│   └──────────┘
└───────────┘
```

| Etapa | Qué hace | ¿Llega a la imagen final? |
|---|---|---|
| `deps` | Instala **todas** las dependencias (incluye Jest) con `npm ci` | No |
| `builder` | Copia el código y ejecuta los tests | No (es una **puerta de calidad**) |
| `prod-deps` | Instala solo dependencias de producción (`--omit=dev`) | Solo su `node_modules` |
| `runner` | Copia `node_modules` de producción, `app.js`, `task/` y `package.json` (desde `builder`); corre como usuario `node` | **Sí** |

### Detalles importantes

- **`npm ci` + `package-lock.json`** instala exactamente las versiones del lock. El build es reproducible: lo que pasó los tests es lo que se despliega.
- **`NODE_ENV=production`** hace que las librerías activen su modo de producción.
- **`USER node`** evita ejecutar como root. La imagen oficial de Node ya trae ese usuario.
- **Apagado ordenado (`SIGTERM`)**: dentro del contenedor, Node es el proceso 1 (PID 1) y, sin un manejador, **ignora `docker stop` y `Ctrl+C`**. Docker espera 10 segundos y lo mata a la fuerza (`SIGKILL`), sin dejarle terminar lo que estaba haciendo. `app.js` escucha `SIGTERM`/`SIGINT`, detiene la tarea y sale limpiamente.
- **`.dockerignore` excluye `node_modules`**. Las dependencias se instalan dentro del contenedor y no se copian desde tu máquina, donde podrían estar compiladas para otro sistema operativo.

> **Ojo con BuildKit:** BuildKit, el motor de build actual de Docker, **omite las etapas de las que la imagen final no depende**. Si `runner` no usara nada de `builder`, los tests nunca se ejecutarían. Por eso `runner` incluye `COPY --from=builder /app/package.json ./`: esa dependencia explícita obliga a pasar por la puerta de calidad.

## La mirada del arquitecto

**1. Shift-left de la calidad.** Los tests corren *dentro* del proceso de construcción del artefacto. Ninguna imagen sin probar puede existir, sin importar qué servidor de CI se use.

**2. Separar dependencias por propósito.** Desarrollo y producción tienen necesidades distintas. Jest en producción solo añade peso y vulnerabilidades potenciales.

**3. Workers como componentes de primera clase.** No todo es una API. Los procesos programados (sincronizaciones, limpiezas, reportes) también se empaquetan, versionan y despliegan igual que un servicio web.

### Trade-offs a considerar

| Decisión | Ganas | Pierdes |
|---|---|---|
| Tests dentro del Dockerfile | Garantía de calidad portable | Builds más lentos; los reportes de tests quedan dentro de la capa |
| Tests en un paso aparte del CI | Reportes visibles, paralelización | La garantía depende de la configuración del pipeline |
| Cron dentro del contenedor | Simple y autocontenido | Si escalas a 3 réplicas, la tarea se ejecuta **3 veces** |
| Cron del orquestador (Kubernetes `CronJob`, EventBridge…) | Una sola ejecución, reintentos, historial | Más infraestructura que operar |
| Manejar `SIGTERM` en la app | Apagado limpio en despliegues y escalado | Código extra (alternativa: `docker run --init` o `tini`) |

## Para practicar

1. Rompe el test (cambia `toBe(2)` por `toBe(3)`) y reconstruye. Comprueba que la imagen no se genera.
2. Compara tamaños: `docker build --target deps -t ct-deps .` frente a la imagen final.
3. Comenta los `process.on(...)` de `app.js`, reconstruye y mide cuánto tarda `docker stop`. ¿Qué le pasaría a una sincronización a medias durante un despliegue?
4. Ejecuta `docker run --rm cron-ticker whoami` para confirmar que el proceso no corre como root.
5. Levanta dos contenedores a la vez. ¿Cuántas veces se ejecuta `syncDB`? ¿Qué pasaría si fuera una sincronización real con una base de datos?
6. Pregunta de arquitectura: diseña cómo garantizarías que la tarea se ejecute **exactamente una vez**, aunque haya varias réplicas. (Pistas: locks distribuidos, líder elegido, `CronJob` del orquestador, idempotencia.)
