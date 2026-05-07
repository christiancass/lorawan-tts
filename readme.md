# Despliegue Parametrizado de The Things Stack (TTS)

## Introducción

Este documento describe el funcionamiento del script `deploy.sh` utilizado para automatizar el despliegue de un servidor LoRaWAN basado en The Things Stack (TTS) utilizando Docker Compose.

El script permite:

- Parametrizar automáticamente la IP o dominio del servidor.
- Actualizar dinámicamente el archivo YAML de configuración.
- Ejecutar migraciones de base de datos.
- Crear usuarios administradores.
- Crear el cliente OAuth de la consola.
- Levantar todos los servicios Docker necesarios.
- Realizar verificaciones automáticas del estado del sistema.

El script soporta dos modos de operación:

1. `deploy`
2. `reset`

---

# Arquitectura General

El despliegue utiliza:

- Docker Compose
- PostgreSQL
- Redis
- The Things Stack
- Redes Docker externas
- Configuración YAML parametrizada

---

# Estructura Esperada del Proyecto

```text
project/
│
├── deploy.sh
├── docker-compose.yml
├── .env
├── .env.example
├── .gitignore
│
├── config/
│   └── stack/
│       └── ttn-lw-stack-docker.yml
│
├── data/
│   ├── postgres/
│   └── redis/
```

---

# Requisitos Previos

## Software requerido

- Docker
- Docker Compose
- Python 3
- curl

## Verificación manual

```bash
docker --version
docker compose version
python3 --version
curl --version
```

---

# Construcción del Archivo `.env`

El sistema utiliza un archivo `.env` para almacenar variables de entorno sensibles y parámetros de configuración del despliegue.

## ¿Por qué NO debe subirse a GitHub?

El archivo `.env` puede contener:

- secretos OAuth
- contraseñas
- configuraciones internas
- dominios privados
- parámetros de infraestructura

## Agregar `.env` al `.gitignore`

```gitignore
.env
```

## Crear el Archivo `.env`

```bash
nano .env
```

---

# Ejemplo Completo del Archivo `.env`

```env
BASE_HOST=192.168.1.100

WEB_PORT=1885

MQTT_PORT=1883
MQTT_TLS_PORT=8883

BASICSTATION_TLS_PORT=8887

CONSOLE_SECRET=console-secret-2026

ADMIN_ID=adminlocal
ADMIN_EMAIL=admin@local.test

POSTGRES_USER=root
POSTGRES_PASSWORD=root
POSTGRES_DB=ttn_lorawan
```

---

# Explicación de Variables

| Variable | Descripción |
|---|---|
| `BASE_HOST` | IP o dominio base |
| `WEB_PORT` | Puerto web |
| `MQTT_PORT` | MQTT sin TLS |
| `MQTT_TLS_PORT` | MQTT con TLS |
| `BASICSTATION_TLS_PORT` | Puerto Basic Station |
| `CONSOLE_SECRET` | Secreto OAuth |
| `ADMIN_ID` | Usuario administrador |
| `ADMIN_EMAIL` | Correo administrador |
| `POSTGRES_USER` | Usuario PostgreSQL |
| `POSTGRES_DB` | Base de datos |

---

# Modos de Operación

## Deploy

```bash
./deploy.sh
```

Conserva datos existentes.

---

## Reset

```bash
./deploy.sh reset
```

Elimina datos persistentes y reconstruye completamente el sistema.

---

# Flujo del Script

## 1. Verificación de Archivos

Valida:

```text
.env
config/stack/ttn-lw-stack-docker.yml
```

---

## 2. Verificación de Dependencias

Valida:

- Docker
- Python3
- curl

---

## 3. Carga del `.env`

```bash
source .env
```

---

## 4. Selección Dinámica del Host

El script solicita:

```text
IP o dominio a usar
```

Esto evita modificar manualmente el YAML.

---

## 5. Actualización del YAML

Actualiza automáticamente:

- OAuth
- Console
- MQTT
- Basic Station
- sender-address

---

## 6. Backup Automático

```bash
cp archivo archivo.bak.fecha
```

---

## 7. Gestión de Persistencia

### Deploy

Conserva:

```text
data/postgres
data/redis
```

### Reset

Elimina:

```bash
rm -rf data/postgres data/redis
```

---

## 8. Inicialización de Base de Datos

Levanta:

- PostgreSQL
- Redis

y espera disponibilidad mediante:

```bash
pg_isready
```

---

## 9. Migraciones

```bash
docker compose run --rm stack is-db migrate
```

---

## 10. Creación del Administrador

Solo en reset.

Solicita contraseña y ejecuta:

```bash
create-admin-user
```

---

## 11. Creación del Cliente OAuth

Crea:

```text
console
```

---

## 12. Levantamiento Final

```bash
docker compose up -d stack
```

---

# Healthcheck

Consulta:

```text
/healthz
```

---

# Comandos Útiles

## Ver contenedores

```bash
docker compose ps
```

## Logs

```bash
docker logs --tail 100 -f tts-stack
```

## Reiniciar

```bash
docker compose restart
```

## Detener

```bash
docker compose down
```

---

# Solución de Problemas

## Permission denied

```bash
sudo chown -R $USER:$USER data
```

---

## Docker no está corriendo

```bash
sudo systemctl start docker
```

---

## invalid_redirect_uri

Verificar:

```yaml
redirect-uri:
  - http://IP:1885/console/oauth/callback
```

---

# Ejemplo de Uso

## Reset completo

```bash
chmod +x deploy.sh
./deploy.sh reset
```

## Despliegue normal

```bash
./deploy.sh
```

---

# Acceso Final

## Consola Web

```text
http://IP:1885/console
```

---

# Consideraciones Finales

Este sistema permite:

- despliegues rápidos
- cambios dinámicos de red
- automatización completa
- recuperación rápida
- laboratorios LoRaWAN replicables
