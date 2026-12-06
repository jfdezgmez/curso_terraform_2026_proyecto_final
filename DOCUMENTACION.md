# Documentación del proyecto

**Autor/a:** Jose Fernandez
**Opción:** Floci

## 1. Arquitectura

Planteo dos entornos independientes creados con los mismos módulos. Cada uno tiene su propia VPC (10.0.0.0/16), con una subred pública por zona, un salida a internet y servidores web nginx en EC2. La diferencia principal es que en producción he duplicado las zonas y los servidores para conseguir alta disponibilidad, además de añadir un bucket específico para logs. El estado de Terraform de ambos entornos se guarda en el bucket S3 que genera bootstrap/, separado por claves distintas y protegido con use_lockfile.

| | dev | pro |
| --- | --- | --- |
| Zonas | 1: eu-west-1a | 2: eu-west-1a y eu-west-1b |
| Servidores | 1: a (Desarrollo · servidor A) | 2: a en 1a y b en 1b (Producción · servidor A/B) |
| Bucket de logs | No | Sí: jose-fdez-pro-logs |
| Estado | s3://jose-fdez-tfstate-proyecto/dev/terraform.tfstate | s3://jose-fdez-tfstate-proyecto/pro/terraform.tfstate |

```text
                 Bucket del estado (bootstrap, estado local)
                 ├── dev/terraform.tfstate
                 └── pro/terraform.tfstate

 dev  VPC 10.0.0.0/16               pro  VPC 10.0.0.0/16
 └── Subred 1a ── EC2 a (nginx)     ├── Subred 1a ── EC2 a (nginx)
                                    ├── Subred 1b ── EC2 b (nginx)
                                    └── Bucket de logs (privado y cifrado)
```

## 2. Cómo se ha organizado el código

- bootstrap/: crea el bucket S3 del estado. 
- modules/: tres módulos reutilizados por los dos entornos.
  - red
  - servidor_web
  - logs
- envs/dev y envs/pro: un directorio por entorno.
- scripts/ y .github/workflows/: para las pruebas.

## 3. Decisiones de seguridad

| Medida | Dónde | Por qué |
| --- | --- | --- |
| IMDSv2 obligatorio (`http_tokens = "required"`) | `modules/servidor_web` | Sin token, una aplicación vulnerable (SSRF) podría leer las credenciales de la instancia desde el servicio de metadatos. Corrige AWS-0028 |
| Disco raíz cifrado (`root_block_device { encrypted = true }`) | `modules/servidor_web` | Protege los datos en reposo si se copia o reutiliza el volumen. Corrige AWS-0131 |
| Entrada solo al puerto 80 | `modules/servidor_web` | Grupo de seguridad mínimo: sin SSH ni otros puertos abiertos |
| Cifrado SSE-S3 (AES256) | `modules/logs` y `bootstrap` | Datos en reposo cifrados en los dos buckets |
| Bloqueo del acceso público (los cuatro a `true`) | `modules/logs` y `bootstrap` | Ningún bucket puede hacerse público por ACL ni por política. Corrige AWS-0086, 0087, 0091 y 0093 |
| Versionado y caducidad | `modules/logs` y `bootstrap` | Recuperar versiones anteriores del estado; los logs se borran a los 30 días |
| Estado remoto cifrado y con bloqueo | `backend.tf` + `backend-*.hcl` | `encrypt = true` y `use_lockfile = true`: el estado contiene datos sensibles y no se puede modificar a la vez desde dos sitios |
| Nada privado en Git | `.gitignore` | Fuera el estado, los `terraform.tfvars` y `.terraform/`; ninguna clave en el código |
| Etiquetas por defecto | `providers.tf` | `default_tags` con curso, proyecto, propietario y entorno |
| Trivy y TFLint en el CI | `scripts/ci.sh` | Cada push se analiza; el CI falla con hallazgos HIGH o CRITICAL |



### Hallazgos de Trivy aceptados

Cada excepción (`#trivy:ignore:...`) debe estar justificada aquí y en un comentario junto al recurso.

| Regla | Severidad | Justificación |
| --- | --- | --- |
| AWS-0104 (`modules/servidor_web`, `aws_vpc_security_group_egress_rule.todo`) | CRITICAL | La instancia necesita salir a Internet para instalar nginx con apt al arrancar y recibir actualizaciones. No hay subredes privadas ni NAT, y los repositorios de Ubuntu no tienen un rango de IP fijo. La entrada sí está limitada al puerto 80 |
| AWS-0164 (`modules/red`, `aws_subnet.publica`) | HIGH | Los servidores web son públicos porque no hay balanceador de carga, así que sus subredes asignan IP pública. |
| AWS-0132 (`bootstrap`, `aws_s3_bucket_server_side_encryption_configuration.estado`) | HIGH | El bucket del estado se cifra con SSE-S3 (clave gestionada por AWS) y no con una clave KMS propia.|
| AWS-0132 (`modules/logs`, `aws_s3_bucket_server_side_encryption_configuration.logs`) | HIGH | Igual que el anterior: los logs se cifran con SSE-S3. |

Para secuencializar, describir y analizar esta parte e integrarla, me he apoyado en la inteligencia artificial, ya que había algunos conceptos que no dominaba (SSRF, por ejemplo).

## 4. CI/CD

A través de GitHub Actions en mi fork del repositorio. Además, he ejecutado ./scripts/ci.sh en local.

| Workflow | Cuándo se ejecuta | Qué hace |
| --- | --- | --- |
| ci.yml | En cada push | Llama a scripts/ci.sh: terraform fmt -check, terraform validate de bootstrap y de cada entorno, TFLint con el plugin de AWS y Trivy (falla con hallazgos HIGH o CRITICAL). No necesita credenciales |
| despliegue-prueba.yml | En cada push a main o a mano (workflow_dispatch) | Arranca un Floci dentro del runner y llama a scripts/despliegue-prueba.sh: crea el bucket del estado, despliega dev con el estado en S3, comprueba los outputs, las instancias y el fichero de estado, y lo destruye todo al final, también dice si algo falla |

## 5. Cómo desplegar

```bash
# 1. Bucket del estado (estado local)
cd bootstrap
cp ../envs/dev/terraform.tfvars.example terraform.tfvars   
terraform init && terraform apply
terraform output bucket_estado                            

# 2. Entorno dev (9 recursos)
cd ../envs/dev
cp terraform.tfvars.example terraform.tfvars
terraform init -backend-config=../../backend-floci.hcl -backend-config="bucket=jose-fdez-tfstate-proyecto"
terraform apply

# 3. Entorno pro (20 recursos)
cd ../pro
cp terraform.tfvars.example terraform.tfvars
terraform init -backend-config=../../backend-floci.hcl -backend-config="bucket=jose-fdez-tfstate-proyecto"
terraform apply
```

Para destruir: terraform destroy en envs/pro, después en envs/dev y, por último, en bootstrap.

## 6. Mejoras posibles

- Balanceador y subredes privadas: un ALB en las subredes públicas y las instancias en subredes privadas con NAT. Así creo que desaparecerían las excepciones AWS-0164 y AWS-0104.
