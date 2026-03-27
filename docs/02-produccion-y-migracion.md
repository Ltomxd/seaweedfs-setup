# 🚀 SeaweedFS — Producción y Migración desde Contabo

> Setup completo de SeaweedFS en VPS con Docker, Nginx, SSL y migración desde Contabo Object Storage.

---

## 🗺️ Arquitectura final

```
Internet
    ↓
storage.tudominio.com (DNS only en Cloudflare)
    ↓
Nginx (puerto 443 HTTPS) — proxy inverso con SSL
    ↓
127.0.0.1:8333 (SeaweedFS S3 API — solo localhost)

Puertos internos (jamás accesibles desde fuera):
  127.0.0.1:8333 → S3 API
  127.0.0.1:9333 → Master UI
  127.0.0.1:8888 → Filer UI
  127.0.0.1:18080 → Volume server
```

---

## ✅ Requisitos previos

- VPS con Ubuntu 24
- Docker instalado
- Nginx instalado
- Certbot instalado
- Dominio con DNS en Cloudflare

---

## PASO 1 — Instalar Docker Compose Plugin

```bash
# Agregar repositorio oficial de Docker
curl -fsSL https://download.docker.com/linux/ubuntu/gpg | gpg --dearmor -o /usr/share/keyrings/docker-archive-keyring.gpg

echo "deb [arch=amd64 signed-by=/usr/share/keyrings/docker-archive-keyring.gpg] https://download.docker.com/linux/ubuntu $(lsb_release -cs) stable" | tee /etc/apt/sources.list.d/docker.list > /dev/null

apt-get update
apt-get install docker-compose-plugin -y

# Verificar
docker compose version
```

---

## PASO 2 — Estructura de carpetas

```bash
mkdir -p /var/www/tu-proyecto/seaweedfs/{data,config}
mkdir -p /var/www/tu-proyecto/seaweedfs/data/{master,volume,filer}
cd /var/www/tu-proyecto/seaweedfs
```

```
seaweedfs/
├── docker-compose.yml
├── config/
│   └── s3.json
└── data/
    ├── master/
    ├── volume/
    └── filer/
```

---

## PASO 3 — Generar credenciales seguras

```bash
echo "ACCESS_KEY: $(openssl rand -hex 32)"
echo "SECRET_KEY: $(openssl rand -base64 48 | tr -d '\n/+=' )$(openssl rand -hex 8)"
```

> ⚠️ Guardar estas claves en un lugar seguro inmediatamente.

---

## PASO 4 — Crear config/s3.json

```bash
nano /var/www/tu-proyecto/seaweedfs/config/s3.json
```

```json
{
  "identities": [
    {
      "name": "admin",
      "credentials": [
        {
          "accessKey": "TU_ACCESS_KEY",
          "secretKey": "TU_SECRET_KEY"
        }
      ],
      "actions": [
        "Admin",
        "Read",
        "Write",
        "List",
        "Tagging"
      ]
    }
  ]
}
```

---

## PASO 5 — Crear docker-compose.yml

```bash
cat > /var/www/tu-proyecto/seaweedfs/docker-compose.yml << 'EOF'
services:
  seaweedfs:
    image: chrislusf/seaweedfs:latest
    container_name: seaweedfs
    restart: unless-stopped
    ports:
      - "127.0.0.1:8333:8333"
      - "127.0.0.1:9333:9333"
      - "127.0.0.1:8888:8888"
      - "127.0.0.1:18080:8080"
    volumes:
      - ./data:/data
      - ./config/s3.json:/etc/seaweedfs/s3.json:ro
    command: >
      server
      -s3
      -s3.config=/etc/seaweedfs/s3.json
      -s3.port=8333
      -filer
      -dir=/data
      -master.volumeSizeLimitMB=1000
      -volume.max=10
EOF
```

> ⚠️ El `127.0.0.1:` antes de cada puerto es crítico — hace que los puertos sean inaccesibles desde internet.

---

## PASO 6 — Levantar el contenedor

```bash
cd /var/www/tu-proyecto/seaweedfs
docker compose up -d

# Verificar que está corriendo
docker compose ps

# Ver logs
docker compose logs -f seaweedfs
# Salir: Ctrl+C
```

---

## PASO 7 — Crear el bucket

```bash
docker exec -it seaweedfs weed shell -master=localhost:9333
```

Dentro del shell:
```
s3.bucket.create -name=my-app-storage
exit
```

---

## PASO 8 — Configurar DNS en Cloudflare

En **dash.cloudflare.com → DNS → Records → Add record**:

| Campo | Valor |
|---|---|
| Type | `A` |
| Name | `storage` |
| IPv4 | IP del VPS |
| Proxy status | **DNS only** 🌥️ (NO proxied) |

> ⚠️ Debe ser DNS only, no Proxied. Cloudflare Proxy rompe las presigned URLs de S3.

---

## PASO 9 — Configurar Nginx

```bash
nano /etc/nginx/sites-available/storage.tudominio.com
```

