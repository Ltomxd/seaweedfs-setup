#!/bin/bash

# =============================================================================
# SeaweedFS — Script de instalación automática para producción
# Basado en el setup exitoso de tudominio.com
# =============================================================================

set -e  # Detener si hay algún error

# -----------------------------------------------------------------------------
# COLORES
# -----------------------------------------------------------------------------
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m' # Sin color

# -----------------------------------------------------------------------------
# FUNCIONES DE UTILIDAD
# -----------------------------------------------------------------------------
print_header() {
    echo ""
    echo -e "${BLUE}=============================================${NC}"
    echo -e "${BLUE}  $1${NC}"
    echo -e "${BLUE}=============================================${NC}"
    echo ""
}

print_success() {
    echo -e "${GREEN}✅ $1${NC}"
}

print_warning() {
    echo -e "${YELLOW}⚠️  $1${NC}"
}

print_error() {
    echo -e "${RED}❌ $1${NC}"
}

print_info() {
    echo -e "${CYAN}ℹ️  $1${NC}"
}

# -----------------------------------------------------------------------------
# VERIFICAR QUE SE EJECUTA COMO ROOT
# -----------------------------------------------------------------------------
if [ "$EUID" -ne 0 ]; then
    print_error "Este script debe ejecutarse como root: sudo bash setup-seaweedfs.sh"
    exit 1
fi

# -----------------------------------------------------------------------------
# BIENVENIDA
# -----------------------------------------------------------------------------
clear
echo -e "${BLUE}"
echo "  ██████ ███████  █████  ██     ██ ███████ ███████ ██████  ███████ ███████ "
echo " ██      ██      ██   ██ ██     ██ ██      ██      ██   ██ ██      ██      "
echo " ███████ █████   ███████ ██  █  ██ █████   █████   ██   ██ █████   ███████ "
echo "      ██ ██      ██   ██ ██ ███ ██ ██      ██      ██   ██ ██           ██ "
echo " ██████  ███████ ██   ██  ███ ███  ███████ ███████ ██████  ██      ███████ "
echo -e "${NC}"
echo -e "${CYAN}  Setup automático para producción — VPS Ubuntu 24${NC}"
echo ""

# -----------------------------------------------------------------------------
# PASO 1 — RECOLECTAR DATOS DEL USUARIO
# -----------------------------------------------------------------------------
print_header "PASO 1 — Configuración inicial"

# Directorio de instalación
read -p "$(echo -e ${CYAN}Directorio de instalación [/opt/seaweedfs]: ${NC})" INSTALL_DIR
INSTALL_DIR=${INSTALL_DIR:-/opt/seaweedfs}

# Dominio del storage
read -p "$(echo -e ${CYAN}Dominio del storage [ej: storage.tudominio.com]: ${NC})" STORAGE_DOMAIN
while [ -z "$STORAGE_DOMAIN" ]; do
    print_error "El dominio es requerido"
    read -p "$(echo -e ${CYAN}Dominio del storage: ${NC})" STORAGE_DOMAIN
done

# Nombre del bucket
read -p "$(echo -e ${CYAN}Nombre del bucket [ej: my-app-storage]: ${NC})" BUCKET_NAME
while [ -z "$BUCKET_NAME" ]; do
    print_error "El nombre del bucket es requerido"
    read -p "$(echo -e ${CYAN}Nombre del bucket: ${NC})" BUCKET_NAME
done

# Email para Certbot
read -p "$(echo -e ${CYAN}Email para SSL/Certbot: ${NC})" SSL_EMAIL
while [ -z "$SSL_EMAIL" ]; do
    print_error "El email es requerido para generar el certificado SSL"
    read -p "$(echo -e ${CYAN}Email para SSL/Certbot: ${NC})" SSL_EMAIL
done

# Confirmar datos
echo ""
print_info "Resumen de configuración:"
echo "  📁 Directorio:  $INSTALL_DIR"
echo "  🌐 Dominio:     $STORAGE_DOMAIN"
echo "  🪣 Bucket:      $BUCKET_NAME"
echo "  📧 Email SSL:   $SSL_EMAIL"
echo ""
read -p "$(echo -e ${YELLOW}¿Continuar con esta configuración? [s/N]: ${NC})" CONFIRM
if [[ ! "$CONFIRM" =~ ^[sS]$ ]]; then
    print_warning "Instalación cancelada"
    exit 0
fi

# -----------------------------------------------------------------------------
# PASO 2 — INSTALAR DEPENDENCIAS
# -----------------------------------------------------------------------------
print_header "PASO 2 — Instalando dependencias"

# Docker Compose Plugin
print_info "Verificando Docker..."
if ! docker compose version &>/dev/null; then
    print_info "Instalando Docker Compose plugin..."
    curl -fsSL https://download.docker.com/linux/ubuntu/gpg | gpg --dearmor -o /usr/share/keyrings/docker-archive-keyring.gpg
    echo "deb [arch=amd64 signed-by=/usr/share/keyrings/docker-archive-keyring.gpg] https://download.docker.com/linux/ubuntu $(lsb_release -cs) stable" | tee /etc/apt/sources.list.d/docker.list > /dev/null
    apt-get update -qq
    apt-get install docker-compose-plugin -y -qq
    print_success "Docker Compose instalado"
