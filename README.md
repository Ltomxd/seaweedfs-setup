# 🗄️ SeaweedFS Production Setup

> Guía completa y script de automatización para desplegar [SeaweedFS](https://github.com/seaweedfs/seaweedfs) como object storage compatible con S3 en un VPS Ubuntu, como alternativa gratuita a Contabo, AWS S3 o MinIO.

---

## ¿Qué es SeaweedFS?

SeaweedFS es un sistema de almacenamiento distribuido de objetos, compatible con la API de S3. Es ideal para reemplazar servicios de pago como Contabo Object Storage cuando ya tienes un VPS con espacio disponible.

---

## ✅ ¿Qué incluye este repo?

```
📁 seaweedfs-production-setup/
├── README.md                          ← estás aquí
├── scripts/
│   └── setup-seaweedfs.sh             ← script de instalación automática
└── docs/
    ├── 01-local-setup.md              ← cómo probarlo en local con Docker
    └── 02-produccion-y-migracion.md   ← despliegue en VPS + migración desde Contabo
```

---

## 🚀 Instalación rápida en VPS

```bash
# Descargar el script
curl -O https://raw.githubusercontent.com/Ltomxd/seaweedfs-production-setup/main/scripts/setup-seaweedfs.sh

# Dar permisos y ejecutar
chmod +x setup-seaweedfs.sh
sudo bash setup-seaweedfs.sh
```

El script te pedirá interactivamente:
- Directorio de instalación
- Dominio del storage (ej: `storage.tudominio.com`)
- Nombre del bucket
- Email para SSL

Y automáticamente:
- Instala Docker Compose, Nginx y Certbot
- Genera credenciales seguras
- Levanta SeaweedFS con Docker
- Crea el bucket
- Configura Nginx
- Genera SSL con Let's Encrypt
- Activa UFW
- Ejecuta prueba de seguridad

---

## 🏗️ Arquitectura

```
Internet
    ↓
storage.tudominio.com  (DNS only en Cloudflare)
    ↓
Nginx (443 HTTPS)
    ↓
127.0.0.1:8333  (SeaweedFS S3 API — solo localhost)

Puertos internos — jamás accesibles desde fuera:
  127.0.0.1:8333  → S3 API
  127.0.0.1:9333  → Master UI
  127.0.0.1:8888  → Filer UI
  127.0.0.1:18080 → Volume server
```

---

## 🔒 Capas de seguridad

| Capa | Mecanismo | Protege contra |
|---|---|---|
| Docker | `127.0.0.1:` en ports | Acceso directo a puertos internos |
| Nginx | Proxy inverso con SSL | Tráfico sin cifrar |
| Presigned URLs | Expiran en 900 segundos | Acceso no autorizado a archivos |
| UFW | Solo 22, 80, 443 abiertos | Cualquier otro puerto |
| S3 credentials | Solo en el servidor | Acceso no autenticado |

---

## ⚙️ Variables de entorno para tu app

Una vez instalado, actualiza el `.env` de tu app:

```env
S3_ENDPOINT=https://storage.tudominio.com
S3_ACCESS_KEY=tu_access_key_generada
S3_SECRET_KEY=tu_secret_key_generada
S3_BUCKET=tu-bucket
S3_REGION=us-east-1
```

> ⚠️ Usar `us-east-1` en `S3_REGION`, no `default`.

---

## 📋 Requisitos previos

- VPS con Ubuntu 24
- Docker instalado
- Dominio con DNS administrado (Cloudflare recomendado)
- Registro DNS tipo `A` apuntando al VPS en modo **DNS only** (no proxied)

> ⚠️ Si usas Cloudflare, el registro debe estar en **DNS only (nube gris)** — el modo Proxied rompe las presigned URLs de S3.

---

## 🗂️ Documentación completa

- [Setup local para desarrollo](docs/01-local-setup.md)
- [Despliegue en producción y migración desde Contabo](docs/02-produccion-y-migracion.md)

---

## 🛠️ Comandos útiles post-instalación

```bash
# Ver estado
docker compose -f /opt/seaweedfs/docker-compose.yml ps

# Ver logs
docker compose -f /opt/seaweedfs/docker-compose.yml logs -f

# Reiniciar
docker compose -f /opt/seaweedfs/docker-compose.yml restart

# Ver espacio disponible
df -h

# Crear bucket adicional
docker exec seaweedfs weed shell -master=localhost:9333 <<< "s3.bucket.create -name=nuevo-bucket"
```

---

## 📦 Migración desde Contabo (o cualquier S3)

```bash
# Instalar rclone
apt-get install rclone -y

# Configurar remotos
rclone config

# Migrar archivos
rclone copy contabo:tu-bucket seaweedfs:tu-bucket --progress
```

Ver guía completa en [docs/02-produccion-y-migracion.md](docs/02-produccion-y-migracion.md)

---

## 📄 Licencia

MIT — libre para usar, modificar y distribuir.