```nginx
server {
    listen 80;
    server_name storage.tudominio.com;

    # Solo permite GET, POST y HEAD — bloquea DELETE y PUT desde fuera
    if ($request_method !~ ^(GET|POST|HEAD)$) {
        return 405;
    }

    ignore_invalid_headers off;
    client_max_body_size 0;
    proxy_buffering off;
    proxy_request_buffering off;
    chunked_transfer_encoding off;

    location / {
        proxy_pass http://127.0.0.1:8333;
        proxy_http_version 1.1;
        proxy_set_header Connection "";
        proxy_set_header Host              $host;
        proxy_set_header X-Real-IP         $remote_addr;
        proxy_set_header X-Forwarded-For   $remote_addr;
        proxy_set_header X-Forwarded-Host  $host;
        proxy_set_header X-Forwarded-Port  $server_port;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_connect_timeout 300;
        proxy_read_timeout    300;
        proxy_send_timeout    300;
    }
}
```

```bash
# Activar sitio
ln -s /etc/nginx/sites-available/storage.tudominio.com \
      /etc/nginx/sites-enabled/

# Verificar configuración
nginx -t

# Recargar
systemctl reload nginx
```

---

## PASO 10 — SSL con Certbot

```bash
# Instalar si no está
apt-get install certbot python3-certbot-nginx -y

# Generar certificado
certbot --nginx -d storage.tudominio.com

# Verificar
nginx -t
systemctl reload nginx
```

---

## PASO 11 — Firewall UFW

```bash
# PRIMERO permitir SSH para no perder acceso
ufw allow 22
ufw allow 80
ufw allow 443

# Verificar antes de activar
ufw show added

# Activar
ufw enable

# Verificar estado
ufw status
```

> ⚠️ Los puertos de SeaweedFS NO necesitan bloquearse explícitamente porque están atados a `127.0.0.1` en Docker.

---

## PASO 12 — Actualizar .env de la app

```bash
nano /var/www/tu-proyecto/api/.env
```

```env
S3_ENDPOINT=https://storage.tudominio.com
S3_ACCESS_KEY=TU_ACCESS_KEY
S3_SECRET_KEY=TU_SECRET_KEY
S3_BUCKET=my-app-storage
S3_REGION=us-east-1
```

> ⚠️ `S3_REGION` debe ser `us-east-1`, no `default`.

Reiniciar la app:
```bash
pm2 restart clinical-api
pm2 logs clinical-api --lines 20
```

---

## PASO 13 — Migración desde Contabo con rclone

### Instalar rclone
```bash
apt-get install rclone -y
```

### Configurar remotos
```bash
mkdir -p ~/.config/rclone

cat > ~/.config/rclone/rclone.conf << 'EOF'
[contabo]
type = s3
provider = Other
access_key_id = ACCESS_KEY_CONTABO
secret_access_key = SECRET_KEY_CONTABO
endpoint = usc1.contabostorage.com
region = us-east-1
force_path_style = true

[seaweedfs]
type = s3
provider = Other
access_key_id = TU_ACCESS_KEY_SEAWEEDFS
secret_access_key = TU_SECRET_KEY_SEAWEEDFS
endpoint = http://localhost:8333
region = us-east-1
force_path_style = true
EOF
```

### Verificar archivos en Contabo
```bash
rclone ls contabo:my-app-storage
```

### Migrar todo
```bash
# Nota: doble my-app-storage porque Contabo tiene subcarpeta con el mismo nombre
rclone copy contabo:my-app-storage/my-app-storage seaweedfs:my-app-storage --progress
```

### Verificar migración
```bash
rclone ls seaweedfs:my-app-storage
```

---

## PASO 14 — Verificación final

```bash
# El storage debe responder AccessDenied sin presigned URL
curl https://storage.tudominio.com

# Debe bloquear DELETE desde fuera
curl -X DELETE https://storage.tudominio.com/my-app-storage/archivo.pdf
# Respuesta esperada: 405 Method Not Allowed ✅

# PUT también bloqueado
curl -X PUT https://storage.tudominio.com/test.txt -d "hola"
# Respuesta esperada: 405 Method Not Allowed ✅

# Los puertos internos no deben ser accesibles
curl http://IP_DEL_VPS:8333  # debe fallar
curl http://IP_DEL_VPS:9333  # debe fallar
```

---

## 🔒 Capas de seguridad implementadas

| Capa | Mecanismo | Protege contra |
|---|---|---|
| Docker | `127.0.0.1:` en ports | Acceso directo a puertos internos |
| Nginx | Solo permite GET, POST y HEAD | DELETE y PUT bloqueados desde fuera |
| Presigned URLs | Expiran en 900 segundos | Acceso no autorizado a archivos |
| UFW | Solo 22, 80, 443 abiertos | Cualquier otro puerto |
| S3 credentials | En `s3.json` solo en servidor | Acceso no autenticado |

---

## 🛠️ Comandos útiles de mantenimiento

```bash
# Ver estado del contenedor
docker compose -f /var/www/tu-proyecto/seaweedfs/docker-compose.yml ps

# Ver logs en tiempo real
docker compose -f /var/www/tu-proyecto/seaweedfs/docker-compose.yml logs -f

# Reiniciar SeaweedFS
docker compose -f /var/www/tu-proyecto/seaweedfs/docker-compose.yml restart

# Ver espacio usado
df -h

# Ver archivos en el bucket
docker exec seaweedfs weed shell -master=localhost:9333 <<< "s3.buckets.list"

# Reiniciar la API
pm2 restart clinical-api
pm2 logs clinical-api --lines 50
```

---

## 🔗 Relacionado

- [[SeaweedFS-Local-Setup]] ← setup en local para desarrollo