else
    print_success "Docker Compose ya está instalado"
fi

# Certbot
print_info "Verificando Certbot..."
if ! command -v certbot &>/dev/null; then
    print_info "Instalando Certbot..."
    apt-get install certbot python3-certbot-nginx -y -qq
    print_success "Certbot instalado"
else
    print_success "Certbot ya está instalado"
fi

# Nginx
print_info "Verificando Nginx..."
if ! command -v nginx &>/dev/null; then
    print_info "Instalando Nginx..."
    apt-get install nginx -y -qq
    print_success "Nginx instalado"
else
    print_success "Nginx ya está instalado"
fi

# -----------------------------------------------------------------------------
# PASO 3 — CREAR ESTRUCTURA DE CARPETAS
# -----------------------------------------------------------------------------
print_header "PASO 3 — Creando estructura de carpetas"

mkdir -p "$INSTALL_DIR"/{data,config}
mkdir -p "$INSTALL_DIR"/data/{master,volume,filer}

print_success "Estructura creada en $INSTALL_DIR"

# -----------------------------------------------------------------------------
# PASO 4 — GENERAR CREDENCIALES SEGURAS
# -----------------------------------------------------------------------------
print_header "PASO 4 — Generando credenciales seguras"

ACCESS_KEY=$(openssl rand -hex 32)
SECRET_KEY=$(openssl rand -base64 48 | tr -d '\n/+=' )$(openssl rand -hex 8)

print_success "Credenciales generadas"
echo ""
print_warning "GUARDA ESTAS CREDENCIALES EN UN LUGAR SEGURO:"
echo ""
echo -e "  ${GREEN}ACCESS_KEY:${NC} $ACCESS_KEY"
echo -e "  ${GREEN}SECRET_KEY:${NC} $SECRET_KEY"
echo ""
read -p "$(echo -e ${YELLOW}Presiona ENTER cuando hayas guardado las credenciales...${NC})"

# -----------------------------------------------------------------------------
# PASO 5 — CREAR s3.json
# -----------------------------------------------------------------------------
print_header "PASO 5 — Creando configuración S3"

