# 🗄️ SeaweedFS — Setup Local con Docker

> Alternativa gratuita a Contabo Object Storage, compatible con S3 API.

---

## 📁 Estructura de carpetas

```bash
mkdir -p ~/seaweedfs-test/{data,config}
mkdir -p ~/seaweedfs-test/data/{master,volume,filer}
cd ~/seaweedfs-test
```

```
seaweedfs-test/
├── docker-compose.yml
├── config/
│   └── s3.json          ← credenciales S3
└── data/
    ├── master/           ← metadata del master
    ├── volume/           ← archivos reales
    └── filer/            ← índice de archivos
```

---

## 🔑 Generar credenciales

```bash
echo "ACCESS_KEY: $(openssl rand -hex 16)"
echo "SECRET_KEY: $(openssl rand -base64 32 | tr -d '\n')"
```

> ⚠️ Guardar estas claves en un lugar seguro, se usan en el siguiente paso.

---

## 📄 config/s3.json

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

## 🐳 docker-compose.yml

```yaml
services:
  seaweedfs:
    image: chrislusf/seaweedfs:latest
    container_name: seaweedfs
    restart: unless-stopped
    ports:
      - "8333:8333"     # S3 API
      - "9333:9333"     # Master UI
      - "8888:8888"     # Filer UI
      - "18080:8080"    # Volume server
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
```

> 💡 En local se exponen todos los puertos sin restricción.
> En producción se agrega `127.0.0.1:` antes de cada puerto.

---

## 🚀 Levantar el contenedor

```bash
cd ~/seaweedfs-test
docker compose up -d

# Verificar que está corriendo
docker compose ps

# Ver logs en tiempo real
docker compose logs -f seaweedfs
# Salir de logs: Ctrl+C
```

---

## 🪣 Crear el bucket

```bash
# Entrar al shell de SeaweedFS
docker exec -it seaweedfs weed shell -master=localhost:9333

# Dentro del shell:
s3.bucket.create -name=my-app-storage
exit

# Verificar que existe
docker exec seaweedfs weed shell -master=localhost:9333 <<< "s3.buckets.list"
```

---

## 🧪 Probar subida de archivo

```bash
# Crear archivo de prueba
echo "Hola desde SeaweedFS!" > /tmp/test.txt

# Subir al bucket
curl -X PUT http://localhost:8333/my-app-storage/test.txt \
  -H "Content-Type: text/plain" \
  --aws-sigv4 "aws:amz:us-east-1:s3" \
  --user "TU_ACCESS_KEY:TU_SECRET_KEY" \
  --upload-file /tmp/test.txt

# Leer el archivo
curl http://localhost:8333/my-app-storage/test.txt \
  --aws-sigv4 "aws:amz:us-east-1:s3" \
  --user "TU_ACCESS_KEY:TU_SECRET_KEY"
```

---

## 🌐 Interfaces disponibles en local

| Interfaz | URL | Descripción |
|---|---|---|
| S3 API | http://localhost:8333 | Endpoint S3 compatible |
| Master UI | http://localhost:9333 | Dashboard del master |
| Filer UI | http://localhost:8888 | Explorador de archivos |

---

## ⚙️ Variables de entorno para la app

```env
S3_ENDPOINT=http://localhost:8333
S3_ACCESS_KEY=TU_ACCESS_KEY
S3_SECRET_KEY=TU_SECRET_KEY
S3_BUCKET=my-app-storage
S3_REGION=us-east-1
```

> ⚠️ Usar `us-east-1` en `S3_REGION`, no `default`. SeaweedFS lo requiere aunque no lo use.

---

## 🛑 Bajar el contenedor

```bash
docker compose down

# Bajar y borrar los datos (reset total)
docker compose down -v
```

---

## 🔗 Relacionado

- [[SeaweedFS-Produccion-VPS]] ← siguiente paso
- [[SeaweedFS-Migracion-Contabo]] ← migrar archivos existentes
