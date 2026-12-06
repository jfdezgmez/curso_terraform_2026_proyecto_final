# MÓDULO logs · Bucket S3 para los logs, con caducidad de los objetos

resource "aws_s3_bucket" "logs" {
  bucket        = var.nombre
  force_destroy = true
}

resource "aws_s3_bucket_versioning" "logs" {
  bucket = aws_s3_bucket.logs.id

  versioning_configuration {
    status = "Enabled"
  }
}

# Cifrado en reposo con SSE-S3 (AES256).
# Excepción justificada (AWS-0132): se cifra con la clave gestionada por S3 y no
# con una clave KMS propia (CMK). Para unos logs de curso es suficiente y evita el
# coste y la gestión de una clave KMS. En un proyecto real con requisitos de
# auditoría usaríamos aws:kms con una CMK y rotación.
#trivy:ignore:AWS-0132
resource "aws_s3_bucket_server_side_encryption_configuration" "logs" {
  bucket = aws_s3_bucket.logs.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

# Bucket privado: los cuatro bloqueos del acceso público activados.
# Corrige AWS-0086, AWS-0087, AWS-0091 y AWS-0093
resource "aws_s3_bucket_public_access_block" "logs" {
  bucket = aws_s3_bucket.logs.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_lifecycle_configuration" "logs" {
  bucket = aws_s3_bucket.logs.id

  rule {
    id     = "caducar-logs"
    status = "Enabled"

    filter {}

    expiration {
      days = var.dias_retencion
    }

    noncurrent_version_expiration {
      noncurrent_days = var.dias_retencion
    }
  }
}