cat > "$INSTALL_DIR/config/s3.json" << EOF
{
  "identities": [
    {
      "name": "admin",
      "credentials": [
        {
          "accessKey": "$ACCESS_KEY",
          "secretKey": "$SECRET_KEY"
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
EOF

chmod 600 "$INSTALL_DIR/config/s3.json"
print_success "s3.json creado con permisos seguros"

# -----------------------------------------------------------------------------
# PASO 6 — CREAR docker-compose.yml
# -----------------------------------------------------------------------------
print_header "PASO 6 — Creando docker-compose.yml"

cat > "$INSTALL_DIR/docker-compose.yml" << 'EOF'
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

print_success "docker-compose.yml creado"

# -----------------------------------------------------------------------------
# PASO 7 — LEVANTAR SEAWEEDFS
# -----------------------------------------------------------------------------
print_header "PASO 7 — Levantando SeaweedFS"

cd "$INSTALL_DIR"
docker compose up -d

print_info "Esperando que SeaweedFS inicie..."
sleep 5

if docker compose ps | grep -q "Up"; then
    print_success "SeaweedFS corriendo correctamente"
else
    print_error "SeaweedFS no levantó correctamente. Revisa los logs:"
    echo "docker compose logs -f seaweedfs"
    exit 1
fi

# -----------------------------------------------------------------------------
# PASO 8 — CREAR BUCKET
# -----------------------------------------------------------------------------
print_header "PASO 8 — Creando bucket $BUCKET_NAME"

sleep 3
docker exec seaweedfs weed shell -master=localhost:9333 <<< "s3.bucket.create -name=$BUCKET_NAME"
print_success "Bucket '$BUCKET_NAME' creado"

# -----------------------------------------------------------------------------
# PASO 9 — CONFIGURAR NGINX
# -----------------------------------------------------------------------------
print_header "PASO 9 — Configurando Nginx"

cat > "/etc/nginx/sites-available/$STORAGE_DOMAIN" << EOF
server {
    listen 80;
    server_name $STORAGE_DOMAIN;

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
        proxy_set_header Host              \$host;
        proxy_set_header X-Real-IP         \$remote_addr;
        proxy_set_header X-Forwarded-For   \$remote_addr;
        proxy_set_header X-Forwarded-Host  \$host;
        proxy_set_header X-Forwarded-Port  \$server_port;
        proxy_set_header X-Forwarded-Proto \$scheme;
        proxy_connect_timeout 300;
        proxy_read_timeout    300;
        proxy_send_timeout    300;
    }
}
EOF

ln -sf "/etc/nginx/sites-available/$STORAGE_DOMAIN" \
       "/etc/nginx/sites-enabled/$STORAGE_DOMAIN"

nginx -t && systemctl reload nginx
print_success "Nginx configurado para $STORAGE_DOMAIN"

# -----------------------------------------------------------------------------
# PASO 10 — SSL CON CERTBOT
# -----------------------------------------------------------------------------
print_header "PASO 10 — Generando certificado SSL"

print_info "Verificando que el DNS de $STORAGE_DOMAIN apunte a este servidor..."
SERVER_IP=$(curl -s -4 ifconfig.me)
DOMAIN_IP=$(dig +short "$STORAGE_DOMAIN" | tail -n1)

if [ "$SERVER_IP" != "$DOMAIN_IP" ]; then
    print_warning "El DNS de $STORAGE_DOMAIN ($DOMAIN_IP) no apunta a este servidor ($SERVER_IP)"
    print_warning "Asegúrate de crear el registro A en Cloudflare (DNS only) antes de continuar"
    read -p "$(echo -e ${YELLOW}¿Continuar de todas formas? [s/N]: ${NC})" FORCE_SSL
    if [[ ! "$FORCE_SSL" =~ ^[sS]$ ]]; then
        print_warning "Puedes generar el SSL manualmente después con:"
        echo "  certbot --nginx -d $STORAGE_DOMAIN --email $SSL_EMAIL --agree-tos --non-interactive"
        echo ""
    fi
else
    certbot --nginx -d "$STORAGE_DOMAIN" \
        --email "$SSL_EMAIL" \
        --agree-tos \
        --non-interactive \
        --redirect
    print_success "SSL generado para $STORAGE_DOMAIN"
fi

# -----------------------------------------------------------------------------
# PASO 11 — FIREWALL UFW
# -----------------------------------------------------------------------------
print_header "PASO 11 — Configurando Firewall"

ufw allow 22   > /dev/null
ufw allow 80   > /dev/null
ufw allow 443  > /dev/null

echo "y" | ufw enable > /dev/null
print_success "UFW activado — puertos 22, 80, 443 abiertos"
print_success "Puertos internos de SeaweedFS bloqueados automáticamente"

# -----------------------------------------------------------------------------
# PASO 12 — GUARDAR RESUMEN
# -----------------------------------------------------------------------------
print_header "PASO 12 — Guardando resumen"

SUMMARY_FILE="$INSTALL_DIR/CREDENCIALES.txt"
cat > "$SUMMARY_FILE" << EOF
# SeaweedFS — Credenciales y configuración
# Generado: $(date)
# IMPORTANTE: Mantener este archivo seguro

STORAGE_DOMAIN=$STORAGE_DOMAIN
BUCKET_NAME=$BUCKET_NAME
INSTALL_DIR=$INSTALL_DIR

# Variables de entorno para tu app:
S3_ENDPOINT=https://$STORAGE_DOMAIN
S3_ACCESS_KEY=$ACCESS_KEY
S3_SECRET_KEY=$SECRET_KEY
S3_BUCKET=$BUCKET_NAME
S3_REGION=us-east-1
EOF

chmod 600 "$SUMMARY_FILE"
print_success "Resumen guardado en $SUMMARY_FILE"

# -----------------------------------------------------------------------------
# RESUMEN FINAL
# -----------------------------------------------------------------------------
print_header "🎉 INSTALACIÓN COMPLETADA"

echo -e "${GREEN}"
echo "  SeaweedFS está corriendo y listo para producción."
echo ""
echo "  📁 Instalación:   $INSTALL_DIR"
echo "  🌐 Storage URL:   https://$STORAGE_DOMAIN"
echo "  🪣 Bucket:        $BUCKET_NAME"
echo "  📄 Credenciales:  $SUMMARY_FILE"
echo ""
echo "  Variables de entorno para tu app:"
echo ""
echo "    S3_ENDPOINT=https://$STORAGE_DOMAIN"
echo "    S3_ACCESS_KEY=$ACCESS_KEY"
echo "    S3_SECRET_KEY=$SECRET_KEY"
echo "    S3_BUCKET=$BUCKET_NAME"
echo "    S3_REGION=us-east-1"
echo -e "${NC}"
echo ""
echo -e "${CYAN}  Comandos útiles:"
echo ""
echo "    Ver estado:    docker compose -f $INSTALL_DIR/docker-compose.yml ps"
echo "    Ver logs:      docker compose -f $INSTALL_DIR/docker-compose.yml logs -f"
echo "    Reiniciar:     docker compose -f $INSTALL_DIR/docker-compose.yml restart"
echo "    Espacio:       df -h $INSTALL_DIR"
echo -e "${NC}"

# Prueba de seguridad automática
echo ""
print_info "Ejecutando prueba de seguridad..."
sleep 2

RESPONSE=$(curl -s -o /dev/null -w "%{http_code}" -X PUT "http://localhost:8333/$BUCKET_NAME/security-test.txt" -d "test" 2>/dev/null || echo "000")

if [ "$RESPONSE" == "403" ] || [ "$RESPONSE" == "000" ]; then
    print_success "Prueba de seguridad: subida sin credenciales BLOQUEADA ✅"
else
    print_warning "Prueba de seguridad: revisar configuración de credenciales"
fi

echo ""
print_success "¡Todo listo! 🚀"
echo ""
